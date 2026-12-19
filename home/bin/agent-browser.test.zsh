#!/bin/zsh
# Checks `agent-browser ensure <id>` (home/bin/agent-browser) and agent-browser-mcp's start of
# Chrome, which run the same code (agent_browser_ensure, home/lib/agent-browser.zsh): nothing
# starts while the DevTools port answers; a loaded launchd agent is kickstarted, else Chrome is
# opened through Launch Services on the browser's own profile and port; a Chrome that never
# answers fails after 20 seconds, and a start that fails at once; one held closed returns 75 at
# once; a wrong or malformed id or usage is 2; callers take turns on the shared lock; and a token
# in the caller's environment goes nowhere.
# Run: zsh home/bin/agent-browser.test.zsh
# Every tool that could reach Chrome, launchd or Launch Services (curl, launchctl, open, tmutil,
# defaults, npm, node) is a function here, which zsh runs before anything on PATH, and PATH holds
# only links to the plain file tools the scripts need, so a missing stub fails instead of
# reaching the real tool. No Chrome starts and no port opens: the fake curl answers for a
# made-up Chrome. It runs under sandbox-exec too (home/lib/test-sandbox.zsh), which refuses
# open, osascript, osacompile, shortcuts and Apple events, or, inside a nix build, as a build
# user that its canary proves can reach no one's session or files.
emulate -L zsh
source ${0:A:h:h}/lib/test-sandbox.zsh
test_sandbox $0 "$@"
test_sandbox_canary
zmodload zsh/system
zmodload -F zsh/stat b:zstat

bin=${0:A:h}
tmp=$(mktemp -d)
tmp=${tmp:A}
trap 'rm -rf $tmp' EXIT
B=$tmp/bin W=$tmp/world home=$tmp/home
mkdir -p $B $W $home
for tool in jq mkdir touch chmod ln mv rm cp grep sed cut; ln -s ${commands[$tool]:?$tool is not installed} $B/$tool
print '{"browsers": [{"id": "main", "name": "Agent Browser", "port": 9333},
  {"id": "harvard", "name": "Harvard Browser", "port": 9334}]}' >$tmp/config.json
profile=$home/.local/share/agent-browser-harvard/profile
label=gui/$UID/org.nix-community.home.agent-browser-chrome-harvard
marks=$home/.local/state/agent-browser
canary=CANARY-not-a-secret-4f2a

integer fails=0 st sleeps
pass() { print -r -- "ok    $1"; }
fail() { print -r -- "FAIL  $1"$'\n'"      status $st, calls:"$'\n'"$log"$'\n'"      err: $err"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail "$1 ($2)"; fi
}

# The made-up world: $W/up holds the port its Chrome answers on, once started; with $W/loaded,
# its launchd agent is loaded; with $W/stays-down, a started Chrome never answers. Each stub
# logs its call in $W/calls (and every call of the whole test in $tmp/all), and each 0.2-second
# wait in $W/sleeps.
stubs() {
  PATH=$B HOME=$home DOTFILES_LOCAL_CONFIG=$tmp/config.json
  export OP_SERVICE_ACCOUNT_TOKEN=$canary
  called() { print -r -- "$*" >>$W/calls; print -r -- "$*" >>$tmp/all; }
  chrome() { [[ -e $W/stays-down ]] || print 9334 >$W/up; }
  curl() {
    called curl "$@"
    [[ -e $W/up && $* == *" http://127.0.0.1:$(<$W/up)/json/version" ]] || return 7
    print -r -- '{"Browser": "Chrome/140.0.7339.81", "webSocketDebuggerUrl": "ws://127.0.0.1/devtools/browser/x"}'
  }
  launchctl() {
    called launchctl "$@"
    case $1 in
      print) [[ -e $W/loaded ]] ;;
      kickstart) [[ ! -e $W/start-fails ]] && chrome ;;
      *) return 64 ;;
    esac
  }
  open() { called open "$@"; [[ ! -e $W/start-fails ]] && chrome; }
  tmutil() { called tmutil "$@"; }
  defaults() { print 140.0.7339.81; }
  shasum() { print "0123456789abcdef  -"; }
  sleep() { print s >>$W/sleeps; }
  npm() { called npm "$@"; return 1; }
  node() { called node "$@"; }
  local tool
  for tool in pgrep lsof osascript osacompile shortcuts; functions[$tool]="called $tool \"\$@\"; return 1"
}

