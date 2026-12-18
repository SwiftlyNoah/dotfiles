#!/bin/zsh
# Checks mac-slop against a made-up home folder with slop of every class planted in it: what the
# report finds and says, and that --fix acts on the safe tier only and never on an exclusion.
# Run: zsh home/bin/mac-slop.test.zsh
# mac-slop runs as its own zsh -f under env -i, with PATH (MAC_SLOP_PATH) set to a temp bin
# folder holding links to the plain tools it reads with (git, find, du, jq, plutil...) and stubs
# for every tool that reads or changes the live system (launchctl, lsof, ps, xcrun, uv, npm, pod,
# swift, brew, once), so no folder holding a real one is on its PATH and a broken stub fails
# instead of reaching it. HOME, job health, the reports and the state folder are all in a temp
# folder. MAC_SLOP_NOW puts its clock 100 days ahead, so whatever this test makes now is 100
# days old to it, and "recent" files are dated a day before that clock. Some planted names and
# values are code to zsh's arithmetic: a folder's name prints a pwned mark on stderr, and each
# value (pwn) makes its own $tmp/pwned-<mark> file, if mac-slop ever runs it. Copies of the bin
# folder without lsof, plutil or jq check that --fix then touches no file or folder.
emulate -L zsh
setopt extended_glob
zmodload zsh/datetime
script=${0:A:h}/mac-slop
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
tmp=${tmp:A}
trap 'chmod -R u+w $tmp 2>/dev/null; rm -rf $tmp' EXIT
integer fails=0 st day=86400
integer T=$(( EPOCHSECONDS + 100 * day )) # mac-slop's clock
H=$tmp/home
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com \
  GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
