#!/bin/zsh
# Checks home/bin/bar against a stub launchctl and a stub mac-fix beside a copy of it, in a temp
# HOME, so nothing reaches the Mac's launchd. Run: zsh home/bin/bar.test.zsh
emulate -L zsh
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
mkdir -p $tmp/bin $tmp/home
cp ${0:A:h}/bar $tmp/bin/bar
for name in launchctl mac-fix; do
  print -rl -- "#!$zsh_bin -f" "print -r -- \"$name \$*\" >>$tmp/calls" \
    "[[ $name != launchctl || \$1 != print ]] || exit \${STUB_LOADED:-0}" >$tmp/bin/$name
  chmod +x $tmp/bin/$name
done
integer failed
check() { # description: passes when the last command's status was 0
  if (( $? == 0 )); then print -r -- "ok    $1"
  else print -r -- "FAIL  $1"; print -r -- "      out: $out"; print -r -- "      calls: $(<$tmp/calls)"; failed=1
  fi
}
run() { : >$tmp/calls; out=$(HOME=$tmp/home PATH=$tmp/bin:/usr/bin:/bin $zsh_bin -f $tmp/bin/bar "$@" 2>&1); st=$? }
readonly off=$tmp/home/.local/state/bar-off job=gui/$UID/org.nix-community.home.sketchybar

run
(( st == 0 )) && [[ $out == on ]]
check "bar with no file says on"
run off
(( st == 0 )) && [[ -e $off && $(<$tmp/calls) == "launchctl print $job"$'\n'"launchctl bootout $job" ]]
check "bar off makes the file and boots the running bar out"
run
[[ $out == "off ('bar on' brings it back)" ]]
check "bar then says off"
STUB_LOADED=113 run off
(( st == 0 )) && [[ -e $off && $(<$tmp/calls) == "launchctl print $job" ]]
check "bar off again, with the bar not loaded, only keeps the file"
run on
(( st == 0 )) && [[ ! -e $off && $(<$tmp/calls) == "mac-fix bar" ]]
check "bar on removes the file and hands over to mac-fix bar"
run sideways
(( st == 2 )) && [[ $out == "usage: bar [on|off]" ]]
check "anything else is a usage error"
exit $failed
