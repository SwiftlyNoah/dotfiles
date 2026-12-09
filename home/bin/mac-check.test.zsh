#!/bin/zsh
# Checks mac-check's Automatic updates, Notifications and herdr server lines against stubbed
# SoftwareUpdate preferences, terminal-notifier answers and audit sessions, and the result it
# leaves in job health.
# Run: zsh home/bin/mac-check.test.zsh
# Every tool mac-check calls is a function here, which zsh runs before anything on PATH, so
# no real check runs and a broken stub fails instead of reaching the real tool. Job health
# goes to a temp folder, and the herdr server lines get a temp HOME, with or without the
# herdr-server login agent.
emulate -L zsh
mac_check=${0:A:h}/mac-check
export JOB_HEALTH_DIR=$(mktemp -d)
trap 'rm -rf $JOB_HEALTH_DIR' EXIT
integer fails=0
tools=(defaults fdesetup pmset sysadminctl tmutil df git profiles scutil terminal-notifier herdr lsof ps python3
  launchctl /usr/libexec/ApplicationFirewall/socketfilterfw)

same() { # want, got
  [[ $2 == $1 ]] && print "ok    $1" || { print "FAIL  want: $1\n      got:  $2"; fails+=1; }
}

# In a subshell that has defined its stubs: stubs every other tool, then runs mac-check there,
# so its job health exit trap runs when the subshell ends, as at the end of a real run.
run_mac_check() {
  for tool in $tools; (( ${+functions[$tool]} )) || functions[$tool]=:
  set --
  source $mac_check
}

