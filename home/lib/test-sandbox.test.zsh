#!/bin/zsh
# Checks home/lib/test-sandbox.zsh's choice of what a test runs under when sandbox-exec can't
# start: inside a real nix build, the test runs in full as the build user once its canary
# proves that user reaches no one (it never skips); anywhere else it fails. Run: zsh
# home/lib/test-sandbox.test.zsh
# Each case is a small test file of its own, run with a made-up environment. Where this test can
# start sandbox-exec (by hand on the Mac), each runs inside a minimal profile, as a nix build
# does, so its own sandbox-exec is refused the way nix refuses it; inside a nix build it is
# already refused. The cases run nothing but zsh, sandbox-exec, launchctl managername and the
# helper's reads of /dev/console and /Users.
emulate -L zsh
lib=${0:A:h}/test-sandbox.zsh
source $lib # only defines its functions
# Asked before anything here sets a variable of its own: $out is the build's output.
test_sandbox_in_nix_build && in_build=1 || in_build=0
tmp=$(mktemp -d)
tmp=${tmp:A}
trap 'rm -rf $tmp' EXIT
integer fails=0 st
zsh_bin=${commands[zsh]:-/bin/zsh}

pass() { print -- "ok    $1"; }
fail() { print -- "FAIL  $1\n      ${2:-}"; fails+=1; }
check() { # what, zsh condition
  if eval $2; then pass $1; else fail $1 "$2\n      status: $st\n      said: $said"; fi
}

# The minimal profile nix puts every build under on a Mac (sandbox = false), which makes macOS
# refuse any profile with a rule in it inside.
minimal='(version 1)
(allow default)
(deny file-write-setugid)'
if /usr/bin/sandbox-exec -p $minimal /usr/bin/true 2>/dev/null; then
  wrap=(/usr/bin/sandbox-exec -p $minimal)
else
  wrap=()
fi

mkdir -p $tmp/build $tmp/home
print -r -- "source $lib
test_sandbox \$0
[[ \${1:-} == canary ]] && test_sandbox_canary
print -r -- \"went on as \${TEST_SANDBOX_MODE:-nothing}\"" >$tmp/case.test.zsh

run() { # variables for the case's environment, a lone "--", the case's arguments; sets $st, $said
  local -a vars=(PATH=$PATH TMPDIR=$tmp)
  while [[ $1 != -- ]]; do vars+=($1); shift; done
  shift
  env -i $vars $wrap $zsh_bin -f $tmp/case.test.zsh "$@" >$tmp/said 2>&1
  st=$?
  said=$(<$tmp/said)
}
nix_build=(HOME=/homeless-shelter NIX_BUILD_TOP=$tmp/build out=/nix/store/00000000000000000000000000000000-tests)

run $nix_build --
check "in a nix build that refuses sandbox-exec: the test goes on as the build user, never skipped" \
  '(( st == 0 )) && [[ $said == *"note  case.test.zsh runs as this nix build'"'"'s user"* && $said == *"went on as build-user" && $said != *skip* ]]'

run $nix_build IN_NIX_SHELL=impure --
check "in a nix dev shell that refuses sandbox-exec: fails, exit 71" \
  '(( st == 71 )) && [[ $said == *"FAIL  case.test.zsh (exit 71"* && $said != *"went on"* ]]'

run HOME=$tmp/home --
check "anywhere else that refuses sandbox-exec: fails, exit 71" \
  '(( st == 71 )) && [[ $said != *"went on"* ]]'

run ${nix_build:#out=*} out=$tmp/out-not-in-the-store --
check "an output outside the nix store is no nix build: fails, exit 71" '(( st == 71 ))'

# The canary, not the variables, lets a test go on: as a person (the user at the screen, or one
# who owns a home folder), the same variables get nothing past it.
run $nix_build -- canary
if (( in_build )); then
  check "the real nix build user passes the canary and the test goes on" \
    '(( st == 0 )) && [[ $said == *"ok    a nix build user: "* && $said == *"went on as build-user" ]]'
else
  check "a person who sets a nix build's variables by hand is stopped by the canary" \
    '(( st == 1 )) && [[ $said == *"FAIL  not a nix build user that can reach no one: "* && $said != *"went on"* ]]'
fi

(( fails == 0 ))
