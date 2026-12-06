#!/bin/zsh
# Builds "Mac Jobs.app" from main.c with the Xcode command line tools and installs it to
# ~/Applications (MAC_JOBS_APPS in tests). home.nix runs this on every rebuild, and it builds only
# when the installed app was not made from this main.c and this script: macOS keeps the app's
# removable volume permission only while its code stays the same. `--force` builds anyway.
#
# The build is reproducible: the same main.c and toolchain give the same binary and the same ad
# hoc signature (cdhash), so even a forced rebuild keeps the permission (test.zsh checks it).
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

here=${0:A:h}
apps=${MAC_JOBS_APPS:-$HOME/Applications}
app="$apps/Mac Jobs.app"
stamp=Contents/Resources/source-hash

hash=$(cat "$here/build.sh" "$here/main.c" | shasum -a 256 | cut -d' ' -f1)
if [[ ${1:-} != --force && -f $app/$stamp && $(<"$app/$stamp") == $hash ]] &&
  codesign --verify "$app" 2>/dev/null; then
  exit 0
fi

stage=$(mktemp -d "${TMPDIR:-/tmp}/mac-jobs.XXXXXX")
trap 'rm -rf "${stage:?}"' EXIT
bundle="$stage/Mac Jobs.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"

# Unsigned by the linker: codesign signs the whole bundle below.
clang -Os -Wall -Wextra -Werror -mmacosx-version-min=15.0 -Wl,-no_adhoc_codesign \
  -o "$bundle/Contents/MacOS/mac-jobs" "$here/main.c"

# LSBackgroundOnly: opened from Finder it shows nothing, and with no job it just exits.
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Mac Jobs</string>
  <key>CFBundleDisplayName</key><string>Mac Jobs</string>
  <key>CFBundleExecutable</key><string>mac-jobs</string>
  <key>CFBundleIdentifier</key><string>com.noahbrauner.mac-jobs</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSBackgroundOnly</key><true/>
  <key>NSRemovableVolumesUsageDescription</key><string>mac-tidy copies folders and archives old transcripts to your external disks.</string>
</dict>
</plist>
PLIST
print -r -- "$hash" > "$bundle/$stamp"

xattr -cr "$bundle"
codesign --force --sign - "$bundle"
mkdir -p "$apps"
rm -rf "${app:?}"
mv "$bundle" "$app"
print -r -- "$app"
