#!/bin/zsh
# Checks mac-crashes on synthetic crash reports: which are a simulator's, a Mac app's or something
# else's, the counts it prints, and what --notify posts, remembers and leaves in job health.
# Run: zsh home/bin/mac-crashes.test.zsh
# Every report here is made up: a header line and a body holding only the fields mac-crashes
# reads. terminal-notifier is a stub that logs its arguments, and mac-crashes runs with PATH
# holding only the stub's folder and links to the real tools it also runs (jq, sort, and mktemp,
# mv, mkdir, chmod and rm for job health), so a broken stub fails instead of reaching the real
# one. The reports, its state, HOME and job health are temp folders.
emulate -L zsh
setopt extended_glob
zmodload -F zsh/datetime b:strftime p:EPOCHSECONDS
mac_crashes=${0:A:h}/mac-crashes
zsh=${commands[zsh]}
touch=${commands[touch]}
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
integer fails=0 rc
readonly tab=$'\t'

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what is being checked, then a command that succeeds when it holds
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then pass $name; else fail $name "$* (exit $rc: $(<$tmp/stdout)$(<$tmp/stderr))"; fi
}
health() { # what is being checked, a jq condition on the job health the last run left
  if jq -e $2 $health >/dev/null 2>&1; then pass $1; else fail $1 "$2, got: $(<$health)"; fi
}

# bin has every tool mac-crashes runs; nojq has them all but jq.
bin=$tmp/bin nojq=$tmp/nojq
mkdir -p $bin $nojq
for tool in jq sort mktemp mv mkdir chmod rm; do
  ln -s ${commands[$tool]:?$tool is not installed} $bin/$tool
  [[ $tool == jq ]] || ln -s $commands[$tool] $nojq/$tool
done
# terminal-notifier: one line per call, its arguments joined by |, exiting STUB_NOTIFY_EXIT.
print -rl -- "#!$zsh -f" 'print -r -- "${(j:|:)@}" >>$STUB_LOG' 'exit ${STUB_NOTIFY_EXIT:-0}' \
  >$bin/terminal-notifier
chmod +x $bin/terminal-notifier
export HOME=$tmp/home MAC_CRASHES_PATH=$bin MAC_CRASHES_SETTLE=0 JOB_HEALTH_DIR=$tmp/health \
  STUB_LOG=$tmp/notified __NIX_DARWIN_SET_ENVIRONMENT_DONE=1
health=$JOB_HEALTH_DIR/mac-crashes.json

run() { # mac-crashes's arguments
  $zsh -f $mac_crashes "$@" >$tmp/stdout 2>$tmp/stderr
  rc=$?
}
fresh() { # new, empty reports and state folders, and no notifications or job health yet
  export MAC_CRASHES_REPORTS=$(mktemp -d $tmp/reports.XXXXXX) MAC_CRASHES_STATE=$(mktemp -d $tmp/state.XXXXXX)
  rm -f $STUB_LOG $health
}
report() { # file name, header line, [body]: a report, written now
  print -r -- $2 >$MAC_CRASHES_REPORTS/$1
  [[ -z ${3:-} ]] || print -r -- $3 >>$MAC_CRASHES_REPORTS/$1
}
age() { # minutes, file names: as if written that long ago
  local stamp f
  strftime -s stamp %Y%m%d%H%M.%S $(( EPOCHSECONDS - $1 * 60 ))
  shift
  for f; $touch -t $stamp $MAC_CRASHES_REPORTS/$f
}
header() { # name, platform, [more header fields]: a crash report's header line
  print -r -- "{\"app_name\":\"$1\",\"name\":\"$1\",\"platform\":$2,\"bug_type\":\"309\"${3:+,$3}}"
}
mac_app() { # bundle name, file name: a crash of a Mac app in /Applications
  report $2 "$(header main 1)" \
    "{\"procPath\":\"/Applications/$1.app/Contents/MacOS/main\",\"parentProc\":\"launchd\",\"procRole\":\"Foreground\"}"
}
simulator() { # file name: a crash of a simulator's daemon
  report $1 "$(header simdaemond 7)" \
    '{"procPath":"/Volumes/VOLUME/*/simdaemond","coalitionName":"com.apple.CoreSimulator.SimDevice.00000000-0000-4000-8000-000000000001","parentProc":"launchd_sim"}'
}
tool() { # file name: a crash of a command line tool
  report $1 "$(header cli 1)" '{"procPath":"/usr/local/bin/cli","parentProc":"zsh","procRole":"Unspecified"}'
}
url() { # a report's file name: its file URL, as the notification opens it
  REPLY="file://$MAC_CRASHES_REPORTS/${${1// /%20}//\'/%27}"
}

