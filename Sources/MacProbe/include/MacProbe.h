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

/// Allocated bytes under each root, on the root's own volume, read with getattrlistbulk on
/// several threads. A file with more than one name counts once.
typedef struct GMDiskUsage GMDiskUsage;
GMDiskUsage *gm_du_open(void);
void gm_du_add(GMDiskUsage *job, const char *root);
/// Blocks until every root is measured or the job is cancelled.
void gm_du_run(GMDiskUsage *job, int threads);
void gm_du_cancel(GMDiskUsage *job);
/// The bytes measured so far, or -1 when the root could not be read.
int64_t gm_du_total(GMDiskUsage *job, int root);
void gm_du_counts(GMDiskUsage *job, int64_t *visited, int64_t *skipped);
void gm_du_close(GMDiskUsage *job);
