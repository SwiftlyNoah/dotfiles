#!/bin/zsh
# Builds "Edge Guard.app" with swiftc and installs it to ~/Applications, only when EdgeGuard.swift
# or this script changed: macOS keeps its Accessibility permission for exactly this build, so an
# unchanged source keeps the app (and the permission) as they are. home.nix runs this on every
# rebuild; `--force` builds anyway.
set -euo pipefail
export PATH="/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

here=${0:A:h}
app="$HOME/Applications/Edge Guard.app"
stamp="$HOME/Library/Application Support/Edge Guard/build-hash"
agent=org.nix-community.home.edge-guard

hash=$(cat "$here/build.sh" "$here/EdgeGuard.swift" | shasum -a 256 | cut -d' ' -f1)
if [[ ${1:-} != --force && -d $app && -f $stamp && $(<$stamp) == $hash ]]; then
  exit 0
fi

stage=$(mktemp -d "${TMPDIR:-/tmp}/edge-guard.XXXXXX")
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Edge Guard.app"
mkdir -p "$bundle/Contents/MacOS"

# Swift 5 mode: the event tap is a C callback on one run loop, which Swift 6's isolation checks
# can't see.
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos15.0" \
  -o "$bundle/Contents/MacOS/EdgeGuard" "$here/EdgeGuard.swift"

cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Edge Guard</string>
  <key>CFBundleExecutable</key><string>EdgeGuard</string>
  <key>CFBundleIdentifier</key><string>com.noahbrauner.edge-guard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$bundle" >/dev/null
mkdir -p "$HOME/Applications" "${stamp:h}"
rm -rf "$app"
mv "$bundle" "$app"
print -r -- "$hash" > "$stamp"
# A running copy is the old build: start the new one.
launchctl kickstart -k "gui/$(id -u)/$agent" 2>/dev/null || true
