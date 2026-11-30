#!/usr/bin/env bash
# Takes a fresh Mac from nothing to this configuration. Safe to run again.
# After it finishes, use ./rebuild.sh for every later change.
#
# On a brand-new Mac (no git yet), run it straight from GitHub; it clones the repo itself:
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/SwiftlyNoah/dotfiles/main/bootstrap.sh)"
set -euo pipefail

readonly REPO_URL="https://github.com/SwiftlyNoah/dotfiles.git"
readonly CLONE="$HOME/github/SwiftlyNoah/dotfiles"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" && pwd -P)"

# Under sudo, whoami would say "root" (breaking step 2) and ~ would be root's home.
# This script asks for your password at the points that need root.
if [ "$(id -u)" -eq 0 ]; then
  echo "Do not run bootstrap.sh with sudo. Run it as your normal user:" >&2
  echo "    ./bootstrap.sh" >&2
  echo "It will prompt for your password when it needs root." >&2
  exit 1
fi

if xcode-select -p >/dev/null 2>&1; then
  [ -n "${BOOTSTRAP_CONTINUED:-}" ] || echo "==> 0. Xcode Command Line Tools: installed"
else
  echo "==> 0. Xcode Command Line Tools (git, and the compilers Homebrew needs)"
  # The way Homebrew's installer does it: no dialog, so it also works over SSH. This
  # file makes softwareupdate offer the tools.
  touch /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
  label=$(softwareupdate --list 2>/dev/null |
    sed -nE 's/^[*] Label: (Command Line Tools for Xcode.*)$/\1/p' | sort -V | tail -n1)
  if [ -z "$label" ]; then
    echo "    softwareupdate offers no Command Line Tools. Run xcode-select --install, then this again." >&2
    exit 1
  fi
  sudo softwareupdate --install "$label" --verbose
  rm -f /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
fi

# Run from a clone. Started from GitHub (no repo around this script), clone and go on there.
if [ ! -f "$DIR/flake.nix" ]; then
  if [ -d "$CLONE/.git" ]; then
    # --autostash keeps local edits, such as the user line step 2 sets.
    git -C "$CLONE" pull --rebase --autostash
  else
    mkdir -p "$(dirname "$CLONE")"
    git clone "$REPO_URL" "$CLONE"
  fi
  echo "==> Continuing from $CLONE"
  BOOTSTRAP_CONTINUED=1 exec "$CLONE/bootstrap.sh"
fi

# The terminal running this, by the name System Settings lists it under.
case "${TERM_PROGRAM:-}" in
  Apple_Terminal) TERMINAL_APP=Terminal ;;
  WezTerm) TERMINAL_APP=WezTerm ;;
  iTerm.app) TERMINAL_APP=iTerm ;;
  *) TERMINAL_APP="this terminal" ;;
esac
# The system's privacy database opens only to an app with Full Disk Access.
has_full_disk_access() { head -c 1 "/Library/Application Support/com.apple.TCC/TCC.db" >/dev/null 2>&1; }
# Whether another account already manages this Mac's system (home/bin/mac-system-owner):
# then this account gets only its home part, and Homebrew, gh and the apps are already here.
system_elsewhere() { [ -x "$DIR/home/bin/mac-system-owner" ] && ! "$DIR/home/bin/mac-system-owner" --me; }

echo "==> Full Disk Access for $TERMINAL_APP"
# macOS lets a terminal write a few settings (the menu bar's order, Maccy's shortcut, the
# Finder sidebar) only with Full Disk Access, and only a person can turn it on: no script can,
# short of a device-management server. A switch without it skips those with a warning.
if has_full_disk_access; then
  echo "    on"
elif [ -t 0 ]; then
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" || true
  echo "    Off. In System Settings (just opened), turn on $TERMINAL_APP (use + if it isn't listed)."
  echo "    macOS applies it only after a restart of the app: quit $TERMINAL_APP (Cmd-Q), reopen it, and run"
  echo "        $DIR/bootstrap.sh"
  echo "    again. Everything already done is skipped."
  read -r -p "    Or press return to go on without it for now (a later ./rebuild.sh applies those settings): " _
fi

echo "==> 1. Determinate Nix"
if command -v nix >/dev/null 2>&1; then
  echo "    already installed"
else
  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix |
    sh -s -- install --no-confirm
  # shellcheck disable=SC1091
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

