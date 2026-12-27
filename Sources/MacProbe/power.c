#include "MacProbe.h"
#include <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>

// IOReport has no public header. See clocks.c for the calls both files share.
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t,
                                                   uint64_t) __attribute__((weak_import));
extern CFTypeRef IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *,
                                            uint64_t, CFTypeRef) __attribute__((weak_import));
extern CFDictionaryRef IOReportCreateSamples(CFTypeRef, CFDictionaryRef, CFTypeRef)
    __attribute__((weak_import));
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef, CFDictionaryRef, CFTypeRef)
    __attribute__((weak_import));
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef) __attribute__((weak_import));
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef) __attribute__((weak_import));
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef, int) __attribute__((weak_import));

struct GMPowerSource {
  io_connect_t smc;
  io_service_t gpu;
  CFTypeRef subscription;
  CFMutableDictionaryRef channels;
  CFDictionaryRef previous;
  uint64_t previous_ns;
};

/// The System Management Controller's request layout. The driver checks its size.
typedef struct {
  uint32_t key;
  uint8_t version[8], limits[16];
  struct {
    uint32_t size, type;
    uint8_t attributes;
  } info;
  uint8_t result, status, command;
  uint32_t index;
  uint8_t bytes[32];
} SMCRequest;

static uint32_t code(const char *s) {
  return (uint32_t)s[0] << 24 | (uint32_t)s[1] << 16 | (uint32_t)s[2] << 8 | (uint32_t)s[3];
}

static int smc_float(io_connect_t smc, const char *key, float *value) {
  SMCRequest in = {.key = code(key), .command = 9}, out = {0};
  size_t size = sizeof(out);
  if (IOConnectCallStructMethod(smc, 2, &in, sizeof(in), &out, &size) || out.result ||
      out.info.type != code("flt ") || out.info.size != 4)
    return 0;
  in.info.size = 4;
  in.command = 5;
  size = sizeof(out);
  memset(&out, 0, sizeof(out));
  if (IOConnectCallStructMethod(smc, 2, &in, sizeof(in), &out, &size) || out.result)
    return 0;
  memcpy(value, out.bytes, 4);
  return 1;
}

static CFMutableDictionaryRef gpu_channels(void) {
  if (!IOReportCopyChannelsInGroup || !IOReportCreateSubscription || !IOReportCreateSamples ||
      !IOReportCreateSamplesDelta || !IOReportChannelGetChannelName || !IOReportChannelGetUnitLabel ||
      !IOReportSimpleGetIntegerValue)
    return NULL;
  CFDictionaryRef all = IOReportCopyChannelsInGroup(CFSTR("Energy Model"), NULL, 0, 0, 0);
  if (!all)
    return NULL;
  CFMutableDictionaryRef wanted = CFDictionaryCreateMutableCopy(NULL, 0, all);
  CFMutableArrayRef kept = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
  CFArrayRef rows = CFDictionaryGetValue(all, CFSTR("IOReportChannels"));
  for (CFIndex i = 0; rows && i < CFArrayGetCount(rows); ++i) {
    CFDictionaryRef row = CFArrayGetValueAtIndex(rows, i);
    CFStringRef name = IOReportChannelGetChannelName(row);
    if (name && CFEqual(name, CFSTR("GPU Energy")))
      CFArrayAppendValue(kept, row);
  }
  CFDictionarySetValue(wanted, CFSTR("IOReportChannels"), kept);
  CFIndex count = CFArrayGetCount(kept);
  CFRelease(kept);
  CFRelease(all);
  if (count)
    return wanted;
  CFRelease(wanted);
  return NULL;
}

GMPowerSource *gm_power_open(void) {
  GMPowerSource *s = calloc(1, sizeof(*s));
  if (!s)
    return NULL;
  io_iterator_t found = 0;
  if (!IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &found)) {
    io_service_t service;
    while ((service = IOIteratorNext(found))) {
      if (!s->smc && IOServiceOpen(service, mach_task_self(), 0, &s->smc))
        s->smc = 0;
      IOObjectRelease(service);
    }
    IOObjectRelease(found);
  }
  s->gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"));
  CFMutableDictionaryRef wanted = gpu_channels();
  if (wanted) {
    s->subscription = IOReportCreateSubscription(NULL, wanted, &s->channels, 0, NULL);
    CFRelease(wanted);
  }
  return s;
}

void gm_power_close(GMPowerSource *s) {
  if (!s)
    return;
  if (s->smc)
    IOServiceClose(s->smc);
  if (s->gpu)
    IOObjectRelease(s->gpu);
  if (s->previous)
    CFRelease(s->previous);
  if (s->channels)
    CFRelease(s->channels);
  if (s->subscription)
    CFRelease(s->subscription);
  free(s);
}

static double joules(CFDictionaryRef delta) {
  double total = -1;
  CFArrayRef rows = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
  for (CFIndex i = 0; rows && i < CFArrayGetCount(rows); ++i) {
    CFDictionaryRef row = CFArrayGetValueAtIndex(rows, i);
    CFStringRef unit = IOReportChannelGetUnitLabel(row);
    double scale = !unit                              ? 0
                   : CFStringHasPrefix(unit, CFSTR("nJ")) ? 1e-9
                   : CFStringHasPrefix(unit, CFSTR("uJ")) ? 1e-6
                   : CFStringHasPrefix(unit, CFSTR("mJ")) ? 1e-3
                                                          : 0;
    int64_t value = IOReportSimpleGetIntegerValue(row, 0);
    if (scale > 0 && value >= 0)
      total = (total < 0 ? 0 : total) + (double)value * scale;
  }
  return total;
}

