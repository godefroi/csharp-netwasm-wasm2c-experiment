#!/usr/bin/env bash
# Step 6: benchmarks through the whole chain (C# -> NetWasm CoreModule -> wasm2c
# -> gcc), compared with the same loop written in plain C. Timing happens inside
# the module through a host-supplied clock, so each benchmark is measured alone.
#   bits     xorshift32 + bit fiddling, 50M iterations (not constant-foldable)
#   throw    100k throw/catch of an exception through 3 frames
#   finally  10M iterations of a loop body wrapped in try/finally; measures the
#            per-entry cost of wasm2c's setjmp-based try_table lowering
set -euo pipefail
WT=$(find /root/.nuget/packages -type f -name wasm-tools -perm -u+x | head -1)
P=/work/src/CoreBench
rm -rf "$P" && mkdir -p "$P/wit" && cd "$P"

cat > wit/bench.wit <<'EOF'
package exp:bench@0.1.0;

interface host {
  print: func(message: string);
  now-us: func() -> u64;
}

world bench {
  import host;
  export run: func() -> s32;
}
EOF

cat > CoreBench.csproj <<'EOF'
<Project Sdk="NetWasm.Sdk/0.16.1">
  <PropertyGroup>
    <OutputType>CoreModule</OutputType>
    <TargetFramework>net10.0-netwasm</TargetFramework>
    <ImplicitUsings>disable</ImplicitUsings>
    <Nullable>enable</Nullable>
    <NetWasmWitPath>$(MSBuildProjectDirectory)/wit</NetWasmWitPath>
    <NetWasmWorld>exp:bench@0.1.0/bench</NetWasmWorld>
    <NetWasmOptimization>O3</NetWasmOptimization>
  </PropertyGroup>
  <ItemGroup>
    <NetWasmWit Include="wit/bench.wit" World="exp:bench@0.1.0/bench" Namespace="CoreBench.Wit" Accessibility="Internal" />
  </ItemGroup>
</Project>
EOF

cat > Program.cs <<'EOF'
using System;

namespace CoreBench.Wit;

internal static partial class BenchExports
{
    static int s_sink;

    public static partial int Run()
    {
        ulong t0 = HostImports.NowUs();
        uint bits = Bits(1u, 50_000_000);
        ulong t1 = HostImports.NowUs();
        HostImports.Print($"bits    result={bits} time_us={t1 - t0}");

        t0 = HostImports.NowUs();
        int caught = 0;
        for (int i = 0; i < 100_000; i++)
        {
            try { Throw(2, i); }
            catch (InvalidOperationException) { caught++; }
        }
        t1 = HostImports.NowUs();
        HostImports.Print($"throw   caught={caught} time_us={t1 - t0}");

        t0 = HostImports.NowUs();
        int fin = 0;
        for (int i = 0; i < 10_000_000; i++)
        {
            // The callee can throw (on a value only known at runtime) and isn't
            // inlined, so the try region can't be optimized away. An earlier
            // version with `s_sink += i` as the body ran at ~0.3 ns/iteration,
            // i.e. the try had been elided.
            try { s_sink += MaybeThrow(i); }
            finally { fin++; }
        }
        t1 = HostImports.NowUs();
        HostImports.Print($"finally count={fin} sink={s_sink} time_us={t1 - t0}");
        return 42;
    }

    static uint Bits(uint x, int n)
    {
        uint acc = 0;
        for (int i = 0; i < n; i++)
        {
            x ^= x << 13; x ^= x >> 17; x ^= x << 5;
            acc ^= (x >> (i & 7)) | (x << 3);
        }
        return acc;
    }

    static int s_trigger = -1;

