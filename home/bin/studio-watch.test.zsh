#!/bin/zsh
# Checks home/bin/studio-watch: enrollment, what each kind of outage pushes and when, the wake,
# away and blip rules, re-binding a new Tailscale node, every coverage problem, the drill,
# snooze, and the files it keeps. Run: zsh home/bin/studio-watch.test.zsh
# It runs under sandbox-exec (home/lib/test-sandbox.zsh), which refuses ssh, ssh-keyscan,
# Tailscale, claude-pool, osascript and outbound connections, and proves it before anything
# runs; inside a nix build, which refuses sandbox-exec, it runs as the build user, which its
# canary proves can reach no one's session or files. studio-watch runs as its own zsh -f in test mode (STUDIO_WATCH_TEST=1), so it refuses to
# start unless every tool it would run is one of the fakes below, in this test's temp folder.
# The fakes read a made-up world (node IDs in 100.64.0.0/10, keys made up here, a router on
# 192.168.77.0/24) and log their arguments; the clock is STUDIO_WATCH_NOW.
emulate -L zsh
setopt extended_glob
source ${0:A:h:h}/lib/test-sandbox.zsh
test_sandbox $0 "$@"
test_sandbox_canary
before=$(test_sandbox_untouched)

zmodload -F zsh/datetime b:strftime
script=${0:A:h}/studio-watch
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
tmp=${tmp:A}
trap 'chmod -R u+w $tmp; rm -rf $tmp' EXIT
W=$tmp/world S=$tmp/state H=$tmp/health B=$tmp/bin
mkdir -p $B $tmp/home
for tool in jq mktemp mkdir chmod mv rm; ln -s ${commands[$tool]:?$tool is not installed} $B/$tool
export TZ=America/New_York

integer fails=0 st now
pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2\n      out: $out\n      err: $err"; fi
}
at() { local e; strftime -r -s e '%Y-%m-%dT%H:%M' $1; REPLY=$e; } # Eastern wall time to epoch
iso() { TZ=UTC0 strftime -s REPLY '%Y-%m-%dT%H:%M:%S.250000Z' $1; }

# Made-up host keys: the Studio's normal ones, its before-unlock one, and a stranger's.
made_up() { local i k=AAAAC3NzaC1lZDI1NTE5AAAAI; for i in {1..43}; k+=${${(s::):-ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789}[RANDOM % 62 + 1]}; REPLY=$k; }
made_up; NORMAL_ED=$REPLY; made_up; NORMAL_EC=$REPLY; made_up; PRE_ED=$REPLY; made_up; STRANGER=$REPLY
readonly LAN=192.168.77.7 TS_IP=100.64.0.7 STUDIO_ID=nStudio0001CNTRL

# ---- the fakes

cat_fake() { # name, body (zsh): each logs its arguments first
  print -r -- "#!$zsh_bin -f
print -r -- \"$1 \$*\" >>$W/calls.log
$2" >$B/$1
  chmod +x $B/$1
}
cat_fake fake-tailscale '
[[ $* == "status --json" ]] || exit 64
case $(<'$W'/tailscale.mode) in
  junk) print "this is not json" ;;
  fail) exit 1 ;;
  slow) zmodload zsh/zselect; zselect -t 500; print -r -- "$(<'$W'/tailscale.json)" ;;
  hang) zmodload zsh/zselect; { zselect -t 3000 } & zselect -t 3000 ;;
  *) print -r -- "$(<'$W'/tailscale.json)" ;;
esac'
cat_fake fake-keyscan '
[[ -r '$W'/scan/${@[-1]} ]] && print -r -- "$(<'$W'/scan/${@[-1]})"
exit 0'
cat_fake fake-route '
[[ $* == "-n get default" && -r '$W'/gateway ]] || { print -u2 "route: not in table"; exit 1; }
print -r -- "   route to: default
destination: default
    gateway: $(<'$W'/gateway)
  interface: en1"'