GMPower gm_power_sample(GMPowerSource *s) {
  GMPower power = {-1, -1};
  if (!s)
    return power;
  float watts;
  if (s->smc && smc_float(s->smc, "PSTR", &watts) && watts > 0 && watts < 2000)
    power.mac = watts;
  if (!s->subscription || !s->channels)
    return power;
  CFDictionaryRef now = IOReportCreateSamples(s->subscription, s->channels, NULL);
  uint64_t now_ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
  if (now && s->previous && now_ns > s->previous_ns) {
    CFDictionaryRef delta = IOReportCreateSamplesDelta(s->previous, now, NULL);
    double used = delta ? joules(delta) : -1;
    if (used >= 0)
      power.gpu = used / ((double)(now_ns - s->previous_ns) / 1e9);
    if (delta)
      CFRelease(delta);
  }
  if (s->previous)
    CFRelease(s->previous);
  s->previous = now;
  s->previous_ns = now_ns;
  return power;
}

int gm_gpu_times(GMPowerSource *s, GMGPUTime *rows, int capacity) {
  io_iterator_t clients = 0;
  if (!s || !s->gpu || IORegistryEntryGetChildIterator(s->gpu, kIOServicePlane, &clients))
    return 0;
  int count = 0;
  io_registry_entry_t client;
  while ((client = IOIteratorNext(clients))) {
    CFTypeRef creator = IORegistryEntryCreateCFProperty(client, CFSTR("IOUserClientCreator"), NULL, 0);
    CFTypeRef usage = IORegistryEntryCreateCFProperty(client, CFSTR("AppUsage"), NULL, 0);
    char text[64];
    int pid = 0;
    if (creator && usage && CFGetTypeID(creator) == CFStringGetTypeID() &&
        CFGetTypeID(usage) == CFArrayGetTypeID()) {
      CFIndex used = 0;
      CFStringGetBytes(creator, CFRangeMake(0, CFStringGetLength(creator)), kCFStringEncodingUTF8, '?',
                       false, (UInt8 *)text, sizeof(text) - 1, &used);
      text[used] = 0;
      if (sscanf(text, "pid %d", &pid) == 1 && pid > 0) {
        uint64_t total = 0;
        for (CFIndex i = 0; i < CFArrayGetCount(usage); ++i) {
          CFDictionaryRef entry = CFArrayGetValueAtIndex(usage, i);
          int64_t value = 0;
          CFTypeRef number = CFGetTypeID(entry) == CFDictionaryGetTypeID()
                                 ? CFDictionaryGetValue(entry, CFSTR("accumulatedGPUTime"))
                                 : NULL;
          if (number && CFGetTypeID(number) == CFNumberGetTypeID())
            CFNumberGetValue(number, kCFNumberSInt64Type, &value);
          if (value > 0)
            total += (uint64_t)value;
        }
        int slot = 0;
        while (slot < count && rows[slot].pid != pid)
          ++slot;
        if (slot < capacity) {
          if (slot == count)
            rows[count++] = (GMGPUTime){pid, 0};
          rows[slot].time_ns += total;
        }
      }
    }
    if (creator)
      CFRelease(creator);
    if (usage)
      CFRelease(usage);
    IOObjectRelease(client);
  }
  IOObjectRelease(clients);
  return count;
}

// XNU calls these groups coalitions. The names below follow bsd/sys/coalition.h, which is private.
extern int coalition_info_resource_usage(uint64_t, void *, size_t) __attribute__((weak_import));
enum { PID_COALITION_INFO = 20, STARTED = 0, CPU_TIME = 3, ENERGY = 11, QOS_COUNT = 23,
       INSTRUCTIONS = 31, P_INSTRUCTIONS = 35 };

int gm_members(GMMember *rows, int capacity) {
  static pid_t pids[16384];
  int count = proc_listallpids(pids, sizeof(pids)), kept = 0;
  for (int i = 0; i < count && kept < capacity; ++i) {
    struct {
      uint64_t id[2], reserved[3];
    } info = {0};
    if (proc_pidinfo(pids[i], PID_COALITION_INFO, 0, &info, sizeof(info)) > 0 && info.id[0])
      rows[kept++] = (GMMember){pids[i], info.id[0]};
  }
  return kept;
}

int gm_group_use(uint64_t group, GMGroupUse *use) {
  static mach_timebase_info_data_t base;
  if (!base.denom)
    mach_timebase_info(&base);
  uint64_t v[64] = {0};
  // Seven kinds of thread priority put the later fields where this code reads them.
  if (!coalition_info_resource_usage || coalition_info_resource_usage(group, v, sizeof(v)) ||
      v[QOS_COUNT] != 7)
    return 0;
  *use = (GMGroupUse){v[STARTED], v[CPU_TIME] * base.numer / base.denom, v[ENERGY], v[INSTRUCTIONS],
                      v[P_INSTRUCTIONS]};
  return 1;
}

int32_t gm_responsible(int32_t pid) {
  static pid_t (*lookup)(pid_t);
  static int resolved;
  if (!resolved) {
    lookup = (pid_t(*)(pid_t))dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");
    resolved = 1;
  }
  return lookup ? lookup(pid) : -1;
}

int gm_efficiency(int32_t pid, int on) {
  return setpriority(PRIO_DARWIN_PROCESS, (id_t)pid, on ? PRIO_DARWIN_BG : 0) == 0;
}
