#include "MacProbe.h"
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <unistd.h>

typedef struct GMDir {
  struct GMDir *next;
  int root, top;
  char path[];
} GMDir;

typedef struct {
  uint64_t ino;
  int32_t dev, used;
} GMLink;

struct GMDiskUsage {
  pthread_mutex_t lock, links_lock;
  pthread_cond_t wake;
  GMDir *stack;
  int active, cancelled, count, capacity;
  char **roots;
  dev_t *devices;
  int64_t *totals, visited, skipped;
  GMLink *links;
  size_t link_capacity, link_count;
};

/// Apple suggests 64 to 128 KiB. One call returns about a thousand entries.
enum { BULK = 128 * 1024 };

GMDiskUsage *gm_du_open(void) {
  GMDiskUsage *job = calloc(1, sizeof(*job));
  if (!job)
    return NULL;
  pthread_mutex_init(&job->lock, NULL);
  pthread_mutex_init(&job->links_lock, NULL);
  pthread_cond_init(&job->wake, NULL);
  return job;
}

void gm_du_add(GMDiskUsage *job, const char *root) {
  if (job->count == job->capacity) {
    int capacity = job->capacity ? job->capacity * 2 : 16;
    char **roots = realloc(job->roots, capacity * sizeof(*roots));
    dev_t *devices = roots ? realloc(job->devices, capacity * sizeof(*devices)) : NULL;
    int64_t *totals = devices ? realloc(job->totals, capacity * sizeof(*totals)) : NULL;
    if (roots)
      job->roots = roots;
    if (devices)
      job->devices = devices;
    if (!totals)
      return;
    job->totals = totals;
    job->capacity = capacity;
  }
  job->roots[job->count] = strdup(root);
  job->devices[job->count] = 0;
  job->totals[job->count] = 0;
  job->count += 1;
}

static void add(int64_t *value, int64_t amount) {
  __atomic_fetch_add(value, amount, __ATOMIC_RELAXED);
}

/// True the first time a file with several names is seen.
static int first_link(GMDiskUsage *job, dev_t dev, uint64_t ino) {
  pthread_mutex_lock(&job->links_lock);
  if (job->link_count * 2 >= job->link_capacity) {
    size_t capacity = job->link_capacity ? job->link_capacity * 2 : 1024;
    GMLink *links = calloc(capacity, sizeof(*links));
    if (!links) {
      pthread_mutex_unlock(&job->links_lock);
      return 1;
    }
    for (size_t i = 0; i < job->link_capacity; ++i) {
      if (!job->links[i].used)
        continue;
      size_t slot = (job->links[i].ino * 31 + (uint32_t)job->links[i].dev) & (capacity - 1);
      while (links[slot].used)
        slot = (slot + 1) & (capacity - 1);
      links[slot] = job->links[i];
    }
    free(job->links);
    job->links = links;
    job->link_capacity = capacity;
  }
  size_t slot = (ino * 31 + (uint32_t)dev) & (job->link_capacity - 1);
  while (job->links[slot].used) {
    if (job->links[slot].ino == ino && job->links[slot].dev == (int32_t)dev) {
      pthread_mutex_unlock(&job->links_lock);
      return 0;
    }
    slot = (slot + 1) & (job->link_capacity - 1);
  }
  job->links[slot] = (GMLink){ino, (int32_t)dev, 1};
  job->link_count += 1;
  pthread_mutex_unlock(&job->links_lock);
  return 1;
}

static GMDir *dir(const char *parent, size_t length, const char *name, int root, int top) {
  size_t extra = name ? strlen(name) + 1 : 0;
  GMDir *d = malloc(sizeof(GMDir) + length + extra + 1);
  if (!d)
    return NULL;
  memcpy(d->path, parent, length);
  if (name) {
    d->path[length] = '/';
    memcpy(d->path + length + 1, name, extra - 1);
  }
  d->path[length + extra] = 0;
  d->root = root;
  d->top = top;
  d->next = NULL;
  return d;
}

