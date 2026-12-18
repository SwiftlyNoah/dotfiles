#!/bin/zsh
# Builds Noah's Mac into a temporary folder (never installing or restarting it) and runs the
# Room tests (Tests/) against a fake `noah` (Tests/fake-noah) that answers from the room
# fixtures in Fixtures/room, which are copied from noah-os's test/fixtures/room, the menu's
# tests (the rows the bar draws, menu.json, the native menu), and the bar guard's tests
# against a fake SketchyBar and launchd.
set -euo pipefail
export PATH="/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

here=${0:A:h}
stage=$(mktemp -d "${TMPDIR:-/tmp}/noahs-mac-test.XXXXXX")
trap 'rm -rf "$stage"' EXIT
target="$(uname -m)-apple-macos15.0"

# The whole app, as build.sh compiles it.
swiftc -parse-as-library -swift-version 6 -warnings-as-errors -target "$target" \
  -o "$stage/NoahsMac" "$here"/Sources/*.swift

# Everything that needs no app running with the tests: the room's model and CLI client, the
# menu's rows, menu.json and the native menu's items, the portal's status line, the bar guard and look, and
# the user switcher's and sound outputs' lists.
plain=(Room RoomCLI RoomLinks MenuExport RoomMenuItems Bar BarGuard BarLook Portal LocalConfig Users Outputs)
swiftc -parse-as-library -swift-version 6 -warnings-as-errors -target "$target" \
  -o "$stage/room-tests" $here/Sources/${^plain}.swift "$here"/Tests/*.swift

# The remote tests' host: a home whose noah-os is the fake, reached through Tests/fake-ssh.
mkdir -p "$stage/ssh-home/coding/noah-os/bin" "$stage/empty-home"
ln -s "$here/Tests/fake-noah" "$stage/ssh-home/coding/noah-os/bin/noah"

ROOM_FIXTURES="$here/Fixtures/room" FAKE_NOAH="$here/Tests/fake-noah" TEST_SCRATCH="$stage" \
  FAKE_SSH="$here/Tests/fake-ssh" FAKE_SSH_HOME="$stage/ssh-home" "$stage/room-tests"