cat_fake fake-arp '
[[ $1 == -n ]] || exit 64
print -r -- "? ($2) at $(<'$W'/router) on en1 ifscope [ethernet]"'
cat_fake fake-sysctl '
print -r -- "{ sec = $(<'$W'/waketime), usec = 431000 } Wed Dec 16 03:00:00 2026"
print -r -- "{ sec = 1000, usec = 0 } Thu Jan  1 00:16:40 1970"'
# claude-pool remote notify as the local notices of claude-pool refuse it (exit 2): a source,
# key or thread out of their patterns, a missing or empty title, a title over 100 or a body over
# 400 characters (cut there otherwise). Every refusal is also kept in $tmp/refused.log, which the
# last check wants empty, so a key the real one would refuse fails the test.
cat_fake fake-notify '
refuse() { print -r -- "$*" >>'$tmp'/refused.log; print -u2 -r -- "claude-pool: $*"; exit 2; }
key_re="^[a-z][a-z0-9:._-]{0,79}\$" word_re="^[a-z][a-z0-9-]{0,31}\$"
case "$1 $2 $3" in
  "remote devices --json") (( $# == 3 )) || exit 64; print -r -- "$(<'$W'/devices.json)" ;;
  "remote local-notices status") [[ $* == "remote local-notices status --json" ]] || exit 64
    print -r -- "$(<'$W'/local.json)" ;;
  "remote notify --status") (( $# == 4 )) || exit 64
    [[ $4 =~ $key_re ]] || refuse "--status of a key out of its pattern: $4"
    print -r -- "$(<'$W'/notify-status)" ;;
  "remote notify --source")
    typeset -A given
    shift 2
    while (( $# )); do
      [[ $1 == --(source|key|thread|title|body) && $# -ge 2 && -z ${given[$1]+x} ]] || refuse "usage: $1"
      given[$1]=$2; shift 2
    done
    [[ ${given[--source]} =~ $word_re ]] || refuse "source: ${given[--source]}"
    [[ ${given[--key]-} =~ $key_re ]] || refuse "key: ${given[--key]-}"
    [[ ${given[--thread]-notices} =~ $word_re ]] || refuse "thread: ${given[--thread]-}"
    [[ -n ${given[--title]-} && ${#given[--title]} -le 100 && -n ${given[--body]+x} && ${#given[--body]} -le 400 ]] ||
      refuse "title or body: ${given[--title]-}"
    code=$(<'$W'/notify-exit)
    (( code )) && { print -u2 "claude-pool: local notices are off on this Mac"; exit $code; }
    print -r -- "${given[--key]}|${given[--title]}|${given[--body]}" >>'$W'/pushes
    print queued ;;
  *) exit 64 ;;
esac'

# ---- the world

tailnet() { # Studio online (true or false), last seen (epoch, 0 for the zero time), then
  # name=value: self (online), backend, id, ip, expiry (epoch), user (the Studio node's owner;
  # this Mac's is 5001), sharee (true: a node of a user this tailnet shared a node with), also
  # (the ID of a second node with the Studio's name, offline since the same time, as an old
  # node left listed after a reinstall; also_online=true puts it online too)
  local online=$1 seen=$2 self=true backend=Running id=$STUDIO_ID ip=$TS_IP expiry=0 user=5001 sharee=false also= kv
  local also_online=false
  shift 2
  for kv; local $kv
  local seen_iso=0001-01-01T00:00:00Z expiry_iso=
  (( seen )) && { iso $seen; seen_iso=$REPLY; }
  (( expiry )) && { iso $expiry; expiry_iso=$REPLY; }
  jq -n --arg backend $backend --argjson self $self --arg id $id --arg ip $ip --argjson online $online \
    --arg seen "$seen_iso" --arg expiry "$expiry_iso" --argjson user $user --argjson sharee $sharee \
    --arg also "$also" --argjson also_online $also_online '
    {BackendState: $backend, Self: {HostName: "laptop-test", Online: $self, UserID: 5001},
     Peer: ({"nodekey:aa01": ({ID: $id, HostName: "studio-test", DNSName: "studio-test.example.ts.net.",
       OS: "macOS", Online: $online, LastSeen: $seen, TailscaleIPs: [$ip, "fd7a:115c:a1e0::7"],
       CurAddr: "192.168.77.7:41641", UserID: $user}
       + (if $sharee then {ShareeNode: true} else {} end)
       + (if $expiry == "" then {} else {KeyExpiry: $expiry} end))}
       + (if $also == "" then {} else {"nodekey:aa02": {ID: $also, HostName: "studio-test",
         DNSName: "studio-test-1.example.ts.net.", OS: "macOS", Online: $also_online, LastSeen: $seen,
         TailscaleIPs: ["100.64.0.8"], UserID: 5001}} end))}' \
    >$W/tailscale.json
}
scan() { # address, what answers: normal, prelogin, banner (normal keys, the other banner), other,
  # none, subset (one normal key, the other banner), subset-same (one normal key, its banner) or
  # overlap (one normal key and the before-unlock one, the other banner)
  local banner="SSH-2.0-OpenSSH_9.9" keys=("ssh-ed25519 $NORMAL_ED" "ecdsa-sha2-nistp256 $NORMAL_EC")
  local pre_banner="SSH-2.0-OpenSSH_9.8 prelogin"
  case $2 in
    none) rm -f $W/scan/$1; return ;;
    prelogin) banner=$pre_banner keys=("ssh-ed25519 $PRE_ED") ;;
    banner) banner=$pre_banner ;;
    other) keys=("ssh-ed25519 $STRANGER") ;;
    subset) banner=$pre_banner keys=("ssh-ed25519 $NORMAL_ED") ;;
    subset-same) keys=("ssh-ed25519 $NORMAL_ED") ;;
    overlap) banner=$pre_banner keys=("ssh-ed25519 $NORMAL_ED" "ssh-rsa $PRE_ED") ;;
  esac
  local k out=
  for k in $keys; out+="# $1:22 $banner"$'\n'"$1 $k"$'\n'
  print -rn -- $out >$W/scan/$1
}
network() { # home or away (another router, on the same subnet)
  print 192.168.77.1 >$W/gateway
  [[ $1 == home ]] && print a0:36:bc:1:2:3 >$W/router || print de:ad:be:ef:0:1 >$W/router
}
woke() { print $1 >$W/waketime; }

