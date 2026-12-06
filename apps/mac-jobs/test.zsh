#!/bin/zsh
# Checks Mac Jobs (main.c): it runs only the jobs on its list, from the dotfiles' bin folder and
# never from PATH or a path in its arguments, passes the remaining arguments and the exit status
# through, and the script it runs keeps its pid and starts processes the app is responsible for.
#
#   zsh apps/mac-jobs/test.zsh   builds the app with build.sh into a temp folder twice, checks the
#                                second build is skipped and a forced one has the same cdhash,
#                                then tests that app
#   MAC_JOBS_EXE=<binary> zsh -f apps/mac-jobs/test.zsh
#                                tests a binary built elsewhere (flake.nix's mac-jobs check)
#
# Stub jobs in a temp folder (MAC_JOBS_BIN) stand in for home/bin. Each run gets an empty
# environment whose PATH holds only a decoy mac-tidy, which must never run. Nothing outside the
# temp folder is written.
emulate -L zsh
here=${0:A:h}
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
integer fails=0
zsh_bin=${commands[zsh]:-/bin/zsh}

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what is being checked, then a command that succeeds when it holds
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then pass $name; else fail $name "$*"; fi
}

exe=${MAC_JOBS_EXE:-}
if [[ -z $exe ]]; then
  path=(/usr/bin /bin /usr/sbin /sbin $path) # Apple's stat, codesign and clang, as build.sh uses
  export TMPDIR=$tmp
  cdhash() { codesign -dvvv $1 2>&1 | sed -n 's/^CDHash=//p'; }
  MAC_JOBS_APPS=$tmp/one $here/build.sh >$tmp/build.out 2>&1
  app="$tmp/one/Mac Jobs.app"
  exe="$app/Contents/MacOS/mac-jobs"
  check "build.sh installs the app where MAC_JOBS_APPS says" test -x $exe
  codesign -dv $app >$tmp/codesign 2>&1
  check "signed ad hoc as com.noahbrauner.mac-jobs" \
    grep -qx 'Identifier=com.noahbrauner.mac-jobs' $tmp/codesign
  check "with its Info.plist sealed into the signature" grep -q '^Info.plist entries=' $tmp/codesign
  check "and the signature verifies strictly" codesign --verify --strict $app
  before=$(stat -f %m:%i $exe)
  MAC_JOBS_APPS=$tmp/one $here/build.sh >$tmp/build.out 2>&1
  check "an unchanged source is not built again" \
    test $? -eq 0 -a ! -s $tmp/build.out -a "$(stat -f %m:%i $exe)" = $before
  MAC_JOBS_APPS=$tmp/two $here/build.sh --force >/dev/null 2>&1
  check "a forced build elsewhere has the same cdhash" \
    test -n "$(cdhash $app)" -a "$(cdhash $app)" = "$(cdhash $tmp/two/Mac\ Jobs.app)"
  mkdir $tmp/changed
  cp $here/build.sh $here/main.c $tmp/changed/
  print '// a change' >>$tmp/changed/main.c
  MAC_JOBS_APPS=$tmp/one $tmp/changed/build.sh >$tmp/build.out 2>&1
  check "a changed source is built again" grep -qx "$app" $tmp/build.out
  MAC_JOBS_APPS=$tmp/one $here/build.sh >/dev/null 2>&1 # back to this source's app
fi

# Prints the path of the executable responsible for the pid it is given: the one macOS charges
# that process's file access to.
cat >$tmp/responsible.c <<'C'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int responsibility_get_responsible_for_pid(pid_t pid, pid_t *rpid, uint64_t *urpid,
                                           size_t *pathlen, char *path);
int main(int argc, char **argv) {
  pid_t rpid;
  uint64_t urpid;
  char path[4096];
  size_t len = sizeof path;
  if (argc != 2 || responsibility_get_responsible_for_pid(atoi(argv[1]), &rpid, &urpid, &len, path))
    return 1;
  printf("%s\n", path);
  return 0;
}
C
${CC:-clang} -o $tmp/responsible $tmp/responsible.c

