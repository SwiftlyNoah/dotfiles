#!/bin/zsh
# Checks mac-check's Automatic updates, Notifications, herdr server and Studio watch lines
# against stubbed SoftwareUpdate preferences, terminal-notifier answers, audit sessions and
# studio-watch job health, and the result it leaves in job health.
# Run: zsh home/bin/mac-check.test.zsh
# Every tool mac-check calls is a function here, which zsh runs before anything on PATH, so
# no real check runs and a broken stub fails instead of reaching the real tool. It runs under
# sandbox-exec too (home/lib/test-sandbox.zsh), which refuses terminal-notifier, osascript and
# outbound connections, or, inside a nix build, as a build user that its canary proves can reach
# no one's session or files. Job health and the settings (DOTFILES_LOCAL_CONFIG) are temp files,
# and the herdr server lines get a temp HOME, with or without the herdr-server login agent.
emulate -L zsh
source ${0:A:h:h}/lib/test-sandbox.zsh
test_sandbox $0 "$@"
test_sandbox_canary
zmodload -F zsh/datetime b:strftime p:EPOCHSECONDS
mac_check=${0:A:h}/mac-check
export JOB_HEALTH_DIR=$(mktemp -d)
export DOTFILES_LOCAL_CONFIG=$JOB_HEALTH_DIR/config.json
print '{"studioWatch": null}' >$DOTFILES_LOCAL_CONFIG
trap 'rm -rf $JOB_HEALTH_DIR' EXIT
integer fails=0
tools=(defaults fdesetup pmset sysadminctl tmutil df git profiles scutil terminal-notifier herdr lsof ps python3
  launchctl sysctl /usr/libexec/ApplicationFirewall/socketfilterfw)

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

