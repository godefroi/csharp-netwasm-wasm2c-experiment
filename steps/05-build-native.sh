#!/usr/bin/env bash
# Step 5: compile the wasm2c output plus host.c with plain gcc and run it.
# Two variants:
#   guard   - wasm2c defaults on x86-64 (mmap + guard pages, no bounds checks)
#   mcu     - what an MMU-less microcontroller would need: explicit bounds
#             checks and malloc'd linear memory instead of mmap
set -euo pipefail
cd /work/native
RT=/opt/wabt/wasm2c
SRC="corehello.c host.c $RT/wasm-rt-impl.c $RT/wasm-rt-mem-impl.c $RT/wasm-rt-exceptions-impl.c"
INC="-I. -I$RT -I/opt/wabt/simde"
gcc --version | head -1

build() {  # $1 = name, rest = extra flags
  local name=$1; shift
  echo "########## $name: $*"
  gcc -O2 -std=gnu11 $INC "$@" $SRC -lm -o "corehello-$name"
  size "corehello-$name"
  for i in 1 2 3; do "./corehello-$name"; done
}

build guard
build mcu -DWASM_RT_MEMCHECK_BOUNDS_CHECK=1 -DWASM_RT_USE_MMAP=0
