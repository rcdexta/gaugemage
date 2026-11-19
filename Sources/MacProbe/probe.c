#include "MacProbe.h"
#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <net/if.h>
#include <net/route.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/sysctl.h>

int gm_processes(GMProcess *rows, int capacity) {
  int *pids = calloc(capacity, sizeof(*pids));
  if (!pids)
    return 0;
  int count = proc_listallpids(pids, capacity * sizeof(*pids)), n = 0;
  mach_timebase_info_data_t clock;
  mach_timebase_info(&clock);
  for (int i = 0; i < count && i < capacity; ++i) {
    struct rusage_info_v2 info;
    if (pids[i] <= 0 ||
        proc_pid_rusage(pids[i], RUSAGE_INFO_V2, (rusage_info_t *)&info))
      continue;
    GMProcess *p = &rows[n];
    if (proc_name(pids[i], p->name, sizeof(p->name)) <= 0)
      continue;
    p->pid = pids[i];
    p->start = info.ri_proc_start_abstime;
    p->time_ns =
        (uint64_t)((long double)(info.ri_user_time + info.ri_system_time) *
                   clock.numer / clock.denom);
    p->resident = info.ri_resident_size;
    ++n;
  }
  free(pids);
  return n;
}

int gm_cpu(uint32_t *ticks, int capacity) {
  natural_t count = 0;
  processor_info_array_t info = NULL;
  mach_msg_type_number_t size = 0;
  mach_port_t host = mach_host_self();
  kern_return_t status =
      host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size);
  mach_port_deallocate(mach_task_self(), host);
  if (status != KERN_SUCCESS)
    return 0;
  int n = count < capacity ? (int)count : capacity;
  memcpy(ticks, info, n * CPU_STATE_MAX * sizeof(*ticks));
  vm_deallocate(mach_task_self(), (vm_address_t)info, size * sizeof(integer_t));
  return n;
}

int gm_network(const char *name, uint64_t *received, uint64_t *sent) {
  unsigned index = if_nametoindex(name);
  if (!index)
    return 0;
  int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, (int)index};
  size_t size = 0;
  if (sysctl(mib, 6, NULL, &size, NULL, 0) || !size)
    return 0;
  char *buf = malloc(size);
  int found = 0;
  if (buf && !sysctl(mib, 6, buf, &size, NULL, 0)) {
    for (size_t at = 0; at + sizeof(struct if_msghdr) <= size;) {
      struct if_msghdr *h = (void *)(buf + at);
      if (!h->ifm_msglen || at + h->ifm_msglen > size)
        break;
      if (h->ifm_type == RTM_IFINFO2 &&
          h->ifm_msglen >= sizeof(struct if_msghdr2)) {
        struct if_msghdr2 *v = (void *)h;
        *received = v->ifm_data.ifi_ibytes;
        *sent = v->ifm_data.ifi_obytes;
        found = 1;
        break;
      }
      at += h->ifm_msglen;
    }
  }
  free(buf);
  return found;
}

GMMemory gm_memory(void) {
  GMMemory out = {0};
  vm_statistics64_data_t vm = {0};
  mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
  mach_port_t host = mach_host_self();
  vm_size_t page = 0;
  host_page_size(host, &page);
  if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count) ==
      KERN_SUCCESS) {
    out.wired = (uint64_t)vm.wire_count * page;
    out.compressed = (uint64_t)vm.compressor_page_count * page;
    out.active = (uint64_t)vm.internal_page_count * page;
  }
  mach_port_deallocate(mach_task_self(), host);
  struct xsw_usage swap = {0};
  size_t size = sizeof(swap);
  if (!sysctlbyname("vm.swapusage", &swap, &size, NULL, 0))
    out.swap = swap.xsu_used;
  size = sizeof(out.pressure);
  sysctlbyname("kern.memorystatus_vm_pressure_level", &out.pressure, &size,
               NULL, 0);
  return out;
}