sw() { # runs studio-watch at $now; sets $st, $out and $err
  env -i PATH=$B HOME=$tmp/home TZ=$TZ STUDIO_WATCH_TEST=1 STUDIO_WATCH_TEST_ROOT=$tmp STUDIO_WATCH_NOW=$now \
    STUDIO_WATCH_TAILSCALE=${tailscale_path-$B/fake-tailscale} STUDIO_WATCH_NOTIFY=${notify_path-$B/fake-notify} \
    STUDIO_WATCH_KEYSCAN=$B/fake-keyscan STUDIO_WATCH_ROUTE=$B/fake-route STUDIO_WATCH_ARP=$B/fake-arp \
    STUDIO_WATCH_SYSCTL=$B/fake-sysctl STUDIO_WATCH_STATE=$S JOB_HEALTH_DIR=$H \
    DOTFILES_LOCAL_CONFIG=$tmp/config.json STUDIO_WATCH_TAILSCALE_TIMEOUT=1 ${poll:+STUDIO_WATCH_POLL=$poll} \
    TMPDIR=$tmp $zsh_bin -f $script "$@" >$tmp/out 2>$tmp/err
  st=$?
  out=$(<$tmp/out) err=$(<$tmp/err)
}
at_check() { now=$1; sw check; }
pushes() { local -a l; [[ -s $W/pushes ]] && l=(${(f)"$(<$W/pushes)"}); REPLY=$#l; }
pushed() { [[ -s $W/pushes ]] && print -r -- "$(<$W/pushes)"; } # key|title|body, one a line
health() { jq -e $1 $H/studio-watch.json >/dev/null 2>&1; } # a jq condition on job health
state() { jq -r --arg k $1 '.[$k] // ""' $S/state.json; } # one value of the flat state
problems() { # the open problems, by name
  local -a names=(${(f)"$(jq -r 'keys[] | select(test("^problem\\..*\\.since$")) | split(".")[1]' $S/state.json)"})
  REPLY=${(j: :)names}
}
keyscans() { local -a l=(${(M)${(f)"$(<$W/calls.log)"}:#fake-keyscan *}); REPLY=$#l; }

at 2026-12-16T03:00; readonly T0=$REPLY # a Wednesday
print '{"studioWatch": null}' >$tmp/config.json

fresh() { # a new world, enrolled at home with the Studio up, the drill off
  [[ -r $W/calls.log ]] && print -r -- "$(<$W/calls.log)" >>$tmp/all-calls.log
  rm -rf $W $S $H
  mkdir -p $W/scan
  : >$W/calls.log
  print ok >$W/tailscale.mode
  print 0 >$W/notify-exit
  print '[{"name": "Test Phone", "push": true, "held": null}]' >$W/devices.json
  print '{"on": true, "sources": ["studio-watch"]}' >$W/local.json
  print '{"key": "x", "status": "sent"}' >$W/notify-status
  unset tailscale_path notify_path
  now=$T0
  network home; tailnet true $T0; scan $LAN normal; scan $TS_IP normal; woke $(( T0 - 3600 ))
  sw enroll
  (( st == 0 )) || fail "enroll in fresh" "$out $err"
  enroll_out=$out
  sw drill off
}
prelogin() { # enroll --prelogin while the Studio's home address shows $1, then up again
  tailnet false $now; scan $LAN $1
  sw enroll --prelogin
  tailnet true $now; scan $LAN normal
}
outage() { # from $1 on: offline, last seen then, its home address showing $2 (or away)
  tailnet false $1
  if [[ $2 == away ]]; then network away; else network home; scan $LAN $2; fi
}

# ---- enrollment

fresh
check "enroll records the node, home address, router and keys" \
  '[[ "$(state enrolled.id) $(state enrolled.lan) $(state enrolled.router) $(state enrolled.banner)" == "$STUDIO_ID $LAN a0:36:bc:01:02:03 SSH-2.0-OpenSSH_9.9" && $(state enrolled.keys) == "ecdsa-sha2-nistp256 $NORMAL_EC"$'"'"'\n'"'"'"ssh-ed25519 $NORMAL_ED" ]]'
check "enroll suggests the before-unlock record next" '[[ $enroll_out == *"enroll --prelogin"* ]]'
check "state is 0600 in a 0700 folder" '[[ -n $S(N/f700) && -n $S/state.json(N.f600) ]]'
scan $LAN other; sw enroll
check "enroll refuses a home address whose keys differ from the Studio's over Tailscale" \
  '(( st == 2 )) && [[ $err == *"its host keys differ"* ]]'
scan $LAN normal; tailnet false $now; sw enroll
check "enroll refuses a Studio that is offline" '(( st == 2 )) && [[ $err == *"offline on Tailscale"* ]]'
for who in user=7002 sharee=true; do
  tailnet true $now $who; sw enroll
  check "enroll refuses a node with the Studio's name and keys but $who" \
    '(( st == 2 )) && [[ $err == *"found no Tailscale machine of yours"* && $(state enrolled.id) == $STUDIO_ID ]]'
done
# Reinstalled: a new node online with the Studio's name, the old one still listed offline under
# the same name. The online one is the Studio, found alone or by the name both share.
for how in "" "--peer studio-test"; do
  rm -rf $S
  tailnet true $now id=nStudio0002CNTRL ip=100.64.0.9 also=$STUDIO_ID; scan 100.64.0.9 normal
  sw enroll ${=how}
  check "enroll ${how:-alone} beside the old node left offline: takes the one online" \
    '(( st == 0 )) && [[ $(state enrolled.id) == nStudio0002CNTRL ]]'
done
# Two online with one name: it names each by its DNS label, which --peer then takes.
tailnet true $now also=nStudio0003CNTRL also_online=true; scan 100.64.0.8 normal
sw enroll
check "enroll with two online nodes of one name: refused, naming each by its DNS label" \
  '(( st == 2 )) && [[ $err == *"found 2 Tailscale machines of yours for a Mac named like studio: studio-test (online), studio-test-1 (online); name one with --peer <name>"* ]]'
sw enroll --peer studio-test-1 --lan $LAN
check "enroll --peer with a DNS label the hint gave: enrolled" \
  '(( st == 0 )) && [[ $(state enrolled.id) == nStudio0003CNTRL ]]'
rm -rf $S
tailnet true $now
sw enroll
(( st == 0 )) || fail "enroll again after the two-node rows" "$out $err"
tailnet true $now; sw enroll --prelogin
check "enroll --prelogin refuses while the Studio is online" '(( st == 2 )) && [[ $err == *"online on Tailscale"* ]]'
prelogin prelogin
check "different keys before unlock: distinct keys" '[[ $(state enrolled.distinct) == keys ]]'
prelogin banner
check "the same keys and another banner: distinct banner" '[[ $(state enrolled.distinct) == banner ]]'
prelogin normal
check "the same keys and banner: distinct none" '[[ $(state enrolled.distinct) == none ]]'
prelogin subset
check "only some of the normal keys and another banner: distinct banner, not keys" \
  '[[ $(state enrolled.distinct) == banner && $out == *"same host keys but another banner"* ]]'
prelogin subset-same
check "only some of the normal keys and the same banner: distinct none" \
  '[[ $(state enrolled.distinct) == none && $out == *"looks the same as after it"* ]]'
prelogin overlap
check "a normal key and one only before unlock: distinct keys" '[[ $(state enrolled.distinct) == keys ]]'
sw status
check "status says when the before-unlock record was made" \
  '[[ $out == *"Before unlock, recorded 3:00 am: other host keys"* ]]'
tailnet false $now; scan $LAN none; sw enroll --prelogin
check "no answer before unlock: refused, the record unchanged" \
  '(( st == 2 )) && [[ $err == *"may not join Wi-Fi"* && $(state enrolled.distinct) == keys ]]'

# ---- never enrolled

rm -rf $S $H
at_check $T0
check "never enrolled: not-enrolled on the first check, and no look at the Studio" \
  'health ".ok == false and (.summary | startswith(\"not-enrolled: \"))" && [[ $out == *"not enrolled"* ]]'

# ---- the Studio up all along

fresh
at_check $T0
check "up: the first check logs one line" '(( st == 0 )) && [[ $out == *" online" && $out != *$'"'"'\n'"'"'* ]]'
at_check $(( T0 + 300 )); at_check $(( T0 + 600 ))
check "up: then nothing" '[[ -z $out ]]'
pushes; check "up: no push" '(( REPLY == 0 ))'
check "up: job health ok" 'health ".label == \"studio-watch\" and .ok == true and .every_minutes == 5"'

# ---- the FileVault screen at home

for distinct in prelogin banner; do
  fresh; prelogin $distinct
  at_check $T0
  t1=$(( T0 + 1000 ))
  outage $t1 $distinct
  at_check $(( t1 + 300 ))
  pushes; check "FileVault ($distinct): nothing after one check" '(( REPLY == 0 ))'
  at_check $(( t1 + 600 ))
  pushes; check "FileVault ($distinct): one push on the second, 10 minutes gone" '(( REPLY == 1 ))'
  check "FileVault ($distinct): its title, time and key" \
    '[[ $(pushed) == "studio-watch:filevault:$t1|Studio waits at FileVault|Your Mac Studio restarted and has waited at the FileVault screen since 3:16 am. Nothing runs on it until you unlock it at its keyboard." ]]'
  at_check $(( t1 + 900 )); at_check $(( t1 + 1800 ))
  pushes; check "FileVault ($distinct): no second push" '(( REPLY == 1 ))'
  tailnet true $(( t1 + 2100 )); scan $LAN normal; at_check $(( t1 + 2100 ))
  pushes; check "FileVault ($distinct): back online clears the outage without a push" \
    '(( REPLY == 1 )) && [[ -z $(state outage.start) && $out == *"back on Tailscale after 35m"* ]]'
done

# ---- answers at home that can't tell the FileVault screen apart

for enrolled in none unset; do
  fresh; [[ $enrolled == none ]] && prelogin normal
  t1=$(( T0 + 1000 ))
  outage $t1 normal
  for m in 5 10 15 20 25; at_check $(( t1 + m * 60 ))
  pushes; check "distinct $enrolled: nothing before 30 minutes" '(( REPLY == 0 ))'
  at_check $(( t1 + 1800 ))
  check "distinct $enrolled: the neutral push at 30" \
    '[[ $(pushed) == "studio-watch:neutral:$t1|Studio is off Tailscale|Your Mac Studio still answers at home but has been off Tailscale since 3:16 am. It may be waiting at the FileVault screen, or Tailscale stopped on it." ]]'
done

# ---- keys both servers show
# Each row: what the Studio showed before the unlock when enrolled, what its home address shows
# in an outage, and the one push by 30 minutes. Keys both servers show never name either, so a
# screen that shows only some of the normal keys never reads as the normal server.

for enrolled seen kind in subset subset filevault subset-same subset-same neutral \
  overlap overlap filevault overlap subset neutral overlap normal tailscale; do
  fresh; prelogin $enrolled
  t1=$(( T0 + 1000 ))
  outage $t1 $seen
  for m in 5 10 15 20 25 30; at_check $(( t1 + m * 60 ))
  check "before unlock $enrolled, then $seen: the $kind push, and only that" \
    '[[ $(pushed) == "studio-watch:$kind:$t1|"* && $(pushes; print $REPLY) == 1 ]]'
done

# ---- the FileVault screen seen once, then the normal server

fresh; prelogin prelogin
t1=$(( T0 + 1000 ))
outage $t1 prelogin; at_check $(( t1 + 300 ))
scan $LAN normal
for m in 10 15 20 25; at_check $(( t1 + m * 60 ))
pushes; check "prelogin once, then normal: no FileVault push" '(( REPLY == 0 ))'
at_check $(( t1 + 1800 ))
check "then the normal server at 30 minutes: off Tailscale while on" \
  '[[ $(pushed) == "studio-watch:tailscale:$t1|Studio is off Tailscale|Your Mac Studio is on but has been off Tailscale since 3:16 am, so your phone can'"'"'t reach it." ]]'

# ---- silent and a stranger at home

fresh; prelogin prelogin
t1=$(( T0 + 1000 ))
outage $t1 none
for m in 5 10 15 20 25; at_check $(( t1 + m * 60 ))
pushes; check "silent: nothing before 30 minutes" '(( REPLY == 0 ))'
at_check $(( t1 + 1800 ))
check "silent: off the network at 30" \
  '[[ $(pushed) == "studio-watch:network:$t1|Studio is off the network|Your Mac Studio hasn'"'"'t answered since 3:16 am, on Tailscale or at home. It'"'"'s off or lost Wi-Fi." ]]'
fresh; prelogin prelogin
outage $t1 other
for m in 5 10 30 35; at_check $(( t1 + m * 60 ))
check "an unknown host key: logged as unexpected, pushed as off the network, never FileVault" \
  '[[ $(pushed) == studio-watch:network:* && $(<$W/calls.log) != *filevault* ]]'

# ---- away from home

fresh; prelogin prelogin
t1=$(( T0 + 1000 ))
outage $t1 away
: >$W/calls.log
for m in 5 24 29; at_check $(( t1 + m * 60 ))
pushes; check "away: nothing at 29 minutes" '(( REPLY == 0 ))'
at_check $(( t1 + 1800 ))
check "away: went offline at 30" \
  '[[ $(pushed) == "studio-watch:away:$t1|Studio went offline|Your Mac Studio has been off Tailscale since 3:16 am. From here I can'"'"'t tell why; it may be waiting at the FileVault screen." ]]'
keyscans; check "away: a network with another router (the same subnet) is never probed" '(( REPLY == 0 ))'
network home; scan $LAN prelogin
at_check $(( t1 + 2100 )); at_check $(( t1 + 2400 ))
pushes; check "then home, at the FileVault screen: the precise push too" \
  '(( REPLY == 2 )) && [[ ${${(f)"$(pushed)"}[2]} == studio-watch:filevault:$t1\|* ]]'

# ---- findings that change from check to check
# Two findings in a row that differ push only what both support, so a home address that answers
# every other time (a flaky Wi-Fi before the unlock, or someone dropping the probe), a stranger's
# answer every other time, or a router that comes and goes can't hold the warning back while
# the Studio is gone for hours. Each row: what the Studio showed before the unlock when
# enrolled, what the odd and the even checks see, and the one push that comes at 30 minutes.
for enrolled odd even kind in normal none normal away prelogin prelogin none away \
  prelogin prelogin other away prelogin prelogin normal neutral prelogin normal away away \
  normal normal away away; do
  fresh; prelogin $enrolled
  t1=$(( T0 + 1000 ))
  for (( m = 5; m <= 120; m += 5 )); do
    if (( m / 5 % 2 )); then outage $t1 $odd; else outage $t1 $even; fi
    at_check $(( t1 + m * 60 ))
    (( m == 25 )) && { pushes; pushes_at_25=$REPLY; }
    (( m == 30 )) && { pushes; pushes_at_30=$REPLY; }
  done
  pushes
  check "before unlock $enrolled, then $odd and $even by turns for 2 hours: one $kind push, at 30 minutes" \
    '(( pushes_at_25 == 0 && pushes_at_30 == 1 && REPLY == 1 )) && [[ $(pushed) == "studio-watch:$kind:$t1|"* ]]'
done

# ---- a Tailscale key that expired

fresh
t1=$(( T0 + 1000 ))
tailnet false $t1 expiry=$(( t1 - 60 )); network away
at_check $(( t1 + 1500 )); at_check $(( t1 + 1800 ))
check "an expired key: its own push" '[[ $(pushed) == "studio-watch:expired:$t1|Studio'"'"'s Tailscale key expired|"* ]]'

# ---- this Mac just woke, or can't judge

fresh
wake=$(( T0 + 36000 ))
tailnet false $T0; network home; scan $LAN none; woke $wake
at_check $(( wake + 60 ))
pushes; check "a minute after a wake with an old outage: cannot judge, no push" \
  '(( REPLY == 0 )) && [[ $out == *"cannot judge: this Mac just woke"* ]]'
at_check $(( wake + 240 ))
pushes; check "4 minutes awake: judged, nothing yet" '(( REPLY == 0 ))'
at_check $(( wake + 540 ))
pushes; check "9 minutes awake: the push, with the time last seen" \
  '(( REPLY == 1 )) && [[ $(pushed) == *"since 3:00 am, on Tailscale"* ]]'
fresh
tailnet false $T0 self=false; scan $LAN none
for m in 40 45 50; at_check $(( T0 + m * 60 ))
pushes; check "this Mac offline: cannot judge, no push, no problem" \
  '(( REPLY == 0 )) && health ".ok" && [[ $(state observation.state) == "cannot judge: this Mac is offline" ]]'
tailnet false $T0 backend=Stopped
for m in 55 60; at_check $(( T0 + m * 60 ))
pushes; check "this Mac's Tailscale stopped: cannot judge, no push" '(( REPLY == 0 )) && health ".ok"'
# This Mac's own Tailscale signed out (its node key expired) or offline for good: no check can
# judge. An hour of that awake is a problem of its own, pushed once it has been open a day and a
# check is again an hour into such a spell, so the watcher is never blind with every signal
# green, and a sleep never counts as time it couldn't judge.
spell() { # from $1, a check every 5 minutes for $2 minutes, this Mac awake since 10 minutes before
  local -i t
  woke $(( $1 - 600 ))
  for (( t = $1; t <= $1 + $2 * 60; t += 300 )) at_check $t
}
for why in backend=NeedsLogin self=false; do
  fresh
  tailnet false $T0 $why; network home; scan $LAN none
  spell $(( T0 + 300 )) 55
  check "$why for 55 minutes: no problem yet" 'health ".ok"'
  at_check $(( T0 + 3900 ))
  check "$why for an hour: cannot-judge, no Studio push" \
    'health ".summary | startswith(\"cannot-judge: no check could judge for 1h 0m\")" && [[ ! -s $W/pushes ]]'
  spell $(( T0 + 86400 + 600 )) 55
  check "$why a day on, after a sleep, 55 minutes into a new spell: still open, no push yet" \
    'health ".summary | startswith(\"cannot-judge: \")" && [[ ! -s $W/pushes ]]'
  at_check $(( T0 + 86400 + 600 + 3600 ))
  check "$why a day on, an hour into a new spell: one Studio watch needs a look push" \
    '[[ $(pushed) == "studio-watch:blind:cannot-judge:2026-w51|Studio watch needs a look|The MacBook can'"'"'t watch your Mac Studio right now (the MacBook'"'"'s own Tailscale is signed out, stopped or offline). Run studio-watch status on the MacBook." ]]'
  for d in 5 6 40; spell $(( T0 + d * 86400 + 600 )) 60
  pushes; check "$why for weeks: one push a week, job health failing all along" \
    '(( REPLY == 3 )) && health ".ok == false"'
  tailnet false $T0; at_check $(( T0 + 40 * 86400 + 4500 ))
  problems; check "$why, then one judged check: not cleared yet" '[[ $REPLY == *cannot-judge* ]]'
  at_check $(( T0 + 40 * 86400 + 4800 ))
  problems; check "$why, then two judged checks in a row: cleared" '[[ $REPLY != *cannot-judge* ]]'
done
fresh
tailnet false $T0 backend=NeedsLogin
for h in 1 2 5 30 50; { woke $(( T0 + h * 3600 - 60 )); at_check $(( T0 + h * 3600 )); }
check "checks only ever a minute after a wake, Tailscale not back yet: no cannot-judge" \
  'health ".ok" && [[ ! -s $W/pushes ]]'
# One check that couldn't judge, then a day asleep, then a wake where Tailscale takes minutes to
# come back (a captive portal): the sleep is no time spent blind.
fresh
tailnet false $T0 self=false; network home; scan $LAN none
at_check $(( T0 + 300 ))
woke $(( T0 + 86400 ))
at_check $(( T0 + 86400 + 60 )); at_check $(( T0 + 86400 + 300 ))
check "one check that can't judge, a day asleep, 5 minutes awake still offline: no cannot-judge, no push" \
  'health ".ok" && [[ ! -s $W/pushes && $(problems; print $REPLY) != *cannot-judge* ]]'
# The same with two hours of the tailscale command failing in place of the sleep.
fresh
tailnet false $T0 self=false; network home; scan $LAN none
at_check $(( T0 + 300 ))
print fail >$W/tailscale.mode
for (( t = T0 + 600; t <= T0 + 7200; t += 300 )) at_check $t
print ok >$W/tailscale.mode
at_check $(( T0 + 7500 ))
problems; check "one check that can't judge, two hours of tailscale failing, then another: no cannot-judge" \
  '[[ $REPLY != *cannot-judge* && ! -s $W/pushes ]]'
# A check that can't judge between two judged findings neither makes nor breaks their pair.
fresh
t1=$(( T0 + 1000 ))
outage $t1 none; at_check $(( t1 + 1500 ))
tailnet false $t1 self=false; at_check $(( t1 + 1800 ))
tailnet false $t1; at_check $(( t1 + 2100 ))
pushes; check "a check that can't judge between two judged findings 10 minutes apart: they pair, the push goes" \
  '(( REPLY == 1 )) && [[ $(pushed) == studio-watch:network:$t1\|* ]]'
# Judged only every 20 minutes, three checks that can't judge between each: no two findings close
# enough to pair, so no Studio push, but a watcher that seldom judges is blind: cannot-judge.
fresh
t1=$(( T0 + 1000 ))
outage $t1 none
for (( i = 1; i <= 16; i++ )); do
  if (( i % 4 )); then tailnet false $t1 self=false; else tailnet false $t1; fi
  at_check $(( t1 + 600 + i * 300 ))
done
check "judged only every 20 minutes: no pair and no Studio push, but cannot-judge after an hour" \
  '[[ ! -s $W/pushes ]] && health ".summary | startswith(\"cannot-judge: \")"'
# A judged check, then this Mac asleep 8 hours: the old finding doesn't make a pair.
fresh
tailnet false $T0; network home; scan $LAN none
at_check $(( T0 + 2400 ))
woke $(( T0 + 30000 )); at_check $(( T0 + 30000 + 200 ))
pushes; check "a finding from before a sleep doesn't count toward the two" '(( REPLY == 0 ))'

# ---- the tailscale command

for mode in junk fail slow; do
  fresh; tailnet false $T0; scan $LAN none
  print $mode >$W/tailscale.mode
  for m in 40 45; at_check $(( T0 + m * 60 ))
  pushes; check "tailscale $mode: a tailscale-cli problem, no push" \
    '(( REPLY == 0 )) && health ".ok == false and (.summary | startswith(\"tailscale-cli: \"))"'
done
# A tool that hangs and leaves a child holding its output: given up on at its limit all the
# same, not when the child lets go (30 s here; the bound leaves room for a busy Mac).
fresh; print hang >$W/tailscale.mode
integer began=$SECONDS
at_check $(( T0 + 300 ))
integer took=$(( SECONDS - began ))
check "tailscale hangs with a child holding its output: given up after its limit (took ${took}s)" \
  '(( took < 20 )) && health ".summary | test(\"tailscale-cli: .*timed out\")"'
# The limit is wall time: on a busy Mac each look at the running tool comes late (here, a
# quarter second apart in place of a fiftieth), and counting looks would let a tool that takes
# 5 seconds run past a 1 second limit.
fresh; tailnet false $T0; scan $LAN none; print slow >$W/tailscale.mode
poll=25; at_check $(( T0 + 300 )); unset poll
check "looks a quarter second apart: a 5 second tool still given up on at its 1 second limit" \
  'health ".summary | test(\"tailscale-cli: tailscale status timed out after 1 s\")"'
fresh; tailscale_path=; at_check $(( T0 + 300 ))
check "no tailscale setting: a tailscale-cli problem" 'health ".ok == false and (.summary | test(\"tailscale-cli: .*not set\"))"'

# ---- the Studio's node gone

fresh
tailnet true $T0 id=nStudio0002CNTRL ip=100.64.0.9; scan 100.64.0.9 normal
at_check $(( T0 + 300 ))
check "a new node with the Studio's name and enrolled key: re-bound, no push, no problem" \
  '[[ $(state enrolled.id) == nStudio0002CNTRL && ! -s $W/pushes ]] && health ".ok"'
# A reinstall leaves the old node listed, offline, until it is deleted in the admin console.
fresh
tailnet true $T0 id=nStudio0002CNTRL ip=100.64.0.9 also=$STUDIO_ID; scan 100.64.0.9 normal
for m in 5 10 35 40; at_check $(( T0 + m * 60 ))
check "a new node with the Studio's name and key, the old one still listed offline: re-bound, no push" \
  '[[ $(state enrolled.id) == nStudio0002CNTRL && $(state rebound.from) == $STUDIO_ID && ! -s $W/pushes ]] && health ".ok"'
fresh
tailnet true $T0 id=nImpostor03CNTRL ip=100.64.0.9 user=7002 also=$STUDIO_ID; scan 100.64.0.9 normal
for m in 5 10 35 40; at_check $(( T0 + m * 60 ))
check "the old node listed offline and another user's node with its name: not taken, the outage pushed" \
  '[[ $(state enrolled.id) == $STUDIO_ID && $(pushed) == studio-watch:neutral:$T0\|* ]]'
fresh
tailnet true $T0 id=nImpostor01CNTRL ip=100.64.0.9; scan 100.64.0.9 other
at_check $(( T0 + 300 ))
check "a new node with the Studio's name but another key: not trusted, peer-missing" \
  '[[ $(state enrolled.id) == $STUDIO_ID ]] && health ".ok == false and (.summary | startswith(\"peer-missing\"))"'
# Public host keys are anyone's to replay, so a node that shows them proves nothing: the node
# must be signed in as this Mac's own Tailscale user, and not shared in from another tailnet.
for who in user=7002 sharee=true; do
  fresh
  tailnet true $T0 id=nImpostor02CNTRL ip=100.64.0.9 $who; scan 100.64.0.9 normal
  at_check $(( T0 + 300 ))
  check "a node with the Studio's name and its replayed keys, but $who: not trusted, peer-missing" \
    '[[ $(state enrolled.id) == $STUDIO_ID ]] && health ".ok == false and (.summary | test(\"^peer-missing: .*signed in as your Tailscale user\"))"'
done
fresh
tailnet true $T0 id=nStudio0002CNTRL ip=100.64.0.9; scan 100.64.0.9 normal; network away
: >$W/calls.log
at_check $(( T0 + 300 ))
keyscans
check "away, the node gone: peer-missing, and no probe" \
  '(( REPLY == 0 )) && [[ $(state enrolled.id) == $STUDIO_ID ]] && health ".ok == false"'
at_check $(( T0 + 86400 + 300 ))
pushes; check "peer-missing a day later: one Studio watch needs a look push" \
  '(( REPLY == 1 )) && [[ $(pushed) == "studio-watch:blind:peer-missing:2026-w51|Studio watch needs a look|The MacBook can'"'"'t watch your Mac Studio right now (the Studio is gone from Tailscale'"'"'s list of machines). Run studio-watch status on the MacBook." ]]'
at_check $(( T0 + 86400 + 3600 )); at_check $(( T0 + 2 * 86400 ))
pushes; check "and no second one that week" '(( REPLY == 1 ))'
at_check $(( T0 + 5 * 86400 ))
pushes; check "the next week, one more" '(( REPLY == 2 )) && [[ $(pushed) == *blind:peer-missing:2026-w52* ]]'

# ---- the push path

fresh; tailnet false $T0; network away
print 1 >$W/notify-exit
print '[{"name": "Test Phone", "push": true, "held": {"why": "no reachable token"}}]' >$W/devices.json
for t in 3600 3900 90000 90300; at_check $(( T0 + t ))
problems
check "notify failing and no reachable phone: both problems" '[[ $REPLY == "no-phone notify-failing" ]]'
pushes; check "they never push about themselves" '(( REPLY == 0 )) && [[ $(<$W/calls.log) != *blind* ]]'
$B/fake-notify remote notify --source studio-watch --key studio-watch:blind:x:2026-W51 --thread mac \
  --title Title --body Body 2>/dev/null
st=$?
check "the fake claude-pool refuses a key the real one would" \
  '(( st == 2 )) && [[ $(<$tmp/refused.log) == "key: studio-watch:blind:x:2026-W51" ]]'
: >$tmp/refused.log
print 0 >$W/notify-exit
at_check $(( T0 + 90600 ))
pushes; check "once notify works: the push it owed, once" \
  '(( REPLY == 1 )) && [[ $(pushed) == studio-watch:away:$T0\|* ]]'
at_check $(( T0 + 90900 ))
pushes; check "still one push in all" '(( REPLY == 1 ))'
print '[]' >$W/devices.json
at_check $(( T0 + 50 * 3600 ))
check "no phone paired with push: no-phone" 'health ".summary | test(\"no-phone: no phone paired\")"'
print '{"on": false, "sources": []}' >$W/local.json
at_check $(( T0 + 74 * 3600 ))
check "local notices off: notify-failing" 'health ".summary | test(\"notify-failing: claude-pool.s local notices are off\")"'
print '{"on": true, "ready": false, "sources": ["studio-watch"]}' >$W/local.json
at_check $(( T0 + 98 * 3600 ))
check "local notices on but not ready: notify-failing" 'health ".summary | test(\"notify-failing: .*not ready\")"'
print '{"on": true, "ready": true, "sources": ["studio-watch"]}' >$W/local.json
at_check $(( T0 + 122 * 3600 ))
problems; check "on and ready: notify-failing cleared" '[[ $REPLY != *notify-failing* ]]'

for bad in releases missing unexecutable; do
  fresh
  case $bad in
    releases) mkdir -p $tmp/releases/abc; cp $B/fake-notify $tmp/releases/abc/fake-notify; notify_path=$tmp/releases/abc/fake-notify ;;
    missing) notify_path= ;;
    unexecutable) print '#!/bin/zsh' >$tmp/not-run; chmod 644 $tmp/not-run; notify_path=$tmp/not-run ;;
  esac
  tailnet false $T0; network away; : >$W/calls.log
  for m in 40 45; at_check $(( T0 + m * 60 ))
  check "notify $bad: notify-path, and claude-pool never runs" \
    'health ".summary | startswith(\"notify-path: \")" && [[ $(<$W/calls.log) != *fake-notify* ]]'
done
# claude-pool's release store, as lib/release.py lays it out: current is a relative link to
# releases/<sha>, which gc removes once current moves on. A path through current, or a link
# into it, is the stable launcher; a link straight to releases/<sha> is not.
store=$tmp/share/claude-pool sha=0123456789abcdef0123456789abcdef01234567
mkdir -p $store/releases/$sha $tmp/local-bin $tmp/pinned-bin
cp $B/fake-notify $store/releases/$sha/fake-notify
ln -s releases/$sha $store/current
ln -s $store/current/fake-notify $tmp/local-bin/fake-notify
ln -s $store/releases/$sha/fake-notify $tmp/pinned-bin/fake-notify
for via in current link pinned; do
  fresh
  case $via in
    current) notify_path=$store/current/fake-notify ;;
    link) notify_path=$tmp/local-bin/fake-notify ;;
    pinned) notify_path=$tmp/pinned-bin/fake-notify ;;
  esac
  tailnet false $T0; network away; : >$W/calls.log
  for m in 30 35; at_check $(( T0 + m * 60 ))
  if [[ $via == pinned ]]; then
    check "notify, a link straight to releases/<sha>: notify-path, and claude-pool never runs" \
      'health ".summary | startswith(\"notify-path: \")" && [[ $(<$W/calls.log) != *fake-notify* ]]'
  else
    check "notify, $via through the release store's current: taken, and the push goes" \
      'health ".ok" && [[ $(pushed) == studio-watch:away:$T0\|* ]]'
  fi
