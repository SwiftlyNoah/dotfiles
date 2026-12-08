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
#                               only while someone is logged in at the screen. Reads both with
#                               launchctl print, which needs no root.
#   herdr_server_state          one line in $REPLY on the default server, returning 1 when it
#                               runs outside the login session (or can't be found)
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

# The asid in a launchctl print's security context, in $REPLY.
_herdr_asid() {
  emulate -L zsh
  setopt extended_glob
  local line
  for line in ${(f)"$(launchctl print $1 2>/dev/null)"}; do
    if [[ $line == [[:space:]]#asid\ =\ (#b)(<->) ]]; then
      REPLY=$match[1]
      return 0
    fi
  done
  return 1
}

herdr_in_login_session() {
  emulate -L zsh
  local login
  _herdr_asid gui/$UID || return 1
  login=$REPLY
  _herdr_asid pid/$1 && [[ $REPLY == $login ]]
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
    agent=$(launchctl print gui/$UID/$HERDR_SERVER_LABEL 2>/dev/null)
    if [[ $'\n'$agent$'\n' == *$'\n\tpid = '$pid$'\n'* ]]; then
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
