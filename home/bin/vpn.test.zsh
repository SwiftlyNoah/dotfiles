#!/bin/zsh
# Checks vpn connected, the menu bar's probe: its exit code for made-up ifconfig listings, that
# it prints nothing, and that it runs ifconfig once and nothing else.
# Run: zsh home/bin/vpn.test.zsh
# vpn runs as its own zsh -f with PATH set to a temp bin folder holding only a stub ifconfig,
# so no folder with the real ifconfig is on it, and the Cisco command line (called by its full
# path) is never reached by a case that answers from ifconfig. The addresses are documentation
# ranges and made-up Tailscale ones.
emulate -L zsh
script=${0:A:h}/vpn
zsh_bin=$(whence -p zsh)
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
export STUB_CALLS=$tmp/calls LISTING=$tmp/listing
mkdir -p $tmp/bin $tmp/empty
integer fails=0

# ifconfig records its arguments, then prints $LISTING, or fails when there is none.
print -rl -- "#!$zsh_bin -f" 'print -r -- "ifconfig $*" >>$STUB_CALLS' \
  '[[ -f $LISTING ]] || exit 1' 'print -rn -- "$(<$LISTING)"' >$tmp/bin/ifconfig
chmod +x $tmp/bin/ifconfig

t=$'\t'
lo=("lo0: flags=8049<UP,LOOPBACK,RUNNING,MULTICAST> mtu 16384" "${t}inet 127.0.0.1 netmask 0xff000000")
en=("en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500"
  "${t}ether 02:00:00:00:00:01" "${t}inet 192.0.2.10 netmask 0xffffff00 broadcast 192.0.2.255")
# One of the system's own tunnels (iCloud Private Relay and the like): link-local IPv6 only.
system=("utun0: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1500"
  "${t}inet6 fe80::a1:b2%utun0 prefixlen 64 scopeid 0x17" "${t}nd6 options=201<PERFORMNUD,DAD>")
# Tailscale's tunnel, which lists its IPv4 address before its fd7a:115c:a1e0::/48 one.
tailscale=("utun4: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1280"
  "${t}inet6 fe80::c3:d4%utun4 prefixlen 64 scopeid 0x1b"
  "${t}inet 100.101.102.103 --> 100.101.102.103 netmask 0xffffffff"
  "${t}inet6 fd7a:115c:a1e0::1 prefixlen 48" "${t}nd6 options=201<PERFORMNUD,DAD>")
# Cisco's tunnel while connected: the address vpnagentd puts on its utun.
cisco=("utun16: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1390"
  "${t}inet 198.51.100.7 --> 198.51.100.7 netmask 0xffffff00"
  "${t}inet6 fe80::e5:f6%utun16 prefixlen 64 scopeid 0x26")
# A tunnel that holds an address but is down.
down=("utun15: flags=8050<POINTOPOINT,RUNNING,MULTICAST> mtu 1280"
  "${t}inet 198.51.100.9 --> 198.51.100.9 netmask 0xffffffff")

probe() { # what is being checked, the exit code wanted, then the listing's lines or -none
  local name=$1 want=$2 got out; shift 2
  rm -f $STUB_CALLS $LISTING
  [[ $1 == -none ]] || print -rl -- "$@" >$LISTING
  out=$(PATH=$tmp/bin $zsh_bin -f $script connected 2>&1)
  got=$?
  if [[ $got == $want && -z $out && $(<$STUB_CALLS) == "ifconfig " ]]; then
    print -- "ok    $name"
  else
    print -- "FAIL  $name\n      exit $got (want $want), output [$out], calls [$(<$STUB_CALLS 2>/dev/null)]"
    fails+=1
  fi
}

probe "disconnected, with only Tailscale's tunnel holding an IPv4 address" 1 \
  $lo $en $system $tailscale
probe "connected: a utun that is up holds an IPv4 address" 0 $lo $en $system $tailscale $cisco
probe "connected, with Cisco's tunnel listed before Tailscale's" 0 $lo $cisco $tailscale $en
probe "connected, without Tailscale" 0 $lo $en $system $cisco
probe "a tunnel that is down does not count" 1 $lo $en $system $tailscale $down
probe "the address under a down tunnel is not credited to the one before it" 1 \
  $lo $system $down $tailscale
probe "an IPv4 address on a network port is not the VPN" 1 $lo $en $system
probe "cannot tell when ifconfig fails" 3 -none
probe "cannot tell when ifconfig lists nothing" 3 ""

# With no ifconfig on PATH at all, it cannot tell either, and nothing else is tried.
out=$(PATH=$tmp/empty $zsh_bin -f $script connected 2>&1)
got=$?
if [[ $got == 3 && -z $out ]]; then
  print -- "ok    cannot tell when ifconfig is not on PATH"
else
  print -- "FAIL  cannot tell when ifconfig is not on PATH\n      exit $got (want 3), output [$out]"
  fails+=1
fi

(( fails == 0 ))