done

# ---- the monthly drill

fresh; sw drill on
at 2027-01-03T18:55; now=$REPLY # the first Sunday of January
tailnet true $now; at_check $now
pushes; check "drill: not before 19:00 on the first Sunday" '(( REPLY == 0 ))'
print '{"status": "queued"}' >$W/notify-status
at_check $(( now + 300 ))
check "drill: one notice from 19:00, at home with the Studio up" \
  '[[ $(pushed) == "studio-watch:drill:2027-01|Studio watch is on|This is its monthly check that a warning would reach you." ]]'
at_check $(( now + 3600 ))
check "drill: queued after an hour is still waiting" '[[ $(state drill.result) == waiting ]] && health ".ok"'
at_check $(( now + 300 + 7500 ))
check "drill: queued after 2 hours fails" 'health ".summary | startswith(\"drill-failed: \")"'
print '{"status": "sent"}' >$W/notify-status
at_check $(( now + 300 + 9000 ))
check "drill: sent later clears it" '[[ $(state drill.result) == passed ]] && health ".ok"'
at_check $(( now + 86400 ))
pushes; check "drill: once a month" '(( REPLY == 1 ))'
fresh; sw drill on
at 2027-01-03T19:05; now=$REPLY
tailnet true $now; at_check $now; at_check $(( now + 600 ))
check "drill: sent within 2 hours passes" '[[ $(state drill.result) == passed ]]'
# Missed on the first Sunday (away): caught up later that month, but never where claude-pool
# would hold it for the night (23:00 to 08:00), which would fail it at 2 hours.
fresh; sw drill on
at 2027-01-03T19:05; now=$REPLY; tailnet true $now; network away; at_check $now
network home
at 2027-01-04T23:30; now=$REPLY; tailnet true $now; at_check $now
at 2027-01-05T07:55; now=$REPLY; at_check $now
pushes; check "drill: a catch-up at 23:30 or 07:55 waits" \
  '(( REPLY == 0 )) && [[ -z $(state drill.month) ]] && health ".ok"'
