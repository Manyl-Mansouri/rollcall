#!/bin/bash
# Builds Rollcall.app, installs it in /Applications and opens it.
# With --no-install it only builds, into build/.
# With --release it builds for Apple silicon and Intel and zips the app, without installing it.
set -euo pipefail
cd "$(dirname "$0")"
VERSION=1.1
command -v swiftc >/dev/null && xcrun --show-sdk-path >/dev/null 2>&1 || { echo "Rollcall needs Apple's command line tools. Run: xcode-select --install"; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || { echo "Rollcall needs macOS 15 or later."; exit 1; }
A=build/Rollcall.app; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
compile() { swiftc -O -swift-version 5 -parse-as-library -target "$1-apple-macos15.0" Sources/*.swift -o "$2"; }
if [ "${1:-}" = --release ]; then
  compile arm64 build/arm64; compile x86_64 build/x86_64
  lipo -create build/arm64 build/x86_64 -output "$A/Contents/MacOS/Rollcall"; rm build/arm64 build/x86_64
else
  compile "$(uname -m)" "$A/Contents/MacOS/Rollcall"
fi
cp Collectors/* Assets/Rollcall.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.manyl.rollcall</string>
<key>CFBundleName</key><string>Rollcall</string>
<key>CFBundleExecutable</key><string>Rollcall</string>
<key>CFBundleIconFile</key><string>Rollcall</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Rollcall reads CPU, memory and disk use from your other computers over your local network.</string>
</dict></plist>
P
# Signs with your own certificate if you have one, so macOS remembers its permissions between builds.
# A release never uses an Apple Development certificate: its name carries the owner's email address.
KINDS='Developer ID Application|Apple Development'; [ "${1:-}" = --release ] && KINDS='Developer ID Application'
ID=$(security find-identity -v -p codesigning | awk -v kinds="$KINDS" '$0 ~ kinds {print $2; exit}')
codesign --force --options runtime --sign "${ID:--}" "$A"
[ "${1:-}" = --no-install ] && exit
if [ "${1:-}" = --release ]; then
  rm -f "build/Rollcall-$VERSION.zip"; ditto -c -k --keepParent "$A" "build/Rollcall-$VERSION.zip"; rm -rf "$A"
  echo "Made build/Rollcall-$VERSION.zip"; exit
fi
pkill -x Rollcall || true; sleep 1
# Moved, not copied: with a second copy around, macOS may open that one at login.
rm -rf /Applications/Rollcall.app; mv "$A" /Applications/
open /Applications/Rollcall.app ${1:+--args "$@"}
