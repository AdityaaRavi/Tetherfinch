#!/bin/bash
# Self-contained local development app. The public build still needs Developer ID.
set -eu
cd "$(dirname "$0")/.."
app=${APP_DIR:-build/direct}/LensBridge.app
mkdir -p "$app/Contents/MacOS"
cp "${APP_BIN:-build/LensBridge}" "$app/Contents/MacOS/LensBridge.new"
mv "$app/Contents/MacOS/LensBridge.new" "$app/Contents/MacOS/LensBridge"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.lensbridge.usb</string>
<key>CFBundleName</key><string>LensBridge</string>
<key>CFBundleExecutable</key><string>LensBridge</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSCameraUsageDescription</key><string>Publish phone video to the selected virtual camera.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