print '{"status": "queued"}' >$W/notify-status
at 2027-01-05T08:05; now=$REPLY; drill_at=$now; at_check $now
check "drill: caught up from 08:00 the next day" '[[ $(pushed) == "studio-watch:drill:2027-01|"* ]]'
# claude-pool may owe it later than asked (its hourly limit): the 2 hours start at its due.
TZ=UTC0 strftime -s due '%Y-%m-%dT%H:%M:%SZ' $(( drill_at + 3 * 3600 ))
print -r -- '{"key": "studio-watch:drill:2027-01", "status": "queued", "due": "'$due'"}' >$W/notify-status
at_check $(( drill_at + 2 * 3600 + 600 )); at_check $(( drill_at + 4 * 3600 ))
check "drill: queued 4 hours on but due an hour ago is still waiting" \
  '[[ $(state drill.result) == waiting ]] && health ".ok"'
at_check $(( drill_at + 5 * 3600 + 600 ))
check "drill: 2 hours past its due fails" 'health ".summary | startswith(\"drill-failed: \")"'
# Turned off while its notice waits: nothing about the drill opens again.
fresh; sw drill on
print '{"status": "queued"}' >$W/notify-status
at 2027-01-03T19:05; now=$REPLY; drill_at=$now; tailnet true $now; at_check $now
sw drill off
for h in 1 3 5 24; at_check $(( drill_at + h * 3600 ))
check "drill off while its notice waits: no drill-failed after" 'health ".ok" && [[ $(problems; print $REPLY) != *drill-failed* ]]'
fresh
at 2027-01-03T19:05; now=$REPLY; tailnet true $now; at_check $now
sw status
pushes; check "drill off: none sent, and status says coverage is unproven" \
  '(( REPLY == 0 )) && [[ $out == *"Drill: off; nothing has proven that a warning reaches your phone"* ]]'

