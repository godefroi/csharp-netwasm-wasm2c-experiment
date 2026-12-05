#!/usr/bin/env bash
# Step 2: what does the hello-world output actually contain? Count EH and SIMD
# opcodes, and list the core module's imports (what a host would have to supply).
set -uxo pipefail
cd /work/src/Hello/publish/local
WT=$(find /root/.nuget/packages -type f -name wasm-tools -perm -u+x | head -1)
echo "wasm-tools: $WT"
"$WT" --version
"$WT" component wit Hello.wasm | head -60
CORE=/work/src/Hello/bin/Release/net10.0-netwasm/Hello.core.wasm
ls -la "$CORE"
"$WT" print "$CORE" > /work/logs/02-hello.core.wat
echo "--- opcode counts in Hello.core.wasm"
for op in try_table throw_ref 'throw ' v128 i8x16 i32x4 'memory.grow' call_indirect; do
  printf '%-14s %s\n' "$op" "$(grep -c -- "$op" /work/logs/02-hello.core.wat)"
done
echo "--- imports"
grep '(import' /work/logs/02-hello.core.wat
echo "--- memory / exports"
grep -E '\((memory|export)' /work/logs/02-hello.core.wat
