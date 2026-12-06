#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# The bar's tests, headless and in a few seconds: every Lua file parses with the Lua 5.5 the bar
# runs, then each test/test_*.lua loads the whole config against the stub (stub.lua) and the
# fixture home. Needs jq. Runs in `nix flake check` too.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
config=$(dirname "$here")
# shellcheck source=lua.sh
. "$here/lua.sh"

luac=$(dirname "$lua")/luac
find "$config" -name '*.lua' -exec "$luac" -p {} +
"$luac" -p "$config/sketchybarrc"

home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
# New York's time, spelled out so it needs no time zone files (the Nix sandbox may have none).
export TZ=EST5EDT,M3.2.0,M11.1.0 BAR_FIXTURE_HOME="$home"
"$lua" "$here/fixture.lua" "$home" 1770751800 # the stub's clock (stub.lua)

status=0
for t in "$here"/test_*.lua; do
  "$lua" "$t" || status=1
done
exit $status
