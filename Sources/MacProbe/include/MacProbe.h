#pragma once
#include <stdint.h>

typedef struct {
  int32_t pid;
  uint64_t start, time_ns, resident;
  char name[128];
} GMProcess;
int gm_processes(GMProcess *rows, int capacity);
int gm_cpu(uint32_t *ticks, int capacity);
int gm_network(const char *name, uint64_t *received, uint64_t *sent);
typedef struct {
  uint64_t wired, compressed, active, swap;
  int pressure;
} GMMemory;
GMMemory gm_memory(void);
