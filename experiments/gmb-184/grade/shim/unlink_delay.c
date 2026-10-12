// GMB-184 grader amplifier: after unlink() of a path whose basename equals
// $GMB184_DELAY_AFTER (default "daemon.pid"), sleep $GMB184_DELAY_MS (default 50).
// Widens the window in which an outside reader sees the pid file gone while
// other state files remain, independent of how the code orders its removals.
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
static void maybe_sleep(const char *path) {
  const char *want = getenv("GMB184_DELAY_AFTER"); if (!want) want = "daemon.pid";
  const char *ms = getenv("GMB184_DELAY_MS");
  const char *base = strrchr(path, '/'); base = base ? base + 1 : path;
  if (strcmp(base, want) == 0) usleep((ms ? atoi(ms) : 50) * 1000);
}
static int my_unlink(const char *path) { int r = unlink(path); if (r == 0) maybe_sleep(path); return r; }
static int my_unlinkat(int fd, const char *path, int flag) { int r = unlinkat(fd, path, flag); if (r == 0) maybe_sleep(path); return r; }
static int my_remove(const char *path) { int r = remove(path); if (r == 0) maybe_sleep(path); return r; }
__attribute__((used)) static struct { const void *n, *o; } interposers[] __attribute__((section("__DATA,__interpose"))) = {
  { (const void *)my_unlink, (const void *)unlink },
  { (const void *)my_unlinkat, (const void *)unlinkat },
  { (const void *)my_remove, (const void *)remove },
};
