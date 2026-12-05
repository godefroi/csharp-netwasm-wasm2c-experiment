#!/usr/bin/env bash
# Step 7: why does linear memory grow from 320 KiB to 1344 KiB during the throw
# benchmark? Run five rounds of 100k throw/catch and an allocation-only loop,
# printing linear memory after each round, under each collector NetWasm offers.
# A plateau means heap-growth policy; steady growth would mean a leak.
set -euo pipefail
P=/work/src/CoreMem
rm -rf "$P" && mkdir -p "$P/wit" && cd "$P"
cp /work/src/CoreBench/wit/bench.wit wit/
sed -e 's/CoreBench/CoreMem/g' /work/src/CoreBench/CoreBench.csproj > CoreMem.csproj

cat > Program.cs <<'EOF'
using System;

namespace CoreMem.Wit;

internal static partial class BenchExports
{
    static object? s_keep;

    public static partial int Run()
    {
        HostImports.Print("start");
        for (int round = 1; round <= 5; round++)
        {
            int caught = 0;
            for (int i = 0; i < 100_000; i++)
            {
                try { throw new InvalidOperationException("boom"); }
                catch (InvalidOperationException) { caught++; }
            }
            HostImports.Print($"throw round {round} caught={caught}");
        }
        for (int round = 1; round <= 5; round++)
        {
            // 100k short-lived 64-byte arrays per round, no exceptions involved.
            for (int i = 0; i < 100_000; i++) s_keep = new byte[64];
            HostImports.Print($"alloc round {round}");
        }
        return 42;
    }
}
EOF

H='w2c_cm32p20x7Cexp0x3Abench0x2Fhost0x4000x2E1'
RT=/opt/wabt/wasm2c
for gc in Compact NetWasm NetWasmGen; do
  echo "########## NetWasmGarbageCollector=$gc"
  dotnet publish -c Release -o "publish-$gc" -p:NetWasmGarbageCollector=$gc 2>&1 | grep -E 'error' || true
  ls -la "publish-$gc/CoreMem.wasm"
  D=/work/native/mem-$gc && rm -rf "$D" && mkdir -p "$D" && cd "$D"
  cp "$P/publish-$gc/CoreMem.wasm" .
  wasm2c CoreMem.wasm -n coremem -o coremem.c
  sed -e 's/corebench/coremem/g' /work/native/bench/host.c > host.c
  gcc -O2 -std=gnu11 -I. -I$RT -I/opt/wabt/simde -DWASM_RT_MEMCHECK_BOUNDS_CHECK=1 -DWASM_RT_USE_MMAP=0 \
      -DWASM_RT_NONCONFORMING_UNCHECKED_STACK_EXHAUSTION=1 \
      coremem.c host.c $RT/wasm-rt-impl.c $RT/wasm-rt-mem-impl.c $RT/wasm-rt-exceptions-impl.c -lm -o mem
  ./mem || echo "  (exit $?)"
  cd "$P"
done
