# shellcheck shell=sh
# Sourced by run.sh and bar.sh: sets $lua to the Lua the bar runs. $LUA wins (the flake check
# passes Nix's lua5_5); else the one SketchyBar's Nix wrapper puts first on its PATH.
lua=${LUA:-}
if [ -z "$lua" ] && wrapper=$(command -v sketchybar); then
  dir=$(grep -o '/nix/store/[a-z0-9]*-lua-5\.5[0-9.]*/bin' "$wrapper" | head -n 1)
  [ -n "$dir" ] && lua=$dir/lua
fi
if [ -z "$lua" ] || [ "$("$lua" -e 'io.write(_VERSION)')" != "Lua 5.5" ]; then
  echo "no Lua 5.5 found: set LUA to the one SketchyBar runs" >&2
  exit 1
fi
