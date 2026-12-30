#!/bin/zsh
# Checks home/bin/mac-fix: each fix against stubs, each in a dry run, the root steps, the bar's
# hold-off around Noah's Mac's guard and Hammerspoon's watchdog, a fix that isn't one, and the log.
# Run: zsh home/bin/mac-fix.test.zsh
# mac-fix runs as its own zsh -f with PATH set to a temp bin folder holding only stubs (launchctl,
# pgrep, pkill, killall, sudo, open, hs, sketchybar, blueutil, agent-browser-doctor) and jq, so no
# folder with a real one is on it and a broken stub fails instead of reaching the Mac. Each stub
# records its arguments and keeps its state in a temp folder. HOME and MAC_FIX_LOG point there
# too, and MAC_FIX_PAUSE=0 makes every wait instant. Device names and addresses are made up.
emulate -L zsh
zmodload zsh/datetime
script=${0:A:h}/mac-fix
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export STUB_CALLS=$tmp/calls STUB_STATE=$tmp/state
readonly S=$tmp/state agents=$tmp/home/Library/LaunchAgents nl=$'\n'
readonly bar=org.nix-community.home.sketchybar mac=org.nix-community.home.noahs-mac
readonly login=org.nix-community.home.login-hammerspoon
readonly guard_file="$tmp/home/Library/Application Support/Noah's Mac/bar-guard.json"
readonly watchdog_file=$tmp/home/.local/state/bar-watchdog.json
log=$tmp/logs/mac-fix.log
mkdir -p $tmp/bin $tmp/empty
ln -s ${commands[jq]:?jq is needed for the tests} $tmp/bin/jq

