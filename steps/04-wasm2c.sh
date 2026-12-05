#!/usr/bin/env bash
# Step 4: translate the CoreModule to C with wasm2c and look at what the host
# has to provide (import signatures, instance struct, exports).
set -euo pipefail
OUT=/work/native
mkdir -p "$OUT"
cd "$OUT"
cp /work/src/CoreHello/publish/CoreHello.wasm .
wasm2c --version
wasm2c CoreHello.wasm -n corehello -o corehello.c
ls -la corehello.c corehello.h
wc -l corehello.c
echo "--- header: imports / exports / instance"
grep -n -E 'w2c_|wasm_rt_' corehello.h | grep -v '^\s*//' | head -60
