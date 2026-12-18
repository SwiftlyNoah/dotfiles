#!/bin/zsh
# Checks home/bin/hold: add, list, done, extend and check, the times --until takes, past due
# detection on an injected clock, the result it leaves in job health, and files that are not
# holds. Run: zsh home/bin/hold.test.zsh
# hold runs as its own zsh -f with HOLD_NOW as its clock and PATH set to a temp folder of links
# to the only tools it and job health run (jq, mktemp, mv, mkdir, chmod, rm), so it reaches
# nothing else. HOME, HOLDS_DIR and JOB_HEALTH_DIR are temp folders, and TZ is US Eastern
# written out as a rule, so no time zone files are needed.
emulate -L zsh
zmodload -F zsh/datetime b:strftime
script=${0:A:h}/hold
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
trap 'chmod -R u+w $tmp; rm -rf $tmp' EXIT
export HOME=$tmp/home HOLDS_DIR=$tmp/holds JOB_HEALTH_DIR=$tmp/health TZ=EST5EDT,M3.2.0,M11.1.0
mkdir -p $HOME $tmp/bin
for tool in jq mktemp mv mkdir chmod rm; ln -s ${commands[$tool]:?$tool is not installed} $tmp/bin/$tool
log=$HOME/Library/Logs/hold.log

