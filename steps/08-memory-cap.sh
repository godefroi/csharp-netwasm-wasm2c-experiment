#!/usr/bin/env bash
# Step 8: does the Compact GC collect instead of growing when memory.grow is
# refused? Rewrite the max-pages argument in wasm2c's generated instantiate
# (module declares 3 initial / 32768 max pages of 64 KiB) to simulate a small
# chip, then rerun the step 7 workload.
#   8 pages = 512 KiB (all of an ESP32-C6's SRAM; unrealistic but an upper bound)
#   6 pages = 384 KiB
#   5 pages = 320 KiB (the high-water mark the bits benchmark reached)
#   4 pages = 256 KiB
set -euo pipefail
RT=/opt/wabt/wasm2c
cd /work/native/mem-Compact
for pages in 8 6 5 4; do
  echo "########## max $pages pages ($((pages * 64)) KiB)"
  sed -e "s/wasm_rt_allocate_memory(&instance->w2c_cm32p2_memory, 3, 32768,/wasm_rt_allocate_memory(\&instance->w2c_cm32p2_memory, 3, $pages,/" \
      coremem.c > coremem-cap.c
  grep -c "w2c_cm32p2_memory, 3, $pages," coremem-cap.c
  gcc -O2 -std=gnu11 -I. -I$RT -I/opt/wabt/simde -DWASM_RT_MEMCHECK_BOUNDS_CHECK=1 -DWASM_RT_USE_MMAP=0 \
      -DWASM_RT_NONCONFORMING_UNCHECKED_STACK_EXHAUSTION=1 \
      coremem-cap.c host.c $RT/wasm-rt-impl.c $RT/wasm-rt-mem-impl.c $RT/wasm-rt-exceptions-impl.c -lm -o mem-cap
  ./mem-cap || echo "  (exit $?)"
done
