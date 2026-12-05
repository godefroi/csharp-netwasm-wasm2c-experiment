#!/usr/bin/env bash
# Step 9: tell apart two explanations for step 8's failures under a memory cap.
#   (a) the GC grows instead of collecting when it could have collected, or
#   (b) the GC needs memory in fixed ~1 MiB segments regardless of live data.
# Same workload as step 7, but Run() catches whatever escapes and prints its
# type/message, and the cap is swept around the uncapped high-water marks
# (start 256 KiB = 4 pages; after throws 1344 KiB = 21 pages; after allocs 2368 KiB = 37 pages).
set -euo pipefail
P=/work/src/CoreMemSweep
rm -rf "$P" && mkdir -p "$P/wit" && cd "$P"
cp /work/src/CoreBench/wit/bench.wit wit/
sed -e 's/CoreBench/CoreMemSweep/g' /work/src/CoreBench/CoreBench.csproj > CoreMemSweep.csproj
cat > Program.cs <<'EOF'
using System;

namespace CoreMemSweep.Wit;

internal static partial class BenchExports
{
    static object? s_keep;

    public static partial int Run()
    {
        try
        {
            for (int round = 1; round <= 3; round++)
            {
                for (int i = 0; i < 100_000; i++)
                {
                    try { throw new InvalidOperationException("boom"); }
                    catch (InvalidOperationException) { }
                }
                HostImports.Print($"throw round {round} ok");
            }
            for (int round = 1; round <= 3; round++)
            {
                for (int i = 0; i < 100_000; i++) s_keep = new byte[64];
                HostImports.Print($"alloc round {round} ok");
            }
            return 42;
        }
        catch (Exception e)
        {
            HostImports.Print("escaped: " + e.GetType().FullName + ": " + e.Message);
            return 1;
        }
    }
}
EOF
dotnet publish -c Release -o publish 2>&1 | grep -E 'error' || true

D=/work/native/memsweep && rm -rf "$D" && mkdir -p "$D" && cd "$D"
cp "$P/publish/CoreMemSweep.wasm" .
wasm2c CoreMemSweep.wasm -n coremem -o coremem.c
cp /work/native/mem-Compact/host.c .
RT=/opt/wabt/wasm2c
grep -o 'wasm_rt_allocate_memory([^;]*' coremem.c
for pages in 5 8 12 16 19 20 21 22 36 37 38; do
  echo "########## max $pages pages ($((pages * 64)) KiB)"
  sed -E "s/(wasm_rt_allocate_memory\(&instance->w2c_cm32p2_memory, [0-9]+, )32768,/\1$pages,/" coremem.c > coremem-cap.c
  gcc -O2 -std=gnu11 -I. -I$RT -I/opt/wabt/simde -DWASM_RT_MEMCHECK_BOUNDS_CHECK=1 -DWASM_RT_USE_MMAP=0 \
      -DWASM_RT_NONCONFORMING_UNCHECKED_STACK_EXHAUSTION=1 \
      coremem-cap.c host.c $RT/wasm-rt-impl.c $RT/wasm-rt-mem-impl.c $RT/wasm-rt-exceptions-impl.c -lm -o mem-cap
  ./mem-cap || echo "  (exit $?)"
done
