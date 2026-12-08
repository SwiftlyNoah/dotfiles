#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# Runs this folder's whole config as a test bar beside the real one, against the fixture home,
# and writes what it drew to a folder: bar.json and items.json (`--query` of the bar and of every
# item, for render.swift), side-effects.log (what it would have run outside itself), and its logs.
#
#   test/bar.sh [<out folder>] [--private] [--popup=<item>]...
#
# --popup opens that item's popup before the dump, for `render.swift <out> <png> <item>`.
#
# The test bar has a name of its own (SketchyBar's mach port follows its name), so it only ever
# talks to itself; BAR_TEST=1 logs every hs, open and SketchyBar command instead of running it,
# and puts the bar at the bottom of the main screen, inset, where Hammerspoon's watchdog never
# takes it for the band. It is stopped, by its own PID, after a few seconds.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
config=$(dirname "$here")
out=
private=0
popups=
for a in "$@"; do
  case $a in
    --private) private=1 ;;
    --popup=*) popups="$popups ${a#--popup=}" ;;
    *) out=$a ;;
  esac
done
[ -n "$out" ] || out=$(mktemp -d)
mkdir -p "$out"
# shellcheck source=lua.sh
. "$here/lua.sh"
real=$(command -v sketchybar) || { echo "bar.sh: no sketchybar on PATH" >&2; exit 1; }

tmp=$(mktemp -d)
"$lua" "$here/fixture.lua" "$tmp/home" "$(date +%s)"
# The app font's glyph map (from Nix, nothing of mine), so the app in front gets its glyph.
icons=$HOME/.config/sketchybar-app-font
if [ -d "$icons" ]; then mkdir -p "$tmp/home/.config" && ln -s "$icons" "$tmp/home/.config/"; fi
name=sketchybar-test-$$
ln -s "$real" "$tmp/$name"
bar() { "$tmp/$name" "$@"; }

# Any `open` the config runs for real lands here instead (hs and SketchyBar's CLI are logged by
# U.cmd, and the test checks that every command goes through it).
mkdir "$tmp/shim"
printf '#!/bin/sh\necho "open $*" >> "%s/real-calls.log"\nexit 1\n' "$out" > "$tmp/shim/open"
chmod +x "$tmp/shim/open"
: > "$out/real-calls.log"
: > "$out/side-effects.log"

PATH="$tmp/shim:$PATH" BAR_TEST=1 BAR_TEST_LOG="$out/side-effects.log" HOME="$tmp/home" \
  STUDIO_SENSORS_DIR="$tmp/home/studio" "$tmp/$name" --config "$config/sketchybarrc" \
  > "$out/bar.out.log" 2> "$out/bar.err.log" &
pid=$!
stop() {
  kids=$(pgrep -P "$pid" || true)
  kill "$pid" 2> /dev/null || true
  for k in $kids; do kill "$k" 2> /dev/null || true; done
  rm -rf "$tmp"
}
trap stop EXIT INT TERM

# edge.band is added last, so once it answers the whole config has run.
i=0
until bar --query edge.band > /dev/null 2>&1; do
  i=$((i + 1))
  [ $i -lt 100 ] || { echo "bar.sh: the test bar never finished its config" >&2; cat "$out/bar.err.log" >&2; exit 1; }
  sleep 0.1
done

# What the apps around the bar would send it, invented, once SbarLua listens for events.
sleep 1
[ $private = 1 ] || bar --trigger noah_privacy ON=0 WHY=
bar --trigger noah_moon STATE=tinted COLOR=#c4a7e7
bar --trigger noah_pool ACCOUNT=login PCT=37 MOVED=0 STATE=ok SESSIONS=3 NEEDS=0 RESETS=
bar --trigger front_app_switched INFO=Finder
sleep 2 # for the jq runs that fill the pills
for p in $popups; do bar --set "$p" popup.drawing=on; done
[ -z "$popups" ] || sleep 1

bar --query bar > "$out/bar.json"
jq -r '.items[]' "$out/bar.json" | while read -r item; do bar --query "$item"; done > "$out/items.raw"
jq -s . "$out/items.raw" > "$out/items.json"

ran=$(wc -l < "$out/real-calls.log" | tr -d ' ')
logged=$(wc -l < "$out/side-effects.log" | tr -d ' ')
failed=$(grep -c 'failed: ' "$out/bar.err.log" || true)
echo "bar.sh: $(jq length "$out/items.json") items in $out; $logged side effects logged, $ran run for real, $failed items failed"
[ "$ran" = 0 ] && [ "$failed" = 0 ]