updates() { # expected Automatic updates line, then KEY=value for each key present
  local want=$1 got; shift
  got=$(
    typeset -A prefs
    for kv; prefs[${kv%%=*}]=${kv#*=}
    defaults() {
      [[ $1 == read && $2 == /Library/Preferences/com.apple.SoftwareUpdate ]] || return 1
      (( ${+prefs[$3]} )) && print -- $prefs[$3]
    }
    run_mac_check
  )
  same $want ${(M)${(f)got}:#(PASS|FAIL)  Automatic updates:*}
}

on=(AutomaticCheckEnabled=1 AutomaticDownload=1 CriticalUpdateInstall=1 ConfigDataInstall=1)
updates "PASS  Automatic updates: check, download, security responses and macOS installs on" \
  $on AutomaticallyInstallMacOSUpdates=1
updates "FAIL  Automatic updates: AutomaticallyInstallMacOSUpdates is off" \
  $on AutomaticallyInstallMacOSUpdates=0
updates "FAIL  Automatic updates: AutomaticCheckEnabled, AutomaticallyInstallMacOSUpdates are off" \
  ${on:#AutomaticCheckEnabled=*} AutomaticCheckEnabled=0 AutomaticallyInstallMacOSUpdates=0
# macOS leaves AutomaticCheckEnabled out while checking is at its default, on.
updates "PASS  Automatic updates: check, download, security responses and macOS installs on" \
  ${on:#AutomaticCheckEnabled=*} AutomaticallyInstallMacOSUpdates=1
# Absent, macOS installs updates only when asked, so it still fails.
updates "FAIL  Automatic updates: AutomaticallyInstallMacOSUpdates is off" $on
updates "FAIL  Automatic updates: ConfigDataInstall is off" \
  ${on:#ConfigDataInstall=*} AutomaticallyInstallMacOSUpdates=1

notifications() { # expected Notifications line, then authorization, alerts, alert style
  local want=$1 got
  got=$(
    local authorization=$2 alerts=$3 style=$4
    terminal-notifier() { # the lines of terminal-notifier 3.1's -diagnose that mac-check reads
      [[ $* == -diagnose ]] || return 64
      [[ -n $authorization ]] || { print "Usage: terminal-notifier -[message|list|remove]"; return 1; }
      print -l -- "terminal-notifier 3.1.0" "  authorization       $authorization" \
        "  alerts              $alerts" "  alert style         $style" "" "Problems found:"
      return 3
    }
    run_mac_check
  )
  same $want ${(M)${(f)got}:#(PASS|FAIL)  Notifications:*}
}

settings="System Settings > Notifications > terminal-notifier"
notifications "PASS  Notifications: terminal-notifier may alert (banners)" authorized enabled banners
notifications "PASS  Notifications: terminal-notifier may alert (alerts (stay until dismissed))" \
  authorized enabled "alerts (stay until dismissed)"
# How macOS muted it on 2026-12-05: every job's notification said "Notifications are turned off".
notifications "FAIL  Notifications: off for terminal-notifier (authorization denied), so no failure alerts anyone (turn on Allow notifications in $settings)" \
  denied enabled banners
notifications "FAIL  Notifications: off for terminal-notifier (authorization provisional), so no failure alerts anyone (turn on Allow notifications in $settings)" \
  provisional enabled banners
notifications "FAIL  Notifications: terminal-notifier never asked to notify, so no failure alerts anyone (run terminal-notifier -message test and allow it)" \
  "not requested yet" enabled banners
notifications "FAIL  Notifications: terminal-notifier shows nothing on screen (alert style none; pick Banners in $settings)" \
  authorized enabled none
notifications "FAIL  Notifications: terminal-notifier shows nothing on screen (alert style banners; pick Banners in $settings)" \
  authorized disabled banners
# An older terminal-notifier has no -diagnose: nothing to read, so it fails.
notifications "FAIL  Notifications: off for terminal-notifier (authorization unknown), so no failure alerts anyone (turn on Allow notifications in $settings)"

agent_home=$JOB_HEALTH_DIR/agent-home no_agent_home=$JOB_HEALTH_DIR/no-agent-home
mkdir -p $agent_home/Library/LaunchAgents $no_agent_home/Library/LaunchAgents
touch $agent_home/Library/LaunchAgents/org.nix-community.home.herdr-server.plist

herdr_line() { # expected herdr server line ("" for none), the audit sessions of the server and
  # the login, then the HOME to run in (one with the login agent)
  local want=$1 got
  got=$(
    local server_asid=$2 login_asid=$3
    HOME=${4:-$agent_home}
    herdr() { [[ $* == "status server --json" ]] && print -r -- '{"running":true,"socket":"/tmp/x.sock"}'; }
    lsof() { [[ $* == "-t -a -c herdr -- /tmp/x.sock" ]] && print 4242; }
    launchctl() {
      [[ $1 == print && $2 == gui/<-> ]] || return 113
      print -l -- "$2 = {" "	security context = {" "		asid = $login_asid"
    }
    python3() { [[ $1 == -I && $2 == -c && $4 == 4242 ]] && print $server_asid; }
    run_mac_check
  )
  got=${(M)${(f)got}:#(PASS|FAIL)  herdr server:*}
  same "${want:-no herdr server line}" "${got:-no herdr server line}"
}

herdr_line "PASS  herdr server: pid 4242, in the login session, started from a terminal there" 100021 100021
# An account without the login agent (herdrLoginSession off, one reached only over SSH) runs its
# server outside the login session by design, so there is nothing to check.
herdr_line "" 100148 100021 $no_agent_home
# The server the MacBook's herdr started over SSH on 2026-12-08.
herdr_line "FAIL  herdr server: pid 4242 runs outside the login session (started over SSH or by a background job), so its panes can't use the login keychain, gh or Touch ID. Fix: herdr server stop (it ends every pane; herdr brings the layout back), then herdr in a new WezTerm window" \
  100148 100021

# Job health, from the last run above, where the stubs make most checks fail.
health=$JOB_HEALTH_DIR/mac-check.json
jq -e '.label == "mac-check" and .ok == false and .every_minutes == 1440
  and (.summary | test("^[0-9]+/11 pass, FAIL: .*herdr server, Notifications$"))
  and (.log | endswith("/Library/Logs/mac-check.log"))' $health >/dev/null &&
  print "ok    job health names the failing checks" ||
  { print "FAIL  job health names the failing checks\n      got:  $(<$health)"; fails+=1; }

(( fails == 0 ))
