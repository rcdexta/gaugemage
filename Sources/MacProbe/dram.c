#include "MacProbe.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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
extern CFStringRef IOReportChannelGetSubGroup(CFDictionaryRef) __attribute__((weak_import));
extern int IOReportStateGetCount(CFDictionaryRef) __attribute__((weak_import));
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int) __attribute__((weak_import));
extern int64_t IOReportStateGetResidency(CFDictionaryRef, int) __attribute__((weak_import));

struct GMDRAMSource {
  CFTypeRef subscription;
  CFMutableDictionaryRef channels;
  CFDictionaryRef previous;
};

/// 'b' for the traffic of the memory controller, 's' for the memory stalls of a performance
/// cluster, and 0 for the other channels.
static char kind(CFDictionaryRef row) {
  CFStringRef group = IOReportChannelGetSubGroup(row), name = IOReportChannelGetChannelName(row);
  if (!group || !name)
    return 0;
  if (CFEqual(group, CFSTR("DCS BW")) && CFStringHasPrefix(name, CFSTR("AMCC")) &&
      CFStringHasSuffix(name, CFSTR("RD+WR")))
    return 'b';
  return CFStringHasPrefix(group, CFSTR("PACC")) && CFEqual(name, CFSTR("DRAM Stall")) ? 's' : 0;
}

GMDRAMSource *gm_dram_open(void) {
  if (!IOReportCopyChannelsInGroup || !IOReportCreateSubscription || !IOReportCreateSamples ||
      !IOReportCreateSamplesDelta || !IOReportChannelGetChannelName || !IOReportChannelGetSubGroup ||
      !IOReportStateGetCount || !IOReportStateGetNameForIndex || !IOReportStateGetResidency)
    return NULL;
  CFDictionaryRef all = IOReportCopyChannelsInGroup(CFSTR("PMP"), NULL, 0, 0, 0);
  if (!all)
    return NULL;
  CFMutableDictionaryRef wanted = CFDictionaryCreateMutableCopy(NULL, 0, all);
  CFMutableArrayRef kept = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
  CFArrayRef rows = CFDictionaryGetValue(all, CFSTR("IOReportChannels"));
  for (CFIndex i = 0; rows && i < CFArrayGetCount(rows); ++i) {
    CFDictionaryRef row = CFArrayGetValueAtIndex(rows, i);
    if (kind(row))
      CFArrayAppendValue(kept, row);
  }
  CFDictionarySetValue(wanted, CFSTR("IOReportChannels"), kept);
  GMDRAMSource *s = CFArrayGetCount(kept) ? calloc(1, sizeof(*s)) : NULL;
  if (s)
    s->subscription = IOReportCreateSubscription(NULL, wanted, &s->channels, 0, NULL);
  CFRelease(kept);
  CFRelease(wanted);
  CFRelease(all);
  if (s && (!s->subscription || !s->channels)) {
    gm_dram_close(s);
    return NULL;
  }
  return s;
}

void gm_dram_close(GMDRAMSource *s) {
  if (!s)
    return;
  if (s->previous)
    CFRelease(s->previous);
  if (s->channels)
    CFRelease(s->channels);
  if (s->subscription)
    CFRelease(s->subscription);
  free(s);
}

/// Each state is a range, named by its upper end, such as "32GB/s" or "4%". Adds the time in each
/// state, weighted by the middle of its range. Returns 0 when a name does not have this form.
static int add(CFDictionaryRef row, const char *unit, double *weighted, double *ticks) {
  double below = 0;
  for (int i = 0; i < IOReportStateGetCount(row); ++i) {
    char text[32], tail[8] = "";
    double upper;
    CFStringRef name = IOReportStateGetNameForIndex(row, i);
    if (!name || !CFStringGetCString(name, text, sizeof(text), kCFStringEncodingUTF8) ||
        sscanf(text, " %lf%7s", &upper, tail) != 2 || strcmp(tail, unit) || upper <= below)
      return 0;
    int64_t time = IOReportStateGetResidency(row, i);
    if (time > 0) {
      *weighted += (double)time * (below + upper) / 2;
      *ticks += (double)time;
    }
    below = upper;
  }
  return 1;
}

GMDRAM gm_dram_sample(GMDRAMSource *s) {
  GMDRAM result = {-1, -1};
  if (!s)
    return result;
  CFDictionaryRef now = IOReportCreateSamples(s->subscription, s->channels, NULL);
  CFDictionaryRef delta =
      now && s->previous ? IOReportCreateSamplesDelta(s->previous, now, NULL) : NULL;
  if (s->previous)
    CFRelease(s->previous);
  s->previous = now;
  if (!delta)
    return result;
  double traffic = 0, stalled = 0, awake = 0;
  int controllers = 0;
  CFArrayRef rows = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
  for (CFIndex i = 0; rows && i < CFArrayGetCount(rows); ++i) {
    CFDictionaryRef row = CFArrayGetValueAtIndex(rows, i);
    char what = kind(row);
    double weighted = 0, ticks = 0;
    if (what == 'b' && add(row, "GB/s", &weighted, &ticks) && ticks > 0) {
      traffic += weighted / ticks;
      ++controllers;
    } else if (what == 's' && add(row, "%", &weighted, &ticks)) {
      stalled += weighted;
      awake += ticks;
    }
  }
  CFRelease(delta);
  if (controllers)
    result.bandwidth = traffic;
  if (awake > 0)
    result.stall = stalled / awake;
  return result;
}
