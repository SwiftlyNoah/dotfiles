#!/bin/zsh
# Checks home/bin/herdr-server and home/lib/herdr-session.zsh: what the login agent runs, ensure
# before herdr attaches, and the one line mac-check prints on the running server.
# Run: zsh home/bin/herdr-server.test.zsh
# Each run is its own zsh -f with PATH (and HERDR_SERVER_PATH, the PATH herdr-server sets for
# itself) set to a temp bin folder holding only stub herdr, launchctl, lsof, ps, perl and python3,
# so no folder with a real one is on it and a broken stub fails instead of reaching the real herdr
# server or launchd. The stubs answer from files in a
# temp folder: whether a server answers and how it ends, the audit sessions of the login session
# and of each process, and the agent's pid.
emulate -L zsh
zmodload zsh/zselect
script=${0:A:h}/herdr-server
lib=${0:A:h:h}/lib/herdr-session.zsh
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export STUB=$tmp/stub STUB_CALLS=$tmp/calls HERDR_SERVER_PATH=$tmp/bin
mkdir -p $tmp/bin $tmp/no-herdr $STUB
integer fails=0 st

stub() { # name, body
  print -rl -- "#!$zsh_bin -f" $2 >$tmp/bin/$1
  chmod +x $tmp/bin/$1
}
# herdr: status answers from $STUB/socket (a server answers on that socket) the way herdr 0.9.5
# does. server records the environment it would hand its panes, then exits with the status in
# $STUB/exit (0), or with $STUB/run there runs until a SIGTERM, which it records, then exits 3
# (a status of its own, which the agent's 143 from the signal can't pass for).
stub herdr 'print -r -- "herdr $*" >>$STUB_CALLS
case $* in
  "status server --json")
    if [[ -f $STUB/socket ]]; then
      print -r -- "{\"status\":\"running\",\"running\":true,\"version\":\"0.9.5\",\"socket\":\"$(<$STUB/socket)\",\"session\":null}"
    else
      print -r -- "{\"status\":\"not_running\",\"running\":false,\"version\":null,\"socket\":\"/tmp/none.sock\",\"session\":null}"
    fi ;;
  server)
    print -r -- "server env: LANG=${LANG-unset} XPC_SERVICE_NAME=${XPC_SERVICE_NAME-unset}" >>$STUB_CALLS
    if [[ -f $STUB/run ]]; then
      zmodload zsh/zselect
      trap "print -r -- \"server got TERM\" >>\$STUB_CALLS; exit 3" TERM
      print -rn -- $$ >$STUB/ready
      while :; do zselect -t 10; done
    fi
    [[ -f $STUB/exit ]] && exit $(<$STUB/exit)
    exit 0 ;;
  *) exit 64 ;;