    [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
    static int MaybeThrow(int i)
    {
        if (i == s_trigger) throw new InvalidOperationException("never");
        return i;
    }

    static void Throw(int depth, int i)
    {
        if (depth > 0) { Throw(depth - 1, i); return; }
        throw new InvalidOperationException("boom");
    }
}
EOF

dotnet publish -c Release -o publish 2>&1 | grep -E 'error|warn|Optimiz|->' || true
ls -la publish/CoreBench.wasm
"$WT" print publish/CoreBench.wasm > /work/logs/06-corebench.wat
echo "try_table: $(grep -c try_table /work/logs/06-corebench.wat)  v128: $(grep -c v128 /work/logs/06-corebench.wat)"
grep '(import\|(memory' /work/logs/06-corebench.wat

N=/work/native/bench && rm -rf "$N" && mkdir -p "$N" && cd "$N"
cp "$P/publish/CoreBench.wasm" .
wasm2c CoreBench.wasm -n corebench -o corebench.c
grep -E '^(void|u32|u64).*w2c_.*host.*\(' corebench.h
echo "wasm_rt_try sites in C: $(grep -c wasm_rt_try corebench.c)"
# Show the try sites inside the function that calls MaybeThrow in a loop, to
# confirm a setjmp sits in the hot loop (look for a loop label near a try).
grep -n -E 'wasm_rt_try|^static .*\(|L[0-9]+:|goto L' corebench.c | grep -B2 -A2 wasm_rt_try | head -60

# Same import-name mangling scheme as host.c in step 5.
H='w2c_cm32p20x7Cexp0x3Abench0x2Fhost0x4000x2E1'
cat > host.c <<EOF
#include <stdio.h>
#include <time.h>
#include "corebench.h"
#include "wasm-rt-impl.h"
struct $H { w2c_corebench* module; };
void ${H}_print(struct $H* h, u32 ptr, u32 len) {
  wasm_rt_memory_t* m = &h->module->w2c_cm32p2_memory;
  if ((u64)ptr + len > m->size) { fprintf(stderr, "print OOB\n"); return; }
  printf("  [cs] %.*s  (linear memory now %llu KiB)\n", (int)len, (const char*)m->data + ptr,
         (unsigned long long)m->size / 1024);
}
u64 ${H}_now0x2Dus(struct $H* h) {
  struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
  return (u64)ts.tv_sec * 1000000u + ts.tv_nsec / 1000;
}
int main(void) {
  wasm_rt_init();
  w2c_corebench mod; struct $H host = {&mod};
  wasm2c_corebench_instantiate(&mod, &host);
  // Traps longjmp to the runtime's jump buffer; without this the process aborts.
  wasm_rt_trap_t trap = wasm_rt_impl_try();
  if (trap != WASM_RT_TRAP_NONE) {
    printf("  TRAP: %s\n", wasm_rt_strerror(trap));
    return 2;
  }
  w2c_corebench_cm32p2_initialize(&mod);
  u32 r = w2c_corebench_cm32p20x7C0x7Crun(&mod);
  w2c_corebench_cm32p20x7C0x7Crun_post(&mod, r);
  printf("  linear memory high-water: %llu bytes\n", (unsigned long long)mod.w2c_cm32p2_memory.size);
  wasm2c_corebench_free(&mod); wasm_rt_free();
  return r == 42 ? 0 : 1;
}
EOF

cat > baseline.c <<'EOF'
// The "bits" benchmark written directly in C, as the reference point.
#include <stdio.h>
#include <time.h>
static unsigned bits(unsigned x, int n) {
  unsigned acc = 0;
  for (int i = 0; i < n; i++) {
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    acc ^= (x >> (i & 7)) | (x << 3);
  }
  return acc;
}
int main(void) {
  struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
  unsigned r = bits(1u, 50000000);
  clock_gettime(CLOCK_MONOTONIC, &b);
  printf("  [c ] bits    result=%u time_us=%ld\n", r,
         (b.tv_sec - a.tv_sec) * 1000000L + (b.tv_nsec - a.tv_nsec) / 1000);
}
EOF

RT=/opt/wabt/wasm2c
SRC="corebench.c host.c $RT/wasm-rt-impl.c $RT/wasm-rt-mem-impl.c $RT/wasm-rt-exceptions-impl.c"
INC="-I. -I$RT -I/opt/wabt/simde"
gcc -O2 -std=gnu11 $INC $SRC -lm -o bench-guard
gcc -O2 -std=gnu11 $INC -DWASM_RT_MEMCHECK_BOUNDS_CHECK=1 -DWASM_RT_USE_MMAP=0 $SRC -lm -o bench-mcu
# mcu-unchecked: no wasm-level stack depth checks. wasm2c's depth counter
# (the default once mmap is off) leaks on every caught exception because
# wasm_rt_try doesn't restore wasm_rt_call_stack_depth; the bench-mcu run traps
# with "Call stack exhausted" after enough throws. On ESP-IDF the RTOS stack
# guard would cover overflow instead.
gcc -O2 -std=gnu11 $INC -DWASM_RT_MEMCHECK_BOUNDS_CHECK=1 -DWASM_RT_USE_MMAP=0 \
    -DWASM_RT_NONCONFORMING_UNCHECKED_STACK_EXHAUSTION=1 $SRC -lm -o bench-mcu-unchecked
gcc -O2 baseline.c -o baseline
size bench-guard bench-mcu bench-mcu-unchecked

for v in baseline bench-guard bench-mcu bench-mcu-unchecked; do
  echo "########## $v"
  for i in 1 2 3; do ./$v || echo "  (exit $?)"; done
done
