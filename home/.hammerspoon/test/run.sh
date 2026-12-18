#!/bin/sh
# Hammerspoon's config, headless and in a second: each test/test_*.lua loads the whole init.lua
# against the stub (stub.lua), with a temporary home. Runs in `nix flake check` too, with the
# Lua 5.4 Hammerspoon runs; set LUA to use another.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
lua=${LUA:-lua}
"$lua" -e 'assert(_VERSION == "Lua 5.4", "Hammerspoon runs Lua 5.4, this is " .. _VERSION)'

home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HS_TEST_HOME="$home"

status=0
for t in "$here"/test_*.lua; do
  "$lua" "$t" || status=1
done
exit $status