time_machine() { # expected Time Machine line, what tmutil latestbackup prints, the Destinations dates
  local want=$1 got
  got=$(
    local tm_latest=$2; shift 2; local -a dates=("$@")
    tmutil() { [[ $1 == latestbackup && -n $tm_latest ]] && print -- $tm_latest; [[ $1 == latestbackup ]] || return 0; }
    defaults() {
      [[ $1 == read && $2 == /Library/Preferences/com.apple.TimeMachine && $3 == Destinations ]] || return 1
      print -l -- "(" "    {" "        ReferenceLocalSnapshotDate = \"$(strftime %Y-%m-%d $EPOCHSECONDS) 23:59:59 +0000\";"
      print -- "        SnapshotDates =         ("
      local d; for d in $dates; print -- "            \"$d +0000\","
      print -l -- "        );" "    }" ")"
    }
    run_mac_check
  )
  same $want ${(M)${(f)got}:#(PASS|FAIL)  Time Machine:*}
}

today=$(strftime %Y-%m-%d $EPOCHSECONDS)
old_day=$(strftime %Y-%m-%d $(( EPOCHSECONDS - 10 * 86400 )))
# Without Full Disk Access tmutil prints nothing: the preferences' newest backup counts, not the
# local snapshot reference date.
time_machine "PASS  Time Machine: last backup $today (0 days ago)" "" "$old_day 12:00:00" "$today 00:00:01"
time_machine "FAIL  Time Machine: last backup $old_day (10 days ago)" "" "$old_day 12:00:00"
time_machine "FAIL  Time Machine: no completed backup found (is the backup disk connected?)" ""
# With Full Disk Access tmutil's own answer is used.
time_machine "PASS  Time Machine: last backup $today (0 days ago)" \
  "/Volumes/Time Machine/Backups.backupdb/x/$today-101500" "$old_day 12:00:00"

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

studio_watch() { # expected Studio watch line ("" for none), then this Mac's LocalHostName, and
  # studio-watch's job health: ok (or "none" for no file), minutes since it ran, minutes awake;
  # then its job in launchd: its last exit code ("never" for none yet, "unloaded" for no job)
  local want=$1 got
  got=$(
    local name=$2 ok=$3 ran=$4 awake_minutes=$5 exit_code=${6:-0} stamp summary
    print '{"studioWatch": {"host": "Test-Laptop", "notify": null, "tailscale": null}}' >$DOTFILES_LOCAL_CONFIG
    if [[ $ok == none ]]; then
      rm -f $JOB_HEALTH_DIR/studio-watch.json
    else
      # What studio-watch writes: "ok" (or a note) when it passes, its first problem when not.
      [[ $ok == true ]] && summary=ok || summary="peer-missing: the enrolled Tailscale node is gone"
      strftime -s stamp '%Y-%m-%dT%H:%M:%S%z' $(( EPOCHSECONDS - ran * 60 ))
      print -r -- "{\"v\":1,\"label\":\"studio-watch\",\"ok\":$ok,\"ran_at\":\"${stamp[1,-3]}:${stamp[-2,-1]}\",\"summary\":\"$summary\",\"failing_since\":null,\"every_minutes\":5,\"log\":null}" \
        >$JOB_HEALTH_DIR/studio-watch.json
    fi
    launchctl() {
      [[ $1 == print && $2 == gui/$UID/org.nix-community.home.studio-watch && $exit_code != unloaded ]] || return 113
      print -r -- "gui/$UID/org.nix-community.home.studio-watch = {"
      print -r -- $'\tstate = not running'
      [[ $exit_code == never ]] && print -r -- $'\tlast exit code = (never exited)' ||
        print -r -- $'\tlast exit code = '$exit_code
      print -r -- "}"
    }
    scutil() { [[ $* == "--get LocalHostName" ]] && print -r -- $name; }
    sysctl() {
      [[ $* == "-n kern.waketime kern.boottime" ]] || return 1
      print -r -- "{ sec = $(( EPOCHSECONDS - awake_minutes * 60 )), usec = 0 } Wed Dec 16 03:00:00 2026"
      print -r -- "{ sec = 1000, usec = 0 } Thu Jan  1 00:16:40 1970"
    }
    run_mac_check
  )
  got=${(M)${(f)got}:#(PASS|FAIL)  Studio watch:*}
  same "${want:-no Studio watch line}" "${got:-no Studio watch line}"
}

studio_watch "" Other-Mac true 3 600
studio_watch "PASS  Studio watch: ran 3 min ago: ok" test-laptop true 3 600
studio_watch "PASS  Studio watch: ran 3 min ago: ok" Test-Laptop true 3 600 never
studio_watch "FAIL  Studio watch: no job health (has the studio-watch job run? ~/Library/Logs/studio-watch.log)" \
  Test-Laptop none 0 600
studio_watch "FAIL  Studio watch: failing: peer-missing: the enrolled Tailscale node is gone (studio-watch status)" \
  Test-Laptop false 3 600
studio_watch "FAIL  Studio watch: last ran 120 min ago, so the job isn't running (launchctl list | grep studio-watch)" \
  Test-Laptop true 120 600
# Just after a wake the job hasn't had its turn yet: a stale file passes until 15 minutes on,
# as long as launchd still has the job and its last run didn't fail.
studio_watch "PASS  Studio watch: ran 120 min ago: ok" Test-Laptop true 120 5
# mac-check runs at 21:00 or, with the MacBook asleep then, at wake: a job that is gone or broken
# fails it then too, or it would pass for as long as the MacBook sleeps through 21:00.
studio_watch "FAIL  Studio watch: its job isn't loaded in launchd (rebuild the dotfiles here, or launchctl list | grep studio-watch)" \
  Test-Laptop true 120 5 unloaded
studio_watch "FAIL  Studio watch: its job isn't loaded in launchd (rebuild the dotfiles here, or launchctl list | grep studio-watch)" \
  Test-Laptop true 3 600 unloaded
studio_watch "FAIL  Studio watch: its job last exited 127, so its job health is from an earlier run (~/Library/Logs/studio-watch.log)" \
  Test-Laptop true 120 5 127
print '{"studioWatch": null}' >$DOTFILES_LOCAL_CONFIG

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