esac'
# perl -MPOSIX -e <script> <command...>: records that it was asked to start a session for the
# command, then runs it.
stub perl 'print -r -- "perl ${*[1,2]} setsid, then ${*[4,-1]}" >>$STUB_CALLS
[[ $1 == -MPOSIX && $2 == -e && $3 == *"POSIX::setsid()"*"exec @ARGV"* ]] || exit 64
shift 3
exec "$@"'
# ps -o ppid= -p <pid>: the parent in $STUB/ppid.
stub ps 'print -r -- "ps $*" >>$STUB_CALLS
[[ $* == "-o ppid= -p "<-> ]] || exit 64
[[ -f $STUB/ppid ]] && print -r -- "  $(<$STUB/ppid)"
exit 0'
# launchctl: print gui/<uid> from $STUB/gui (the login session's asid; missing: no one is logged
# in), print of the job from $STUB/job (its pid; empty: loaded, not running; missing: not
# loaded). kickstart starts the server when $STUB/starts holds its socket.
stub launchctl 'print -r -- "launchctl $*" >>$STUB_CALLS
case $1 in
  print)
    case $2 in
      gui/<->)
        [[ -f $STUB/gui ]] || exit 113
        print -rl -- "$2 = {" "	type = login" "	security context = {" "		uid = 501" "		asid = $(<$STUB/gui)" "	}" "}" ;;
      gui/<->/*)
        [[ -f $STUB/job ]] || exit 113
        print -rl -- "$2 = {" "	state = waiting"
        [[ -s $STUB/job ]] && print -r -- "	pid = $(<$STUB/job)"
        print -rl -- "	program = /x/herdr-server" "}" ;;
      *) exit 64 ;;
    esac ;;
  kickstart) [[ -f $STUB/starts ]] && print -rn -- "$(<$STUB/starts)" >$STUB/socket; exit 0 ;;
  *) exit 64 ;;
esac'
# python3 -I -c <script> <pid>: the audit session of the pid, from $STUB/pid.<pid> or $STUB/pid,
# when the script reads it from the task's audit token.
stub python3 'print -r -- "python3 $1 $2 audit token of ${*[4,-1]}" >>$STUB_CALLS
[[ $1 == -I && $2 == -c && $3 == *task_name_for_pid*task_info* ]] || exit 64
f=$STUB/pid.$4
[[ -f $f ]] || f=$STUB/pid
[[ -f $f ]] || exit 1
print -r -- "$(<$f)"'
# lsof -t -a -c herdr -- <socket>: the pid in $STUB/lsof.
stub lsof 'print -r -- "lsof $*" >>$STUB_CALLS
[[ $* == "-t -a -c herdr -- "* ]] || exit 64
[[ -f $STUB/lsof ]] && print -r -- "$(<$STUB/lsof)"
exit 0'

# The same stubs but herdr.
for f in $tmp/bin/*(N); [[ ${f:t} == herdr ]] || ln -s $f $tmp/no-herdr/${f:t}

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2\n      status: $st\n      out: $out\n      calls: $(calls)"; fi
}
calls() { [[ -f $STUB_CALLS ]] && print -r -- "$(<$STUB_CALLS)"; }
called() { [[ -f $STUB_CALLS ]] && (( ${${(f)"$(<$STUB_CALLS)"}[(Ie)$1]} )); } # one whole call
given() { # a fresh world: key=value for each stub file
  rm -rf $STUB $STUB_CALLS
  mkdir -p $STUB
  local kv
  for kv; print -rn -- ${kv#*=} >$STUB/${kv%%=*}
}
run() { # herdr-server with arguments; sets $st and $out (stdout and stderr)
  out=$(PATH=$tmp/bin $zsh_bin -f $script "$@" 2>&1)
  st=$?
}
state() { # herdr_server_state's status and line
  out=$(PATH=$tmp/bin $zsh_bin -f -c 'source $1; herdr_server_state; print -r -- "$? $REPLY"' state $lib 2>&1)
  st=$?
}
sock=/tmp/synthetic/herdr.sock
outside="runs outside the login session (started over SSH or by a background job), so its panes can't use the login keychain, gh or Touch ID. Fix: herdr server stop (it ends every pane; herdr brings the layout back), then herdr in a new WezTerm window"

# The line mac-check prints.
given
state
check "no server: not running, and that passes" '[[ $out == "0 not running" ]]'
given socket=$sock lsof=4242 gui=100021 pid.4242=100021 job=4241 ppid=4241
state
check "the agent's server in the login session passes and says so" \
  '[[ $out == "0 pid 4242, in the login session, run by the herdr-server login agent" ]]'
given socket=$sock lsof=4242 gui=100021 pid.4242=100021 job=4241 ppid=1
state
check "a server a terminal there started passes too" \
  '[[ $out == "0 pid 4242, in the login session, started from a terminal there" ]]'
# How it was on 2026-12-08: the MacBook's herdr attached first after a rebuild, over SSH.
given socket=$sock lsof=4242 gui=100021 pid.4242=100148 job=
state
check "a server in an SSH session's audit session fails, with the fix" '[[ $out == "1 pid 4242 $outside" ]]'
check "the server's session is read from its own task" 'called "python3 -I -c audit token of 4242"'
given socket=$sock lsof=4242 pid.4242=100148
state
check "with no one logged in at the screen, no server is in the login session" '[[ $out == "1 pid 4242 $outside" ]]'
given socket=$sock gui=100021
state
want="1 running, but no process holds $sock, so its session can't be read"
check "a server whose process can't be found fails" '[[ $out == $want ]]'
check "lsof is asked for the herdr process holding the server's own socket" \
  'called "lsof -t -a -c herdr -- $sock"'

# What the login agent runs.
given
LANG= run
check "with no server, the agent runs herdr server, leading a session of its own" \
  '(( st == 0 )) && called "perl -MPOSIX -e setsid, then herdr server" && called "herdr server"'
check "its panes get a UTF-8 LANG and not the launchd job's service name" \
  'called "server env: LANG=en_US.UTF-8 XPC_SERVICE_NAME=unset"'
given
LANG=fr_FR.UTF-8 XPC_SERVICE_NAME=org.nix-community.home.herdr-server run
check "a LANG it was given stays" 'called "server env: LANG=fr_FR.UTF-8 XPC_SERVICE_NAME=unset"'
given exit=70
run
check "a server that crashes ends the agent with its status, so launchd starts it again" '(( st == 70 ))'
# launchd's SIGTERM at logout goes to the agent's own process, which passes it on.
given run=1
PATH=$tmp/bin $zsh_bin -f $script >$tmp/out 2>&1 &
agent=$!
repeat 100; do [[ -s $STUB/ready ]] && break; zselect -t 5; done
kill -TERM $agent
wait $agent
st=$?
check "a SIGTERM to the agent stops the server, and the agent exits with its status" \
  '(( st == 3 )) && called "server got TERM"'
given socket=$sock lsof=4242 gui=100021 pid.4242=100148
run
check "with a server already answering, it starts none and exits 0, so launchd leaves it" \
  '(( st == 0 )) && ! called "herdr server"'
want=" a herdr server already answers, so this one does not start: pid 4242 $outside"
check "and its log says which server, and where" '[[ $out == <->-<->-<->" "<->:<->:<->$want ]]'

# ensure, before herdr attaches.
given socket=$sock
run ensure
check "ensure with a server answering does nothing more" \
  '(( st == 0 )) && [[ $(calls) == "herdr status server --json" ]]'
given starts=$sock job= gui=100021 pid=100148
run ensure
check "ensure with no server starts the login agent from SSH and waits for it" \
  '(( st == 0 )) && called "launchctl kickstart gui/$UID/org.nix-community.home.herdr-server"'
given job= gui=100021 pid=100148
HERDR_SERVER_WAIT=1 run ensure
want="herdr-server: the login agent started, but no herdr server answered within 1 s. See ~/Library/Logs/herdr-server.log and ~/.config/herdr/herdr-server.log."
check "ensure fails, naming the logs, when the agent's server never answers" '(( st == 1 )) && [[ $out == $want ]]'
given gui=100021 pid=100021
run ensure
check "ensure without the agent, in the login session, lets herdr start its own" \
  '(( st == 0 )) && [[ -z $out && $(calls) != *kickstart* ]]'
given pid=100148
run ensure
want="herdr-server: no herdr server is running for $USERNAME, and one started from here would run outside the login session, where its panes can't use the login keychain, gh or Touch ID. Log in at the Mac's screen (Screen Sharing works): the herdr-server login agent starts it there, and then this connects."
check "ensure over SSH with no one logged in at the screen refuses, and says what to do" \
  '(( st == 1 )) && [[ $out == $want ]]'
check "and never starts a server itself" '! called "herdr server" && [[ $(calls) != *kickstart* ]]'
run sideways
check "an unknown command is a usage error" '(( st == 2 )) && [[ $out == "Usage: herdr-server [ensure]" ]]'

# Without herdr, either way.
given gui=100021 pid=100021 job=
HERDR_SERVER_PATH=$tmp/no-herdr run
check "the agent without herdr says so plainly, and fails so launchd tries again" \
  '(( st == 127 )) && [[ $out == "herdr-server: herdr not found" ]] && [[ ! -f $STUB_CALLS ]]'
given gui=100021 pid=100021 job=
HERDR_SERVER_PATH=$tmp/no-herdr run ensure
check "ensure without herdr says so plainly, and fails" \
  '(( st == 127 )) && [[ $out == "herdr-server: herdr not found" ]] && [[ ! -f $STUB_CALLS ]]'

(( fails == 0 ))
