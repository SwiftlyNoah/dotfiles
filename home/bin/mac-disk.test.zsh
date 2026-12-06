#!/bin/zsh
# Checks mac-disk on a synthetic home folder: what a sample records, the alert on a sudden drop
# or low free space, how long samples are kept, and the table of the week.
# Run: zsh home/bin/mac-disk.test.zsh
# du, df and tmutil are stub programs, and PATH holds only their folder and links to the real
# tools mac-disk also runs (timeout, which starts du, jq, and mktemp, mv, mkdir, chmod and rm for
# job health), so a broken stub fails instead of reaching the real tool. HOME, MAC_DISK_DIR and
# JOB_HEALTH_DIR are temp folders.
emulate -L zsh
setopt extended_glob
zmodload -F zsh/datetime b:strftime p:EPOCHSECONDS
mac_disk=${0:A:h}/mac-disk
zsh=${commands[zsh]}
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
integer fails=0 rc
readonly G=1048576 # kilobytes in a GB

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what is being checked, then a command that succeeds when it holds
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then pass $name; else fail $name "$* (exit $rc: $(<$tmp/stdout)$(<$tmp/stderr))"; fi
}

bin=$tmp/bin
mkdir -p $bin
for tool in timeout jq mktemp mv mkdir chmod rm; do
  ln -s ${commands[$tool]:?$tool is not installed} $bin/$tool
done
stub() { # name, zsh code
  print -rl -- "#!$zsh -f" $2 >$bin/$1
  chmod +x $bin/$1
}
# du -skxH -- <folder>: the kilobytes in <folder>/.kb, or as .hang, .denied or .partial say.
stub du '
print -r -- "$*" >>$STUB_LOG
[[ $# == 3 && $1 == -skxH && $2 == -- ]] || exit 64
if [[ -e $3/.hang ]]; then zmodload zsh/zselect; zselect -t 6000; exit 0; fi
if [[ -e $3/.denied ]]; then print -u2 "du: $3: Operation not permitted"; exit 1; fi
print -r -- "$(<$3/.kb)	$3"
[[ ! -e $3/.partial ]]'
stub df '
[[ $* == "-k /" && -n ${STUB_FREE_KB:-} ]] || exit 1
print "Filesystem 1024-blocks Used Available Capacity iused ifree %iused Mounted on"
print "/dev/disk3s1s1 1948455240 12000000 $STUB_FREE_KB 3% 486811 4294094883 0% /"'
stub tmutil '
[[ $* == "listlocalsnapshots /" && $STUB_SNAPSHOTS != fail ]] || exit 1
print "Snapshots for disk /:"
integer i
repeat $STUB_SNAPSHOTS print "com.apple.TimeMachine.2026-01-01-0$(( ++i ))0000.local"'
export PATH=$bin HOME=$tmp/home JOB_HEALTH_DIR=$tmp/health STUB_LOG=$tmp/du.log MAC_DISK_TIMEOUT=1 \
  STUB_SNAPSHOTS=3 __NIX_DARWIN_SET_ENVIRONMENT_DONE=1
health=$JOB_HEALTH_DIR/mac-disk.json
[[ $($zsh -f -c 'print -r -- $PATH') == $bin ]] || { print "FAIL  zsh's startup files change PATH"; exit 1; }

# The synthetic home: folders whose sizes the du stub reads from .kb.
folder() { # path under HOME, size in GB or hang, denied or partial:GB
  mkdir -p $HOME/$1
  local -i kb=$(( ${2#partial:} * G ))
  case $2 in
    hang | denied) : >$HOME/$1/.$2 ;;
    partial:*) : >$HOME/$1/.partial; print $kb >$HOME/$1/.kb ;;
    *) print $kb >$HOME/$1/.kb ;;
  esac
}
folder .claude/projects 20
folder coding/app 1
folder coding/.worktrees 50
folder coding/slow hang
folder .local/state/tool 0.002
folder Library/Caches partial:3
folder .cache denied
folder me 5
folder me/inside 1
folder .Trash 0
: >$HOME/coding/notes.txt
: >$HOME/.local/state/file.json

run() { # mac-disk's arguments
  $zsh -f $mac_disk "$@" >$tmp/stdout 2>$tmp/stderr
  rc=$?
}
said() { # a line the last run printed, the time in its first line left out
  local -a lines=("${(@f)$(<$tmp/stdout)}")
  lines[1]=${lines[1]/ [0-9][0-9]:[0-9][0-9]:/:}
  (( ${lines[(Ie)$1]} ))
}
day() { # days ago: that date in $REPLY
  local -i noon
  strftime -r -s noon '%Y-%m-%d %H' "$today 12"
  strftime -s REPLY %Y-%m-%d $(( noon - $1 * 86400 ))
}
seed() { # days ago, free GB, sizes in GB as JSON, [notes as JSON]: an earlier sample
  day $1
  jq -nc --arg date $REPLY --argjson free $2 --argjson sizes $3 --argjson notes ${4:-'{}'} \
    '{v: 1, date: $date, t: "\($date)T07:00:00-05:00", free_kb: ($free * 1048576), snapshots: 2,
      sizes_kb: ($sizes | map_values(. * 1048576 | round)), notes: $notes}' >$MAC_DISK_DIR/$REPLY.json
}
fresh() { # a new MAC_DISK_DIR and job health, and the free space df reports in GB
  export MAC_DISK_DIR=$(mktemp -d $tmp/state.XXXXXX) STUB_FREE_KB=$(( $1 * G ))
  rm -f $health $STUB_LOG
}
strftime -s today %Y-%m-%d $EPOCHSECONDS
day 1; yesterday=$REPLY

# A first sample: every folder's size, and why one is missing.
fresh 500
run --sample
today_file=$MAC_DISK_DIR/$today.json
check "a sample exits 0" test $rc -eq 0
check "a sample is one JSON line in today's file" jq -e --arg day $today --argjson g $G '. == {
  v: 1, date: $day, t: .t, free_kb: (500 * $g), snapshots: 3,
  sizes_kb: {"~/.Trash": 0, "~/.claude/projects": (20 * $g), "~/.local/state/tool": 2097,
    "~/Library/Caches": (3 * $g), "~/coding/.worktrees": (50 * $g), "~/coding/app": $g, "~/me": (5 * $g)},
  notes: {"~/.cache": "unreadable", "~/Library/Caches": "partly unreadable",
    "~/coding/slow": "timed out after 1 s"}}' $today_file
