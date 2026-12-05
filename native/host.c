// Minimal host for the wasm2c translation of CoreHello.wasm.
// Supplies the one import the world declares (host.print) and drives the
// component-model-style core exports: initialize, run, run_post.
#include <stdio.h>
#include <time.h>

#include "corehello.h"

// wasm2c names the import module after its Wasm name,
// "cm32p2|exp:hello/host@0.1", hex-escaping the punctuation.
#define HOST_T struct w2c_cm32p20x7Cexp0x3Ahello0x2Fhost0x4000x2E1
HOST_T {
  w2c_corehello* module;
};

// print(message: string) lowers to (ptr, len) into the module's linear memory.
void w2c_cm32p20x7Cexp0x3Ahello0x2Fhost0x4000x2E1_print(HOST_T* host, u32 ptr, u32 len) {
  wasm_rt_memory_t* mem = &host->module->w2c_cm32p2_memory;
  if ((u64)ptr + len > mem->size) {
    fprintf(stderr, "print: out of bounds (%u+%u > %llu)\n", ptr, len, (unsigned long long)mem->size);
    return;
  }
  printf("[wasm] %.*s\n", (int)len, (const char*)mem->data + ptr);
}

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}

int main(void) {
  wasm_rt_init();

  w2c_corehello module;
  HOST_T host = {&module};
  wasm2c_corehello_instantiate(&module, &host);
  printf("linear memory after instantiate: %llu bytes\n", (unsigned long long)module.w2c_cm32p2_memory.size);

  w2c_corehello_cm32p2_initialize(&module);

  double t0 = now_ms();
  u32 result = w2c_corehello_cm32p20x7C0x7Crun(&module);
  double t1 = now_ms();
  w2c_corehello_cm32p20x7C0x7Crun_post(&module, result);

  printf("run() returned %u in %.1f ms\n", result, t1 - t0);
  printf("linear memory after run: %llu bytes\n", (unsigned long long)module.w2c_cm32p2_memory.size);

  wasm2c_corehello_free(&module);
  wasm_rt_free();
  return result == 42 ? 0 : 1;
}
