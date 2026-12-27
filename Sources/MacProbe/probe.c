#include "MacProbe.h"
#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <net/if.h>
#include <net/if_mib.h>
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
    struct rusage_info_v6 info;
    if (pids[i] <= 0 ||
        proc_pid_rusage(pids[i], RUSAGE_INFO_V6, (rusage_info_t *)&info))
      continue;
    GMProcess *p = &rows[n];
    if (proc_name(pids[i], p->name, sizeof(p->name)) <= 0)
      continue;
    p->pid = pids[i];
    struct proc_bsdshortinfo bsd;
    p->ppid = proc_pidinfo(pids[i], PROC_PIDT_SHORTBSDINFO, 0, &bsd,
                           sizeof(bsd)) == sizeof(bsd)
                  ? (int32_t)bsd.pbsi_ppid
                  : 0;
    p->start = info.ri_proc_start_abstime;
    long double tick = (long double)clock.numer / clock.denom;
    p->time_ns = (uint64_t)((info.ri_user_time + info.ri_system_time) * tick);
    p->resident = info.ri_resident_size;
    p->written = info.ri_diskio_byteswritten;
    p->child_ns = (uint64_t)((info.ri_child_user_time + info.ri_child_system_time) * tick);
    p->energy = info.ri_energy_nj;
    p->energy_p = info.ri_penergy_nj;
    p->instructions = info.ri_instructions;
    p->instructions_p = info.ri_pinstructions;
    ++n;
  }
  free(pids);
  return n;
}

int gm_cwd(int32_t pid, char *path, int capacity, uint64_t *started) {
  struct proc_vnodepathinfo info;
  struct proc_bsdinfo bsd;
  if (capacity <= 0 ||
      proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, sizeof(info)) !=
          sizeof(info) ||
      proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, sizeof(bsd)) != sizeof(bsd))
    return 0;
  strlcpy(path, info.pvi_cdir.vip_path, (size_t)capacity);
  *started = bsd.pbi_start_tvsec;
  return (int)strlen(path);
}

int32_t gm_parent(int32_t pid, char *name, int capacity) {
  struct proc_bsdshortinfo bsd;
  if (proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &bsd, sizeof(bsd)) !=
      sizeof(bsd))
    return 0;
  if (capacity > 0 && proc_name((int)bsd.pbsi_ppid, name, capacity) <= 0)
    name[0] = 0;
  return (int32_t)bsd.pbsi_ppid;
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
  int mib[] = {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, (int)index,
               IFDATA_GENERAL};
  struct ifmibdata data;
  size_t size = sizeof(data);
  if (sysctl(mib, 6, &data, &size, NULL, 0) || size < sizeof(data) ||
      strncmp(data.ifmd_name, name, IFNAMSIZ) != 0 ||
      !(data.ifmd_flags & IFF_UP) || !(data.ifmd_flags & IFF_RUNNING))
    return 0;
  *received = data.ifmd_data.ifi_ibytes;
  *sent = data.ifmd_data.ifi_obytes;
  return (int)index;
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
    out.has_vm_stats = 1;
    out.swapouts = vm.swapouts;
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