# ---- the daily host key check

fresh
scan $LAN other; at_check $(( T0 + 3600 ))
check "the daily key check waits a day after enrolling" 'health ".ok"'
at_check $(( T0 + 86400 ))
check "a key that isn't enrolled at the Studio's home address: host-key-changed, no Studio push" \
  'health ".summary | startswith(\"host-key-changed: \")" && [[ ! -s $W/pushes ]]'
scan $LAN normal; at_check $(( T0 + 2 * 86400 ))
check "the enrolled key again: cleared" 'health ".ok"'
# Up on Tailscale, but nothing answers at its home address (the router moved it): a FileVault
# wait would read as off the network, so that is a problem too, once it isn't a blip.
fresh
scan $LAN none; at_check $(( T0 + 86400 ))
check "no answer at its home address once: maybe a blip, no problem yet" 'health ".ok"'
at_check $(( T0 + 86400 + 1800 )); keyscans; scans_then=$REPLY
at_check $(( T0 + 86400 + 3600 ))
keyscans
check "an hour later, still nothing: lan-silent, no Studio push" \
  '(( scans_then == REPLY - 1 )) && health ".summary | startswith(\"lan-silent: \")" && [[ ! -s $W/pushes ]]'
for h in 2 3 25 26; at_check $(( T0 + 86400 + h * 3600 ))
check "a day of that: one Studio watch needs a look push" \
  '[[ $(pushed) == "studio-watch:blind:lan-silent:2026-w51|Studio watch needs a look|The MacBook can'"'"'t watch your Mac Studio right now (the Studio doesn'"'"'t answer at its home address). Run studio-watch status on the MacBook." ]]'
