#!/bin/zsh
# Runs mac-update --scheduled against stubbed package managers: a step that fails holds back
# only itself, and the run says what failed and exits 1.
# Run: zsh home/bin/mac-update.test.zsh
# Every tool mac-update calls is a function here, which zsh runs before anything on PATH, so
# no real package manager runs and a broken stub fails instead of reaching the real tool. HOME
# is a scratch folder, so the system-owner check is a stub too.
emulate -L zsh
mac_update=${0:A:h}/mac-update
integer fails=0 commits_waiting=0 # dotfiles commits a rebuild would apply
scratch=$(mktemp -d)
trap 'rm -rf -- "${scratch:?}"' EXIT
mkdir -p $scratch/.dotfiles/home/bin
print -l '#!/bin/sh' 'exit 0' >$scratch/.dotfiles/home/bin/mac-system-owner
chmod +x $scratch/.dotfiles/home/bin/mac-system-owner
print '{"deployDays": []}' >$scratch/config.json

# One scheduled run. Each argument is a brew command that fails, such as "upgrade --cask
# proxyman": any brew call holding all of its words fails, as Homebrew does when one of the
# casks it was given fails. Leaves the run's exit status in $scratch/status, and each package
# manager call and notification in $scratch/calls, and its job health result in
# $scratch/job-health/mac-update.json.
run() {
  local -a failing=("$@")
  : >$scratch/calls
  (
    # USER as launchd sets it: the nix flake check build runs without one.
    export HOME=$scratch DOTFILES_LOCAL_CONFIG=$scratch/config.json JOB_HEALTH_DIR=$scratch/job-health
    export USER=${USER:-$(id -un)}
    brew() {
      local -a args=("$@") words
      local entry
      print -r -- "brew $*" >>$scratch/calls
      [[ $1 == outdated ]] && print -l 1password codex proxyman
      for entry in $failing; do
        words=(${(z)entry})
        (( ${#words:|args} )) || return 1
      done
    }
    npm() { [[ $1 == ls ]] || print -r -- "npm $*" >>$scratch/calls; }
    uv() { [[ $2 == list ]] || print -r -- "uv $*" >>$scratch/calls; }
    git() { [[ $3 == rev-list ]] && print $commits_waiting; true; }
    terminal-notifier() { print -r -- "notify ${@[-1]}" >>$scratch/calls; }
    set -- --scheduled
    source $mac_update
  ) >/dev/null 2>&1
  print $? >$scratch/status
}

check() { # description, then a pattern that must (or, after !, must not) match a line of calls
  local what=$1 want=0
  shift
  [[ $1 == '!' ]] && { want=1; shift; }
  grep -qE -- "$1" $scratch/calls
  (( $? == want )) && print "ok    $what" || { print "FAIL  $what"; fails+=1; }
}

health() { # description, then a pattern the run's job health file must match
  grep -qE -- "$2" $scratch/job-health/mac-update.json 2>/dev/null &&
    print "ok    $1" || { print "FAIL  $1"; fails+=1; }
}

exits() { # expected exit status
  local got=$(<$scratch/status)
  [[ $got == $1 ]] && print "ok    exits $1" || { print "FAIL  exits $got, want $1"; fails+=1; }
}

run
exits 0
check "upgrades the formulae" '^brew upgrade --formula$'
check "upgrades each outdated cask" '^brew upgrade --cask (.* )?codex( |$)'
check "leaves 1Password to a run at the desk" ! '^brew upgrade --cask (.* )?1password( |$)'
check "updates the npm globals" '^npm install --global .*vercel@latest'
check "upgrades uv's Pythons" '^uv python upgrade$'
check "says nothing failed" ! '^notify Failed'
health "job health says the run passed" '"ok":true,.*"summary":"[0-9]+ packages updated"'

# Proxyman asks for a password to replace its helper, which a scheduled run can't give.
run "upgrade --cask proxyman"
exits 1
check "upgrades the other casks" '^brew upgrade --cask (.* )?codex( |$)'
check "still updates the npm globals" '^npm install --global '
check "still upgrades uv's Pythons" '^uv python upgrade$'
check "names the cask that failed" '^notify Failed: proxyman\.'
health "job health names the cask that failed" '"ok":false,.*"summary":"failed: proxyman"'

run "update --quiet"
exits 1
check "upgrades with the package data it has" '^brew upgrade --formula$'
check "names brew update" '^notify Failed: brew update\.'

run "upgrade --formula" "upgrade --cask codex"
exits 1
check "names every step that failed" '^notify Failed: Homebrew formulae, codex\.'

# Each notification posted in mac-update's group replaces the last, so all of it goes in one.
commits_waiting=2
run "upgrade --cask proxyman"
check "says what failed" '^notify Failed: proxyman\.'
check "and, in the same notification, that a rebuild waits" '^2 dotfiles update\(s\) waiting'
got=$(grep -c '^notify ' $scratch/calls)
[[ $got == 1 ]] && print "ok    one notification" || { print "FAIL  $got notifications, want 1"; fails+=1; }

(( fails == 0 ))
