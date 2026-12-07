#pragma once
#include <stdint.h>

typedef struct {
  int32_t pid, ppid;
  uint64_t start, time_ns, resident, written;
  char name[128];
} GMProcess;
int gm_processes(GMProcess *rows, int capacity);
int gm_cwd(int32_t pid, char *path, int capacity, uint64_t *started);
int32_t gm_parent(int32_t pid, char *name, int capacity);
int gm_cpu(uint32_t *ticks, int capacity);
int gm_network(const char *name, uint64_t *received, uint64_t *sent);
typedef struct {
  uint64_t wired, compressed, active, swap;
  uint64_t swapouts;
  int has_vm_stats, pressure;
} GMMemory;
GMMemory gm_memory(void);

#include <CoreFoundation/CoreFoundation.h>
typedef struct GMClocks GMClocks;
GMClocks *gm_clocks_open(void);
void gm_clocks_close(GMClocks *source);
CFDictionaryRef gm_clocks_sample(GMClocks *source) CF_RETURNS_RETAINED;