plutil=${commands[plutil]:-/usr/bin/plutil}
[[ -x $plutil ]] || plutil=

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2"; fi
}
said() { # what, fixed text the last run printed
  if [[ $(<$tmp/out) == *"$2"* ]]; then pass $1; else fail $1 "no \"$2\" in:\n$(<$tmp/out)\n$(<$tmp/err)"; fi
}
not_said() {
  if [[ $(<$tmp/out) != *"$2"* ]]; then pass $1; else fail $1 "\"$2\" in: $(grep -F -- "$2" $tmp/out)"; fi
}
said_as() { # what, tier (fix or noah), fixed text: the finding's line starts with its tier
  local -a lines=(${(M)${(f)"$(<$tmp/out)"}:#*"$3"*})
  if [[ $lines[1] == $2\ * ]]; then pass $1; else fail $1 "no $2 line with \"$3\" in:\n$(<$tmp/out)"; fi
}
have_branch() { # branch, repos...: each still has it
  local b=$1 r
  shift
  for r; git -C $r show-ref -q --verify refs/heads/$b || return 1
}
dirs_exist() { local d; for d; [[ -d $d ]] || return 1; }
called() { [[ -r $tmp/calls && $(<$tmp/calls) == *"$1"* ]]; } # a stub was run with these arguments
# The size in MB the last run printed before this fixed text, in $mb (0 if none). The disk may
# give a file more blocks than it holds, more so under load, so tests check a size's range.
mb_of() {
  local -a lines=(${(M)${(f)"$(<$tmp/out)"}:#* MB  "$1"*})
  mb=0
  [[ ${lines[1]:-} == (#b)[a-z]##\ ##([0-9]##.[0-9])\ MB\ \ * ]] && mb=$match[1]
}
recent() { touch -t $(strftime '%Y%m%d%H%M.%S' $(( T - day ))) $@; } # a day old to mac-slop
fill() { # file, KB: real blocks, so du counts them
  mkdir -p ${1:h} && head -c $(( $2 * 1024 )) /dev/zero >$1
}
commit() { # repo, file, [epoch]: commits a change to file, dated then (now, so 100 days old, by default)
  local when="@${3:-$EPOCHSECONDS} +0000"
  print -r -- "$RANDOM" >>$1/$2
  git -C $1 add -A && GIT_AUTHOR_DATE=$when GIT_COMMITTER_DATE=$when git -C $1 commit -q -m "change $2"
}
new_repo() { # folder
  git init -q -b main $1 && commit $1 README
}
# A value that, evaluated in zsh's arithmetic, runs a command making $tmp/pwned-<mark>: an
# element of an array every zsh has, with no space, so splitting a list of them keeps it whole.
pwn() { print -rn -- 'path[$(:>'$tmp/pwned-$1')]'; } # mark

slop() { # runs mac-slop with arguments (on PATH $SLOP_BIN, $tmp/bin by default); sets $st; SLOP_NOW, if set, is its clock
  env -i HOME=$H MAC_SLOP_PATH=${SLOP_BIN:-$tmp/bin} MAC_SLOP_NOW=${SLOP_NOW:-$T} MAC_SLOP_CAP_MB=1 \
    MAC_SLOP_CODE_ROOTS=$H/coding:$H/dev MAC_SLOP_DOTFILES=$H/.dotfiles MAC_SLOP_STATE=$tmp/state \
    MAC_SLOP_HM_AGENTS=$tmp/hm MAC_SLOP_UV_SYSTEM=$tmp/etc/uv/uv.toml MAC_SLOP_POOL_PRUNE=$tmp/stubs/prune-check-cache JOB_HEALTH_DIR=$tmp/health \
    ${MAC_SLOP_REPORTS:+MAC_SLOP_REPORTS=$MAC_SLOP_REPORTS} ${TZ:+TZ=$TZ} ${UV_LINK_MODE:+UV_LINK_MODE=$UV_LINK_MODE} \
    STUB_CALLS=$tmp/calls STUB_DIR=$tmp/stubs \
    $zsh_bin -f $script "$@" >$tmp/out 2>$tmp/err
  st=$?
}

# The bin folder: real tools mac-slop only reads with, and stubs. Each stub records its
# arguments; launchctl, lsof and ps answer from files in $tmp/stubs. lsof answers from open, or
# from open.later once it has run (lsof.ran) when that file exists, so a test can open a file
# between the checks and --fix. The claude-pool-check prune runs fix.hook when there is one,
# so a test can change a path in the middle of --fix.
mkdir -p $tmp/bin $tmp/stubs $H
for tool in git du find jq awk sed sort grep ls mkdir mv rm touch mktemp chmod; do
  ln -s ${commands[$tool]:?$tool is not on PATH} $tmp/bin/$tool
done
stub() { # name (in $tmp/bin) or path, zsh body run after recording "name args"
  local file=$1
  [[ $file == */* ]] || file=$tmp/bin/$1
  print -rl -- "#!$zsh_bin -f" 'print -r -- "${0:t} $*" >>$STUB_CALLS' $2 >$file
  chmod +x $file
}
bin_without() { # folder, tools...: a copy of $tmp/bin without those tools
  local dir=$1 f
  shift
  mkdir -p $dir
  for f in $tmp/bin/*; (( ${@[(Ie)${f:t}]} )) || cp -P $f $dir/
}
# Without plutil, a stand-in that reads no plist (the test then plants none), so mac-slop still
# knows what launch agents name: none.
if [[ -n $plutil ]]; then ln -s $plutil $tmp/bin/plutil; else stub plutil 'exit 1'; fi
stub launchctl 'case $1 in
  list) print "PID\tStatus\tLabel"; while read -r l; do print -- "-\t0\t$l"; done <$STUB_DIR/loaded ;;
  print) [[ -r $STUB_DIR/print.${2:t} ]] && { print -r -- "$(<$STUB_DIR/print.${2:t})"; exit 0; }; exit 113 ;;
  *) exit 1 ;;
esac'
stub lsof 'f=$STUB_DIR/open
[[ -e $STUB_DIR/lsof.ran && -e $STUB_DIR/open.later ]] && f=$STUB_DIR/open.later
: >>$STUB_DIR/lsof.ran
while read -r l; do print -r -- "n$l"; done <$f'
stub ps 'while read -r l; do print -r -- $l; done <$STUB_DIR/ps'
stub xcrun '[[ $* == "simctl list devices unavailable -j" ]] &&
  print "{\"devices\": {\"com.apple.CoreSimulator.SimRuntime.iOS-17-0\": [{\"udid\": \"0A0A0A0A-0000-4000-8000-000000000001\", \"name\": \"Old\"}]}}"
exit 0'
stub uv 'exit 0'
stub npm '[[ $1 == ls ]] && print "{\"dependencies\": {\"eas-cli\": {}, \"left-pad\": {}}}"
exit 0'
stub pod '[[ -e $STUB_DIR/pod.fails ]] && exit 1; exit 0' # its clean fails while pod.fails is there
stub swift 'exit 0'
stub brew 'case $1 in
  leaves) print -l gh cameroncooke/axe/axe stray-formula ;;
  list) print -l wezterm stray-cask ;;
esac
exit 0'
stub once 'exit 0'
print -rl -- "#!$zsh_bin -f" 'print -r -- "prune-check-cache $*" >>$STUB_CALLS' \
  '[[ -x $STUB_DIR/fix.hook ]] && $STUB_DIR/fix.hook' 'exit 0' >$tmp/stubs/prune-check-cache
chmod +x $tmp/stubs/prune-check-cache
: >$tmp/stubs/open >$tmp/stubs/ps >$tmp/stubs/loaded >$tmp/stubs/pod.fails

# The dotfiles: what is declared.
D=$H/.dotfiles
mkdir -p $D/home/bin
print -rl -- '  homebrew = {' '    brews = [' '      "gh" # GitHub CLI' '      # a comment' '      "cameroncooke/axe/axe"' \
  '    ]' '    ++ lib.optionals xcode [' '      "meta/fb/idb-companion"' '    ];' '    casks = [' '      "wezterm"' '    ];' '  };' \
  >$D/configuration.nix
print -r -- 'readonly -a NPM_GLOBALS=(eas-cli firebase-tools vercel)' >$D/home/bin/mac-update
print -rl -- com.noahbrauner.past com.noahbrauner.future com.noahbrauner.crashy '"Known"' >$D/jobs.txt
new_repo $D

# Launch agents.
A=$H/Library/LaunchAgents
mkdir -p $A $tmp/hm $H/stray $H/dev/tools
agent() { # label, json without the label
  print -r -- "{\"Label\": \"$1\", $2}" >$A/$1.plist && $plutil -convert xml1 $A/$1.plist
}
today=$(strftime '%m%d' $T)
if [[ -n $plutil ]]; then
  agent com.noahbrauner.past '"ProgramArguments": ["/bin/sh", "-c", "true"], "StartCalendarInterval": {"Month": 1, "Day": 1}'
  agent com.noahbrauner.future '"ProgramArguments": ["/bin/sh", "-c", "true"], "StartCalendarInterval": [{"Month": 12, "Day": 31}]'
  agent com.noahbrauner.gone "\"ProgramArguments\": [\"/bin/zsh\", \"$H/nowhere/run.sh\"], \"WorkingDirectory\": \"$H/nowhere\""
  print -r -- '#!/bin/sh' >$H/stray/tool && chmod +x $H/stray/tool
  agent com.example.stray "\"Program\": \"$H/stray/tool\""
  new_repo $H/dev/tools
  print -r -- 'true' >$H/dev/tools/run.sh && git -C $H/dev/tools add run.sh && git -C $H/dev/tools commit -q -m run
  agent com.example.tracked "\"ProgramArguments\": [\"/bin/sh\", \"$H/dev/tools/run.sh\"]"
  agent org.nix-community.home.old '"ProgramArguments": ["/bin/sh"]'
  # A current job whose log mac-tidy rotates (home/lib/log-rotate.zsh), yet it is over 50 MB.
  agent org.nix-community.home.current "\"ProgramArguments\": [\"/bin/sh\"], \"StandardOutPath\": \"$H/Library/Logs/job.log\""
  cp $A/org.nix-community.home.current.plist $tmp/hm/
  # once's jobs: one a day past its window, one still ahead (next year to launchd's Month and Day).
  agent com.noahbrauner.once.expired '"ProgramArguments": ["/bin/sh"], "StartCalendarInterval": {"Month": 1, "Day": 1}'
  agent com.noahbrauner.once.ahead '"ProgramArguments": ["/bin/sh"], "StartCalendarInterval": {"Month": 1, "Day": 1}'
  mkdir -p $H/.local/state/once
  print -l "epoch=$(( T - 2 * day ))" window=1800 >$H/.local/state/once/expired.job
  print -l "epoch=$(( T + 300 * day ))" window=1800 >$H/.local/state/once/ahead.job
  # Values that are code to zsh's arithmetic, each making its own mark if it ever runs (pwn): a
  # Month in a plist, a window in once's record, and (below) runs in launchctl's answer.
  agent com.noahbrauner.oddmonth '"ProgramArguments": ["/bin/sh"], "StartCalendarInterval": {"Month": "'"$(pwn month)"'", "Day": 1}'
  agent com.noahbrauner.once.oddwindow '"ProgramArguments": ["/bin/sh"], "StartCalendarInterval": {"Month": 1, "Day": 1}'
  print -l "epoch=$(( T + 300 * day ))" window="$(pwn window)" >$H/.local/state/once/oddwindow.job
  agent com.noahbrauner.crashy '"ProgramArguments": ["/bin/sh"], "KeepAlive": true'
  print -r -- '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>' >$A/com.google.placeholder.plist
  # A plist with a date and data, which have no JSON form, naming a tree as its working folder.
  print -rl -- '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' \
    '<key>Label</key><string>com.example.dated</string>' '<key>ProgramArguments</key><array><string>/bin/sh</string></array>' \
    "<key>WorkingDirectory</key><string>$H/dev/datedjs</string>" '<key>Made</key><date>2026-01-01T00:00:00Z</date>' \
    '<key>Blob</key><data>AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA</data>' \
    '</dict></plist>' >$A/com.example.dated.plist
  $plutil -convert binary1 $A/com.example.dated.plist
  # A plist that doesn't parse, and one that parses (as a string) but holds no dictionary.
  print -r -- '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>x</key></dict>' >$A/com.example.broken.plist
  print -r -- 'garbage' >$A/com.example.string.plist
fi
fill $H/dev/datedjs/node_modules/pkg/index.js 1100
print -l com.apple.something local.tmpjob com.noahbrauner.crashy com.vendor.helper com.noahbrauner.oddruns >$tmp/stubs/loaded
print -l "gui/501/com.noahbrauner.oddruns = {" $'\t'"path = $tmp/elsewhere/odd.plist" $'\t'"runs = $(pwn runs)" \
  $'\t''last exit code = 1' $'\t''properties = keepalive' "}" >$tmp/stubs/print.com.noahbrauner.oddruns
print -l "gui/501/local.tmpjob = {" "	path = $tmp/elsewhere/job.plist" "	program = /bin/sh" "	runs = 1" "}" >$tmp/stubs/print.local.tmpjob
print -l "gui/501/com.noahbrauner.crashy = {" "	path = $A/com.noahbrauner.crashy.plist" "	program = /bin/sh" "	runs = 57" \
  "	last exit code = 1" "	properties = keepalive | runatload | inferred program" "}" >$tmp/stubs/print.com.noahbrauner.crashy
print -l "gui/501/com.vendor.helper = {" "	path = (submitted by smd.574)" "	program = /bin/sh" "}" >$tmp/stubs/print.com.vendor.helper

# Logs.
L=$H/Library/Logs
mkdir -p $L/old $H/.local/state/studio-migrate $tmp/state
dd if=/dev/zero of=$L/big.log bs=1048576 count=0 seek=60 2>/dev/null
dd if=/dev/zero of=$L/growing.log bs=1048576 count=0 seek=20 2>/dev/null
dd if=/dev/zero of=$L/job.log bs=1048576 count=0 seek=60 2>/dev/null
# CoreSimulatorService's logs: it rotates them itself, so they stay out of the report until idle.
mkdir -p $L/CoreSimulator
dd if=/dev/zero of=$L/CoreSimulator/CoreSimulator.prev.log bs=1048576 count=0 seek=65 2>/dev/null
dd if=/dev/zero of=$L/CoreSimulator/CoreSimulator.log bs=1048576 count=0 seek=20 2>/dev/null
recent $L/CoreSimulator/CoreSimulator{,.prev}.log
# The last run's sizes, with two lines a log path holding a newline could have written there.
print -rl -- "$L/growing.log"$'\t'1024$'\t'$(( T - day )) "$L/CoreSimulator/CoreSimulator.log"$'\t'1024$'\t'$(( T - day )) \
  "$L/fresh.log"$'\t'"$(pwn kb)"$'\t'1 \
  "$L/big.log"$'\t'1$'\t'"$(pwn at)" >$tmp/state/log-sizes.tsv
# An earlier run's age marks, from long ago: each run dates them again from its own clock.
mkdir -p $tmp/state/.refs && touch -t 200101010000 $tmp/state/.refs/{14,30,60}
print old >$L/old/a.log; print old >$L/old/b.log
print fresh >$L/fresh.log
print migrated >$H/.local/state/studio-migrate/run.log
# One gcloud command's log (gcloud deletes its own after 30 days).
G=$H/.config/gcloud/logs/2020.01.01/00.00.00.000000.log
mkdir -p ${G:h} && dd if=/dev/zero of=$G bs=1048576 count=0 seek=60 2>/dev/null
recent $L/big.log $L/growing.log $L/job.log $L/fresh.log $H/.local/state/studio-migrate/run.log $G

# Git. proj has a remote; its worktrees cover each case.
git init -q --bare -b main $tmp/remote.git
git clone -q $tmp/remote.git $H/dev/proj 2>/dev/null
P=$H/dev/proj
commit $P README
print -l node_modules .env >$P/.gitignore && git -C $P add .gitignore && git -C $P commit -q -m ignore
git -C $P push -q origin main && git -C $P remote set-head origin main
merged() { # branch, [epoch]: a branch whose commit main then took
  git -C $P switch -q -c $1 main && commit $P $1.txt ${2:-} && git -C $P switch -q main && git -C $P merge -q --ff-only $1
}
merged old-merged
merged recent-merged $(( T - day ))
for b in done dirtyb envb swarmb openb goneb; merged $b
git -C $P switch -q -c unmerged-old main && commit $P unmerged.txt && git -C $P switch -q main
# A branch made a day ago (to mac-slop) at an old commit: its reflog says it is fresh.
GIT_COMMITTER_DATE="@$(( T - day )) +0000" git -C $P branch fresh-name old-merged
git -C $P push -q origin main
git -C $P worktree add -q $H/dev/wt-done done
mkdir -p $H/dev/wt-done/node_modules/pkg && print x >$H/dev/wt-done/node_modules/pkg/index.js && print x >$H/dev/wt-done/.DS_Store
git -C $P worktree add -q $H/dev/wt-dirty dirtyb && print notes >$H/dev/wt-dirty/notes.txt
git -C $P worktree add -q $H/dev/wt-env envb && print 'KEY=synthetic' >$H/dev/wt-env/.env
git -C $P worktree add -q $H/coding/.worktrees/proj-x swarmb
git -C $P worktree add -q $H/dev/wt-open openb
git -C $P worktree add -q $H/dev/wt-gone goneb && rm -rf $H/dev/wt-gone
print change >>$P/README && GIT_COMMITTER_DATE="@$EPOCHSECONDS +0000" git -C $P stash -q
# Old projects with no remote and uncommitted work.
for r in one two; { new_repo $H/dev/old/$r && print edit >>$H/dev/old/$r/README; }
# Repos --fix leaves alone, each with a merged branch idle for 100 days. A course folder holds
# a repo with another nested in it.
for r in $H/coding/appier $H/coding/noah-os $H/me/mod $H/coding/courses/cs50{,/check50-problems}; do
  new_repo $r && git -C $r branch keep-me
done

# Dependencies.
fill $H/dev/oldjs/node_modules/pkg/index.js 1100
fill $H/dev/oldjs/ios/Pods/lib.a 1100
# Finder rewrote a .DS_Store in the idle tree yesterday, which dates its folder too.
: >$H/dev/oldjs/ios/.DS_Store && recent $H/dev/oldjs/ios/.DS_Store $H/dev/oldjs/ios
fill $H/dev/oldpy/.venv/lib/site.py 1100
fill $H/dev/activejs/node_modules/pkg/index.js 1100 && print app >$H/dev/activejs/app.js && recent $H/dev/activejs/app.js
fill $H/dev/openjs/node_modules/pkg/index.js 1100
fill $H/dev/tools/node_modules/pkg/index.js 1100
fill $H/coding/appier/node_modules/pkg/index.js 1100
fill $H/coding/courses/cs1200/node_modules/pkg/index.js 1100
fill $H/coding/.swarm/missions/m/node_modules/pkg/index.js 1100
fill $H/coding/.swarm-appier/missions/m/node_modules/pkg/index.js 1100
fill $H/medical/x/node_modules/pkg/index.js 1100
# A tree whose name is a command to zsh, were it ever expanded twice.
evil_tree=$H/dev/'x $(print -u2 pw${:-}ned-tree)'
fill $evil_tree/node_modules/pkg/index.js 1100

# Caches (every cap is 1 MB here).
fill $H/.cache/uv/archive-v0/mod.so 2048 && : >$H/.cache/uv/.lock
# A script's environment: its package is a clone of the archive's, its __pycache__ Python's own.
fill $H/.cache/uv/environments-v2/validate-0123/lib/pkg/mod.so 2048
fill $H/.cache/uv/environments-v2/validate-0123/lib/pkg/__pycache__/mod.pyc 512
fill $H/.npm/_cacache/content 2048
fill $H/.cache/puppeteer/chrome 2048
fill $H/.cache/huggingface/model 2048
fill $H/Library/Caches/CocoaPods/pods 2048
fill $H/Library/Caches/org.swift.swiftpm/small 100
fill $H/Library/Caches/Homebrew/downloads 2048
fill $H/.cache/claude-pool-check/pool-0123456789/build 2048

# Claude Code.
J=$H/.claude/jobs
iso() { (export TZ=UTC; strftime '%Y-%m-%dT%H:%M:%S.123Z' $1); }
job() { # id, state, age in days
  mkdir -p $J/$1/tmp && fill $J/$1/tmp/out.png 20
  print -r -- "{\"state\": \"$2\", \"updatedAt\": \"$(iso $(( T - $3 * day )))\"}" >$J/$1/state.json
}
job aaaa1111 done 40
job bbbb2222 blocked 40
job cccc3333 done 5
# A finished job whose temp is a link to a folder that isn't the job's.
mkdir -p $J/gggg7777 && fill $H/precious2/keep.bin 20 && ln -s $H/precious2 $J/gggg7777/tmp
print -r -- "{\"state\": \"done\", \"updatedAt\": \"$(iso $(( T - 40 * day )))\"}" >$J/gggg7777/state.json
V=$H/.local/share/claude/versions
mkdir -p $V $H/.local/bin
for v in 2.1.8 2.1.9 2.1.10 2.1.11 2.1.100 2.1.101; fill $V/$v 50
ln -s $V/2.1.8 $H/.local/bin/claude
# Claude Code's own app bundle runs a version through a hard link.
mkdir -p $H/.local/share/claude/ClaudeCode.app/Contents/MacOS && ln $V/2.1.11 $H/.local/share/claude/ClaudeCode.app/Contents/MacOS/claude

# Xcode.
fill $H/Library/Developer/Xcode/DerivedData/Old-abc/Build/x 100
fill $H/Library/Developer/Xcode/DerivedData/New-def/Build/x 100 && recent $H/Library/Developer/Xcode/DerivedData/New-def/Build/x
fill $H/Library/Developer/CoreSimulator/Devices/0A0A0A0A-0000-4000-8000-000000000001/data 100

# Trash, Downloads and apps.
fill $H/.Trash/old-thing 100
fill $H/Downloads/old.zip 100
fill $H/Downloads/new.zip 100 && recent $H/Downloads/new.zip
mkdir -p $H/Applications/{Stray,Known,A\&B,Claude\ Code\ URL\ Handler}.app/Contents

# Earlier reports: the newest four stay. Another folder there is left alone.
R="$H/Documents/Claude/Mac"
for d in 01 02 03 04 05; mkdir -p "$R/2020-01-$d 0900 Mac slop report"
mkdir -p "$R/notes"

# What processes have open.
print -l $H/dev/wt-open/README $H/dev/openjs/node_modules/pkg $V/2.1.10 $H/.cache/uv/.lock >$tmp/stubs/open

# --- The report ---
before=$(cd $H && find . -path ./Documents -prune -o -print | LC_ALL=C sort)
slop
check "the report run exits 0" '(( st == 0 ))'
[[ -s $tmp/err ]] && fail "the report run prints no errors" "$(<$tmp/err)" || pass "the report run prints no errors"
after=$(cd $H && find . -path ./Documents -prune -o -print | LC_ALL=C sort)
check "the report changes nothing in the home folder" '[[ $before == $after ]]'
check "the report runs no cleaning tool" '! called "cache" && ! called reap && ! called "simctl delete" && ! called cleanup && ! called prune-check-cache'
check "a folder named like a command is never run as code" '[[ $(<$tmp/err) != *pwned-tree* ]]'
for mark what in kb "a size in log-sizes.tsv" at "a time in log-sizes.tsv"; do
  check "$what is never run as code" "[[ ! -e \$tmp/pwned-$mark ]]"
done

if [[ -n $plutil ]]; then
  [[ $today != 0101 ]] && said "a plist pinned to a past month and day" "com.noahbrauner.past is pinned to 1/1 (month/day), which has passed"
  not_said "a plist pinned to a day still ahead this year" "com.noahbrauner.future is pinned"
  said "a plist whose program and folder are gone" "com.noahbrauner.gone can't run: $H/nowhere/run.sh, $H/nowhere is gone"
  said "a plist no repo declares" "com.example.stray: no repo declares it"
  not_said "a plist whose program a repo tracks is declared" "com.example.tracked"
  said "a home-manager job no longer in the generation" "org.nix-community.home.old: no repo declares it"
  not_said "a home-manager job in the generation" "org.nix-community.home.current"
  said_as "an expired once job goes to once reap" fix "1 expired one-time job from home/bin/once: com.noahbrauner.once.expired  "
  not_said "a once job still ahead is not reported" "once.ahead"
  said "a crash looping job" "com.noahbrauner.crashy is crash looping: 57 starts since it loaded, last exit 1"
  said "a job loaded from outside LaunchAgents" "local.tmpjob is loaded from $tmp/elsewhere/job.plist, which no repo declares (that plist is gone)"
  not_said "an app's own helper" "com.vendor.helper"
  not_said "an empty placeholder plist" "placeholder"
  for mark what in month "a plist's Month" window "a window in once's record" runs "runs in launchctl's answer"; do
    check "$what is never run as code" "[[ ! -e \$tmp/pwned-$mark ]]"
  done
  not_said "a Month that isn't a number is no date that has passed" "oddmonth is pinned"
  not_said "a once job with a window that isn't a number, still ahead, is not reported" "once.oddwindow"
  not_said "runs that isn't a number is no crash loop" "oddruns is crash looping"
  said "a job log mac-tidy rotates, yet over 50 MB" "A job log over 50 MB, though mac-tidy rotates it  $L/job.log"
  not_said "a job log is not reported as any other log" "A log over 50 MB  $L/job.log"
  said "a plist holding a date and data is read: the tree it names stays" "but a launch agent names it  $H/dev/datedjs/node_modules"
  not_said "a plist holding a date and data is not called unreadable" "can't read  $A/com.example.dated.plist"
  said "a plist that doesn't parse" "A plist launchd can't read  $A/com.example.broken.plist"
  said "a plist that holds no dictionary" "A plist launchd can't read  $A/com.example.string.plist"
else
  print -- "skip  launch agents: plutil is not on this Mac"
fi

said "a log over 50 MB" "A log over 50 MB  $L/big.log"
said "a log growing fast" "A log growing 19 MB a day  $L/growing.log"
said "logs untouched for 60 days" "2 logs untouched for 60 days  $L/old"
not_said "CoreSimulatorService's logs, which it rotates itself, are not reported" "$L/CoreSimulator"
not_said "a fresh small log" "fresh.log"
said "studio-migrate's leftovers" "studio-migrate's leftover state and logs  $H/.local/state/studio-migrate"
said "a gcloud command's log over 50 MB, with what gcloud does with it" "A gcloud command's log over 50 MB  $G"
not_said "a gcloud command's log is not reported as any other log" "A log over 50 MB  $G"

said_as "a clean merged worktree idle 14 days goes to --fix" fix "Worktree of done, merged into origin/main and idle 14 days  $H/dev/wt-done"
said "a merged worktree with uncommitted changes stays" "Worktree of dirtyb, merged into origin/main and idle 14 days, but it has uncommitted changes"
said "a merged worktree holding an ignored .env stays" "Worktree of envb, merged into origin/main and idle 14 days, but it holds ignored files (.env)"
said "a worktree in ~/coding/.worktrees stays" "Worktree of swarmb, merged into origin/main and idle 14 days, but it is in an excluded area"
said "a worktree a process has open stays" "Worktree of openb, merged into origin/main and idle 14 days, but a process has it open"
said "a worktree whose folder is gone" "A worktree whose folder is gone (goneb)  $H/dev/wt-gone"
said_as "merged local branches idle 14 days go to --fix" fix "1 local branch merged into origin/main, idle 14 days: old-merged  $P"
not_said "a recently merged branch stays out of the report" "recent-merged"
not_said "an unmerged branch stays out of the report" "unmerged-old"
not_said "a branch made recently at an old commit stays out of the report" "fresh-name"
said "an old stash" "1 stash older than 30 days  $P"
said "repos with no remote, by folder" "2 repos with no remote: one, two  $H/dev/old"
said "uncommitted work untouched 14 days, by folder" "2 repos with uncommitted changes untouched for 14 days: one, two  $H/dev/old"
said "~/me's repos are checked for a remote" "A repo with no remote  $H/me/mod"
said_as "Appier's merged branches are report only" noah "1 local branch merged into main, idle 14 days: keep-me  $H/coding/appier"
said_as "a live checkout's merged branches are report only" noah "1 local branch merged into main, idle 14 days: keep-me  $H/coding/noah-os"
not_said "~/me's branches are not looked at" "keep-me  $H/me/mod"
said_as "a course repo's merged branches are report only" noah "1 local branch merged into main, idle 14 days: keep-me  $H/coding/courses/cs50"
said_as "a nested course repo's merged branches are report only" noah \
  "1 local branch merged into main, idle 14 days: keep-me  $H/coding/courses/cs50/check50-problems"

said_as "node_modules in an idle tree goes to --fix" fix "node_modules in a tree idle for 60 days  $H/dev/oldjs/node_modules"
mb_of "deps    node_modules in a tree idle for 60 days  $H/dev/oldjs/node_modules"
check "a finding has its size (1100 KB)" '(( mb >= 1.1 && mb < 2 ))'
said "Pods in an idle tree, where Finder only wrote a .DS_Store" "Pods in a tree idle for 60 days  $H/dev/oldjs/ios/Pods"
said "a virtual environment in an idle tree" "A Python environment in a tree idle for 60 days  $H/dev/oldpy/.venv"
not_said "node_modules in an active tree" "activejs"
said "node_modules a process has open stays" "node_modules in a tree idle for 60 days, but a process has it open  $H/dev/openjs/node_modules"
said "node_modules in a tree a launch agent names stays" "but a launch agent names it  $H/dev/tools/node_modules"
said "Appier's node_modules stays" "but it is in an excluded area  $H/coding/appier/node_modules"
said "a course's node_modules stays" "but it is in an excluded area  $H/coding/courses/cs1200/node_modules"
said "~/coding/.swarm's node_modules stays" "but it is in an excluded area  $H/coding/.swarm/missions/m/node_modules"
said "~/coding/.swarm-appier's node_modules stays" "but it is in an excluded area  $H/coding/.swarm-appier/missions/m/node_modules"
said_as "node_modules in a tree named like a command is still found" fix "node_modules in a tree idle for 60 days  $evil_tree/node_modules"
not_said "~/medical is never looked at" "medical"

said_as "uv's cache over its cap" fix "uv's cache is over its 1.0 MB cap  $H/.cache/uv"
# Its archive (2 MB) and an environment's __pycache__ (0.5 MB) make 2.5 MB; the environment's
# package (2 MB more) is a clone of the archive.
uv_line="caches  uv's cache is over its 1.0 MB cap  $H/.cache/uv"
mb_of $uv_line
check "uv's environments count by their __pycache__ only, the rest being clones of its archive" '(( mb >= 2.5 && mb < 4.5 ))'
said_as "npm's cache over its cap" fix "npm's cache is over its 1.0 MB cap"
said_as "Puppeteer's browsers are report only" noah "Puppeteer's browsers are over their 1.0 MB cap"
said_as "Hugging Face models are report only" noah "Hugging Face models are over their 1.0 MB cap"
said_as "CocoaPods' cache" fix "CocoaPods' cache is over its 1.0 MB cap"
not_said "a cache under its cap" "SwiftPM"
said_as "Homebrew's download cache" fix "Homebrew's download cache is over its 1.0 MB cap"
said_as "claude-pool's check cache" fix "claude-pool's check cache is over its 1.0 MB cap"

said_as "a finished Claude job's temp" fix "Temp of a Claude job done 40 days ago  $J/aaaa1111/tmp"
said_as "an unfinished Claude job's temp is report only" noah "Temp of a Claude job still blocked, untouched for 40 days  $J/bbbb2222/tmp"
not_said "a Claude job that finished recently" "cccc3333"
not_said "a Claude job whose temp is a symlink" "gggg7777"
said "a Claude Code version beyond the newest two" "Claude Code 2.1.9, older than the newest 2  $V/2.1.9"
said "a Claude Code version a session runs stays" "Claude Code 2.1.10, older than the newest 2, but a process has it open"
not_said "the version claude points at stays out" "Claude Code 2.1.8"
not_said "the newest two versions stay out" "2.1.100"
not_said "a version another link runs (Claude Code's app bundle) stays out" "Claude Code 2.1.11"

said "DerivedData not built in 14 days" "DerivedData not built in 14 days  $H/Library/Developer/Xcode/DerivedData/Old-abc"
not_said "DerivedData built recently" "New-def"
said "unavailable simulators" "1 unavailable simulator: their OS is no longer installed"
said "an old Trash" "1 item in the Trash for over 30 days  $H/.Trash"
said "old Downloads" "1 item in Downloads untouched for 60 days  $H/Downloads"

said "a Homebrew formula configuration.nix doesn't list" "Homebrew formula stray-formula isn't in configuration.nix"
said "a Homebrew cask configuration.nix doesn't list" "Homebrew cask stray-cask isn't in configuration.nix"
not_said "declared formulae, tap names included" "formula gh "
not_said "a formula listed only by its tap name" "axe isn't"
said "an npm global NPM_GLOBALS doesn't list" "npm global left-pad isn't in NPM_GLOBALS"
not_said "a declared npm global" "eas-cli isn't"
said "an app nothing declares" "Stray.app: nothing declares it"
not_said "an app a repo declares" "Known.app"
not_said "Claude Code's URL handler" "URL Handler"

# The page and the job health it leaves.
reports=("$R"/*\ Mac\ slop\ report(N/))
page="$R/$(strftime '%Y-%m-%d %H%M' $T) Mac slop report/mac-slop.html"
check "the report is in a folder named by its start time" '[[ -s $page ]]'
check "the newest four reports stay" '(( $#reports == 4 )) && [[ ! -e "$R/2020-01-02 0900 Mac slop report" && -e "$R/2020-01-03 0900 Mac slop report" ]]'
check "other folders beside the reports stay" '[[ -d $R/notes ]]'
html=$(<$page)
check "the page is self-contained" '[[ $html != *"<script"* && $html != *"<link"* && $html != *"http"* ]]'
check "the page has light and dark colors" '[[ $html == *"prefers-color-scheme: dark"* && $html == *"color-scheme\" content=\"light dark\""* ]]'
check "the page has a section per class with findings" '[[ $html == *"<section class=\"card\" id=\"git\">"* && $html == *"<section class=\"card\" id=\"caches\">"* ]]'
check "the page shows the home folder as ~" '[[ $html == *"~/dev/wt-done"* ]]'
check "only its commands keep whole paths, so they paste" '(( ${#${(M)${(f)html}:#*$H/*}} > 0 )) && [[ -z ${(M)${(f)html}:#*$H/*~<div class=\"rec\">*} ]]'
check "the page says what --fix would free" '[[ $html == *"--fix would free"* && $html == *"need Noah"* ]]'
check "the page escapes HTML" '[[ $html == *"A&amp;B.app: nothing declares it"* && $html != *"A&B.app"* ]]'
health=$tmp/health/mac-slop.json
check "job health says what was found and how many need Noah" \
  'jq -e ".ok and .every_minutes == 10080 and (.summary | test(\"^[0-9.]+ [KMG]B found, [0-9.]+ [KMG]B for --fix, [0-9]+ need Noah$\"))" $health >/dev/null'

# --- --fix, while npm runs and a process has a uv cache file open ---
print -l $H/dev/wt-open/README $H/dev/openjs/node_modules/pkg $V/2.1.10 $H/.cache/uv/.lock $H/.cache/uv/archive-v0/mod.so >$tmp/stubs/open
print -r -- "$UID /usr/local/bin/node /usr/local/lib/node_modules/npm/bin/npm-cli.js install" >$tmp/stubs/ps
: >$tmp/calls
slop --fix
check "a --fix that fails exits 1" '(( st == 1 ))'
check "--fix runs no planted command" '[[ $(<$tmp/err) != *pwned* && -z $(print $tmp/pwned-*(N)) ]]'
check "--fix removes a clean merged worktree and its branch" '[[ ! -e $H/dev/wt-done ]] && ! git -C $P show-ref -q --verify refs/heads/done'
check "--fix deletes merged branches idle 14 days" '! git -C $P show-ref -q --verify refs/heads/old-merged'
check "--fix keeps a recently merged branch" 'git -C $P show-ref -q --verify refs/heads/recent-merged'
check "--fix keeps a branch made recently at an old commit" 'git -C $P show-ref -q --verify refs/heads/fresh-name'
check "--fix keeps an unmerged branch" 'git -C $P show-ref -q --verify refs/heads/unmerged-old'
check "--fix keeps dirty worktrees, an ignored .env and open ones" '[[ -f $H/dev/wt-dirty/notes.txt && -f $H/dev/wt-env/.env && -d $H/dev/wt-open ]]'
check "--fix keeps ~/coding/.worktrees" '[[ -d $H/coding/.worktrees/proj-x ]] && git -C $P show-ref -q --verify refs/heads/swarmb'
check "--fix keeps the stash" 'git -C $P show-ref -q --verify refs/stash'
check "--fix keeps Appier's, a live checkout's and ~/me's branches" 'have_branch keep-me $H/coding/appier $H/coding/noah-os $H/me/mod'
check "--fix keeps the course repos' branches" 'have_branch keep-me $H/coding/courses/cs50{,/check50-problems}'
check "--fix deletes node_modules in an idle tree" '[[ ! -e $H/dev/oldjs/node_modules && ! -e $evil_tree/node_modules ]]'
check "--fix keeps Pods and .venv" 'dirs_exist $H/dev/oldjs/ios/Pods $H/dev/oldpy/.venv'
check "--fix keeps node_modules that is open, active, or excluded" \
  'dirs_exist $H/{dev/openjs,dev/activejs,coding/appier,coding/courses/cs1200,coding/.swarm/missions/m,coding/.swarm-appier/missions/m,medical/x}/node_modules'
[[ -n $plutil ]] && check "--fix keeps node_modules in a tree a launch agent names" 'dirs_exist $H/dev/tools/node_modules'
[[ -n $plutil ]] && check "--fix keeps node_modules in a tree a plist holding a date names" 'dirs_exist $H/dev/datedjs/node_modules'
check "--fix skips uv while a process has a file in its cache open" '! called "uv cache prune" && [[ $(<$tmp/out) == *"(--fix: skipped, a process has $H/.cache/uv/archive-v0/mod.so open)"* ]]'
check "--fix skips npm while npm runs" '! called "npm cache clean" && [[ $(<$tmp/out) == *"(--fix: skipped, npm is running)"* ]]'
check "--fix cleans the other caches with their own tools" \
  'called "pod cache clean --all" && called "brew cleanup --prune=all" && called "prune-check-cache $H/.cache/claude-pool-check"'
check "--fix leaves report-only caches alone" '[[ -f $H/.cache/puppeteer/chrome && -f $H/.cache/huggingface/model ]]'
check "--fix empties a finished job's temp and keeps its state" '[[ -d $J/aaaa1111/tmp && -z $(ls -A $J/aaaa1111/tmp) && -f $J/aaaa1111/state.json ]]'
check "--fix keeps an unfinished job's temp and a recent one's" '[[ -f $J/bbbb2222/tmp/out.png && -f $J/cccc3333/tmp/out.png ]]'
check "--fix keeps what a job's symlinked temp points at" '[[ -f $H/precious2/keep.bin ]]'
check "--fix removes Claude Code versions beyond two, except one in use, one another link runs and the current one" \
  '[[ ! -e $V/2.1.9 && -f $V/2.1.10 && -f $V/2.1.11 && -f $V/2.1.8 && -f $V/2.1.100 && -f $V/2.1.101 ]]'
check "--fix removes old DerivedData only" '[[ ! -e $H/Library/Developer/Xcode/DerivedData/Old-abc && -d $H/Library/Developer/Xcode/DerivedData/New-def ]]'
check "--fix deletes unavailable simulators" 'called "xcrun simctl delete unavailable"'
[[ -n $plutil ]] && check "--fix runs once reap" 'called "once reap"'
check "--fix leaves logs, the Trash, Downloads and apps alone" \
  '[[ -f $L/big.log && -f $L/old/a.log && -f $H/.Trash/old-thing && -f $H/Downloads/old.zip && -d $H/Applications/Stray.app ]]'
check "--fix never runs a launchctl command that changes a job" '[[ $(<$tmp/calls) != *"launchctl boot"* && $(<$tmp/calls) != *"launchctl unload"* ]]'
check "a failed --fix fails the run in job health" \
  'jq -e ".ok == false and .summary == \"--fix failed: pod cache clean failed\"" $health >/dev/null'
check "the page says what --fix did" '[[ $(<"$R/$(strftime "%Y-%m-%d %H%M" $T) Mac slop report/mac-slop.html") == *"--fix: done"* ]]'

# --- --fix again, with nothing in uv's cache open but its lock, npm idle and pod working ---
print -l $H/.cache/uv/.lock >$tmp/stubs/open
: >$tmp/stubs/ps >$tmp/calls
rm -f $tmp/stubs/pod.fails
slop --fix
check "--fix prunes uv's cache with --force while only its lock is held" 'called "uv cache prune --force"'
check "--fix cleans npm's cache once npm is idle" 'called "npm cache clean --force"'
check "a --fix that all goes well exits 0 and passes in job health" '(( st == 0 )) && jq -e .ok $health >/dev/null'

# --- --fix fails closed: without lsof's answer, plutil or jq, it touches no file or folder ---
# Fresh slop for each kind of path --fix removes: node_modules, a job's temp, a worktree,
# DerivedData and a merged branch. The expired once job and the caches over their cap are still
# there from before.
fill $H/dev/oldjs2/node_modules/pkg/index.js 1100
job ffff6666 done 40
merged done2 && git -C $P push -q origin main && git -C $P worktree add -q $H/dev/wt-done2 done2
merged idle2 && git -C $P push -q origin main
fill $H/Library/Developer/Xcode/DerivedData/Old2-ghi/Build/x 100
kept_all() {
  [[ -d $H/dev/oldjs2/node_modules && -f $J/ffff6666/tmp/out.png && -d $H/dev/wt-done2 &&
    -d $H/Library/Developer/Xcode/DerivedData/Old2-ghi ]] && have_branch idle2 $P &&
    ! called reap && ! called "cache clean" && ! called "cache prune" && ! called purge-cache && ! called cleanup &&
    ! called prune-check-cache && ! called "simctl delete"
}
bin_without $tmp/bin-nolsof lsof
bin_without $tmp/bin-quietlsof lsof && stub $tmp/bin-quietlsof/lsof 'exit 0'
bin_without $tmp/bin-badlsof lsof && stub $tmp/bin-badlsof/lsof 'print -r -- n/; exit 1'
bin_without $tmp/bin-noplutil plutil
bin_without $tmp/bin-nojq jq
for variant lack in nolsof "lsof unavailable" quietlsof "lsof unavailable" badlsof "lsof unavailable" \
  noplutil "plutil unavailable" nojq "jq unavailable"; do
  : >$tmp/calls
  SLOP_BIN=$tmp/bin-$variant slop --fix
  check "$variant: --fix exits 1" '(( st == 1 ))'
  check "$variant: --fix touches no file or folder and runs no cleaning tool" kept_all
  for p in $H/dev/oldjs2/node_modules $J/ffff6666/tmp $H/dev/wt-done2 $H/Library/Developer/Xcode/DerivedData/Old2-ghi \
    $P $H/Library/Developer/CoreSimulator/Devices $H/.cache/claude-pool-check $H/.cache/uv; do
    [[ $variant == nojq && $p == $J/* ]] && continue # the jobs' state is read with jq
    [[ $variant == nojq && $p == */Devices ]] && continue # so is simctl's list
    said "$variant: --fix skips ${p:t}" "$p  (--fix: skipped, $lack)"
  done
  [[ -n $plutil && $lack != (plutil|jq)* ]] && said "$variant: --fix skips once reap" "$A  (--fix: skipped, $lack)"
  check "$variant: the run fails in job health" \
    "jq -e '.ok == false and (.summary | startswith(\"--fix touched no file or folder: $lack\"))' \$health >/dev/null"
done

# A plist that parses but that plutil can't turn into JSON even so (a real that is NaN): what it
# names is unknown, so --fix does nothing.
if [[ -n $plutil ]]; then
  print -rl -- '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' '<key>Label</key><string>com.example.nan</string>' \
    "<key>WorkingDirectory</key><string>$H/dev/oldjs2</string>" '<key>Weight</key><real>nan</real>' '</dict></plist>' >$A/com.example.nan.plist
  : >$tmp/calls
  slop --fix
  rm -f $A/com.example.nan.plist
  check "a plist plutil can't turn into JSON: --fix exits 1" '(( st == 1 ))'
  check "a plist plutil can't turn into JSON: --fix touches no file or folder" kept_all
  said "a plist plutil can't turn into JSON is not called unreadable, and --fix says why it skipped" \
    "$H/dev/oldjs2/node_modules  (--fix: skipped, the paths in com.example.nan.plist were not read)"
  not_said "a plist plutil can't turn into JSON is not a plist launchd can't read" "can't read  $A/com.example.nan.plist"
fi

# --- --fix reads what is open again just before it acts, and never empties through a symlink ---
# lsof's second answer has node_modules open; mid --fix, the job's temp becomes a link.
print -l $H/.cache/uv/.lock >$tmp/stubs/open
print -l $H/.cache/uv/.lock $H/dev/oldjs2/node_modules/pkg >$tmp/stubs/open.later
rm -f $tmp/stubs/lsof.ran
fill $H/precious/keep.bin 20
print -rl -- "#!$zsh_bin -f" "rm -rf $J/ffff6666/tmp && ${commands[ln]:?} -s $H/precious $J/ffff6666/tmp" >$tmp/stubs/fix.hook
chmod +x $tmp/stubs/fix.hook
slop --fix
rm -f $tmp/stubs/fix.hook $tmp/stubs/open.later
check "--fix skips a path a process opened after the checks" \
  '[[ -d $H/dev/oldjs2/node_modules && $(<$tmp/out) == *"$H/dev/oldjs2/node_modules  (--fix: skipped, a process has it open)"* ]]'
check "--fix never empties a job's temp that became a symlink" \
  '[[ -f $H/precious/keep.bin && $(<$tmp/out) == *"$J/ffff6666/tmp  (--fix: skipped, it is a symlink)"* ]]'
check "with lsof and plutil answering, --fix acts again" \
  '(( st == 0 )) && [[ ! -e $H/dev/wt-done2 && ! -e $H/Library/Developer/Xcode/DerivedData/Old2-ghi ]]'

# --- Repos with no remote that mac-backup keeps off this Mac ---
# ~/me as a source and ~/coding as bundles; ~/dev in neither. They count while mac-backup's
# last run passed in job health, no older than twice its cadence plus 30 minutes. A repo with
# no commit yet under ~/coding has nothing mac-backup could bundle, and mac-backup never looks
# for repos in a folder it rebuilds (.cache) or in .worktrees. A source's exclude patterns
# match a name at any depth below it, in any case, as mac-backup gives them to restic: restic's
# own * and ? are patterns there, and every other character, zsh's # ~ | ( and ^ too, is a
# plain one. An exclude holding a [ leaves out, for mac-slop, every repo in its source, so
# each is reported even where restic would keep it: the ~/me/cls sources (~/me leaves them
# out) each have one such exclude, and ~/me/cls0 one without a [, which keeps its repo.
mkdir -p $D/local
print -r -- '{"backup": {"sources": [{"path": "~/me", "exclude": ["arch*", "*.tmp", "#*#", "*~", "x~y", "a|b", "c(",
  "lit\\*", "cls?"]}, {"path": "~/me/cls0", "exclude": ["oo"]}, {"path": "~/me/cls1", "exclude": ["[^#]oo"]},
  {"path": "~/me/cls2", "exclude": ["[#]x"]}, {"path": "~/me/cls3", "exclude": ["[^m]oo"]}, "odd"],
  "bundles": ["~/coding"]}}' >$D/local/config.json
git init -q -b main $H/coding/fresh/empty
new_repo $H/me/Archive/old
for r in 'proj~' 'x~y' 'a|b' 'c(' 'lit*'; new_repo $H/me/left/$r
for r in 'x' 'moo' 'zoo' 'litz'; new_repo $H/me/kept/$r
new_repo $H/me/cls0/'\oo'
new_repo $H/me/cls1/'\oo'
new_repo $H/me/cls2/'\x'
for r in 'moo' 'zoo'; new_repo $H/me/cls3/$r
new_repo $H/coding/tool/.cache/vendored
new_repo $H/coding/.worktrees/clone
backup_health() { # ok (true or false), age in hours to mac-slop's clock
  print -r -- "{\"label\": \"mac-backup\", \"ok\": $1, \"every_minutes\": 1440}" >$tmp/health/mac-backup.json
  touch -t $(strftime '%Y%m%d%H%M.%S' $(( T - $2 * 3600 ))) $tmp/health/mac-backup.json
}
backup_health true 24
slop
said "a repo with no remote mac-backup doesn't keep is still reported" "2 repos with no remote: one, two  $H/dev/old"
check "the page says how mac-backup could keep it" '[[ $(<$page) == *"add its folder to backup.bundles in local/config.json"* ]]'
not_said "a repo with no remote in a backup source is not reported" "A repo with no remote  $H/me/mod"
said "a repo in a folder a backup source excludes is still reported" "A repo with no remote  $H/me/Archive/old"
said "repos a source's excludes match, read as restic reads them, are still reported" \
  "5 repos with no remote: a|b, c(, lit*, proj~, x~y  $H/me/left"
not_said "repos a source's excludes don't match are not reported" "$H/me/kept"
not_said "a repo named with a backslash that an exclude with no [ doesn't match is not reported" "$H/me/cls0"
said "an exclude with a [ counts as leaving out every repo: [^#]oo and a repo named backslash oo" \
  "A repo with no remote  $H/me/cls1/\\oo"
said "an exclude with a [ counts as leaving out every repo: [#]x and a repo named backslash x" \
  "A repo with no remote  $H/me/cls2/\\x"
said "an exclude with a [ counts as leaving out every repo: [^m]oo with moo and zoo" \
  "2 repos with no remote: moo, zoo  $H/me/cls3"
not_said "repos with no remote under a backup bundle are not reported" "with no remote: appier, noah-os"
said "a repo with no commit under a backup bundle is still reported" "A repo with no remote  $H/coding/fresh/empty"
said "a repo in a folder mac-backup rebuilds is still reported" "A repo with no remote  $H/coding/tool/.cache/vendored"
said "a repo in .worktrees under a backup bundle is still reported" "A repo with no remote  $H/coding/.worktrees/clone"
for ok age what in false 24 "a failing mac-backup" true 50 "a mac-backup that stopped"; do
  backup_health $ok $age
  slop
  said "$what keeps nothing: a repo in its source is reported" "A repo with no remote  $H/me/mod"
  said "$what keeps nothing: repos under its bundles are reported" "2 repos with no remote: appier, noah-os  $H/coding"
done
rm -f $D/local/config.json $tmp/health/mac-backup.json

# --- uv set to copy, not clone: its environments count in full (4.5 MB) ---
UV_LINK_MODE=copy slop
mb_of $uv_line
check "uv set to copy by UV_LINK_MODE counts its environments in full" '(( mb >= 4.5 ))'
mkdir -p $H/.config/uv && print -r -- 'link-mode = "copy"' >$H/.config/uv/uv.toml
slop
mb_of $uv_line
check "uv set to copy by its uv.toml counts its environments in full" '(( mb >= 4.5 ))'
print -r -- 'link-mode = "clone"' >$H/.config/uv/uv.toml
mkdir -p $tmp/etc/uv && print -r -- 'link-mode = "copy"' >$tmp/etc/uv/uv.toml
slop
mb_of $uv_line
check "uv set to clone by its uv.toml, over its system one, counts its environments by their __pycache__ only" \
  '(( mb >= 2.5 && mb < 4.5 ))'
rm -f $H/.config/uv/uv.toml
slop
mb_of $uv_line
check "uv set to copy by its system uv.toml counts its environments in full" '(( mb >= 4.5 ))'
rm -f $tmp/etc/uv/uv.toml
# Set to link environments into its cache, uv's cache is never pruned.
print -r -- 'link-mode = "symlink"' >$H/.config/uv/uv.toml
: >$tmp/calls
slop --fix
check "--fix skips uv while its uv.toml links environments into its cache" \
  '! called "uv cache prune" && [[ $(<$tmp/out) == *"$H/.cache/uv  (--fix: skipped, uv is set to link environments into its cache)"* ]]'
rm -f $H/.config/uv/uv.toml

# --- A report folder macOS keeps this job out of ---
mkdir -p $tmp/locked && chmod 500 $tmp/locked
MAC_SLOP_REPORTS=$tmp/locked slop
check "a report it can't write where Noah reads goes to the state folder" '[[ -s $tmp/state/reports/"$(strftime "%Y-%m-%d %H%M" $T) Mac slop report"/mac-slop.html ]]'
check "and the run fails in job health, saying where it went, and exits 1" \
  '(( st == 1 )) && jq -e ".ok == false and (.summary | startswith(\"the report could not be written in\"))" $health >/dev/null'

slop --bogus
check "an unknown option is a usage error" '(( st == 2 )) && [[ $(<$tmp/err) == usage:* ]]'
bad_now=$(pwn now)
SLOP_NOW=$bad_now slop
check "a clock that isn't epoch seconds is a usage error, never run as code" \
  '(( st == 2 )) && [[ ! -e $tmp/pwned-now && $(<$tmp/err) == *"MAC_SLOP_NOW"* ]]'

(( fails == 0 ))