# Every kind of report, with the counts mac-crashes prints for them.
fresh
# Simulators: by the header's platform alone (the body unreadable), by the device's coalition,
# by launchd_sim as the parent, even for an app bundle in the foreground.
report SimShell-2026-12-08-100000.ips "$(header SimShell 7)" '{"procPath":"/Volumes/VOLUME/*/SimSh'
report simdaemond-2026-12-08-100001.ips "$(header simdaemond 1)" \
  '{"procPath":"/usr/libexec/simdaemond","coalitionName":"com.apple.CoreSimulator.SimDevice.00000000-0000-4000-8000-000000000001","parentProc":"Exited process"}'
report simdaemond-2026-12-08-100002.ips "$(header simdaemond 9)" '{"parentProc":"launchd"}'
report WatchFace-2026-12-08-100003.ips "$(header WatchFace 1)" \
  '{"procPath":"/Volumes/VOLUME/*/WatchFace.app/Contents/MacOS/WatchFace","parentProc":"launchd_sim","procRole":"Foreground"}'
# Mac apps: at the top of a bundle, named by it; in the foreground, named by the header.
mac_app "Demo's App" DemosApp-2026-12-08-100004.ips
report rawtool-2026-12-08-100005.ips "$(header rawtool 0)" '{"procPath":"/opt/raw/rawtool","procRole":"Foreground"}'
# Other: a helper app inside another, a fault the app survived, a command line tool, a hang.
report "Demo Helper-2026-12-08-100006.ips" "$(header 'Demo Helper' 1)" \
  "{\"procPath\":\"/Applications/Demo's App.app/Contents/Frameworks/Demo Helper.app/Contents/MacOS/Demo Helper\"}"
report ExcUserFault_DemosApp-2026-12-08-100007.ips "$(header DemosApp 1 '"is_simulated":1')" \
  "{\"procPath\":\"/Applications/Demo's App.app/Contents/MacOS/DemosApp\",\"procRole\":\"Unspecified\"}"
tool cli-2026-12-08-100008.ips
report DemosApp-2026-12-08-100009.ips '{"name":"DemosApp","platform":1,"bug_type":"298"}' \
  "{\"procPath\":\"/Applications/Demo's App.app/Contents/MacOS/DemosApp\"}"
# Unreadable: not JSON, an empty file, a crash with half a body, a header with no bug type.
report garbled-2026-12-08-100010.ips 'not a crash report' 'at all'
report empty-2026-12-08-100011.ips ''
report halfway-2026-12-08-100012.ips "$(header halfway 1)" '{"procPath":"/Applications/Half'
report nobug-2026-12-08-100013.ips '{"name":"nobug","platform":1}' '{}'
# A name with a control character, and what is not a report: another file, and the older reports
# in Retired.
report odd-2026-12-08-100014.ips "$(header 'odd\u0007name' 1)" '{"procPath":"/opt/odd"}'
: >$MAC_CRASHES_REPORTS/notes.txt
mkdir $MAC_CRASHES_REPORTS/Retired
mac_app "Old App" Retired/OldApp-2026-12-01-100000.ips
run
want="15 crash reports in $MAC_CRASHES_REPORTS: 2 app, 5 other, 4 unreadable, 4 simulator
app            1  Demo's App
app            1  rawtool
other          2  DemosApp
other          1  cli
other          1  Demo Helper
other          1  odd name
unreadable     1  empty-2026-12-08-100011
unreadable     1  garbled-2026-12-08-100010
unreadable     1  halfway
unreadable     1  nobug-2026-12-08-100013
simulator      2  simdaemond
simulator      1  SimShell
simulator      1  WatchFace"
check "counts every report by kind and name" test $rc -eq 0 -a "$(<$tmp/stdout)" = $want
check "and writes nothing" test -z "$(print $MAC_CRASHES_STATE/*(N) $JOB_HEALTH_DIR(N))"

