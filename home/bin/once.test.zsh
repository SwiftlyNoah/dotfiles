#!/bin/zsh
# Checks home/bin/once: scheduling, the wrapper launchd runs, list, cancel and reap.
# Run: zsh home/bin/once.test.zsh
# once runs as its own zsh -f with PATH set to a temp bin folder holding only a stub launchctl
# and the tools job health needs, so no folder with the real launchctl is on it and a broken
# stub fails instead of reaching launchd. ONCE_NOW sets its clock. HOME, the LaunchAgents
# folder, the state folder, the log and job health all point into a temp folder.
emulate -L zsh
zmodload zsh/datetime
script=${0:A:h}/once
guard=${0:A:h:h}/.claude/hooks/guard.mjs
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export HOME=$tmp/home ONCE_AGENTS_DIR=$tmp/agents ONCE_STATE_DIR=$tmp/state ONCE_LOG=$tmp/logs/once.log \
  JOB_HEALTH_DIR=$tmp/health STUB_CALLS=$tmp/calls RECORD=$tmp/record TEST_PID=$$
mkdir -p $HOME $tmp/bin $tmp/tools $tmp/work
for tool in mkdir chmod mktemp mv rm; ln -s ${commands[$tool]} $tmp/bin/$tool
stub() { # name, body: a zsh script in $tmp/tools, or $tmp/bin for launchctl
  local dir=$tmp/tools
  [[ $1 == launchctl ]] && dir=$tmp/bin
  print -rl -- "#!$zsh_bin -f" $2 >$dir/$1
  chmod +x $dir/$1
}
# launchctl records its arguments. With STUB_KILL set, as when launchd runs the wrapper, bootout
# also records what is still on disk, then ends the once that called it, as launchd ends a job
# it boots out (never this test itself).
stub launchctl 'print -r -- "$*" >>$STUB_CALLS
if [[ $1 == bootout && -n ${STUB_KILL:-} ]]; then
  print -r -- "on disk at bootout:" $ONCE_AGENTS_DIR/*(N:t) $ONCE_STATE_DIR/*.(job|running)(N:t) >>$STUB_CALLS
  (( PPID == TEST_PID )) || kill -KILL $PPID
fi
exit ${STUB_STATUS:-0}'
# record appends its working folder and arguments, one a line, then a separator.
stub record 'print -rl -- "$PWD" "$@" --- >>$RECORD
exit ${RECORD_STATUS:-0}'
stub noop 'exit 0'
noop=$tmp/tools/noop

integer fails=0 st
pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2${out:+\n      out: $out}${err:+\n      err: $err}"; fi
}
at() { strftime -r -s REPLY '%Y-%m-%dT%H:%M' $1; } # local ISO time to epoch seconds in $REPLY
once() { # runs once at $now with PATH=$run_path from $tmp/work; sets $st, $out, $err
  (cd $tmp/work && ONCE_NOW=$now PATH=${run_path:-$tmp/bin} $zsh_bin -f $script "$@" >$tmp/out 2>$tmp/err)
  st=$?
  out=$(<$tmp/out) err=$(<$tmp/err)
}
files() { print -r -- $ONCE_AGENTS_DIR/*(N:t) $ONCE_STATE_DIR/*(N:t); }
calls() { [[ -f $STUB_CALLS ]] && print -r -- "$(<$STUB_CALLS)"; }
records() { [[ -f $RECORD ]] && print -r -- "$(<$RECORD)"; }
guard() { print -r -- "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"launchctl bootstrap gui/501 $1\"},\"cwd\":\"/tmp\"}" | node $guard; }

at 2026-12-06T12:00; integer start=$REPLY now=$REPLY
at 2026-12-25T07:58; integer due=$REPLY
plist=$ONCE_AGENTS_DIR/com.noahbrauner.once.xmas.plist

# Scheduling: the plist, the sidecar, and the bootstrap.
run_path=$tmp/bin:$tmp/tools once 2026-12-25T07:58 --label xmas -- record 'a b' '' "it's" '$HOME' '"q"'
check "schedules a job" '(( st == 0 )) && [[ $out == "once: xmas runs record "*" at 2026-12-25T07:58 (within 30m)" ]]'
check "the plist is pinned to the month, day, hour and minute" '[[ $(<$plist) == *"<key>StartCalendarInterval</key>
  <dict>
    <key>Month</key>
    <integer>12</integer>
    <key>Day</key>
    <integer>25</integer>
    <key>Hour</key>
    <integer>7</integer>
    <key>Minute</key>
    <integer>58</integer>
  </dict>"* ]]'
check "the plist runs once run <label>" '[[ $(<$plist) == *"<key>Label</key>
  <string>com.noahbrauner.once.xmas</string>
  <key>ProgramArguments</key>
  <array>
    <string>$script</string>
    <string>run</string>
    <string>xmas</string>
  </array>"* ]]'
check "the plist carries the folders to the wrapper" '[[ $(<$plist) == *"<key>ONCE_AGENTS_DIR</key>
    <string>$ONCE_AGENTS_DIR</string>
    <key>ONCE_STATE_DIR</key>
    <string>$ONCE_STATE_DIR</string>
    <key>ONCE_LOG</key>
    <string>$ONCE_LOG</string>"* ]]'
[[ -x /usr/bin/plutil ]] && check "the plist is valid" '/usr/bin/plutil -lint -s $plist'
if (( $+commands[node] )); then
  check "the guard lets launchctl bootstrap a plist once wrote" '[[ -z $(guard $plist) ]]'
  sed 's|<string>run</string>|<string>ran</string>|' $plist >$tmp/com.noahbrauner.once.xmas.plist
  check "the guard refuses the same plist not running once run" '[[ $(guard $tmp/com.noahbrauner.once.xmas.plist) == *deny* ]]'
fi
expected="at=2026-12-25T07:58
epoch=$due
window=1800
cwd=$tmp/work
path=$tmp/bin:$tmp/tools
command=record 'a b' '' 'it'\\''s' '\$HOME' '\"q\"'"
check "the sidecar has the full date, the window, the folder, the PATH and the command" \
  '[[ $(<$ONCE_STATE_DIR/xmas.job) == "$expected" ]]'
check "the state folder is private" '[[ -n $ONCE_STATE_DIR(N/f700) ]]'
check "launchctl bootstraps the plist" '[[ $(calls) == "bootstrap gui/$UID $plist" ]]'

once 2026-12-25T08:00 -- $noop
check "the label defaults to the time and the command" '(( st == 0 )) && [[ -e $ONCE_STATE_DIR/20261225T0800-noop.job ]]'
once 2026-12-25T08:00:00 --window 2h --label two-hours -- $noop
check "seconds :00 and a window in hours" '(( st == 0 )) && [[ $(<$ONCE_STATE_DIR/two-hours.job) == *$'\''\nwindow=7200\n'\''* ]]'

# What once refuses, writing nothing.
before=$(files) calls_before=$(calls)
refused() { # what, expected error, once's arguments
  local what=$1 want=$2
  shift 2
  once "$@"
  check $what '(( st != 0 )) && [[ $err == *"$want"* && $(files) == "$before" && $(calls) == "$calls_before" ]]'
}
refused "a time that has passed" "2026-12-06T11:59 has passed" 2026-12-06T11:59 -- $noop
refused "the current minute" "2026-12-06T12:00 has passed" 2026-12-06T12:00 -- $noop
refused "a time that isn't ISO 8601" "the time is local ISO 8601" tomorrow -- $noop
refused "seconds other than :00" "the time is local ISO 8601" 2026-12-25T07:58:30 -- $noop
refused "a time with an offset" "the time is local ISO 8601" 2026-12-25T07:58-05:00 -- $noop
refused "a date that doesn't exist" "2027-02-30T07:58 is not a time" 2027-02-30T07:58 -- $noop
refused "a window of zero" "the window is" 2026-12-25T07:58 --window 0m --label w -- $noop
refused "a window without a unit" "the window is" 2026-12-25T07:58 --window 30 --label w -- $noop
refused "a label that is a path" "a label is" 2026-12-25T07:58 --label ../x -- $noop
refused "no -- before the command" "usage: once" 2026-12-25T07:58 $noop
refused "no command" "usage: once" 2026-12-25T07:58 --
refused "a command that isn't found" "no-such-tool: command not found" 2026-12-25T07:58 -- no-such-tool
refused "a label already taken" "a once job named xmas exists" 2026-12-25T07:58 --label xmas -- $noop
refused "cancel of a label that is a path" "usage: once" cancel ../x
refused "no arguments" "usage: once"
export STUB_STATUS=1
once 2026-12-25T07:58 --label nope -- $noop
unset STUB_STATUS
check "a bootstrap that fails leaves nothing" '(( st == 1 )) && [[ $err == "once: launchctl bootstrap gui/$UID "*" failed" && $(files) == "$before" &&
  $(calls) == "$calls_before"$'\''\n'\''"bootstrap gui/$UID $ONCE_AGENTS_DIR/com.noahbrauner.once.nope.plist" ]]'
print -n >$STUB_CALLS

# The wrapper, before the time: launchd fires a dated plist every year until then.
now=$(( due - 19 * 86400 ))
once run xmas
check "before the time it does nothing" \
  '(( st == 0 )) && [[ -z $(records) && -z $(calls) && -e $plist && -e $ONCE_STATE_DIR/xmas.job && $(<$ONCE_LOG) == *" xmas: not yet, due 2026-12-25T07:58" ]]'

# In the window: runs the command once, from its folder with its PATH, then removes the job.
# Removal comes before bootout, since bootout ends the wrapper: the stub kills it there.
export STUB_KILL=1
now=$(( due + 60 ))
once run xmas
expected="$tmp/work
a b

it's
\$HOME
\"q\"
---"
check "in the window it runs the command once, with its arguments, from its folder" '[[ $(records) == "$expected" ]]'
check "then removes the plist and the sidecar, and boots the job out last" '[[ $(calls) == "bootout gui/$UID/com.noahbrauner.once.xmas
on disk at bootout: com.noahbrauner.once.20261225T0800-noop.plist com.noahbrauner.once.two-hours.plist 20261225T0800-noop.job two-hours.job" ]]'
check "bootout ended the wrapper, as launchd does" '(( st == 128 + 9 ))'
check "the log has the outcome" '[[ $(<$ONCE_LOG) == *" xmas: running record "*" xmas: done, exit 0"* ]]'

print -n >$STUB_CALLS
once run xmas
check "a second start runs nothing, and removes whatever is left" \
  '[[ $(records) == "$expected" && $(<$ONCE_LOG) == *" xmas: no sidecar"* && $(calls) == "bootout gui/$UID/com.noahbrauner.once.xmas"* ]]'
unset STUB_KILL

# Missing the window (the Mac slept through it), a command that fails, and one still running.
now=$start
once 2026-12-25T07:58 --label late -- $noop
once 2026-12-25T07:58 --label bad -- $tmp/tools/record x
once 2026-12-25T07:58 --label busy -- $noop
now=$(( due + 1801 ))
once run late
check "past the window it doesn't run, removes the job and leaves a failure" \
  '[[ -z $(print -r -- $ONCE_STATE_DIR/late.(job|running)(N) $ONCE_AGENTS_DIR/*.late.plist(N)) &&
  $(<$ONCE_STATE_DIR/late.failed) == "$now late missed its window (due 2026-12-25T07:58)" ]]'
now=$(( due + 1800 ))
export RECORD_STATUS=3
once run bad
unset RECORD_STATUS
check "a command that fails leaves a failure" '[[ $(<$ONCE_STATE_DIR/bad.failed) == "$now bad failed with status 3" &&
  -z $(print -r -- $ONCE_STATE_DIR/bad.(job|running)(N)) && $(<$ONCE_LOG) == *" bad: failed with status 3" ]]'
mv $ONCE_STATE_DIR/busy.job $ONCE_STATE_DIR/busy.running
print -n >$STUB_CALLS
once run busy
check "a job already running is left alone" \
  '(( st == 0 )) && [[ -z $(calls) && -e $ONCE_STATE_DIR/busy.running && -e $ONCE_AGENTS_DIR/com.noahbrauner.once.busy.plist ]]'

# list and cancel.
now=$(( due + 60 ))
touch $ONCE_AGENTS_DIR/com.noahbrauner.once.stray.plist
once list
rows=(${(f)out})
check "list shows each job, its state and its command" '(( st == 0 )) && [[ $rows[1] == LABEL*DUE*WINDOW*STATE*COMMAND &&
  -n ${(M)rows:#20261225T0800-noop *2026-12-25T08:00 *30m *waiting *$noop} &&
  -n ${(M)rows:#two-hours *2026-12-25T08:00 *2h *waiting *$noop} &&
  -n ${(M)rows:#busy *2026-12-25T07:58 *30m *running *$noop} &&
  -n ${(M)rows:#stray *- *- *no sidecar *-} &&
  -n ${(M)rows:#bad *- *- *failed *bad failed with status 3} ]]'
now=$(( due + 1801 ))
once list
rows=(${(f)out})
check "list says when a job is due" '[[ -n ${(M)rows:#two-hours *due *} ]]'
rm $ONCE_AGENTS_DIR/com.noahbrauner.once.stray.plist
print -n >$STUB_CALLS
once cancel two-hours
check "cancel removes the job and boots it out" '(( st == 0 )) && [[ $out == "once: canceled two-hours" &&
  -z $(print -r -- $ONCE_STATE_DIR/two-hours.*(N) $ONCE_AGENTS_DIR/*.two-hours.plist(N)) &&
  $(calls) == "bootout gui/$UID/com.noahbrauner.once.two-hours" ]]'
once cancel two-hours
check "cancel of a job that isn't there fails" '(( st == 1 )) && [[ $err == "once: no once job named two-hours" ]]'

# reap reports a failure for a day, removes plists without a sidecar, and removes jobs a day
# past their window, reporting them as failures.
health=$JOB_HEALTH_DIR/once.json
touch $ONCE_AGENTS_DIR/com.noahbrauner.once.orphan.plist
print -r -- "$(( due - 2 * 86400 )) old failed with status 1" >$ONCE_STATE_DIR/old.failed
print -n >$STUB_CALLS
now=$(( due + 1900 ))
once reap
check "reap reports recent failures in job health" \
  'jq -e ".label == \"once\" and .ok == false and .every_minutes == 60 and .log == \"$ONCE_LOG\" and .summary == \"bad failed with status 3 (and 1 more)\"" $health >/dev/null'
check "drops failures older than a day, and removes a plist without a sidecar" '(( st == 0 )) &&
  [[ $(files) == "com.noahbrauner.once.20261225T0800-noop.plist com.noahbrauner.once.busy.plist 20261225T0800-noop.job bad.failed busy.running late.failed" &&
  $(calls) == "bootout gui/$UID/com.noahbrauner.once.orphan" && $out == *"reap: removed orphan, a plist without a sidecar" ]]'

print -n >$STUB_CALLS
now=$(( due + 120 + 1800 + 86400 + 60 ))
once reap
check "a day past its window a job is removed and reported, never run or never finished" \
  '[[ $(files) == "20261225T0800-noop.failed busy.failed" &&
  $(calls) == "bootout gui/$UID/com.noahbrauner.once.20261225T0800-noop"$'\''\n'\''"bootout gui/$UID/com.noahbrauner.once.busy" &&
  $out == *"reap: removed 20261225T0800-noop"*"reap: removed busy"* &&
  $(<$ONCE_STATE_DIR/busy.failed) == "$now busy started (due 2026-12-25T07:58) but never finished" ]] &&
  jq -e ".ok == false and .summary == \"20261225T0800-noop never ran (due 2026-12-25T08:00) (and 1 more)\"" $health >/dev/null'

now=$start
once 2026-12-31T09:00 --label later -- $noop
now=$(( due + 3 * 86400 ))
once reap
check "a day later the failures are gone and job health passes" \
  '[[ $(files) == "com.noahbrauner.once.later.plist later.job" ]] && jq -e ".ok and .summary == \"1 waiting, 0 removed\"" $health >/dev/null'

check "nothing was written under HOME" '[[ -z $(print -r -- $HOME/*(DN)) ]]'
(( fails == 0 ))
