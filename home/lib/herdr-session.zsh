# Whether this account's herdr server runs in the login session (Aqua), where its panes can use
# the login keychain, gh's token and Touch ID for sudo. Every pane inherits the server's audit
# session, so a server that herdr started from SSH (the MacBook attaching first after a restart,
# or an ssh loopback) leaves every pane outside it: the keychain says "User interaction is not
# allowed" and gh's token reads as invalid. herdr-server (home/bin) keeps it in, and mac-check
# and the prompt (home.nix) report a server outside it.
#
#   herdr_server_running        returns 0 when this account's default herdr server answers,
#                               with its API socket in $REPLY
#   herdr_in_login_session pid  returns 0 when the process runs in the login session: its audit
#                               session is that of the gui/<uid> launchd domain, which exists
#                               only while someone is logged in at the screen
#   herdr_server_state          one line in $REPLY on the default server, returning 1 when it
#                               runs outside the login session (or can't be found)
#
# A process's audit session comes from its task's audit token (task_name_for_pid, which needs no
# root for this account's own processes), read by Python's ctypes. launchctl print pid/<pid>
# can't tell it: its security context is that of whoever first asked about the pid, usually the
# asker. The gui domain's own is right, since loginwindow made it.
#
# HERDR_SERVER_LABEL names the login agent's launchd job (home.nix, herdr-server).

: ${HERDR_SERVER_LABEL:=org.nix-community.home.herdr-server}

herdr_server_running() {
  emulate -L zsh
  local json
  json=$(herdr status server --json 2>/dev/null) || return 1
  [[ $json == *'"running":true'* && $json == *'"socket":"'* ]] || return 1
  REPLY=${${json#*\"socket\":\"}%%\"*}
}

herdr_in_login_session() {
  emulate -L zsh
  setopt extended_glob
  local line login= asid
  for line in ${(f)"$(launchctl print gui/$UID 2>/dev/null)"}; do
    [[ $line == [[:space:]]#asid\ =\ (#b)(<->) ]] && { login=$match[1]; break; }
  done
  [[ -n $login ]] || return 1
  # TASK_AUDIT_TOKEN is task_info flavor 15, and the session is the token's seventh word.
  asid=$(python3 -I -c '
import ctypes, sys
libc = ctypes.CDLL(None)
me = ctypes.c_uint32.in_dll(libc, "mach_task_self_")
task, token, count = ctypes.c_uint32(), (ctypes.c_uint32 * 8)(), ctypes.c_uint32(8)
if libc.task_name_for_pid(me, int(sys.argv[1]), ctypes.byref(task)) or libc.task_info(task, 15, token, ctypes.byref(count)):
    sys.exit(1)
print(token[6])' $1 2>/dev/null) && [[ $asid == $login ]]
}

herdr_server_state() {
  emulate -L zsh
  local socket pid agent fix
  local -a pids
  if ! herdr_server_running; then
    REPLY="not running"
    return 0
  fi
  socket=$REPLY
  pids=(${(f)"$(lsof -t -a -c herdr -- $socket 2>/dev/null)"})
  pid=${pids[1]:-}
  if [[ -z $pid ]]; then
    REPLY="running, but no process holds $socket, so its session can't be read"
    return 1
  fi
  if herdr_in_login_session $pid; then
    # The agent's own process is the server's parent (home/bin/herdr-server).
    agent=$(launchctl print gui/$UID/$HERDR_SERVER_LABEL 2>/dev/null)
    if [[ $'\n'$agent$'\n' == *$'\n\tpid = '${$(ps -o ppid= -p $pid 2>/dev/null)// /}$'\n'* ]]; then
      REPLY="pid $pid, in the login session, run by the herdr-server login agent"
    else
      REPLY="pid $pid, in the login session, started from a terminal there"
    fi
    return 0
  fi
  fix="herdr server stop (it ends every pane; herdr brings the layout back), then herdr in a new WezTerm window"
  REPLY="pid $pid runs outside the login session (started over SSH or by a background job), so its panes can't use the login keychain, gh or Touch ID. Fix: $fix"
  return 1
}