MAC_CRASHES_REPORTS=$tmp/none run
check "no reports folder is no reports" test $rc -eq 0 -a "$(<$tmp/stdout)" = "0 crash reports in $tmp/none"
mkdir -p $HOME/reports
MAC_CRASHES_REPORTS=$HOME/reports run
check "a folder in HOME is shown from ~" test "$(<$tmp/stdout)" = "0 crash reports in ~/reports"
run --bogus
check "an unknown argument shows the usage" test $rc -eq 2 -a "$(<$tmp/stderr)" = "usage: mac-crashes [--notify]"
run --notify extra
check "so does --notify with more" test $rc -eq 2
MAC_CRASHES_PATH=$nojq run
check "without jq it says so" test $rc -eq 1 -a "$(<$tmp/stderr)" = "mac-crashes: jq isn't on PATH"

# --notify's first run takes the reports already there as seen, and posts nothing.
fresh
seen=$MAC_CRASHES_STATE/seen.tsv
mac_app "Demo's App" DemosApp-2026-12-06-090000.ips
age 2880 DemosApp-2026-12-06-090000.ips # two days ago, so outside the last 24 hours
simulator simdaemond-2026-12-08-090000.ips
tool cli-2026-12-08-090000.ips
run --notify
check "the first run exits 0" test $rc -eq 0
check "and posts nothing" test ! -e $STUB_LOG
check "it remembers each report's kind and name" test "$(LC_ALL=C sort $seen)" = "DemosApp-2026-12-06-090000.ips${tab}app${tab}Demo's App
cli-2026-12-08-090000.ips${tab}other${tab}cli
simdaemond-2026-12-08-090000.ips${tab}simulator${tab}simdaemond"
private=($seen(N.f600) $MAC_CRASHES_STATE(N/f700))
check "in a private file" test $#private -eq 2
health "job health passes with the last day's counts, and says it was a first run" '.label == "mac-crashes"
  and .ok and .every_minutes == 1440 and (.log | endswith("/Library/Logs/mac-crashes.log"))
  and .summary == "last 24 h: no app crashes, 1 other, 1 simulator; first run, so the 3 reports here count as seen"'

# New reports: one notification per Mac app, none for the rest.
mac_app "Demo's App" "DemosApp-2026-12-08-100000.ips"
mac_app "Demo's App" "DemosApp-2026-12-08-100100.ips"
age 5 DemosApp-2026-12-08-100000.ips
age 1 DemosApp-2026-12-08-100100.ips
report rawtool-2026-12-08-100200.ips "$(header rawtool 0)" '{"procPath":"/opt/raw/rawtool","procRole":"Foreground"}'
simulator simdaemond-2026-12-08-100300.ips
report "Demo Helper-2026-12-08-100400.ips" "$(header 'Demo Helper' 1)" \
  "{\"procPath\":\"/Applications/Demo's App.app/Contents/Frameworks/Demo Helper.app/Contents/MacOS/Demo Helper\"}"
run --notify
url DemosApp-2026-12-08-100100.ips; demo=$REPLY
url rawtool-2026-12-08-100200.ips; raw=$REPLY
check "a run with new app crashes exits 0" test $rc -eq 0
check "it posts one notification per app, opening its newest report" test "$(LC_ALL=C sort $STUB_LOG)" = \
"-title|Demo's App quit unexpectedly|-message|It crashed 2 times. Click to see the newest report.|-open|$demo|-group|mac-crashes.Demo's App
-title|rawtool quit unexpectedly|-message|Click to see its crash report.|-open|$raw|-group|mac-crashes.rawtool"
health "job health names the apps of the last day" \
  '.ok and .summary == "last 24 h: 3 app crashes (Demo'"'"'s App, rawtool), 2 other, 2 simulator"'
