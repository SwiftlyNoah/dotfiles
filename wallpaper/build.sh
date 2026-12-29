#!/bin/sh
# Render every frame, pack the dynamic wallpaper into ~/Pictures/Wallpapers, and give each
# connected display the one built for its size.
#
#   ./build.sh            the 3024 x 1964 built-in display (and its contact sheet), plus
#                         every display connected now, for example a 3440 x 1440 ultrawide
#   ./build.sh 6016 3384  just this size (for example a 6K display not plugged in yet)
#   ./build.sh --span     one scene across the displays standing side by side now
#
# Needs uv (for numpy and Pillow) and swift (Xcode command line tools).
set -eu
export PYTHONDONTWRITEBYTECODE=1
# bootstrap.sh runs this before a new shell has home-manager's packages (uv) on PATH.
export PATH="/etc/profiles/per-user/$USER/bin:$PATH"
cd "$(dirname "$0")"
WALLPAPERS="$HOME/Pictures/Wallpapers"
mkdir -p "$WALLPAPERS"

# Pack a folder of rendered frames into one dynamic wallpaper: pack FRAMES_DIR OUT
pack() {
  # Sun positions and the dark (midnight) and light (midday) frames come from frames.py,
  # split into words on purpose.
  # shellcheck disable=SC2046
  set -- "$1" "$2" $(uv run python -c '
from frames import FRAMES
names = [f["name"] for f in FRAMES]
print(names.index("Midnight"), names.index("Midday"), *["%g,%g" % f["solar"] for f in FRAMES])
')
  # sh has no locals: names of pack's own, so the caller's FRAMES_DIR and OUT stay as they were.
  PACK_DIR=$1 PACK_OUT=$2 DARK=$3 LIGHT=$4
  shift 4
  PAIRS=""
  for f in "$PACK_DIR"/[0-9][0-9]-*.png; do
    PAIRS="$PAIRS $1 $f"
    shift
  done
  # shellcheck disable=SC2086
  swift build_heic.swift "$PACK_OUT" "$DARK" "$LIGHT" $PAIRS
}

build() { # build W H
  W=$1 H=$2
  FRAMES_DIR=${TMPDIR:-/tmp}/lilac-moon-dynamic/$W
  rm -rf "$FRAMES_DIR"
  uv run render.py --width "$W" --height "$H" --out "$FRAMES_DIR"

  OUT="$WALLPAPERS/lilac-moon-dynamic-${W}x${H}.heic"
  [ "$W" = 3024 ] && [ "$H" = 1964 ] && OUT="$WALLPAPERS/lilac-moon-dynamic.heic"
  pack "$FRAMES_DIR" "$OUT"

  if [ "$W" = 3024 ] && [ "$H" = 1964 ]; then
    uv run contact_sheet.py "$FRAMES_DIR" "$WALLPAPERS/lilac-moon-dynamic-contact-sheet.png"
  fi
}

# Displays standing side by side share one scene: a panorama as wide as all of them, plus the
# strip their bezels hide between each two (SEAM pixels, about the two bezels of a 27" 1080p
# display), cut into one dynamic wallpaper per display. The pines frame the row's outer corners,
# the cabin's lamp falls on the left display and the moon on the right. Its key names the row,
# left to right: 1920x1080+1920x1080. Prints the key.
SEAM=56
span_key() { swift displays.swift row | awk '{ printf "%s%sx%s", (NR > 1 ? "+" : ""), $1, $2 } END { if (NR) print "" }'; }
build_span() { # build_span KEY
  KEY=$1
  WIDTHS=$(printf '%s\n' "$KEY" | tr '+' '\n' | cut -dx -f1 | tr '\n' ' ')
  H=$(printf '%s\n' "$KEY" | cut -d+ -f1 | cut -dx -f2)
  N=$(printf '%s\n' "$KEY" | tr '+' '\n' | wc -l | tr -d ' ')
  TOTAL=$(( $(printf '%s\n' "$KEY" | tr '+' '\n' | cut -dx -f1 | paste -sd+ - | bc) + SEAM * (N - 1) ))
  FRAMES_DIR=${TMPDIR:-/tmp}/lilac-moon-dynamic/span-$KEY
  rm -rf "$FRAMES_DIR"
  uv run render.py --width "$TOTAL" --height "$H" --out "$FRAMES_DIR"
  # shellcheck disable=SC2086
  uv run span.py "$FRAMES_DIR" "$SEAM" $WIDTHS
  i=1
  while [ "$i" -le "$N" ]; do
    pack "$FRAMES_DIR/slice-$i" "$WALLPAPERS/lilac-moon-span-$KEY-$i.heic"
    i=$((i + 1))
  done
}

if [ "${1:-}" = --span ]; then
  KEY=$(span_key)
  [ -n "$KEY" ] || { echo "build.sh --span: the displays don't stand in one row" >&2; exit 1; }
  build_span "$KEY"
  swift displays.swift span "$WALLPAPERS" "$KEY"
  exit 0
fi

if [ $# -ge 2 ]; then
  build "$1" "$2"
else
  build 3024 1964
  swift displays.swift sizes | while read -r W H; do
    [ "$W $H" = "3024 1964" ] || build "$W" "$H"
  done
fi

# Setting it again also makes macOS reread the file after a rebuild.
swift displays.swift set "$WALLPAPERS"