# Runs a script with arguments in a made-up world: first the world's files ($W/<name>; running
# for a Chrome already up, held or logging-out for the marks that hold it closed), then --,
# the script (agent-browser or agent-browser-mcp) and its arguments. Sets st, out, err, log
# (the stubs' calls) and sleeps.
run() {
  rm -rf $W/*(N) $marks
  : >$W/calls
  while [[ $1 != -- ]]; do
    case $1 in
      running) print 9334 >$W/up ;;
      held | logging-out) mkdir -p $marks && touch $marks/$1 ;;
      *) touch $W/$1 ;;
    esac
    shift
  done
  shift
  local script=$bin/$1
  shift
  (stubs; source $script) >$tmp/out 2>$tmp/err
  st=$?
  out=$(<$tmp/out) err=$(<$tmp/err) log=$(<$W/calls) sleeps=0
  [[ -e $W/sleeps ]] && sleeps=${#${(f)"$(<$W/sleeps)"}}
  return 0
}

run running -- agent-browser ensure harvard
check "a Chrome already up: exits 0 and starts nothing" \
  '(( st == 0 )) && [[ $log == "curl -fsS --max-time 1 http://127.0.0.1:9334/json/version" && -z $out$err ]]'

run loaded -- agent-browser ensure harvard
check "down with its launchd agent loaded: kickstarts that agent, not open" \
  '(( st == 0 && ${${(f)log}[(I)launchctl print $label]} && ${${(f)log}[(I)launchctl kickstart $label]} )) && [[ $log != *open* ]]'

run -- agent-browser ensure harvard
want="open -gna Google Chrome --args --user-data-dir=$profile --remote-debugging-port=9334 --remote-debugging-address=127.0.0.1 --enable-features=ForceForegroundPriorityForAllTabs --no-first-run --no-default-browser-check --restore-last-session"
check "down before its launchd agent exists: opens Chrome on its own profile and port" \
  '(( st == 0 && ${${(f)log}[(I)$want]} )) && [[ $log != *kickstart* ]]'
zstat -A mode +mode $profile
check "and readies the profile first: private, out of Time Machine, last exit clean" \
  '(( (mode & 8#777) == 8#700 )) && [[ $log == *"tmutil addexclusion $home/.local/share/agent-browser-harvard"* ]] &&
   jq -e ".profile.exited_cleanly == true" $profile/Default/Preferences >/dev/null'

run loaded stays-down -- agent-browser ensure harvard
check "a Chrome that never answers: exits 1 after 20 seconds of waiting, and says so" \
  '(( st == 1 && sleeps == 100 )) && [[ $err == "agent-browser: the harvard Chrome did not start on port 9334" ]]'
run loaded start-fails -- agent-browser ensure harvard
check "a kickstart that fails: exits 1 at once, without waiting" \
  '(( st == 1 && sleeps == 0 && ${${(f)log}[(I)launchctl kickstart $label]} ))'
run start-fails -- agent-browser ensure harvard
check "an open that fails: exits 1 at once, without waiting" \
  '(( st == 1 && sleeps == 0 && ${${(f)log}[(I)$want]} ))'

for mark in held logging-out; do
  run loaded $mark -- agent-browser ensure harvard
  check "down while $mark: exits 75 at once, says so and starts nothing" \
    '(( st == 75 && sleeps == 0 )) && [[ $log != *kickstart* && $log != *open* && $err == *"held closed"* ]]'
done
run running held -- agent-browser ensure harvard
check "up while held: exits 0, since a Chrome that answers needs no start" '(( st == 0 ))'

run -- agent-browser ensure nope
check "a browser not in the settings: exits 2, naming the ones there are" \
  '(( st == 2 )) && [[ $err == "agent-browser: no browser named '\''nope'\'' (main, harvard)" && -z $log ]]'
# An id that would rewrite the jq filter into a match for harvard, on paths of its own.
run -- agent-browser ensure 'x/../../tmp/evil" or .id == "harvard'
check "an id that isn't letters, digits, _ and -: exits 2 and starts nothing" \
  '(( st == 2 )) && [[ $err == "agent-browser: no browser named "* && -z $log ]]'
for args in "" "start harvard" "ensure" "ensure harvard extra"; do
  run -- agent-browser ${=args}
  check "usage '$args': exits 2" '(( st == 2 )) && [[ $err == "usage: agent-browser ensure <id>" && -z $log ]]'
done

# Callers take turns: one that finds the lock held waits for it, then goes on. It is the file
# agent-browser-mcp locks too, through the same agent_browser_lock.
run running -- agent-browser # only the world: usage stops it before the lock
mkdir -p $home/.local/share/agent-browser
: >>$home/.local/share/agent-browser/.lock
zsystem flock -f lock_fd $home/.local/share/agent-browser/.lock
(stubs; source $bin/agent-browser ensure harvard; print $? >$tmp/waited) >/dev/null 2>&1 &
waiter=$!
command sleep 0.5
st=0 err= log=$(<$W/calls)
check "a second caller waits while the lock is held" '[[ -z $log && ! -e $tmp/waited ]]'
zsystem flock -u $lock_fd
wait $waiter
log=$(<$W/calls)
check "and goes on once it is free" '[[ $(<$tmp/waited) == 0 && $log == curl* ]]'

# agent-browser-mcp starts Chrome through the same code, then runs the server against its port.
mcp_dir=$home/.local/share/agent-browser/mcp-0123456789ab
mkdir -p $mcp_dir/node_modules/.bin $mcp_dir/node_modules/chrome-devtools-mcp/build/src
print '#!/bin/sh' >$mcp_dir/node_modules/.bin/chrome-devtools-mcp
chmod +x $mcp_dir/node_modules/.bin/chrome-devtools-mcp
print "newPage({ background, type: background ? 'window' : 'tab' })" \
  >$mcp_dir/node_modules/chrome-devtools-mcp/build/src/McpContext.js
server="node ${bin:h}/lib/agent-browser-mcp/background.mjs $mcp_dir/node_modules/.bin/chrome-devtools-mcp --browserUrl http://127.0.0.1:9334 --no-usage-statistics --no-performance-crux"
run loaded -- agent-browser-mcp harvard
check "agent-browser-mcp: kickstarts a down Chrome the same way, then runs the server on its port" \
  '(( st == 0 && ${${(f)log}[(I)launchctl kickstart $label]} )) && [[ $log != *npm* && ${${(f)log}[-1]} == $server ]]'
run loaded stays-down -- agent-browser-mcp harvard
check "agent-browser-mcp: a Chrome that never answers stops it before the server" \
  '(( st == 1 && sleeps == 100 )) && [[ $log != *node* && $err == *"did not start on port 9334" ]]'

# Nothing reached a real tool: no stub logged one it shouldn't, and here the sandbox refuses the
# real ones outright (in a nix build, the build user has no session for them to reach).
st=0 err= log=$(<$tmp/all)
check "no call reached pgrep, lsof, osascript, osacompile or shortcuts" \
  '[[ -n $log && $log != *(pgrep|lsof|osascript|osacompile|shortcuts)* ]]'
# Every run had a token in its environment, as a caller holding one might: none of it leaks into
# what was called, printed or written.
check "the canary token reached no call, output or file" '! grep -rqF $canary $tmp'
if [[ ${TEST_SANDBOX_MODE:-} != build-user ]]; then
  for tool in /usr/bin/open /usr/bin/osascript; do
    err=$($tool 2>&1)
    check "the sandbox refuses $tool" '[[ $err == *"not permitted"* ]]'
  done
fi

(( fails == 0 ))