scan $LAN normal; at_check $(( T0 + 86400 + 27 * 3600 ))
check "it answers again: cleared within the hour" 'health ".ok"'

# ---- snooze

fresh; sw snooze 3d
check "snooze says until when" '[[ $out == "No pushes about the Studio until 3:00 am on Dec 19." ]]'
tailnet false $T0; network away
for m in 30 35 40; at_check $(( T0 + m * 60 ))
pushes; check "snoozed: no push" '(( REPLY == 0 ))'
check "snoozed: job health says so, so mac-check shows it" \
  'health ".ok and (.summary | startswith(\"snoozed until 3:00 am on Dec 19\"))"'
sw snooze off; at_check $(( T0 + 45 * 60 ))
pushes; check "snooze off: the push it held" '(( REPLY == 1 ))'
check "snooze off: job health no longer says snoozed" 'health ".ok and .summary == \"ok\""'
# A snooze lasts at most 14 days, so a typo can't hide the Studio for years.
fresh
sw snooze 15d
check "snooze refuses more than 14 days" '(( st == 2 )) && [[ $err == *"14 days"* && -z $(state snoozeUntil) ]]'
sw snooze 9999d
check "snooze refuses 9999 days" '(( st == 2 )) && [[ -z $(state snoozeUntil) ]]'
at 2026-12-25T03:00; now=$REPLY; sw snooze 14d
check "snooze into next year names the year" '[[ $out == "No pushes about the Studio until 3:00 am on Jan 8, 2027." ]]'
# One set past the limit some other way (an older script, a hand edit) is not honored.
jq --arg u $(( T0 + 9999 * 86400 )) '.snoozeUntil = $u' $S/state.json >$tmp/state.new && mv $tmp/state.new $S/state.json
tailnet false $T0; network away
for m in 30 35; at_check $(( T0 + m * 60 ))
pushes; check "a snooze past 14 days in the state: not honored, the push goes" '(( REPLY == 1 ))'