/// Reads one folder, adds its files to its root, and returns its subfolders on the same volume.
static GMDir *measure(GMDiskUsage *job, GMDir *d, char *buffer) {
  int fd = open(d->path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  struct stat own;
  if (fd < 0 || fstat(fd, &own) != 0 || own.st_dev != job->devices[d->root]) {
    if (fd >= 0)
      close(fd);
    add(&job->skipped, 1);
    if (d->top)
      __atomic_store_n(&job->totals[d->root], -1, __ATOMIC_RELAXED);
    return NULL;
  }
  struct attrlist request = {
      .bitmapcount = ATTR_BIT_MAP_COUNT,
      .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE |
                    ATTR_CMN_FLAGS | ATTR_CMN_FILEID | ATTR_CMN_ERROR,
      .dirattr = ATTR_DIR_MOUNTSTATUS,
      .fileattr = ATTR_FILE_LINKCOUNT | ATTR_FILE_ALLOCSIZE,
  };
  int64_t bytes = own.st_blocks * 512, entries = 0, skipped = 0;
  size_t length = strlen(d->path);
  if (length > 0 && d->path[length - 1] == '/')
    length -= 1;
  GMDir *found = NULL;
  int count;
  while ((count = getattrlistbulk(fd, &request, buffer, BULK, 0)) > 0) {
    char *entry = buffer;
    for (int i = 0; i < count; ++i) {
      uint32_t size;
      memcpy(&size, entry, 4);
      char *p = entry + 4;
      attribute_set_t got;
      memcpy(&got, p, sizeof(got));
      p += sizeof(got);
      attrreference_t name;
      memcpy(&name, p, sizeof(name));
      const char *text = p + name.attr_dataoffset;
      p += sizeof(name);
      dev_t dev = 0;
      fsobj_type_t type = VNON;
      uint32_t flags = 0, error = 0;
      uint64_t ino = 0;
      if (got.commonattr & ATTR_CMN_DEVID) {
        memcpy(&dev, p, sizeof(dev));
        p += sizeof(dev);
      }
      if (got.commonattr & ATTR_CMN_OBJTYPE) {
        memcpy(&type, p, sizeof(type));
        p += sizeof(type);
      }
      if (got.commonattr & ATTR_CMN_FLAGS) {
        memcpy(&flags, p, 4);
        p += 4;
      }
      if (got.commonattr & ATTR_CMN_FILEID) {
        memcpy(&ino, p, 8);
        p += 8;
      }
      if (got.commonattr & ATTR_CMN_ERROR) {
        memcpy(&error, p, 4);
        p += 4;
      }
      entries += 1;
      if (error) {
        skipped += 1;
      } else if (type == VDIR) {
        uint32_t mount = 0;
        if (got.dirattr & ATTR_DIR_MOUNTSTATUS)
          memcpy(&mount, p, 4);
        // A mount point, a firmlink or another volume belongs to another tree.
        if (!(mount & DIR_MNTSTATUS_MNTPOINT) && !(flags & SF_FIRMLINK) &&
            dev == job->devices[d->root]) {
          GMDir *child = dir(d->path, length, text, d->root, 0);
          if (child) {
            child->next = found;
            found = child;
          } else {
            skipped += 1;
          }
        }
      } else {
        uint32_t links = 1;
        off_t allocated = 0;
        if (got.fileattr & ATTR_FILE_LINKCOUNT) {
          memcpy(&links, p, 4);
          p += 4;
        }
        if (got.fileattr & ATTR_FILE_ALLOCSIZE)
          memcpy(&allocated, p, sizeof(allocated));
        if (links <= 1 || first_link(job, dev, ino))
          bytes += allocated;
      }
      entry += size;
    }
  }
  if (count < 0)
    skipped += 1;
  close(fd);
  add(&job->totals[d->root], bytes);
  add(&job->visited, entries + d->top);
  if (skipped)
    add(&job->skipped, skipped);
  return found;
}

static void *work(void *context) {
  GMDiskUsage *job = context;
  char *buffer = malloc(BULK);
  pthread_mutex_lock(&job->lock);
  for (;;) {
    while (!job->stack && job->active > 0 && !job->cancelled)
      pthread_cond_wait(&job->wake, &job->lock);
    if (job->cancelled || !job->stack || !buffer)
      break;
    GMDir *d = job->stack;
    job->stack = d->next;
    job->active += 1;
    pthread_mutex_unlock(&job->lock);
    GMDir *found = measure(job, d, buffer);
    free(d);
    pthread_mutex_lock(&job->lock);
    if (found) {
      GMDir *last = found;
      while (last->next)
        last = last->next;
      last->next = job->stack;
      job->stack = found;
    }
    job->active -= 1;
    if (found || job->active == 0)
      pthread_cond_broadcast(&job->wake);
  }
  pthread_cond_broadcast(&job->wake);
  pthread_mutex_unlock(&job->lock);
  free(buffer);
  return NULL;
}

void gm_du_run(GMDiskUsage *job, int threads) {
  for (int i = 0; i < job->count; ++i) {
    struct stat info;
    if (!job->roots[i] || lstat(job->roots[i], &info) != 0) {
      job->totals[i] = -1;
      add(&job->skipped, 1);
    } else if (S_ISDIR(info.st_mode)) {
      job->devices[i] = info.st_dev;
      GMDir *d = dir(job->roots[i], strlen(job->roots[i]), NULL, i, 1);
      if (d) {
        d->next = job->stack;
        job->stack = d;
      }
    } else {
      if (info.st_nlink <= 1 || first_link(job, info.st_dev, info.st_ino))
        job->totals[i] = info.st_blocks * 512;
      add(&job->visited, 1);
    }
  }
  if (threads < 1)
    threads = 1;
  pthread_t *workers = calloc(threads, sizeof(*workers));
  pthread_attr_t attributes;
  pthread_attr_init(&attributes);
  // Utility work gives way to whatever the person is doing.
  pthread_attr_set_qos_class_np(&attributes, QOS_CLASS_UTILITY, 0);
  int started = 0;
  for (int i = 0; workers && i < threads; ++i)
    if (pthread_create(&workers[started], &attributes, work, job) == 0)
      started += 1;
  pthread_attr_destroy(&attributes);
  if (started == 0)
    work(job);
  for (int i = 0; i < started; ++i)
    pthread_join(workers[i], NULL);
  free(workers);
  while (job->stack) {
    GMDir *d = job->stack;
    job->stack = d->next;
    free(d);
  }
}

void gm_du_cancel(GMDiskUsage *job) {
  pthread_mutex_lock(&job->lock);
  job->cancelled = 1;
  pthread_cond_broadcast(&job->wake);
  pthread_mutex_unlock(&job->lock);
}

int64_t gm_du_total(GMDiskUsage *job, int root) {
  return root >= 0 && root < job->count ? __atomic_load_n(&job->totals[root], __ATOMIC_RELAXED) : -1;
}

void gm_du_counts(GMDiskUsage *job, int64_t *visited, int64_t *skipped) {
  *visited = __atomic_load_n(&job->visited, __ATOMIC_RELAXED);
  *skipped = __atomic_load_n(&job->skipped, __ATOMIC_RELAXED);
}

void gm_du_close(GMDiskUsage *job) {
  if (!job)
    return;
  for (int i = 0; i < job->count; ++i)
    free(job->roots[i]);
  free(job->roots);
  free(job->devices);
  free(job->totals);
  free(job->links);
  pthread_cond_destroy(&job->wake);
  pthread_mutex_destroy(&job->lock);
  pthread_mutex_destroy(&job->links_lock);
  free(job);
}
