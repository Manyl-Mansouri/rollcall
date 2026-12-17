#!/bin/bash
# Builds Rollcall.app, installs it in /Applications and opens it.
# With --no-install it only builds, into build/.
set -euo pipefail
cd "$(dirname "$0")"
A=build/Rollcall.app; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos15.0" Sources/*.swift -o "$A/Contents/MacOS/Rollcall"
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
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Rollcall reads CPU, memory and disk use from your other computers over your local network.</string>
</dict></plist>
P
# Signs with your own certificate if you have one, so macOS remembers its permissions between builds.
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application|Apple Development/{print $2; exit}')
codesign --force --options runtime --sign "${ID:--}" "$A"
[ "${1:-}" = --no-install ] && exit
pkill -x Rollcall || true; sleep 1
rm -rf /Applications/Rollcall.app; cp -R "$A" /Applications/
open /Applications/Rollcall.app ${1:+--args "$@"}
