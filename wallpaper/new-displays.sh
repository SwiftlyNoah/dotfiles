#!/bin/sh
# Give every connected display the dynamic wallpaper: displays side by side one panorama across
# them all, else each display the size built for it (building any size not built yet). Hammerspoon runs this whenever a display is plugged in
# or changes resolution (home/.hammerspoon/init.lua), so a new monitor gets Lilac Moon on its
# own. Prints the sizes it built, one "W H" per line; nothing when every size was already there.
set -eu
export PATH="/etc/profiles/per-user/$USER/bin:/usr/bin:/bin:$PATH"
cd "$(dirname "$0")"
WALLPAPERS="$HOME/Pictures/Wallpapers"

# One run at a time: plugging in a display sends several events, and a build takes a minute.
LOCK="${TMPDIR:-/tmp}/lilac-moon-new-displays.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  # A lock left by a run that died (a restart mid-build) is cleared after 15 minutes.
  [ -n "$(find "$LOCK" -maxdepth 0 -mmin +15 2>/dev/null)" ] || exit 0
  rm -rf "$LOCK"
  mkdir "$LOCK"
fi
trap 'rm -rf "$LOCK"' EXIT

# An account with a picture of its own (`"wallpaper"` in its local config, which home.nix links
# to ~/Pictures/Wallpapers/fixed.png) gives every display that. One in another theme than Lilac
# Moon (`"theme"`, which home.nix writes to ~/.config/dotfiles/theme) never builds Lilac Moon.
if [ -f "$WALLPAPERS/fixed.png" ]; then
  swift displays.swift fixed "$WALLPAPERS/fixed.png" >&2
  exit 0
fi
if [ "$(cat "$HOME/.config/dotfiles/theme" 2>/dev/null || echo lilac-moon)" != lilac-moon ]; then
  exit 0
fi

# Displays standing side by side share one scene (build.sh --span), built once per row.
ROW=$(swift displays.swift row | awk '{ printf "%s%sx%s", (NR > 1 ? "+" : ""), $1, $2 }')
if [ -n "$ROW" ]; then
  N=$(printf '%s\n' "$ROW" | tr '+' '\n' | wc -l | tr -d ' ')
  if [ -f "$WALLPAPERS/lilac-moon-span-$ROW-$N.heic" ]; then
    swift displays.swift span "$WALLPAPERS" "$ROW" >&2
  else
    ./build.sh --span >&2
    echo "$ROW"
  fi
  exit 0
fi

swift displays.swift sizes | while read -r W H; do
  if [ "$W $H" = "3024 1964" ]; then
    FILE="$WALLPAPERS/lilac-moon-dynamic.heic"
  else
    FILE="$WALLPAPERS/lilac-moon-dynamic-${W}x${H}.heic"
  fi
  if [ ! -f "$FILE" ]; then
    ./build.sh "$W" "$H" >&2
    echo "$W $H"
  fi
done

# Also for a display whose size was built before: macOS starts every new display on its default.
swift displays.swift set "$WALLPAPERS" >&2