check "its time is the run's, with its offset" jq -e --arg day $today \
  '.t | startswith($day + "T") and test("T[0-9]{2}:[0-9]{2}:[0-9]{2}[-+][0-9]{2}:[0-9]{2}$")' $today_file
lines=("${(@f)$(<$today_file)}")
check "one line" test $#lines -eq 1
measured=("${(@f)$(<$STUB_LOG)}")
want=(-skxH\ --\ $HOME/{.claude/projects,coding/{.worktrees,app,slow},.local/state/tool,Library/Caches,.cache,me,.Trash})
check "du measures each folder once, ~/me as a whole, and no files" test "${(oj:|:)measured}" = "${(oj:|:)want}"
private=($today_file(N.f600) $MAC_DISK_DIR(N/f700))
check "the sample is private" test $#private -eq 2
check "job health passes with the free space" jq -e '.label == "mac-disk" and .ok and .every_minutes == 1440
  and .summary == "500 GB free, 3 not measured in full" and (.log | endswith("/Library/Logs/mac-disk.log"))' $health
check "the first line says the free space" said "mac-disk $today: 500 GB free, 3 not measured in full"
check "the timed out folder is named" said "not measured in full on $today: ~/coding/slow (timed out after 1 s)"
rm -r $HOME/coding/slow # one timeout is enough: each costs MAC_DISK_TIMEOUT

# A drop of more than 50 GB since yesterday fails, naming what grew. ~/me, which yesterday's
# sample skipped, does not count as growth; ~/Library/Caches, which it didn't have, grew from 0.
fresh 500
seed 1 600 '{"~/coding/.worktrees": 10, "~/.claude/projects": 16, "~/coding/app": 1, "~/.Trash": 0.5}' \
  '{"~/me": "timed out after 300 s"}'
run --sample
alert="free space fell 100 GB since ${yesterday[6,-1]}, to 500 GB; grew most: ~/coding/.worktrees +40 GB, ~/.claude/projects +4 GB, ~/Library/Caches +3 GB"
check "a drop over 50 GB exits 1" test $rc -eq 1
check "a drop over 50 GB fails in job health, naming the growers" \
  jq -e --arg s $alert '.ok == false and .summary == $s and .failing_since == .ran_at' $health
check "and says so last" test "${${(f)"$(<$tmp/stdout)"}[-1]}" = "FAIL: $alert"
check "and still saves the sample" test -s $MAC_DISK_DIR/$today.json

fresh 500
seed 1 540 '{"~/coding/app": 1}'
run --sample
check "a drop of 40 GB passes" jq -e '.ok and .summary == "500 GB free, -40 GB since '${yesterday[6,-1]}', 2 not measured in full"' $health
check "the first line says the change" said "mac-disk $today: 500 GB free, -40 GB since ${yesterday[6,-1]}, 2 not measured in full"

fresh 500
seed 2 590 '{}'
run --sample
check "90 GB over two days is under 50 GB a day" jq -e '.ok' $health

fresh 500
seed 3 660 '{}'
run --sample
check "160 GB over three days is over it" jq -e --arg day ${REPLY[6,-1]} \
  '.summary | startswith("free space fell 160 GB since \($day), to 500 GB")' $health

# Under 100 GB free fails on its own.
fresh 90
run --sample
check "under 100 GB free fails" jq -e '.ok == false and .summary == "only 90 GB free"' $health
check "and exits 1" test $rc -eq 1
fresh 90
seed 1 95 '{"~/coding/app": 1}'
run --sample
check "under 100 GB free names the growers" jq -e '.summary | startswith("only 90 GB free; grew most: ~/coding/.worktrees +50 GB")' $health
fresh 90
seed 1 95 '{"~/.claude/projects": 20, "~/coding/app": 1, "~/coding/.worktrees": 50, "~/.local/state/tool": 0,
  "~/Library/Caches": 3, "~/me": 5, "~/.Trash": 0}'