stub() { # name, body: a zsh script that first records its arguments
  print -rl -- "#!$zsh_bin -f" 'zmodload -F zsh/files b:zf_rm' "print -r -- \"$1 \$*\" >>\$STUB_CALLS" $2 >$tmp/bin/$1
  chmod +x $tmp/bin/$1
}
# launchctl: a job is loaded while $S/jobs/<label> holds its state, and disabled while
# <label>.disabled is there. kickstart fails with STUB_KICK, and leaves the job in STUB_STARTS.
stub launchctl '
jobs=$STUB_STATE/jobs
case $1 in
  managername) [[ -n ${STUB_SESSION-Aqua} ]] || exit 1; print -r -- ${STUB_SESSION-Aqua} ;;
  print)
    [[ -f $jobs/${2:t} ]] || { print -u2 -r -- "Could not find service \"${2:t}\""; exit 113; }
    print -rl -- "$2 = {" $'\''\tactive count = 1'\'' $'\''\tstate = '\''"$(<$jobs/${2:t})" \
      $'\''\tendpoints = {'\'' $'\''\t\tstate = active'\'' $'\''\t}'\'' "}" ;;
  print-disabled)
    print -r -- "disabled services = {"
    for f in $jobs/*.disabled(N); print -r -- $'\''\t"'\''${f:t:r}'\''" => disabled'\''
    print -rl -- $'\''\t"com.example.other" => enabled'\'' "}" ;;
  kickstart)
    [[ -f $jobs/${@[-1]:t} ]] || exit 113
    (( ${STUB_KICK:-0} )) && exit $STUB_KICK
    print -r -- ${STUB_STARTS:-running} >$jobs/${@[-1]:t} ;;
  bootstrap)
    [[ -f $jobs/${3:t:r}.disabled ]] && { print -u2 "Bootstrap failed: 119: Service is disabled"; exit 119; }
    print -r -- running >$jobs/${3:t:r} ;;
  enable) zf_rm -f $jobs/${2:t}.disabled ;;
  *) exit 64 ;;
esac'
# Hammerspoon runs while $S/hs-running is there: open makes it, pkill removes it (with
# STUB_HS_STUCK, only pkill -9 does). hs answers with STUB_HS, sketchybar with STUB_BAR.
stub pgrep '[[ -e $STUB_STATE/hs-running ]]'
stub pkill '[[ -n ${STUB_HS_STUCK:-} && $1 != -9 ]] || zf_rm -f $STUB_STATE/hs-running'
stub open ': >$STUB_STATE/hs-running'
readonly hs_body='exit ${STUB_HS:-0}'
stub hs $hs_body
stub sketchybar 'exit ${STUB_BAR:-0}'
stub sudo 'exit ${STUB_SUDO:-0}'
stub killall 'exit 0'
stub agent-browser-doctor 'print -r -- "OK    Test Browser: 1Password enabled"
exit ${STUB_DOCTOR:-0}'
# blueutil: the power in $S/bt/power (STUB_STUCK keeps it from turning on), the paired and nearby devices
# in paired.json and inquiry.json, and a device is connected while $S/bt/connected-<address> is
# there, which --connect makes unless STUB_NO_CONNECT.
readonly blueutil_body='
bt=$STUB_STATE/bt
case $1 in
  --power)
    if (( $# == 1 )); then print -r -- "$(<$bt/power)"
    elif [[ -z ${STUB_STUCK:-} || $2 == 0 ]]; then print -r -- $2 >$bt/power
    fi ;;
  --paired) print -r -- "$(<$bt/paired.json)" ;;
  --inquiry) print -r -- "$(<$bt/inquiry.json)" ;;
  --connect) [[ -n ${STUB_NO_CONNECT:-} ]] && { print -u2 "Failed to connect"; exit 1; }; : >$bt/connected-$2 ;;
  --is-connected) [[ -e $bt/connected-$2 ]] && print 1 || print 0 ;;
esac'
stub blueutil $blueutil_body

integer fails=0 st
# expect <what>, right after a test: passes when the test succeeded.
expect() {
  if (( $? == 0 )); then
    print -- "ok    $1"
  else
    print -r -- "FAIL  $1"
    print -r -- "      exit $st${nl}      out: ${out//$nl/$nl           }${nl}      err: $err"
    print -r -- "      calls: ${(j:; :)${(f)"$(calls)"}}${nl}      log: ${(j:; :)${(f)"$(logged)"}}"
    fails+=1
  fi
}
calls() { [[ -f $STUB_CALLS ]] && print -r -- "$(<$STUB_CALLS)"; }
logged() { [[ -f $log ]] && print -r -- "$(<$log)"; }
# The calls that could change something: all but the reads (launchctl's, pgrep, the bar's query
# and blueutil's lists and states).
changes() {
  local line
  for line in ${(f)"$(calls)"}; do
    [[ $line == (launchctl\ (managername|print|print-disabled)(|\ *)|pgrep\ *|sketchybar\ --query\ *|blueutil\ (--power|--paired\ *|--inquiry\ *|--is-connected\ *)) ]] ||
      print -r -- $line
  done
}
count() { print -r -- ${#${(M)${(f)"$(calls)"}:#$1}}; } # how many calls were exactly this
fresh() { # a Mac where the bar, Noah's Mac and Hammerspoon run, and Bluetooth is on with nothing paired
  rm -rf "${S:?}" $STUB_CALLS $tmp/logs $tmp/home
  mkdir -p $S/jobs $S/bt $agents ${guard_file:h} ${watchdog_file:h}
  print running >$S/jobs/$bar
  print running >$S/jobs/$mac
  print "not running" >$S/jobs/$login
  : >$agents/$bar.plist
  : >$S/hs-running
  print 1 >$S/bt/power
  print '[]' >$S/bt/paired.json
  print '[]' >$S/bt/inquiry.json
}
run() { # mac-fix's arguments; sets $st, $out and $err
  PATH=${run_path:-$tmp/bin} HOME=$tmp/home MAC_FIX_LOG=$log MAC_FIX_PAUSE=0 \
    $zsh_bin -f $script "$@" >$tmp/out 2>$tmp/err
  st=$?
  out=$(<$tmp/out) err=$(<$tmp/err)
}
readonly stamp='[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}'
readonly daemons='killall VDCAssistant AppleCameraAssistant UVCAssistant cameracaptured'
readonly dry="Dry run: I'll show each command and run none."

# The list, and what isn't a fix.
fresh; run list
(( st == 0 )) && [[ $out == *"mac-fix camera "*"mac-fix bluetooth "*"mac-fix bluetooth pair <name>"*"mac-fix bar "*"mac-fix audio "*"mac-fix browser "* ]]
expect "list names every fix"
[[ -z $(calls) && ! -e $log ]]
expect "list runs nothing and logs nothing"
run
(( st == 0 )) && [[ $out == *"mac-fix bar "* ]]
expect "no fix at all lists them"
fresh; run reboot
(( st == 2 )) && [[ -z $out && $err == "mac-fix: there is no fix called \"reboot\". These are the fixes:${nl}mac-fix camera "* ]]
expect "an unknown fix exits 2 and says so, with the list"
[[ -z $(calls) && ! -e $log ]]
expect "an unknown fix runs nothing and logs nothing"
run camera now
(( st == 2 )) && [[ $err == "usage: mac-fix camera"* && -z $(calls) ]]
expect "a fix with words after it exits 2"
run bluetooth reset
(( st == 2 )) && [[ $err == "usage: mac-fix bluetooth"* && -z $(calls) ]]
expect "bluetooth with a word other than pair exits 2"

# Every fix in a dry run: the commands shown, nothing changed, nothing logged.
for fix in camera audio bluetooth "bluetooth pair Test Mouse" bar browser "camera --sudo" "audio --sudo" "bluetooth --sudo"; do
  fresh; run ${=fix} --dry-run
  (( st == 0 )) && [[ $out == "$dry"* && -z $(changes) && ! -e $log ]]
  expect "$fix --dry-run changes nothing and logs nothing"
done
fresh; run camera --dry-run
[[ $out == "$dry${nl}This needs your password, so I didn't run it: sudo $daemons${nl}"* ]]
expect "camera --dry-run prints the root step"
fresh; run camera --sudo --dry-run
[[ $out == "$dry${nl}would run: sudo $daemons${nl}"* ]]
expect "camera --sudo --dry-run shows sudo"
fresh; run audio --dry-run --sudo
[[ $out == "$dry${nl}would run: sudo killall coreaudiod${nl}"* ]]
expect "audio --dry-run --sudo shows sudo: the flags go in any order"
fresh; run bluetooth --dry-run
[[ $out == "$dry${nl}would run: blueutil --power 0${nl}would run, while Bluetooth reads as off: blueutil --power 1" && -z $(calls) ]]
expect "bluetooth --dry-run shows the power cycle and asks Bluetooth nothing"
fresh; run bluetooth --sudo --dry-run
[[ $out == "$dry${nl}would run: sudo killall bluetoothd${nl}would run, while Bluetooth reads as off: blueutil --power 1" ]]
expect "bluetooth --sudo --dry-run shows the daemon restart in place of the power cycle"
fresh; run bluetooth pair Test Mouse --dry-run
[[ $out == *"would look for \"Test Mouse\" in: blueutil --paired --format json"*"blueutil --connect"*"blueutil --inquiry 10"*"blueutil --pair <address>"* && -z $(calls) ]]
expect "bluetooth pair --dry-run shows each step and asks Bluetooth nothing"
fresh; run bar --dry-run
[[ $out == "$dry${nl}would run: launchctl kickstart -k gui/$UID/$bar${nl}would wait up to 10 seconds for the bar to come back${nl}would run: hs -q -t 5 -c 'BarPrivacy.push(true)'" ]]
expect "bar --dry-run shows the restart, the wait and the Hammerspoon nudge"
[[ $(calls) == "launchctl managername${nl}launchctl print gui/$UID/$bar${nl}launchctl print gui/$UID/$mac${nl}pgrep -xq -U $UID Hammerspoon" ]]
expect "bar --dry-run only reads launchd and pgrep"
fresh; rm $S/jobs/$bar; : >$S/jobs/$bar.disabled; rm $S/hs-running; run bar --dry-run
[[ $out == "$dry${nl}would run: launchctl enable gui/$UID/$bar${nl}would run: launchctl bootstrap gui/$UID $agents/$bar.plist${nl}"*"would run: open -g -j -a Hammerspoon" && -z $(changes) ]]
expect "bar --dry-run shows what it would do on this Mac: here, load a disabled job and open Hammerspoon"
fresh; run browser --dry-run
[[ $out == "$dry${nl}would run: agent-browser-doctor --fix" && -z $(calls) ]]
expect "browser --dry-run shows the doctor"

# The root steps: printed, never run, without --sudo; run through sudo with it.
fresh; run camera
(( st == 0 )) && [[ $out == "This needs your password, so I didn't run it: sudo $daemons${nl}Paste that, or run: mac-fix camera --sudo${nl}Then turn the camera off and on in the call"* && -z $(calls) ]]
expect "camera prints sudo killall for the camera daemons and runs nothing"
[[ $(logged) =~ "^$stamp camera: printed for you to run: sudo $daemons\$" ]]
expect "camera logs the printed step"
fresh; run camera --sudo
(( st == 0 )) && [[ $(calls) == "sudo $daemons" && $out == "running: sudo $daemons${nl}Then turn"* ]]
expect "camera --sudo runs it through sudo"
[[ $(logged) =~ "^$stamp camera: sudo $daemons: ok\$" ]]
expect "the log has one line: the time, the fix, the command and ok"
fresh; STUB_SUDO=1 run camera --sudo
(( st == 1 )) && [[ $(logged) == *" camera: sudo $daemons: failed (exit 1)" && $out != *"Then turn"* ]]
expect "a refused sudo fails the fix and is logged"
fresh; run audio
(( st == 0 )) && [[ $out == *"sudo killall coreaudiod"* && -z $(calls) && $(logged) == *" audio: printed for you to run: sudo killall coreaudiod" ]]
expect "audio prints sudo killall coreaudiod and runs nothing"
fresh; run audio --sudo
(( st == 0 )) && [[ $(calls) == "sudo killall coreaudiod" && $(logged) == *" audio: sudo killall coreaudiod: ok" ]]
expect "audio --sudo restarts coreaudiod through sudo"
for fix in camera audio "camera --sudo" "audio --sudo" bluetooth "bluetooth --sudo" bar browser; do
  fresh; run ${=fix}
  (( ! $(count "killall*") )) && [[ $fix == *--sudo || $(changes) != *sudo* ]]
  expect "$fix never runs killall itself, and sudo only with --sudo"
done

# Bluetooth.
fresh; run bluetooth
(( st == 0 )) && [[ $(calls) == "blueutil --power 0${nl}blueutil --power${nl}blueutil --power 1${nl}blueutil --power" ]]
expect "bluetooth turns the power off, then on, and checks it"
[[ $out == *"Bluetooth is on."*"mac-fix bluetooth pair <name>"*"mac-fix bluetooth --sudo" ]]
expect "bluetooth says it is on and what to try next"
[[ $(logged) =~ "^$stamp bluetooth: blueutil --power 0: ok$nl$stamp bluetooth: blueutil --power 1: ok\$" ]]
expect "bluetooth logs each change"
fresh; STUB_STUCK=1 run bluetooth
(( st == 1 )) && [[ $out == *"Bluetooth didn't come back on."*"mac-fix bluetooth --sudo" && $(logged) == *" bluetooth: Bluetooth didn't come back on" ]]
expect "Bluetooth that won't come back on fails, says so, and points to the daemon"
(( $(count "blueutil --power 1") == 3 ))
expect "it asks three times"
fresh; run bluetooth --sudo
(( st == 0 )) && [[ $(calls) == "sudo killall bluetoothd${nl}blueutil --power" && $out == *"Bluetooth is on."* && $out != *"bluetooth --sudo"* ]]
expect "bluetooth --sudo restarts the daemon in place of the power cycle"
fresh; rm $tmp/bin/blueutil; run bluetooth
(( st == 1 )) && [[ $out == "blueutil isn't installed."*"sudo killall bluetoothd"* && -z $(calls) ]]
expect "without blueutil, bluetooth fails, says so and prints the daemon restart"
fresh; run bluetooth --sudo
(( st == 0 )) && [[ $(calls) == "sudo killall bluetoothd" ]]
expect "without blueutil, bluetooth --sudo still restarts the daemon"
fresh; run bluetooth pair Test Mouse
(( st == 1 )) && [[ $out == "blueutil isn't installed."* && -z $(calls) ]]
expect "without blueutil, pair fails and says so"
stub blueutil $blueutil_body

# Pairing, by name.
mouse='{"address":"aa-bb-cc-00-00-01","name":"Test Mouse","connected":false,"paired":true}'
board='{"address":"aa-bb-cc-00-00-02","name":"Test Keyboard","connected":true,"paired":true}'
pad='{"address":"aa-bb-cc-00-00-03","name":"Test Mousepad","connected":false,"paired":true}'
fresh; print -r -- "[$mouse,$board]" >$S/bt/paired.json; run bluetooth pair test KEYBOARD
(( st == 0 )) && [[ $out == "Test Keyboard is already connected." && -z $(changes) && $(logged) == *" bluetooth: Test Keyboard was already connected" ]]
expect "pair: a connected device, found by its name in any case and in several words, is left alone"
fresh; print -r -- "[$mouse,$board]" >$S/bt/paired.json; run bluetooth pair mouse
(( st == 0 )) && [[ $(changes) == "blueutil --connect aa-bb-cc-00-00-01" && $out == *"Test Mouse is connected." && $(logged) == *" bluetooth: blueutil --connect aa-bb-cc-00-00-01: ok" ]]
expect "pair: a paired device found by part of its name is connected"
fresh; print -r -- "[$mouse,$pad]" >$S/bt/paired.json; run bluetooth pair test mouse
(( st == 0 )) && [[ $(changes) == "blueutil --connect aa-bb-cc-00-00-01" ]]
expect "pair: an exact name wins over a longer one that contains it"
fresh; print -r -- "[$mouse,$pad]" >$S/bt/paired.json; run bluetooth pair mou
(( st == 1 )) && [[ $out == "More than one paired device matches \"mou\":${nl}  Test Mouse${nl}  Test Mousepad${nl}"* && -z $(changes) ]]
expect "pair: a name that matches two devices names both and changes nothing"
fresh; print -r -- "[$mouse]" >$S/bt/paired.json; print -r -- "[$mouse]" >$S/bt/inquiry.json; STUB_NO_CONNECT=1 run bluetooth pair Test Mouse
[[ $(changes) == "blueutil --connect aa-bb-cc-00-00-01${nl}blueutil --unpair aa-bb-cc-00-00-01${nl}blueutil --pair aa-bb-cc-00-00-01${nl}blueutil --connect aa-bb-cc-00-00-01" ]]
expect "pair: a paired device that won't connect but is nearby is unpaired, paired and connected again"
(( st == 1 )) && [[ $out == *"paired but won't connect, so I'll pair it again."*"Looking for \"Test Mouse\" nearby"*"Test Mouse is paired but didn't connect."* ]]
expect "pair: it says it looked nearby, and that the device still won't connect"
fresh; print -r -- "[$mouse]" >$S/bt/paired.json; STUB_NO_CONNECT=1 run bluetooth pair Test Mouse
(( st == 1 )) && [[ $(changes) == "blueutil --connect aa-bb-cc-00-00-01" && $out == *"I couldn't find \"Test Mouse\" nearby."* && $(logged) == *"\"Test Mouse\" wasn't found nearby" ]]
expect "pair: a paired device that isn't nearby keeps its pairing"
fresh; print -r -- '[{"address":"aa-bb-cc-00-00-09","name":"Test Trackpad","connected":false},{"address":"aa-bb-cc-00-00-0a","name":null}]' >$S/bt/inquiry.json
run bluetooth pair trackpad
(( st == 0 )) && [[ $(changes) == "blueutil --pair aa-bb-cc-00-00-09${nl}blueutil --connect aa-bb-cc-00-00-09" && $out == *"Test Trackpad is paired and connected." ]]
expect "pair: a new device nearby is paired and connected, with nothing unpaired"
fresh; run bluetooth pair Test Mouse
(( st == 1 )) && [[ -z $(changes) && $out == *"I couldn't find \"Test Mouse\" nearby."* ]]
expect "pair: a device neither paired nor nearby fails and changes nothing"
fresh; print 0 >$S/bt/power; print -r -- "[$mouse]" >$S/bt/paired.json; run bluetooth pair Test Mouse
(( st == 0 )) && [[ $(changes) == "blueutil --power 1${nl}blueutil --connect aa-bb-cc-00-00-01" ]]
expect "pair: Bluetooth that is off is turned on first"
fresh; run bluetooth pair
(( st == 2 )) && [[ $err == "usage: mac-fix bluetooth pair <name>" && -z $(calls) ]]
expect "pair without a name exits 2"
fresh; print -r -- "not json" >$S/bt/paired.json; run bluetooth pair Test Mouse
(( st == 1 )) && [[ -z $(changes) ]]
expect "pair: a list that doesn't read fails without changing anything"

# The bar.
fresh; run bar
(( st == 0 )) && [[ $(changes) == "launchctl kickstart -k gui/$UID/$bar${nl}hs -q -t 5 -c BarPrivacy.push(true)" && $(count "sketchybar --query edge.band") == 1 ]]
expect "bar restarts SketchyBar through launchd, checks its band and has Hammerspoon resend its state"
[[ $out == "running: launchctl kickstart -k gui/$UID/$bar${nl}The bar is back.${nl}running: hs -q -t 5 -c 'BarPrivacy.push(true)'${nl}Hammerspoon answered and sent the bar its state." ]]
expect "bar says what it ran, that the bar is back and that Hammerspoon answered"
[[ $(logged) =~ "^$stamp bar: launchctl kickstart -k gui/$UID/$bar: ok$nl$stamp bar: SketchyBar is back$nl$stamp bar: hs -q -t 5 -c 'BarPrivacy\\.push\\(true\\)': ok\$" ]]
expect "bar logs the restart, the bar's return and the nudge"
fresh; mkdir -p $tmp/home/.local/state; : >$tmp/home/.local/state/bar-off; run bar --dry-run
[[ $out == "$dry${nl}would run: /bin/rm -f $tmp/home/.local/state/bar-off${nl}would run: launchctl kickstart -k"* && -e $tmp/home/.local/state/bar-off ]]
expect "bar --dry-run shows it would end a bar off, and leaves the file"
run bar
(( st == 0 )) && [[ ! -e $tmp/home/.local/state/bar-off && $out == "running: /bin/rm -f $tmp/home/.local/state/bar-off${nl}running: launchctl kickstart -k"* ]]
expect "bar ends a bar off (its file) before it starts the bar"

swift_ago() { print -r -- "{\"restarts\":[1.5,$(( EPOCHSECONDS - 978307200 - $1 )).25],\"gaveUp\":null}"; }
fresh; swift_ago 20 >$guard_file; run bar
(( st == 0 )) && [[ $out == "Noah's Mac restarted the bar "<19-21>" seconds ago. Give it a minute; if it's still gone, run mac-fix bar again." && -z $(changes) ]]
expect "bar holds off while Noah's Mac's restart is under a minute old"
[[ $(logged) =~ "^$stamp bar: held off: Noah's Mac restarted SketchyBar (19|20|21) s ago\$" ]]
expect "the hold-off is logged"
fresh; print -r -- "{\"reloads\":[$(( EPOCHSECONDS - 3000 )),$(( EPOCHSECONDS - 5 ))]}" >$watchdog_file; run bar
(( st == 0 )) && [[ $out == "Hammerspoon restarted the bar "<4-6>" seconds ago."* && -z $(changes) ]]
expect "bar holds off while Hammerspoon's reload is under a minute old"
fresh; swift_ago 30 >$guard_file; print -r -- "{\"reloads\":[$(( EPOCHSECONDS - 4 ))]}" >$watchdog_file; run bar
[[ $out == "Hammerspoon restarted the bar "<3-5>" seconds ago."* ]]
expect "bar names the newer of the two"
fresh; swift_ago 90 >$guard_file; print -r -- "{\"reloads\":[$(( EPOCHSECONDS - 61 ))]}" >$watchdog_file; run bar
(( st == 0 )) && [[ $(changes) == "launchctl kickstart -k"* ]]
expect "restarts over a minute old hold nothing off"
fresh; swift_ago -600 >$guard_file; print -r -- "{\"reloads\":[$(( EPOCHSECONDS + 600 ))]}" >$watchdog_file; run bar
(( st == 0 )) && [[ $(changes) == "launchctl kickstart -k"* ]]
expect "times from the future hold nothing off"
fresh; print -r -- "not json" >$guard_file; print -r -- '{"reloads":"soon"}' >$watchdog_file; run bar
(( st == 0 )) && [[ $(changes) == "launchctl kickstart -k"* ]]
expect "files that don't read hold nothing off"

fresh; rm $S/jobs/$bar; run bar
(( st == 0 )) && [[ $(changes) == "launchctl bootstrap gui/$UID $agents/$bar.plist${nl}hs -q -t 5 -c BarPrivacy.push(true)" && $(count "sketchybar --query edge.band") == 1 && $out == *"The bar is back."* ]]
expect "a SketchyBar job that isn't loaded is bootstrapped from its plist, not kickstarted"
fresh; rm $S/jobs/$bar; : >$S/jobs/$bar.disabled; run bar
(( st == 0 )) && [[ $(changes) == "launchctl enable gui/$UID/$bar${nl}launchctl bootstrap gui/$UID $agents/$bar.plist${nl}"* ]]
expect "a disabled one is enabled first"
fresh; rm $S/jobs/$bar $agents/$bar.plist; run bar
(( st == 1 )) && [[ -z $(changes) && $out == "SketchyBar has no launch agent here"* ]]
expect "with no launch agent at all, bar fails and says so"
fresh; STUB_KICK=5 run bar
(( st == 1 )) && [[ $(changes) == "launchctl kickstart -k gui/$UID/$bar" && $(logged) == *" bar: launchctl kickstart -k gui/$UID/$bar: failed (exit 5)" ]]
expect "a kickstart that fails fails the fix and is logged"
fresh; STUB_BAR=1 run bar
(( st == 1 )) && [[ $out == *"SketchyBar didn't come back within 10 seconds. Its errors are in ~/Library/Logs/sketchybar/sketchybar.err.log." && $(changes) != *hs\ * ]]
expect "a bar that doesn't answer within 10 seconds fails and points to its errors"
(( $(count "sketchybar --query edge.band") == 20 ))
expect "it asked the bar every half second"
fresh; print "not running" >$S/jobs/$mac; run bar
(( st == 0 )) && [[ $(changes) == *"${nl}launchctl kickstart gui/$UID/$mac${nl}"* ]]
expect "Noah's Mac that isn't running is started, without -k"
fresh; rm $S/hs-running; run bar
(( st == 0 )) && [[ $(changes) == *"${nl}open -g -j -a Hammerspoon" && $(changes) != *"hs -q"* ]]
expect "Hammerspoon that isn't running is opened in the background"
fresh; STUB_HS=1 run bar
(( st == 0 )) && [[ $(changes) == *"hs -q -t 5 -c BarPrivacy.push(true)${nl}pkill -x -U $UID Hammerspoon${nl}open -g -j -a Hammerspoon" && $out == *"Hammerspoon didn't answer, so I'm restarting it."* ]]
expect "Hammerspoon that doesn't answer is restarted"
fresh; STUB_HS=1 STUB_HS_STUCK=1 run bar
[[ $(changes) == *"pkill -x -U $UID Hammerspoon${nl}pkill -9 -x -U $UID Hammerspoon${nl}open -g -j -a Hammerspoon" ]]
expect "one that doesn't quit is stopped with -9 before it is opened again"
fresh; rm $tmp/bin/hs; run bar
(( st == 0 )) && [[ $(changes) != *(pkill|open)* && $out == *"Its hs command isn't on PATH"* ]]
expect "without the hs command, a running Hammerspoon is left alone"
stub hs $hs_body

# From launchd's Background session (ssh, a herdr server started from ssh), which can't reach
# SketchyBar or Hammerspoon: launchd's state stands in for the band, and Hammerspoon is left alone.
fresh; STUB_SESSION=Background run bar
(( st == 0 )) && [[ $(changes) == "launchctl kickstart -k gui/$UID/$bar" && $(calls) != *("sketchybar --query"|"${nl}hs ")* ]]
expect "Background: bar restarts SketchyBar and asks neither SketchyBar nor Hammerspoon"
[[ $out == *"SketchyBar is running again. (This shell is in launchd's Background session, so I can't ask the bar itself.)${nl}Hammerspoon is running. This shell is in launchd's Background session and can't reach it, so I left it alone." ]]
expect "Background: it says what it could and couldn't check"
fresh; rm $S/hs-running; STUB_SESSION=Background run bar
(( st == 0 )) && [[ $(changes) == *"${nl}launchctl kickstart gui/$UID/$login" && $out == *"Hammerspoon starts in about 15 seconds." ]]
expect "Background: Hammerspoon that isn't running is started through its login job"
fresh; rm $S/hs-running $S/jobs/$login; STUB_SESSION=Background run bar
(( st == 0 )) && [[ $out == *"Open it on the Mac." && $(changes) != *open* ]]
expect "Background: with no login job, it says to open Hammerspoon on the Mac"
fresh; STUB_SESSION= run bar
(( st == 0 )) && [[ $(changes) == "launchctl kickstart -k gui/$UID/$bar" && $out == *"launchd's unknown session"*"launchd's unknown session and can't reach it, so I left it alone." ]]
expect "a session launchctl can't name counts as not the GUI's"
fresh; STUB_SESSION=Background STUB_STARTS="spawn scheduled" run bar
(( st == 1 )) && [[ $out == *"didn't come back within 10 seconds"* ]]
expect "Background: a job that isn't running after 10 seconds fails"

# The shared browsers.
fresh; run browser
(( st == 0 )) && [[ $(calls) == "agent-browser-doctor --fix" && $out == "running: agent-browser-doctor --fix${nl}OK    Test Browser: 1Password enabled" ]]
expect "browser runs agent-browser-doctor --fix and shows what it says"
[[ $(logged) =~ "^$stamp browser: agent-browser-doctor --fix: ok\$" ]]
expect "browser logs it"
fresh; STUB_DOCTOR=1 run browser
(( st == 1 )) && [[ $(logged) == *" browser: agent-browser-doctor --fix: failed (exit 1)" ]]
expect "browser passes on the doctor's failure"
fresh; run_path=$tmp/empty run browser
(( st == 1 )) && [[ $out == "agent-browser-doctor isn't installed."* ]]
expect "without the doctor on PATH, browser fails and says so"

# The log: MAC_FIX_LOG's folder is made, and a log that can't be written doesn't stop a fix.
fresh; log=$tmp/logs/deeper/mac-fix.log; run camera --sudo
[[ $(logged) == *" camera: sudo $daemons: ok" ]]
expect "the log's folder is made"
fresh; mkdir -p $tmp/logs; : >$tmp/logs/file; log=$tmp/logs/file/mac-fix.log; run camera --sudo
(( st == 0 )) && [[ $(calls) == "sudo $daemons" && $err == "mac-fix: couldn't write to $log" ]]
expect "a log that can't be written is reported, and the fix still runs"

(( fails == 0 ))
