// Mac Jobs: the dotfiles' jobs that write to external disks run through this app, so macOS asks
// for, and remembers, the removable volume permission for this app alone rather than for
// /bin/sh, which every launchd job here starts as (README.md, Disk space).
//
//   mac-jobs <job> [argument ...]
//
// <job> is one of `jobs` below: the script of that name in ~/.dotfiles/home/bin (MAC_JOBS_BIN in
// tests) runs with the remaining arguments, and its exit status is this one's. Anything else
// exits 64 with one line. Nothing in the arguments is ever run as a path or a command.
//
// macOS charges a process's file access to its responsible process, which is fixed when the
// process is spawned and kept across every exec: for home-manager's jobs, the /bin/sh that runs
// `/bin/wait4path /nix/store && exec ...`. So this first starts itself again in place, disclaiming
// that responsibility, which makes the app responsible for itself and for the script it becomes.
#include <errno.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern char **environ;
// libquarantine, part of libSystem: the process spawned is its own responsible process. LLDB,
// Chromium and iTerm2 use it the same way.
int responsibility_spawnattrs_setdisclaim(posix_spawnattr_t *attrs, int disclaim);

static const char *const jobs[] = {"mac-tidy", "mac-backup"};
// Set for the second start, the one that is its own responsible process.
static const char *const disclaimed = "MAC_JOBS_DISCLAIMED";

// Starts this executable again in this process, as its own responsible process. Returns only
// when that failed, with the error.
static int start_disclaimed(char **argv) {
  char self[PATH_MAX];
  uint32_t size = sizeof self;
  if (_NSGetExecutablePath(self, &size) != 0) return ENAMETOOLONG;
  if (setenv(disclaimed, "1", 1) != 0) return errno;
  posix_spawnattr_t attr;
  int err = posix_spawnattr_init(&attr);
  if (!err) err = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETEXEC);
  if (!err) err = responsibility_spawnattrs_setdisclaim(&attr, 1);
  if (!err) err = posix_spawn(NULL, self, NULL, &attr, argv, environ);
  return err;
}

int main(int argc, char **argv) {
  const char *job = argc > 1 ? argv[1] : "";
  size_t i = 0;
  while (i < sizeof jobs / sizeof *jobs && strcmp(job, jobs[i]) != 0) i++;
  if (i == sizeof jobs / sizeof *jobs) {
    fprintf(stderr, "mac-jobs: no job \"%.64s\": it runs mac-tidy or mac-backup\n", job);
    return 64;
  }

  if (!getenv(disclaimed)) {
    int err = start_disclaimed(argv);
    fprintf(stderr, "mac-jobs: could not start as its own responsible process: %s\n", strerror(err));
    return 71;
  }
  unsetenv(disclaimed);

  const char *bin = getenv("MAC_JOBS_BIN"), *home = getenv("HOME");
  char path[PATH_MAX];
  int n = -1;
  if (bin && *bin)
    n = snprintf(path, sizeof path, "%s/%s", bin, job);
  else if (home && *home)
    n = snprintf(path, sizeof path, "%s/.dotfiles/home/bin/%s", home, job);
  if (n < 0 || (size_t)n >= sizeof path) {
    fprintf(stderr, "mac-jobs: no path for %s: HOME is unset or too long\n", job);
    return 71;
  }
  execv(path, argv + 1);
  int err = errno;
  fprintf(stderr, "mac-jobs: %s: %s\n", path, strerror(err));
  return err == ENOENT ? 127 : 126;
}
