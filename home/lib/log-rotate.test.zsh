#!/bin/zsh
# Checks home/lib/log-rotate.zsh: the 10 MB threshold, the cap of three gzip copies, a writer
# that keeps its log open across a rotation, and which logs job_logs hands it.
# Run: zsh home/lib/log-rotate.test.zsh
# HOME and every log are in a temp folder, so nothing is written anywhere else.
emulate -L zsh
source ${0:A:h}/log-rotate.zsh
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export HOME=$tmp/home
logs=$tmp/logs
mkdir -p $logs $HOME/Library/LaunchAgents
integer fails=0
readonly MB=1048576

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what is being checked, then a command that succeeds when it holds
  local name=$1; shift
  if "$@"; then pass $name; else fail $name "$*"; fi
}
fill() { # file, bytes: synthetic log lines
  yes 'synthetic log line from a test job' | head -c $2 >$1
}
size() { zstat +size -- $1; }
names() { print -r -- ${(o)@:t}; } # the files' names, sorted, on one line
gen() { gzip -dc -- $1; }

# The threshold: a log of exactly 10 MB stays, one byte more is rotated.
fill $logs/at.log $(( 10 * MB ))
fill $logs/over.log $(( 10 * MB + 1 ))
out=$(rotate_logs $logs/at.log $logs/over.log)
check "a log of exactly 10 MB is left alone" \
  test "$(size $logs/at.log)" -eq $(( 10 * MB )) -a ! -e $logs/at.log.1.gz
check "a log one byte over 10 MB is gzipped and emptied" \
  test "$(size $logs/over.log)" -eq 0 -a "$(gen $logs/over.log.1.gz | wc -c)" -eq $(( 10 * MB + 1 ))
check "prints one line for the rotated log" \
  test "$out" = "rotate 10M  $logs/over.log  (over 10 MB; gzipped to over.log.1.gz, 3 kept)"
check "the gzip copy is 0600" test -n "$(print -r -- $logs/over.log.1.gz(N.f600))"
check "no temp file is left beside it" test "$(names $logs/over.log.*(N))" = over.log.1.gz

# The cap: five rotations keep the newest three, newest first, and a copy left from a larger
# cap goes too.
export LOG_ROTATE_MAX_BYTES=10
print stale >$logs/cap.log.7.gz
for i in {1..5}; do
  print "generation $i of the synthetic log" >$logs/cap.log
  rotate_logs $logs/cap.log >/dev/null
done
check "five rotations leave exactly three copies" \
  test "$(names $logs/cap.log.*(N))" = "cap.log.1.gz cap.log.2.gz cap.log.3.gz"
check ".1.gz is the newest and .3.gz the oldest kept" test \
  "$(gen $logs/cap.log.1.gz)|$(gen $logs/cap.log.2.gz)|$(gen $logs/cap.log.3.gz)" = \
  "generation 5 of the synthetic log|generation 4 of the synthetic log|generation 3 of the synthetic log"
print "generation 6 of the synthetic log" >$logs/cap.log
LOG_ROTATE_KEEP=1 rotate_logs $logs/cap.log >/dev/null
check "LOG_ROTATE_KEEP=1 keeps one copy" test "$(names $logs/cap.log.*(N))|$(gen $logs/cap.log.1.gz)" = \
  "cap.log.1.gz|generation 6 of the synthetic log"

# launchd opens a job's log for appending: after a rotation the job's next line starts the
# emptied log, with no gap in front of it.
print "before the rotation" >$logs/open.log
exec {fd}>>$logs/open.log
print -u $fd "still before the rotation, longer than ten bytes"
rotate_logs $logs/open.log >/dev/null
print -u $fd "after the rotation"
exec {fd}>&-
check "an open appending writer goes on at the start of the emptied log" \
  test "$(<$logs/open.log)" = "after the rotation"
check "and its earlier lines are in the copy" \
  test "$(gen $logs/open.log.1.gz)" = $'before the rotation\nstill before the rotation, longer than ten bytes'

# Only regular files: a link to a big log is not followed, and a missing log is skipped.
print "target of a link, longer than ten bytes" >$logs/target.log
ln -s $logs/target.log $logs/link.log
rotate_logs $logs/link.log $logs/missing.log >/dev/null
check "a link and a missing log are left alone" \
  test -L $logs/link.log -a ! -e $logs/link.log.1.gz -a ! -e $logs/target.log.1.gz -a ! -e $logs/missing.log
check "returns 0 when nothing failed" eval 'rotate_logs $logs/target.log >/dev/null'

# A log whose folder takes no new file can't be copied: it fails and keeps every line.
mkdir $tmp/locked
print "a log in a folder with no write permission" >$tmp/locked/job.log
chmod 555 $tmp/locked
rotate_logs $tmp/locked/job.log >/dev/null 2>$tmp/stderr
check "a log that can't be copied returns 1 and is not emptied" test $? -eq 1 -a \
  "$(<$tmp/locked/job.log)" = "a log in a folder with no write permission" -a \
  "${${(f)"$(<$tmp/stderr)"}[-1]}" = "could not rotate $tmp/locked/job.log"
chmod 755 $tmp/locked

# -n only prints.
print "a dry run leaves this alone, longer than ten bytes" >$logs/dry.log
out=$(rotate_logs -n $logs/dry.log)
check "-n prints the rotation and changes nothing" \
  test "$out" = "rotate 0M  $logs/dry.log  (over 0 MB; gzipped to dry.log.1.gz, 3 kept)" -a \
  ! -e $logs/dry.log.1.gz -a "$(<$logs/dry.log)" = "a dry run leaves this alone, longer than ten bytes"
unset LOG_ROTATE_MAX_BYTES

# job_logs: the logs named by this account's home-manager plists, each once, and no others.
plist() { # file, StandardOutPath, StandardErrorPath
  print -r -- "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\"><dict>
<key>Label</key><string>${${1:t}%.plist}</string>
${2:+<key>StandardOutPath</key><string>$2</string>}
${3:+<key>StandardErrorPath</key><string>$3</string>}
</dict></plist>" >$HOME/Library/LaunchAgents/$1
}
plist org.nix-community.home.mac-tidy.plist $logs/mac-tidy.log $logs/mac-tidy.log
plist org.nix-community.home.split.plist $logs/split.out.log $logs/split.err.log
plist org.nix-community.home.login-maccy.plist
plist com.example.other.plist $logs/other.log $logs/other.log
job_logs
check "job_logs names the home-manager jobs' logs, each once" \
  test "${(j: :)${(@o)reply}}" = "$logs/mac-tidy.log $logs/split.err.log $logs/split.out.log"

# The run mac-tidy makes, on a 12 MB log beside one no job writes.
fill $logs/mac-tidy.log $(( 12 * MB ))
fill $logs/other.log $(( 12 * MB ))
job_logs
out=$(rotate_logs $reply)
check "a 12 MB job log is rotated" test "$out" = \
  "rotate 12M  $logs/mac-tidy.log  (over 10 MB; gzipped to mac-tidy.log.1.gz, 3 kept)" -a \
  "$(size $logs/mac-tidy.log)" -eq 0 -a "$(gen $logs/mac-tidy.log.1.gz | wc -c)" -eq $(( 12 * MB ))
check "a 12 MB log no job writes is left alone" \
  test "$(size $logs/other.log)" -eq $(( 12 * MB )) -a ! -e $logs/other.log.1.gz

(( fails == 0 ))