echo "==> 2. Username in flake.nix"
REAL_USER="$(whoami)"
FLAKE_USER="$(sed -nE 's/^[[:space:]]*user = "([^"]+)";.*/\1/p' "$DIR/flake.nix" | head -n1)"
if [ -z "$FLAKE_USER" ]; then
  echo "    Could not find the \"user = \" line in flake.nix. Set it by hand, then run this again." >&2
  exit 1
elif [ "$FLAKE_USER" != "$REAL_USER" ]; then
  echo "    flake.nix is set up for \"$FLAKE_USER\", but you are \"$REAL_USER\"."
  read -r -p "    Change it to \"$REAL_USER\"? [y/N] " REPLY
  if [ "$REPLY" = "y" ] || [ "$REPLY" = "Y" ]; then
    sed -i '' -E "s/^([[:space:]]*user = \")[^\"]+(\";.*)/\1${REAL_USER}\2/" "$DIR/flake.nix"
    echo "    Done. Review it with: git diff flake.nix"
  else
    echo "    Set the \"user = \" line in flake.nix yourself, then run this again." >&2
    exit 1
  fi
else
  echo "    already \"$REAL_USER\""
fi

# GitHub (this Mac's SSH key, the sign-in, the signing key), then your own settings: local/,
# a clone of your private dotfiles-local repo (local.example.json shows the format). Without
# one, it offers to make one from the example, with your GitHub name on your commits. On a new
# Mac this waits for the first switch, which installs gh; when another account already
# manages the Mac, gh is here, and doing it first means even the first switch runs on your
# own settings (your name on commits, your browser's own port).
GITHUB_DONE=
SWITCHED=
github_and_settings() {
  local login repo created=
  GITHUB_DONE=1
  if ! "$DIR/home/bin/github-setup"; then
    echo "    Not finished: fix what it reported above, then run home/bin/github-setup." >&2
  fi
  if [ -d "$DIR/local/.git" ]; then
    git -C "$DIR/local" pull --rebase --autostash || true
    echo "    local/: up to date"
    return
  fi
  gh auth status >/dev/null 2>&1 || return 0
  login="$(gh api user --jq .login)"
  repo="$login/dotfiles-local"
  if ! gh repo view "$repo" >/dev/null 2>&1; then
    if [ -t 0 ] && [ ! -f "$DIR/local/config.json" ]; then
      read -r -p "    No $repo yet. Make it now, private, from local.example.json? [Y/n] " reply
      if [ "$reply" != "n" ] && [ "$reply" != "N" ]; then
        tmp="$(mktemp -d)"
        # Your GitHub name, and GitHub's private noreply address, on your commits.
        gh api user --jq '{name: (.name // .login), email: "\(.id)+\(.login)@users.noreply.github.com"}' >"$tmp/git.json"
        jq --slurpfile git "$tmp/git.json" '.git = $git[0]' "$DIR/local.example.json" >"$tmp/config.json"
        rm "$tmp/git.json"
        (cd "$tmp" && git init -q -b main && git add config.json &&
          git -c user.name="$login" -c user.email="$(jq -r .git.email config.json)" -c commit.gpgsign=false \
            commit -q -m "My settings, from local.example.json" &&
          gh repo create dotfiles-local --private --source . --push >/dev/null) && created=1
        rm -rf "$tmp"
        [ -n "$created" ] && echo "    made $repo: edit local/config.json there (the README's Your own settings), commit and push"
      fi
    fi
    gh repo view "$repo" >/dev/null 2>&1 || {
      [ -f "$DIR/local/config.json" ] || echo "    local/: none, so local.example.json (copy it to local/config.json to make your own)"
      return 0
    }
  fi
  gh repo clone "$repo" "$DIR/local" -- -q
  echo "    local/: cloned $repo"
  # A switch that already ran used the example, so this one takes your settings.
  [ -z "$SWITCHED" ] || "$DIR/rebuild.sh"
}

if system_elsewhere; then
  echo "==> GitHub and your own settings first (this Mac's system is $("$DIR/home/bin/mac-system-owner")'s, so gh is already here)"
  export PATH="/opt/homebrew/bin:$PATH"
  github_and_settings
fi

echo "==> 3. First switch"
"$DIR/rebuild.sh"
SWITCHED=1

echo "==> 4. Claude Code"
# The official installer, not a Homebrew cask: claude updates itself in place, which a
# zap-managed cask would fight. It installs to ~/.local/bin, which the switch just put
# on PATH for new shells. This shell predates the switch, so add it here too, or the
# installer would tell you to edit ~/.zshrc (a read-only Nix store link).
export PATH="$HOME/.local/bin:$PATH"
if command -v claude >/dev/null 2>&1; then
  echo "    already installed ($(claude --version 2>/dev/null || echo 'version unknown'))"
else
  curl -fsSL https://claude.ai/install.sh | bash
fi

echo "==> 5. GitHub (this Mac's SSH key, sign-in, the signing key, and your own settings)"
if [ -n "$GITHUB_DONE" ]; then
  echo "    done before the first switch"
else
  github_and_settings
fi

echo "==> 6. Claude setup (account pool, session defaults, shared browser)"
# Needs a GitHub sign-in, since the pool lives in a private repo.
if ! "$DIR/home/bin/claude-setup"; then
  echo "    Not finished: fix what it reported above, then run home/bin/claude-setup." >&2
fi

echo "==> 7. Latest versions of everything else (Homebrew, npm CLIs, Python)"
"$DIR/home/bin/mac-update" --packages

echo "==> 8. Wallpaper"
# Rendered here rather than stored, since it's a few megabytes of pixels.
if [ ! -f ~/Pictures/Wallpapers/lilac-moon-dynamic.heic ] && ! "$DIR/wallpaper/build.sh"; then
  echo "    Not finished: fix what it reported above, then run wallpaper/build.sh." >&2
fi

echo "==> 9. Screen lock"
# macOS turns the screen lock on only with your password, so no setting can do it.
if sysadminctl -screenLock status 2>&1 | grep -q immediate; then
  echo "    on"
elif [ -t 0 ]; then
  echo "    Turning it on: enter your Mac password."
  sysadminctl -screenLock immediate -password - || true
fi

# What's left needs a person: a password, a browser sign-in, a permission or a drive.
todo=()
gh auth status >/dev/null 2>&1 || todo+=("Sign in to GitHub: home/bin/github-setup, then home/bin/claude-setup")
command -v claude >/dev/null && ! claude auth status >/dev/null 2>&1 &&
  todo+=("Sign in to Claude: claude /login")
has_full_disk_access ||
  todo+=("Give $TERMINAL_APP Full Disk Access (System Settings > Privacy & Security), reopen it, then ./rebuild.sh: the menu bar order, Maccy and the Finder sidebar wait for it")
todo+=("Approve Accessibility for Hammerspoon, AltTab and Maccy when each asks (System Settings > Privacy & Security > Accessibility)")
# The Mac's own (Xcode, FileVault, backups, App Store apps) belong to the
# account that manages its system.
if system_elsewhere; then
  todo+=("Sign in to your own Apple ID, 1Password and Chrome, and to the sites your agents use in your shared browser (its Dock launcher)")
  todo+=("Reach this Mac from your own phone or laptop: ask $("$DIR/home/bin/mac-system-owner") to share it from Tailscale's admin console, then claude-pool remote pair")
else
  [ -d /Applications/Xcode.app ] || ls -d /Applications/Xcode-*.app >/dev/null 2>&1 ||
    todo+=("Install Xcode with the Xcodes app (Apple ID), then ./rebuild.sh to add idb-companion and home/bin/claude-setup to build the pool's menu bar app (it needs the full Xcode)")
  fdesetup status | grep -q "FileVault is On" ||
    todo+=("Turn on FileVault (System Settings > Privacy & Security), and save the recovery key in 1Password")
  tmutil destinationinfo 2>/dev/null | grep -q "^Name" ||
    todo+=("Add your Time Machine drives (Encrypt backups on), and keep the passwords in 1Password")
  todo+=("Install the App Store apps by hand: ColorSlurp, Transporter, and Amphetamine on a laptop (configuration.nix lists their IDs)")
fi
# Your own, in every account.
# The Chrome extensions profile (1Password in every Chrome profile, no Claude in Chrome) is a
# user profile, so each account approves its own. Opening it hands it to System Settings.
if ! profiles list 2>/dev/null | grep -q "profileIdentifier: local.dotfiles.chrome-extensions$"; then
  [ -t 0 ] && open "$DIR/home/chrome/extensions.mobileconfig" || true
  todo+=("Approve the Chrome extensions profile (1Password everywhere, no Claude in Chrome) in System Settings > General > Device Management (open home/chrome/extensions.mobileconfig if it isn't listed there)")
fi
sysadminctl -screenLock status 2>&1 | grep -q immediate ||
  todo+=("Turn on the screen lock: sysadminctl -screenLock immediate -password -")
[ -n "$(jq -r '.chromeProfiles[]?' "$DIR/local/config.json" 2>/dev/null)" ] && ! "$DIR/home/bin/chrome-profiles" --check >/dev/null 2>&1 &&
  todo+=("Sign in to and name your Chrome profiles: home/bin/chrome-profiles says which")
[ -n "$(jq -r '.workRepos[]?' "$DIR/local/config.json" 2>/dev/null)" ] &&
  todo+=("Set up your work repos: work-bootstrap")

echo "==> Done. Use ./rebuild.sh for every later change. Still to do:"
for item in "${todo[@]}"; do echo "    - $item"; done
echo "    Check the result any time with mac-check."
# The Dock, the menu bar and the login items take everything only from a fresh login.
if [ -t 0 ]; then
  read -r -p "==> Log out now so the Dock, menu bar and login apps pick it all up? [y/N] " reply
  if [ "$reply" = "y" ] || [ "$reply" = "Y" ]; then
    osascript -e 'tell application "System Events" to log out' || true
  fi
fi
