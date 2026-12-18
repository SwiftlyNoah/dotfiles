# A test file that drives code able to reach Apple events, ssh, Tailscale, claude-pool or the
# network runs itself under sandbox-exec, so a forgotten stub fails instead of reaching the real
# thing. PATH stubs alone are not enough: a script can name a tool by its absolute path, and
# agents run test files by hand, outside any sandbox of nix's.
#
#   source .../lib/test-sandbox.zsh
#   test_sandbox $0 "$@"     at the top of the test: runs the file again under the profile
#                            below and exits with its status; returns only once inside it
#   test_sandbox_canary      fails the test unless the profile refuses a denied exec, an
#                            outbound connection and a write under a denied folder
#   test_sandbox_untouched   prints a listing of the real files a test must never write, to
#                            compare before and after
#
# The profile allows everything but: running osascript, osacompile, open, shortcuts,
# terminal-notifier, ssh, ssh-keyscan, any Tailscale CLI and any claude-pool; sending Apple
# events; outbound connections over IP (unix sockets stay open); and writes under the real
# ~/.config/claude-pool, ~/.local/state/claude-pool, ~/.local/state/studio-watch and
# ~/.local/state/job-health. When sandbox-exec cannot start (a sandbox that refuses another
# inside it), the test fails rather than run without one. The one exception is a nix build, as
# in `nix flake check`: this Mac's nix builders refuse any profile but an empty one, so there
# the test is skipped, saying so, and runs only by hand on the Mac. A build is told by what only
# a builder sets together: NIX_BUILD_TOP a folder, $out a store path, HOME the builder's
# /homeless-shelter, and no IN_NIX_SHELL. `nix develop` and nix-shell also set NIX_BUILD_TOP
# (and IN_NIX_SHELL), so a test run in a dev shell, inside another sandbox, still fails.

typeset -g TEST_SANDBOX_PROFILE='(version 1)
(allow default)
(deny appleevent-send)
(deny process-exec
  (regex #"/(osascript|osacompile|open|shortcuts|terminal-notifier|ssh|ssh-keyscan|claude-pool)$")
  (regex #"/[Tt]ailscale$")
  (subpath (string-append (param "HOME") "/.local/share/claude-pool")))
(deny network-outbound (remote ip))
(deny file-write*
  (subpath (param "CANARY"))
  (subpath (string-append (param "HOME") "/.config/claude-pool"))
  (subpath (string-append (param "HOME") "/.local/state/claude-pool"))
  (subpath (string-append (param "HOME") "/.local/state/studio-watch"))
  (subpath (string-append (param "HOME") "/.local/state/job-health")))'

test_sandbox() { # the test file, its arguments
  emulate -L zsh
  [[ ${TEST_SANDBOX_CANARY:-} == /* ]] && return 0
  local dir test_status
  dir=$(mktemp -d) || exit 1
  dir=${dir:A} # the sandbox matches resolved paths: /private/var, not /var
  print -r -- $TEST_SANDBOX_PROFILE >$dir/profile.sb
  mkdir $dir/canary
  if ! /usr/bin/sandbox-exec -D HOME=$HOME -D CANARY=$dir/canary -f $dir/profile.sb /usr/bin/true 2>/dev/null &&
    [[ -d ${NIX_BUILD_TOP:-} && ${out:-} == /nix/store/?* && $HOME == /homeless-shelter && -z ${IN_NIX_SHELL+x} ]]; then
    rm -rf $dir
    local file=${1:A}
    [[ $file == */home/* ]] && file=home/${file#*/home/}
    print -r -- "skip  ${1:t}: sandbox-exec can't start inside this nix build, so it runs only by hand: zsh $file"
    exit 0
  fi
  TEST_SANDBOX_CANARY=$dir/canary TEST_SANDBOX_HOME=$HOME /usr/bin/sandbox-exec \
    -D HOME=$HOME -D CANARY=$dir/canary -f $dir/profile.sb ${commands[zsh]:-/bin/zsh} -f $1 "${@[2,-1]}"
  test_status=$?
  rm -rf $dir
  (( test_status )) && print -r -- "FAIL  ${1:t} (exit $test_status; 71 means sandbox-exec could not start)"
  exit $test_status
}

test_sandbox_canary() {
  emulate -L zsh
  local refused=() out
  out=$(/usr/bin/ssh -V 2>&1)
  [[ $out != *OpenSSH* ]] && refused+=(exec)
  zmodload zsh/net/tcp
  out=$(ztcp 127.0.0.1 9 2>&1)
  [[ $out == *"not permitted"* ]] && refused+=(network)
  out=$( { print canary >$TEST_SANDBOX_CANARY/write } 2>&1)
  [[ ! -e $TEST_SANDBOX_CANARY/write && $out == *"not permitted"* ]] && refused+=(write)
  if (( $#refused == 3 )); then
    # Only now that the profile is known to hold: one write where the real pool keeps its settings.
    local real=$TEST_SANDBOX_HOME/.config/claude-pool/.test-sandbox-canary-$$
    { print canary >$real } 2>/dev/null
    if [[ -e $real ]]; then
      rm -f $real
    else
      refused+=(pool)
    fi
  fi
  if (( $#refused == 4 )); then
    print "ok    the sandbox refuses an exec, a connection and writes to the real pool's folder"
    return 0
  fi
  print "FAIL  the sandbox refused only: ${refused:-nothing}; stopping before anything real runs"
  exit 1
}

test_sandbox_untouched() { # the real files, with their sizes and times, or "absent"
  emulate -L zsh
  zmodload -F zsh/stat b:zstat
  local home=${TEST_SANDBOX_HOME:-$HOME} file
  local -a seen
  # Where the real job runs (the MacBook), it writes these files itself every five minutes, so
  # a listing would differ without any test's doing: the profile's refusal stands alone there.
  if [[ -e $home/Library/LaunchAgents/org.nix-community.home.studio-watch.plist ]]; then
    print "the real studio-watch job runs here"
    return
  fi
  for file in $home/.local/state/studio-watch $home/.local/state/studio-watch/*(DN) \
    $home/.local/state/job-health/studio-watch.json \
    $home/.config/claude-pool/remote/local-notices.json \
    $home/.config/claude-pool/remote/local-notices-spool.json \
    $home/.local/state/claude-pool/remote/local-notices.log; do
    if zstat -L -A seen +mtime +size -- $file 2>/dev/null; then
      print -r -- "$file $seen"
    else
      print -r -- "$file absent"
    fi
  done
}