# ---- what it runs, and its files

fresh
outage $(( T0 + 1000 )) none; for m in 10 15 50; at_check $(( T0 + m * 60 ))
tailnet true $T0 id=nStudio0002CNTRL ip=100.64.0.9; scan 100.64.0.9 normal; at_check $(( T0 + 3600 ))
scans=(${(M)${(f)"$(<$W/calls.log)"}:#fake-keyscan *})
check "keyscan only ever gets -T 5 and an address: no user name, no password" \
  '(( $#scans )) && [[ -z ${(M)scans:#^fake-keyscan -T 5 [0-9.]##} ]]'
check "nothing it runs carries a user name or password" '[[ $(<$W/calls.log) != *(@|-l |password|-o )* ]]'
print -r -- "$(<$S/state.json)" >$tmp/real-state.json; rm $S/state.json; ln -s $tmp/real-state.json $S/state.json
at_check $(( T0 + 4000 ))
check "a state file that is a link is refused" \
  '(( st == 2 )) && [[ $err == *"is a link"* ]] && health ".ok == false"'
fresh; at_check $T0
check "job health by job-health.zsh's rules" \
  'health ".v == 1 and .label == \"studio-watch\" and (.ok | type) == \"boolean\" and .every_minutes == 5
    and (.ran_at | test(\"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[-+][0-9]{2}:[0-9]{2}$\"))"'
env -i PATH=$B STUDIO_WATCH_TEST=1 STUDIO_WATCH_TEST_ROOT=$tmp STUDIO_WATCH_NOW=$now STUDIO_WATCH_TAILSCALE= \
  STUDIO_WATCH_NOTIFY= STUDIO_WATCH_KEYSCAN=/usr/bin/ssh-keyscan STUDIO_WATCH_ROUTE=$B/fake-route \
  STUDIO_WATCH_ARP=$B/fake-arp STUDIO_WATCH_SYSCTL=$B/fake-sysctl STUDIO_WATCH_STATE=$S JOB_HEALTH_DIR=$H \
  DOTFILES_LOCAL_CONFIG=$tmp/config.json $zsh_bin -f $script check >$tmp/out 2>$tmp/err
st=$? out=$(<$tmp/out) err=$(<$tmp/err)
check "test mode refuses a tool that isn't a fake" '(( st == 3 )) && [[ $err == *"STUDIO_WATCH_KEYSCAN is not under"* ]]'
sw status
check "status shows enrollment, coverage, the push path and the sleep assumption" \
  '[[ $out == *"Enrolled: studio-test"* && $out == *"Coverage: no problems"* && $out == *"Push path: $B/fake-notify"* && $out == *"pmset sleep 0"* ]]'

fresh
all_calls=(${(f)"$(<$tmp/all-calls.log)"})
check "only fakes ran, in every world above" '(( $#all_calls > 100 )) && [[ -z ${(M)all_calls:#^fake-*} ]]'
check "claude-pool refused nothing it was asked, in every world above" '[[ ! -s $tmp/refused.log ]]'
after=$(test_sandbox_untouched)
check "the real studio-watch, job health and local notice files are untouched" '[[ $after == $before ]]'
(( fails == 0 ))
