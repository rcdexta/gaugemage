#pragma once
#include <stdint.h>

typedef struct {
  int32_t pid, ppid;
  uint64_t start, time_ns, resident, written;
  /// CPU energy in nanojoules and instructions since the process started: all cores, then the
  /// performance cores alone.
  uint64_t energy, energy_p, instructions, instructions_p;
  /// CPU time of the child processes that ended.
  uint64_t child_ns;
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

/// Watts of the whole Mac from the power controller, and of the GPU since the previous sample.
/// A value is -1 when this Mac does not report it.
typedef struct {
  double mac, gpu;
} GMPower;
typedef struct GMPowerSource GMPowerSource;
GMPowerSource *gm_power_open(void);
void gm_power_close(GMPowerSource *source);
GMPower gm_power_sample(GMPowerSource *source);

typedef struct {
  int32_t pid;
  uint64_t time_ns;
} GMGPUTime;
/// GPU time per process since it opened the GPU. Returns the number of rows.
int gm_gpu_times(GMPowerSource *source, GMGPUTime *rows, int capacity);

/// Traffic of the unified memory in GB/s, and the percent of their time awake that the performance
/// cores wait for memory. The chip counts both in steps, so they are estimates. -1 when this chip
/// does not report one.
typedef struct {
  double bandwidth, stall;
} GMDRAM;
typedef struct GMDRAMSource GMDRAMSource;
GMDRAMSource *gm_dram_open(void);
void gm_dram_close(GMDRAMSource *source);
GMDRAM gm_dram_sample(GMDRAMSource *source);

/// macOS keeps each app or service, with all that it starts, in one group. A group's totals still
/// count the processes that ended, and macOS reports them for system services too.
typedef struct {
  int32_t pid;
  uint64_t group;
} GMMember;
/// The group of every process. Returns the number of rows.
int gm_members(GMMember *rows, int capacity);
typedef struct {
  uint64_t started, time_ns, energy, instructions, instructions_p;
} GMGroupUse;
int gm_group_use(uint64_t group, GMGroupUse *use);

/// The app that macOS holds responsible for a process, such as Safari for its web content
/// processes, or -1.
int32_t gm_responsible(int32_t pid);

/// Moves a process to the efficiency cores, or lets it use every core again, like
/// `taskpolicy -b -p` and `taskpolicy -B -p`. macOS also lowers its disk and network priority.
/// Processes that it starts later inherit the move. Returns 0 when macOS refuses.
int gm_efficiency(int32_t pid, int on);
