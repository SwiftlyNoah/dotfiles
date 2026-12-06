#!/bin/zsh
# Checks mac-tidy's external disks and log rotation: a disk this job may not write to is
# skipped with one line and a job health failure, a writable one still gets its copy and its
# archived transcripts, and the jobs' logs over 10 MB are rotated.
# Run: zsh home/bin/mac-tidy.test.zsh
# A temp folder stands in for /Volumes (MAC_TIDY_VOLUMES), Claude Code's scratch folder
# (MAC_TIDY_SESSIONS), the home folder and job health, and a folder with no write permission
# stands in for a disk macOS keeps the job off. ps, lsof, kill, sleep, getconf and xcrun are
# functions here, which zsh runs before anything on PATH, so no process is stopped and no
# simulator is touched.
emulate -L zsh
mac_tidy=${0:A:h}/mac-tidy
tmp=$(mktemp -d)
trap 'chmod -R u+w $tmp; rm -rf $tmp' EXIT
export HOME=$tmp/home JOB_HEALTH_DIR=$tmp/health DOTFILES_LOCAL_CONFIG=$tmp/config.json \
  MAC_TIDY_VOLUMES=$tmp/Volumes MAC_TIDY_SESSIONS=$tmp/scratch
health=$JOB_HEALTH_DIR/mac-tidy.json
project=$HOME/.claude/projects/-synthetic-project
integer fails=0

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what is being checked, then a command that succeeds when it holds
  local name=$1; shift
  if "$@" >/dev/null; then pass $name; else fail $name "$*"; fi
}
said() { # pattern: sets $reply to the lines of the last run's output that match it
  local -a lines=(${(f)"$(<$tmp/stdout)"})
  reply=(${(M)lines:#$~1})
}

# In a subshell that stubs the tools that read or change the live system, then runs mac-tidy
# there, so its job health exit trap runs when the subshell ends, as at the end of a real run.
run_mac_tidy() {
  (
    ps() { :; }
    lsof() { :; }
    kill() { return 1; }
    sleep() { :; }
    getconf() { print -r -- $tmp/user-temp/T/; }
    xcrun() { return 1; }
    source $mac_tidy "$@"
  ) >$tmp/stdout 2>$tmp/stderr
}

config() { # disk for the archive, then disks for copies of $tmp/source
  local archive=$1; shift
  jq -n --arg archive $tmp/Volumes/$archive/archive --arg from $tmp/source \
    --args '{archive: $archive, copies: [$ARGS.positional[] | {from: $from, to: "\(.)/copy"}]}' \
    ${@/#/$tmp/Volumes/} >$DOTFILES_LOCAL_CONFIG
}

mkdir -p $project $tmp/source $tmp/scratch $tmp/Volumes/{Locked,Open}
print "synthetic file to copy" >$tmp/source/file.txt
transcripts=()
for id in 0a1b2c3d-0000-4000-8000-00000000000{1,2,3}; do
  print '{"type":"synthetic"}' >$project/$id.jsonl
  touch -t 202601010000 $project/$id.jsonl # idle for far longer than two weeks
  transcripts+=($project/$id.jsonl)
done
chmod 555 $tmp/Volumes/Locked

# The disk macOS keeps the job off holds the archive and one copy; the other disk takes a copy.
config Locked Locked Open
run_mac_tidy
denied="$tmp/Volumes/Locked not writable by this job (macOS removable volume permission), skipped"
said '*not writable*'
check "an unwritable disk gets one line" test $#reply -eq 1 -a "$reply" = $denied
said 'archive *'
check "and nothing per file: no archive lines, no errors" test $#reply -eq 0 -a ! -s $tmp/stderr
check "its transcripts stay where they are" test -f $transcripts[1] -a -f $transcripts[2] -a -f $transcripts[3]
check "the writable disk still gets its copy" test -f $tmp/Volumes/Open/copy/file.txt
check "and no probe file is left on it" test -z "$(print -r -- $tmp/Volumes/Open/.mac-tidy-probe*(N))"
check "job health fails with that line" \
  jq -e --arg denied $denied '.ok == false and .summary == $denied' $health
cat $tmp/stdout $tmp/stderr >$tmp/first-run

# Once the job may write there, transcripts move to the archive and the run passes.
config Open
run_mac_tidy
moved=$tmp/Volumes/Open/archive/"Claude transcripts"/${project:t}
check "a writable archive disk takes the idle transcripts" test \
  -f $moved/${transcripts[1]:t} -a -f $moved/${transcripts[3]:t} -a ! -e $transcripts[1]
check "job health passes" jq -e '.ok == true and (.summary | endswith("GB free"))' $health

# The logs of the jobs home.nix declares, and no other, are rotated once over 10 MB.
mkdir -p $HOME/Library/{LaunchAgents,Logs}
print -r -- "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\"><dict><key>Label</key><string>org.nix-community.home.mac-tidy</string>
<key>StandardOutPath</key><string>$HOME/Library/Logs/mac-tidy.log</string>
<key>StandardErrorPath</key><string>$HOME/Library/Logs/mac-tidy.log</string></dict></plist>" \
  >$HOME/Library/LaunchAgents/org.nix-community.home.mac-tidy.plist
for log in mac-tidy other-app; do
  yes "synthetic line of $log" | head -c $(( 12 * 1048576 )) >$HOME/Library/Logs/$log.log
done
run_mac_tidy --dry-run
said 'rotate *'
check "a dry run names the log it would rotate and rotates nothing" test $#reply -eq 1 -a \
  "$reply" = "rotate 12M  $HOME/Library/Logs/mac-tidy.log  (over 10 MB; gzipped to mac-tidy.log.1.gz, 3 kept)" -a \
  ! -e $HOME/Library/Logs/mac-tidy.log.1.gz
run_mac_tidy
check "a run rotates the job's 12 MB log" test \
  ! -s $HOME/Library/Logs/mac-tidy.log -a -s $HOME/Library/Logs/mac-tidy.log.1.gz
check "and leaves a log no job of home.nix writes alone" test \
  $(wc -c <$HOME/Library/Logs/other-app.log) -eq $(( 12 * 1048576 )) -a ! -e $HOME/Library/Logs/other-app.log.1.gz
check "job health still passes" jq -e '.ok == true' $health

(( fails == 0 )) || { print "the first run's output and errors:"; cat $tmp/first-run; exit 1; }