check "seen.tsv holds every report" test "$(wc -l <$seen)" -eq 8
rm -f $STUB_LOG
run --notify
check "the next run posts nothing new" test $rc -eq 0 -a ! -e $STUB_LOG

# Only simulator and other reports: nothing to post.
simulator simdaemond-2026-12-08-110000.ips
tool cli-2026-12-08-110000.ips
run --notify
check "simulator crashes post nothing" test $rc -eq 0 -a ! -e $STUB_LOG

# A report still being written waits for the next run; one that stays unreadable fails.
report Late-2026-12-08-120000.ips "$(header main 1)" '{"procPath":"/Applications/Late App.app/Con'
run --notify
check "a report half written a moment ago is left for the next run" test $rc -eq 0 -a ! -e $STUB_LOG
check "and not remembered" test -z "$(grep Late $seen)"
health "job health still passes" .ok
mac_app "Late App" Late-2026-12-08-120000.ips
run --notify
url Late-2026-12-08-120000.ips
check "once written, it is read and posted" test "$(<$STUB_LOG)" = \
  "-title|Late App quit unexpectedly|-message|Click to see its crash report.|-open|$REPLY|-group|mac-crashes.Late App"
rm -f $STUB_LOG
report Broken-2026-12-08-130000.ips "$(header main 1)" '{"procPath":"/Applications/Broken.app/Con'
age 15 Broken-2026-12-08-130000.ips
run --notify
check "a report unreadable after 10 minutes is remembered as unreadable" \
  test "$(grep Broken $seen)" = "Broken-2026-12-08-130000.ips${tab}unreadable${tab}main"
health "and fails job health for a day, naming it" \
  '.ok == false and .summary == "can'"'"'t read 1 crash report from the last 24 h: Broken-2026-12-08-130000.ips"'
check "but the run still exits 0" test $rc -eq 0
age 1500 Broken-2026-12-08-130000.ips
run --notify
health "after a day it passes again" .ok

# A muted terminal-notifier fails job health; the report counts as seen all the same.
mac_app "Demo's App" DemosApp-2026-12-08-140000.ips
STUB_NOTIFY_EXIT=3 run --notify
health "a notification that can't be posted fails job health" \
  '.ok == false and .summary == "could not notify that Demo'"'"'s App quit unexpectedly (terminal-notifier exited 3)"'
rm -f $STUB_LOG
run --notify
check "and is not posted again" test ! -e $STUB_LOG

# Removed reports leave seen.tsv.
rm $MAC_CRASHES_REPORTS/cli-2026-12-08-110000.ips $MAC_CRASHES_REPORTS/Late-2026-12-08-120000.ips
run --notify
check "removed reports are forgotten" test -z "$(grep -E 'cli-2026-12-08-110000|Late' $seen)"
check "the rest stay" test "$(wc -l <$seen)" -eq 11

# Without jq nothing is read, and job health says so.
MAC_CRASHES_PATH=$nojq run --notify
check "without jq --notify exits 1" test $rc -eq 1
health "and fails job health" '.ok == false and .summary == "jq isn'"'"'t on PATH, so no crash report was read"'

# A state folder it can't write fails job health.
: >$tmp/plain
MAC_CRASHES_STATE=$tmp/plain/state run --notify
health "seen.tsv that can't be saved fails job health" \
  '.ok == false and .summary == "could not save '$tmp'/plain/state/seen.tsv, so the next run reads these reports again"'

# No reports folder at all, and the default state folder in ~/.local/state.
fresh
unset MAC_CRASHES_STATE
MAC_CRASHES_REPORTS=$tmp/none run --notify
health "with no reports folder --notify passes" \
  '.ok and .summary == "last 24 h: no app crashes; first run, so the 0 reports here count as seen"'
check "the default state is ~/.local/state/mac-crashes/seen.tsv" test -e $HOME/.local/state/mac-crashes/seen.tsv

(( fails == 0 ))
