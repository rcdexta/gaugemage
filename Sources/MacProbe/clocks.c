#include "MacProbe.h"
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// The optional IOReport interface has no public header. Only request CPU
// cluster residencies; keep subscriptions, tables and the previous counter set
// in the recorder.
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef,
                                                   uint64_t, uint64_t, uint64_t)
    __attribute__((weak_import));
extern CFTypeRef IOReportCreateSubscription(void *, CFMutableDictionaryRef,
                                            CFMutableDictionaryRef *, uint64_t,
                                            CFTypeRef)
    __attribute__((weak_import));
extern CFDictionaryRef IOReportCreateSamples(CFTypeRef, CFDictionaryRef,
                                             CFTypeRef)
    __attribute__((weak_import));
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef,
                                                  CFDictionaryRef, CFTypeRef)
    __attribute__((weak_import));
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef)
    __attribute__((weak_import));
extern int IOReportStateGetCount(CFDictionaryRef) __attribute__((weak_import));
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int)
    __attribute__((weak_import));
extern int64_t IOReportStateGetResidency(CFDictionaryRef, int)
    __attribute__((weak_import));

struct GMClocks {
  CFTypeRef subscription;
  CFMutableDictionaryRef channels;
  CFDictionaryRef previous;
  CFDataRef efficiency, performance;
};

static CFDataRef table(io_service_t pmgr, CFStringRef key) {
  CFTypeRef value = IORegistryEntryCreateCFProperty(pmgr, key, NULL, 0);
  if (value && CFGetTypeID(value) != CFDataGetTypeID()) {
    CFRelease(value);
    return NULL;
  }
  return (CFDataRef)value;
}

GMClocks *gm_clocks_open(void) {
  if (!IOReportCopyChannelsInGroup || !IOReportCreateSubscription ||
      !IOReportCreateSamples || !IOReportCreateSamplesDelta ||
      !IOReportChannelGetChannelName || !IOReportStateGetCount ||
      !IOReportStateGetNameForIndex || !IOReportStateGetResidency)
    return NULL;
  io_service_t pmgr = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceNameMatching("pmgr"));
  if (!pmgr)
    return NULL;
  GMClocks *s = calloc(1, sizeof(*s));
  if (s) {
    s->efficiency = table(pmgr, CFSTR("voltage-states1-sram"));
    s->performance = table(pmgr, CFSTR("voltage-states5-sram"));
  }
  IOObjectRelease(pmgr);
  if (!s)
    return NULL;
  CFDictionaryRef available = IOReportCopyChannelsInGroup(
      CFSTR("CPU Stats"), CFSTR("CPU Complex Performance States"), 0, 0, 0);
  if (available) {
    CFMutableDictionaryRef requested =
        CFDictionaryCreateMutableCopy(NULL, 0, available);
    CFRelease(available);
    s->subscription =
        IOReportCreateSubscription(NULL, requested, &s->channels, 0, NULL);
    CFRelease(requested);
  }
  if (!s->channels || !s->subscription || (!s->performance && !s->efficiency)) {
    gm_clocks_close(s);
    return NULL;
  }
  return s;
}

void gm_clocks_close(GMClocks *s) {
  if (!s)
    return;
  if (s->previous)
    CFRelease(s->previous);
  if (s->channels)
    CFRelease(s->channels);
  if (s->subscription)
    CFRelease(s->subscription);
  if (s->performance)
    CFRelease(s->performance);
  if (s->efficiency)
    CFRelease(s->efficiency);
  free(s);
}

static double active_mhz(CFDictionaryRef channel, CFDataRef table) {
  if (!table)
    return 0;
  int states = IOReportStateGetCount(channel);
  // Older chips report Hz, newer ones kHz. Reject a different state layout.
  int count = (int)(CFDataGetLength(table) / 8);
  if (count < 1 || count > 128 || CFDataGetLength(table) != count * 8)
    return 0;
  int active = 0;
  double ticks = 0, weighted = 0;
  for (int i = 0; i < states; i++) {
    CFStringRef name = IOReportStateGetNameForIndex(channel, i);
    if (!name)
      return 0;
    if (CFEqual(name, CFSTR("DOWN")) || CFEqual(name, CFSTR("IDLE")) ||
        CFEqual(name, CFSTR("OFF")))
      continue;
    char state[32], tail;
    int voltage, performance;
    if (active >= count ||
        !CFStringGetCString(name, state, sizeof(state),
                            kCFStringEncodingASCII) ||
        sscanf(state, "V%dP%d%c", &voltage, &performance, &tail) != 2 ||
        voltage != active)
      return 0;
    uint32_t frequency;
    memcpy(&frequency, CFDataGetBytePtr(table) + 8 * active++,
           sizeof(frequency));
    double mhz = frequency / (frequency >= 100000000 ? 1e6 : 1e3);
    int64_t duration = IOReportStateGetResidency(channel, i);
    if (mhz < 100 || mhz > 10000 || duration < 0)
      return 0;
    weighted += duration * mhz;
    ticks += duration;
  }
  return active == count && ticks > 0 ? weighted / ticks : 0;
}

CFDictionaryRef gm_clocks_sample(GMClocks *s) {
  if (!s)
    return NULL;
  CFDictionaryRef now =
      IOReportCreateSamples(s->subscription, s->channels, NULL);
  if (!now) {
    if (s->previous)
      CFRelease(s->previous);
    s->previous = NULL;
    return NULL;
  }
  CFDictionaryRef delta =
      s->previous ? IOReportCreateSamplesDelta(s->previous, now, NULL) : NULL;
  if (s->previous)
    CFRelease(s->previous);
  s->previous = now;
  if (!delta)
    return NULL;
  CFMutableDictionaryRef values =
      CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                &kCFTypeDictionaryValueCallBacks);
  CFArrayRef rows = CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
  if (rows && CFGetTypeID(rows) == CFArrayGetTypeID()) {
    for (CFIndex i = 0; i < CFArrayGetCount(rows); i++) {
      CFDictionaryRef row = CFArrayGetValueAtIndex(rows, i);
      CFStringRef label = IOReportChannelGetChannelName(row);
      char name[24];
      if (!label || !CFStringGetCString(label, name, sizeof(name),
                                        kCFStringEncodingASCII))
        continue;
      if (strncmp(name, "ECPU", 4) && strncmp(name, "PCPU", 4))
        continue;
      if (strspn(name + 4, "0123456789") != strlen(name + 4))
        continue;
      double mhz =
          active_mhz(row, name[0] == 'E' ? s->efficiency : s->performance);
      if (mhz <= 0)
        continue;
      CFNumberRef value = CFNumberCreate(NULL, kCFNumberDoubleType, &mhz);
      CFDictionarySetValue(values, label, value);
      CFRelease(value);
    }
  }
  CFRelease(delta);
  return values;
}