bin=$tmp/bin ran=$tmp/ran
mkdir -p $bin $ran $tmp/home/.dotfiles/home/bin $tmp/path
stub() { # file, exit status: a job that records its pid, the executable responsible for a
  # process it starts, its environment and its arguments
  cat >$1 <<STUB
#!$zsh_bin -f
{
  print -r -- \$\$
  /bin/sh -c 'exec "\$0" \$\$' $tmp/responsible
  print -r -- "\${MAC_JOBS_DISCLAIMED-unset}"
  print -rl -- "\$@"
} >$ran/\${0:t}
exit $2
STUB
  chmod +x $1
}
stub $bin/mac-tidy 3
stub $bin/mac-backup 0
stub $tmp/home/.dotfiles/home/bin/mac-tidy 0
# The decoy on PATH.
print -rl -- "#!$zsh_bin -f" "print decoy >$ran/decoy" >$tmp/path/mac-tidy
chmod +x $tmp/path/mac-tidy

run() { # arguments: runs the app in an empty environment but for these
  rm -rf $ran && mkdir $ran
  env -i HOME=$tmp/home PATH=$tmp/path MAC_JOBS_BIN=$bin "$@" >$tmp/stdout 2>$tmp/stderr &
  pid=$!
  wait $pid
  run_status=$?
}
lines() { reply=("${(@f)$(<$1)}"); } # every line, empty ones included

run $exe mac-tidy --dry-run 'two words' '' '*' '$(touch x)'
lines $ran/mac-tidy
check "mac-tidy runs from MAC_JOBS_BIN and its exit status is the app's" test $run_status -eq 3
check "its arguments pass through exactly, empty ones and spaces included" \
  test "${(j:|:)reply[4,-1]}" = "--dry-run|two words||*|\$(touch x)"
check "the script keeps the app's pid" test "$reply[1]" = $pid
check "the app is the responsible process of what the script starts" test "$reply[2]" = ${exe:A}
check "the script does not see the app's marker" test "$reply[3]" = unset
check "nothing else ran" test ! -e $ran/decoy -a ! -e x -a ! -e $tmp/x

# As launchd starts it: /bin/sh waits for the Nix store, then execs the app. The app still
# becomes the responsible process, not /bin/sh.
run /bin/sh -c 'exec "$0" mac-backup drill' $exe
lines $ran/mac-backup
check "mac-backup drill runs mac-backup with drill" test $run_status -eq 0 -a "$reply[4,-1]" = drill
check "and the app, not /bin/sh, is responsible when /bin/sh execs it" test "$reply[2]" = ${exe:A}

# A caller that skips the second start leaves responsibility where it was: the checks above
# hold only because the app disclaims it.
run MAC_JOBS_DISCLAIMED=1 $exe mac-backup
lines $ran/mac-backup
check "without the second start the app is not responsible" test -n "$reply[2]" -a "$reply[2]" != ${exe:A}

refuses() { # what, then the arguments
  local what=$1; shift
  run $exe "$@"
  lines $tmp/stderr
  check "refuses $what with one line and status 64, running nothing" \
    test $run_status -eq 64 -a $#reply -eq 1 -a ! -s $tmp/stdout -a -z "$(print -r -- $ran/*(N) $tmp/x(N))"
}
refuses "no job"
refuses "an empty job" '' mac-tidy
refuses "a command" touch $tmp/x
refuses "a job not on its list" mac-check
refuses "a job in other case" MAC-TIDY
refuses "a job with a trailing space" 'mac-tidy '
refuses "a relative path" ../bin/mac-tidy
refuses "an absolute path" $bin/mac-tidy

rm $bin/mac-tidy
run $exe mac-tidy
lines $tmp/stderr
check "a missing job exits 127 with one line, and PATH is never searched" \
  test $run_status -eq 127 -a $#reply -eq 1 -a ! -e $ran/decoy
print '#!/bin/sh' >$bin/mac-tidy
chmod 644 $bin/mac-tidy
run $exe mac-tidy
check "a job that is not executable exits 126" test $run_status -eq 126

rm -rf $ran && mkdir $ran
env -i HOME=$tmp/home PATH=$tmp/path $exe mac-tidy
check "without MAC_JOBS_BIN the job comes from ~/.dotfiles/home/bin" \
  test $? -eq 0 -a -f $ran/mac-tidy -a ! -e $ran/decoy

if (( fails )); then
  print -- "$fails failed"
  exit 1
fi
print -- "all passed"
