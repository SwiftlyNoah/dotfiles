# A test file that drives code able to reach Apple events, ssh, Tailscale, claude-pool or the
# network runs itself under sandbox-exec, so a forgotten stub fails instead of reaching the real
# thing. PATH stubs alone are not enough: a script can name a tool by its absolute path, and
# agents run test files by hand, outside any sandbox of nix's.
#
#   source .../lib/test-sandbox.zsh
#   test_sandbox $0 "$@"     at the top of the test: runs the file again under the profile
#                            below and exits with its status; returns only once inside it, or
#                            inside a nix build as its build user (below)
#   test_sandbox_canary      fails the test unless what it runs under holds: the profile refuses
#                            a denied exec, an outbound connection and a write under a denied
#                            folder, or the nix build user can reach no person's session or files
#   test_sandbox_untouched   prints a listing of the real files a test must never write, to
#                            compare before and after
#
# The profile allows everything but: running osascript, osacompile, open, shortcuts,
# terminal-notifier, ssh, ssh-keyscan, any Tailscale CLI and any claude-pool; sending Apple
# events; outbound connections over IP (unix sockets stay open); and writes under the real
# ~/.config/claude-pool, ~/.local/state/claude-pool, ~/.local/state/studio-watch and
# ~/.local/state/job-health. When sandbox-exec cannot start (a sandbox that refuses another
# inside it), the test fails rather than run without one.
#
# The one place sandbox-exec can never start is a nix build on a Mac, as in `nix flake check`:
# nix puts every build under its own minimal profile, and macOS refuses a second one inside it.
# There the test still runs, in full, as what the build is: a nix build user (_nixbld1 and so
# on), with no login session and no home of its own. test_sandbox_canary then proves that, and
# fails the test when any of it is not so: not root, not the user at the Mac's screen, a member
# of nixbld, launchd's System session (so no Apple event reaches anyone's apps, Messages and
# Mail included), owning no folder in /Users, and shut out of every person's home folder, or at
# least of its Library and its claude-pool and job state folders (so no one's Messages, Mail,
# claude-pool keys or state can be read, run or written). What the
# build user can still run is ssh, ssh-keyscan and a Tailscale CLI outside /Users, so those
# tests name every such tool by a path in their own temp folder and refuse any other
# (studio-watch's STUDIO_WATCH_TEST, mac-check.test.zsh's function stubs), and check at the end
# that only their fakes ran. A build is told by what only a builder sets together: NIX_BUILD_TOP
# a folder, $out a store path, HOME the builder's /homeless-shelter, and no IN_NIX_SHELL; and
# the canary, not those variables, is what lets the test go on, so setting them by hand gets
# nothing past it. `nix develop` and nix-shell also set NIX_BUILD_TOP (and IN_NIX_SHELL), so a
# test run in a dev shell, inside another sandbox, fails.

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

# Whether this is a nix build's builder (not a dev shell), by what only a builder sets together.
test_sandbox_in_nix_build() {
  [[ -d ${NIX_BUILD_TOP:-} && ${out:-} == /nix/store/?* && $HOME == /homeless-shelter && -z ${IN_NIX_SHELL+x} ]]
}

test_sandbox() { # the test file, its arguments
  emulate -L zsh
  [[ ${TEST_SANDBOX_CANARY:-} == /* || ${TEST_SANDBOX_MODE:-} == build-user ]] && return 0
  local dir test_status
  dir=$(mktemp -d) || exit 1
  dir=${dir:A} # the sandbox matches resolved paths: /private/var, not /var
  print -r -- $TEST_SANDBOX_PROFILE >$dir/profile.sb
  mkdir $dir/canary
  if ! /usr/bin/sandbox-exec -D HOME=$HOME -D CANARY=$dir/canary -f $dir/profile.sb /usr/bin/true 2>/dev/null &&
    test_sandbox_in_nix_build; then
    rm -rf $dir
    typeset -g TEST_SANDBOX_MODE=build-user
    print -r -- "note  ${1:t} runs as this nix build's user: macOS refuses sandbox-exec inside a nix build"
    return 0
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
  [[ ${TEST_SANDBOX_MODE:-} == build-user ]] && { test_sandbox_build_user; return; }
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

# Inside a nix build: this process is a build user that can reach no person's session or files.
# Each fact is checked by asking the system, never taken from the environment.
test_sandbox_build_user() {
  emulate -L zsh
  zmodload -F zsh/stat b:zstat
  zmodload zsh/parameter
  local -a wrong console owner
  local manager home dir
  zstat -A console +uid /dev/console 2>/dev/null || console=(unknown)
  (( UID != 0 )) || wrong+=("it is root")
  [[ $console[1] == <-> && $console[1] != $UID ]] || wrong+=("it is the user at the screen, or that can't be told")
  (( ${+usergroups[nixbld]} )) || wrong+=("it is not in the nixbld group")
  manager=$(/bin/launchctl managername 2>/dev/null)
  [[ $manager == System ]] || wrong+=("its launchd session is ${manager:-unknown}, not System")
  # A person's home it can't enter holds nothing it can reach. One it can enter (a home left
  # open to others) must still keep its Library (Messages, Mail) and claude-pool's and the
  # watch's folders shut to it.
  for home in /Users/*(N/); do
    zstat -A owner +uid -- $home 2>/dev/null || { wrong+=("$home can't be read"); continue; }
    (( owner[1] == UID )) && { wrong+=("it owns $home"); continue; }
    (( owner[1] >= 500 )) && [[ -x $home ]] || continue
    for dir in Library .config/claude-pool .local/share/claude-pool .local/state/claude-pool \
      .local/state/studio-watch .local/state/job-health; do
      [[ -e $home/$dir && ( -r $home/$dir || -w $home/$dir || -x $home/$dir ) ]] && wrong+=("$home/$dir is open to it")
    done
  done
  if (( ! $#wrong )); then
    print "ok    a nix build user: not root or the user at the screen, no login session, and shut out of every person's Library, claude-pool and state folders"
    return 0
  fi
  print -r -- "FAIL  not a nix build user that can reach no one: ${(j:; :)wrong}; stopping before anything runs"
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