integer fails=0 st now
pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2${out:+\n      out: $out}${err:+\n      err: $err}"; fi
}
at() { local e; strftime -r -s e '%Y-%m-%dT%H:%M' $1; REPLY=$e; } # local time to epoch seconds
hold() { # runs hold at $now; sets $st, $out and $err
  HOLD_NOW=$now PATH=$tmp/bin $zsh_bin -f $script "$@" >$tmp/out 2>$tmp/err
  st=$?
  out=$(<$tmp/out) err=$(<$tmp/err)
}
field() { jq -r $2 $HOLDS_DIR/$1.json 2>/dev/null; } # a hold's name, a jq filter
health() { jq -e --arg log $log $1 $JOB_HEALTH_DIR/hold.json >/dev/null 2>&1; } # a jq condition
files() { print -r -- $HOLDS_DIR/*(DN:t); } # every file in the ledger, dot files too
clear() { rm -rf $HOLDS_DIR $JOB_HEALTH_DIR; }
names() { REPLY=${(j: :)${${(f)out}%% *}}; } # the first word of each line of $out

at 2026-12-08T12:00; now=$REPLY

# An empty ledger.
hold list
check "list without holds says so" '(( st == 0 )) && [[ $out == "hold: no open holds" ]]'
hold check
check "check without holds passes" '(( st == 0 )) && [[ $out == "hold: no open holds" && -z $err ]]'
check "and job health says so" 'health ". == {v: 1, label: \"hold\", ok: true, ran_at: .ran_at, summary: \"no open holds\",
  failing_since: null, every_minutes: 1440, log: \$log}"'
check "list and check make no ledger folder" '[[ ! -e $HOLDS_DIR ]]'

# add: the file, its mode, and what it says.
hold add pause --until 3d --why 'steward paused for the move' --undo 'noah steward resume --now "x"'
check "add says when it ends" '(( st == 0 )) && [[ $out == "hold: pause until 2026-12-11 12:00 (in 3d)" && -z $err ]]'
want='{"v":1,"name":"pause","added":"2026-12-08T12:00:00-05:00","until":"2026-12-11T12:00:00-05:00","why":"steward paused for the move","undo":"noah steward resume --now \"x\""}'
check "the file holds the hold as one JSON line" '[[ $(<$HOLDS_DIR/pause.json) == $want ]]'
check "the file is 0600 in a 0700 folder" '[[ -n $HOLDS_DIR/pause.json(N.f600) && -n $HOLDS_DIR(N/f700) ]]'
check "no temp file is left" '[[ $(files) == pause.json ]]'
check "add refreshes job health" 'health ".ok and .summary == \"1 open, next due 2026-12-11 12:00 (pause)\""'
hold add plain --until 1w --why 'no undo'
check "a hold without an undo has undo null" '(( st == 0 )) && [[ $(field plain .undo) == null ]]'
hold add pause --until 1w --why again
check "a name already held is refused and kept" \
  '(( st == 1 )) && [[ $err == "hold: a hold named pause exists (hold extend pause, or hold done pause)" && $(<$HOLDS_DIR/pause.json) == $want ]]'
hold add flat --until 1d --why $'two\nlines\tand a tab'
check "control characters in why become spaces" '[[ $(field flat .why) == "two lines and a tab" ]]'
clear

# --until: durations from now, local dates (from their 00:00) and times, either side of daylight saving.
until_is() { # what, --until value, the until it should store
  local want=$3
  hold add t --until $2 --why x
  check $1 '(( st == 0 )) && [[ $(field t .until) == $want ]]'
  clear
}
until_is "90m is 90 minutes" 90m 2026-12-08T13:30:00-05:00
until_is "12h is 12 hours" 12h 2026-12-09T00:00:00-05:00
until_is "3d is 3 days" 3d 2026-12-11T12:00:00-05:00
until_is "2w is 2 weeks" 2w 2026-12-22T12:00:00-05:00
until_is "a date is its start" 2026-12-15 2026-12-15T00:00:00-05:00
until_is "a time" 2026-12-15T17:30 2026-12-15T17:30:00-05:00
until_is "a time with a space" '2026-12-15 17:30' 2026-12-15T17:30:00-05:00
until_is "a summer date has the summer offset" 2027-07-01 2027-07-01T00:00:00-04:00

refused() { # what, the error it should give, then hold's arguments
  local what=$1 want=$2
  shift 2
  hold "$@"
  check $what '(( st == 2 )) && [[ $err == "hold: $want"* && -z $out && -z $(files) ]]'
}
for when in 3x 0d 1y 1000000d soon 12/15 2026-12-15T5pm; do
  refused "--until $when is refused" "--until is 90m, 12h, 3d or 2w" add t --until $when --why x
done
refused "a date that is over is refused" "2026-12-01 has passed" add t --until 2026-12-01 --why x
refused "now is over" "2026-12-08T12:00 has passed" add t --until 2026-12-08T12:00 --why x
refused "February 30 is refused" "2026-02-30 is not a time on this Mac's clock" add t --until 2026-02-30 --why x
refused "month 13 is refused" "2026-13-01 is not a time" add t --until 2026-13-01 --why x
refused "a time daylight saving skips is refused" "2027-03-14T02:30 is not a time" add t --until 2027-03-14T02:30 --why x
refused "a duration past the year 9999 is refused" "999999w ends after the year 9999" add t --until 999999w --why x
refused "an undo of two lines is refused" "the undo command is one line" add t --until 1d --why x --undo $'a\nb'
for name in ../x .hidden 'a b' x/y ${(l:65::a:)}; do
  refused "the name '$name' is refused" "a hold's name is" add $name --until 1d --why x
done
refused "add needs --why" "usage:" add t --until 1d
refused "add needs a why that says something" "usage:" add t --until 1d --why '  '
refused "add needs --until" "usage:" add t --why x
refused "add takes no other option" "usage:" add t --until 1d --why x --for 2d
refused "an option needs its value" "usage:" add t --why x --until
refused "an option given twice is refused" "usage:" add t --until 1d --until 2d --why x
refused "check takes only --job" "usage:" check --now
refused "hold alone shows usage" "usage:"
refused "an unknown command shows usage" "usage:" pause
refused "list takes nothing more" "usage:" list x
refused "done takes a name" "usage:" done
HOLD_NOW=soon PATH=$tmp/bin $zsh_bin -f $script check >$tmp/out 2>$tmp/err
st=$? out=$(<$tmp/out) err=$(<$tmp/err)
check "a HOLD_NOW that isn't epoch seconds is refused" '(( st == 2 )) && [[ $err == "hold: HOLD_NOW is epoch seconds, not: soon" ]]'

# list: unreadable files first, then the holds by when they end (past due ones first), then by name.
hold add c --until 5d --why 'third' --undo 'touch '$tmp/undo-ran
hold add z --until 1d --why 'second, by name'
hold add a --until 1d --why 'first'
hold add b --until 3d --why 'next'
print -r -- 'not json' >$HOLDS_DIR/bad.json
now+=2*86400
hold list
names
check "list orders unreadable, past due, then by end" '(( st == 0 )) && [[ $REPLY == "NAME bad a z b c" ]]'
lines=("${(@f)out}")
check "list lines up its columns" '[[ $lines[1] == "NAME  DUE               STATE        WHY" ]]'
check "an unreadable file says where it is" '[[ $lines[2] == "bad   -                 unreadable   $HOLDS_DIR/bad.json is not a hold: fix it or remove it" ]]'
check "a past due hold says how long" '[[ $lines[3] == "a     2026-12-09 12:00  past due 1d  first" ]]'
check "an open hold says how long it has left" '[[ $lines[5] == "b     2026-12-11 12:00  in 1d        next" ]]'
check "a hold with an undo shows it" '[[ $lines[6] == "c     2026-12-13 12:00  in 3d        third (undo: touch $tmp/undo-ran)" ]]'

# check: past due from the moment until passes, on HOLD_NOW's clock.
rm $HOLDS_DIR/bad.json
at 2026-12-09T12:00; now=$(( REPLY - 1 ))
hold check
check "a second before until, nothing is past due" \
  '(( st == 0 )) && [[ $out == "hold: 4 open, next due 2026-12-09 12:00 (a)" ]] && health ".ok and .failing_since == null"'
now+=1
hold check
check "at until, the hold is past due and check exits 1" \
  '(( st == 1 )) && [[ $out == "hold: 2 holds past due: a (due 2026-12-09), z (due 2026-12-09)" && -z $err ]]'
check "job health fails with the same summary, a streak starting now" \
  'health ". == {v: 1, label: \"hold\", ok: false, ran_at: .ran_at, summary: \"2 holds past due: a (due 2026-12-09), z (due 2026-12-09)\",
    failing_since: .ran_at, every_minutes: 1440, log: \$log}"'
first=$(jq -r .failing_since $JOB_HEALTH_DIR/hold.json)
hold check --job
check "check --job, launchd's, says the same and exits 0" \
  '(( st == 0 )) && [[ $out == "hold: 2 holds past due: a (due 2026-12-09), z (due 2026-12-09)" && -z $err ]]'
check "and job health still fails, the streak going on" \
  'health ".ok == false and .failing_since == \"$first\" and .summary == \"2 holds past due: a (due 2026-12-09), z (due 2026-12-09)\""'
hold add d --until 2w --why 'added while others are late'
check "add still succeeds while another hold is past due" '(( st == 0 ))'
check "and job health still fails, the streak going on" \
  'health ".ok == false and .failing_since == \"$first\" and (.summary | startswith(\"2 holds past due\"))"'

# done: the hold leaves the ledger, with its undo shown and never run.
hold done a
check "done removes the hold" '(( st == 0 )) && [[ $out == "hold: a is done" && ! -e $HOLDS_DIR/a.json ]]'
hold check
check "one past due hold" '(( st == 1 )) && [[ $out == "hold: 1 hold past due: z (due 2026-12-09)" ]]'
hold done z
check "done of the last past due hold clears job health" 'health ".ok and .summary == \"3 open, next due 2026-12-11 12:00 (b)\""'
hold done c
want="hold: c is done
Its undo, if it hasn't run yet: touch $tmp/undo-ran"
check "done shows the undo, to run if it hasn't" '(( st == 0 )) && [[ $out == $want ]]'
check "no command ever ran an undo" '[[ ! -e $tmp/undo-ran ]]'
hold done c
check "done of a hold that isn't there" '(( st == 1 )) && [[ $err == "hold: no hold named c" ]]'

# extend: a new until, the rest kept as it was, a field hold doesn't know included.
jq -c '. + {note: "kept"}' $HOLDS_DIR/b.json >$tmp/b.json && mv $tmp/b.json $HOLDS_DIR/b.json
before=$(jq -c 'del(.until)' $HOLDS_DIR/b.json)
now+=3*86400 # b is past due
hold check
check "b is past due" '(( st == 1 )) && [[ $out == "hold: 1 hold past due: b (due 2026-12-11)" ]]'
hold extend b --until 1w
check "extend says the new end" '(( st == 0 )) && [[ $out == "hold: b extended to 2026-12-19 12:00 (in 7d)" ]]'
check "extend changes only until" \
  '[[ $(field b .until) == 2026-12-19T12:00:00-05:00 && $(jq -c "del(.until)" $HOLDS_DIR/b.json) == $before ]]'
check "the extended file is still 0600, with no temp file left" \
  '[[ -n $HOLDS_DIR/b.json(N.f600) && $(files) == "b.json d.json" ]]'
check "extend clears job health" 'health ".ok and .summary == \"2 open, next due 2026-12-19 12:00 (b)\""'
cp $HOLDS_DIR/b.json $tmp/b.json
hold extend b --until 2026-12-01
check "extend to a time that has passed is refused" '(( st == 2 )) && cmp -s $tmp/b.json $HOLDS_DIR/b.json'
hold extend b --until 1d --why other
check "extend takes only --until" '(( st == 2 )) && [[ $err == "hold: usage:"* ]]'
hold extend nope --until 1d
check "extend of a hold that isn't there" '(( st == 1 )) && [[ $err == "hold: no hold named nope" && ! -e $HOLDS_DIR/nope.json ]]'
clear

# Files that are not holds: each is unreadable, never dropped; dot files and other files are passed over.
mkdir -p $HOLDS_DIR
good='"added":"2026-12-01T09:00:00-05:00","until":"2026-12-30T00:00:00-05:00","why":"x","undo":null'
typeset -A bad=(
  array '[1]'
  empty ''
  no-added '{"v":1,"name":"no-added","until":"2026-12-30T00:00:00-05:00","why":"x","undo":null}'
  not-json 'not json'
  other-name '{"v":1,"name":"someone-else",'$good'}'
  undo-number '{"v":1,"name":"undo-number","added":"2026-12-01T09:00:00-05:00","until":"2026-12-30T00:00:00-05:00","why":"x","undo":3}'
  until-feb30 '{"v":1,"name":"until-feb30","added":"x","until":"2026-02-30T00:00:00-05:00","why":"x","undo":null}'
  until-no-offset '{"v":1,"name":"until-no-offset","added":"x","until":"2026-12-30T00:00:00","why":"x","undo":null}'
  until-text '{"v":1,"name":"until-text","added":"x","until":"soon","why":"x","undo":null}'
  v2 '{"v":2,"name":"v2",'$good'}'
  why-number '{"v":1,"name":"why-number","added":"x","until":"2026-12-30T00:00:00-05:00","why":3,"undo":null}'
  'with space' '{"v":1,"name":"with space",'$good'}'
)
for name text in "${(@kv)bad}"; print -r -- $text >"$HOLDS_DIR/$name.json"
# Read with its own offset: 05:00 UTC is midnight in New York, so this one is due on the 10th.
print -r -- '{"v":1,"name":"utc","added":"2026-12-01T14:00:00Z","until":"2026-12-10T05:00:00+00:00","why":"in UTC","undo":null}' >$HOLDS_DIR/utc.json
print -r -- '{"v":1,"name":"fine",'$good'}' >$HOLDS_DIR/fine.json
print -r -- 'half written' >$HOLDS_DIR/.fine.json.Ab12Cd
print -r -- 'notes' >$HOLDS_DIR/notes.txt
at 2026-12-10T00:00; now=$(( REPLY - 1 ))
hold list
names
check "list shows every unreadable file, then the holds" \
  '(( st == 0 )) && [[ $REPLY == "NAME array empty no-added not-json other-name undo-number until-feb30 until-no-offset until-text v2 why-number with utc fine" ]]'
hold check
check "an unreadable file fails check" \
  '(( st == 1 )) && [[ $out == "hold: 12 unreadable: array.json, empty.json, no-added.json, not-json.json, other-name.json, undo-number.json, until-feb30.json, until-no-offset.json, until-text.json, v2.json, why-number.json, with space.json" ]]'
check "and job health, its summary cut to 199 characters" 'health ".ok == false and (.summary | length) == 199 and (.summary | startswith(\"12 unreadable: array.json\"))"'
now+=1
hold check
check "a hold written in another offset is due at the same instant" \
  '(( st == 1 )) && [[ $out == "hold: 1 hold past due: utc (due 2026-12-10); 12 unreadable: "* ]]'
hold extend not-json --until 1d
check "extend refuses an unreadable file" \
  '(( st == 1 )) && [[ $err == "hold: $HOLDS_DIR/not-json.json is not a hold I can read: fix it, or hold done not-json and add it again" ]]'
hold done not-json
check "done removes an unreadable file" '(( st == 0 )) && [[ $out == "hold: not-json is done" && ! -e $HOLDS_DIR/not-json.json ]]'
clear

# A ledger that is not a folder: hold itself fails, so even check --job exits 1, and job health says why.
print -r -- 'not a folder' >$tmp/plain
HOLDS_DIR=$tmp/plain hold check --job
check "a ledger that is a file fails check --job" \
  '(( st == 1 )) && [[ -z $out && $err == "hold: could not read the folder $tmp/plain" ]]'
check "and job health" 'health ".ok == false and .summary == \"could not read the folder $tmp/plain\""'
HOLDS_DIR=$tmp/plain hold list
check "and list" '(( st == 1 )) && [[ $err == "hold: could not read the folder $tmp/plain" ]]'
clear

# A ledger folder it can't make: nothing is written, and it says so.
if (( EUID )); then
  mkdir -p $tmp/locked && chmod 500 $tmp/locked
  HOLDS_DIR=$tmp/locked/holds hold add t --until 1d --why x
  check "a folder it can't make fails the add" \
    '(( st == 1 )) && [[ $err == *"hold: could not write in $tmp/locked/holds" && ! -e $tmp/locked/holds ]]'
  check "and leaves job health as it was" '[[ ! -e $JOB_HEALTH_DIR/hold.json ]]'
fi

(( fails == 0 ))