run --sample
check "growth under 0.1 GB is not named" jq -e '.summary == "only 90 GB free"' $health

# 120 days are kept, today's included; a second sample today replaces the first; other files stay.
fresh 500
seed 120 600 '{}'
seed 119 600 '{}'
oldest=$REPLY
seed 0 999 '{}'
: >$MAC_DISK_DIR/notes.txt
run --sample
kept=($MAC_DISK_DIR/*(N:t))
check "keeps 120 days and removes the older" test "$kept" = "$oldest.json $today.json notes.txt"
check "today's second sample replaces the first" jq -e '.free_kb == 500 * 1048576' $MAC_DISK_DIR/$today.json
check "and an earlier sample today is not the previous one" jq -e '.ok and .summary == "500 GB free, -100 GB since '${oldest[6,-1]}', 2 not measured in full"' $health

# What df or tmutil can't answer.
fresh 500
unset STUB_FREE_KB
run --sample
check "no free space from df fails" jq -e '.ok == false and .summary == "df -k / gave no free space"' $health
check "and saves nothing" test -z "$(print $MAC_DISK_DIR/*(N))"
fresh 500
STUB_SNAPSHOTS=fail run --sample
check "a failing tmutil leaves snapshots out, with a note" \
  jq -e '.snapshots == null and .notes.snapshots == "tmutil listlocalsnapshots / failed"' $MAC_DISK_DIR/$today.json

# The default folder is in ~/.local/state.
fresh 500
unset MAC_DISK_DIR
run --sample
check "the default folder is ~/.local/state/mac-disk" test -s $HOME/.local/state/mac-disk/$today.json
rm -rf $HOME/.local/state/mac-disk

# The table: the last 7 of 9 samples, the 10 biggest folders and any of the 3 that grew most.
# ~/coding/.worktrees grows 10 GB a day; ~/coding/b1 to b9 stay put; ~/.claude/projects is small
# and grows; ~/.cache, smaller still, appears two days ago, so it grew from 0.
fresh 500
for i in {8..0}; do
  day $i
  jq -nc --arg date $REPLY --argjson i $i '
    {v: 1, date: $date, t: "\($date)T07:00:00-05:00", free_kb: ((590 + 10 * $i) * 1048576),
      snapshots: [7, 7, 6, 6, null, 5, 5, 5, 5][$i],
      sizes_kb: ({"~/coding/.worktrees": (110 - 10 * $i), "~/.claude/projects": ([3.5 - 0.5 * $i, 0] | max)}
        + ([range(1; 10) | {key: "~/coding/b\(.)", value: (100 + .)}] | from_entries)
        + (if $i <= 2 then {"~/.cache": 2} else {} end)
        | map_values(. * 1048576 | round)),
      notes: ((if $i == 6 then {"~/me": "timed out after 300 s"} else {} end)
        + (if $i == 0 then {"~/coding/slow": "timed out after 300 s"} else {} end))}' >$MAC_DISK_DIR/$REPLY.json
done
d=()
for i in {6..0}; do day $i; d+=(${REPLY[6,-1]}); done
day 6
want="GB                     ${(j:   :)d}  change
free on /                650     640     630     620     610     600     590     -60
all folders measured     996    1006    1017    1027    1040    1050    1061     +65
local snapshots            5       5       -       6       6       7       7
~/coding/.worktrees       50      60      70      80      90     100     110     +60
~/coding/b9              109     109     109     109     109     109     109       0
~/coding/b8              108     108     108     108     108     108     108       0
~/coding/b7              107     107     107     107     107     107     107       0
~/coding/b6              106     106     106     106     106     106     106       0
~/coding/b5              105     105     105     105     105     105     105       0
~/coding/b4              104     104     104     104     104     104     104       0
~/coding/b3              103     103     103     103     103     103     103       0
~/coding/b2              102     102     102     102     102     102     102       0
~/coding/b1              101     101     101     101     101     101     101       0
~/.claude/projects       0.5       1     1.5       2     2.5       3     3.5      +3
~/.cache                   -       -       -       -       2       2       2      +2

grew most since $REPLY: ~/coding/.worktrees +60 GB, ~/.claude/projects +3 GB, ~/.cache +2 GB
not measured in full on $today: ~/coding/slow (timed out after 300 s)"
run
check "mac-disk shows the last 7 samples and what grew most" test $rc -eq 0 -a "$(<$tmp/stdout)" = $want

fresh 500
run
check "with no samples it says how to take one" test $rc -eq 1 -a "$(<$tmp/stderr)" = \
  "mac-disk: no samples in $MAC_DISK_DIR yet (mac-disk --sample takes one)"
run --bogus
check "an unknown argument shows the usage" test $rc -eq 2 -a "$(<$tmp/stderr)" = "usage: mac-disk [--sample]"
run --sample extra
check "so does --sample with more" test $rc -eq 2

(( fails == 0 ))
