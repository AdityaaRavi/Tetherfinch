#!/bin/bash
# Self-contained local development app. The public build still needs Developer ID.
set -eu
cd "$(dirname "$0")/.."
app=${APP_DIR:-build/direct}/Tetherfinch.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp assets/Tetherfinch.icns LICENSE.md "$app/Contents/Resources/"
cp "${APP_BIN:-build/Tetherfinch}" "$app/Contents/MacOS/Tetherfinch.new"
mv "$app/Contents/MacOS/Tetherfinch.new" "$app/Contents/MacOS/Tetherfinch"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.tetherfinch.usb</string>
<key>CFBundleIconFile</key><string>Tetherfinch.icns</string>
<key>CFBundleName</key><string>Tetherfinch</string>
<key>CFBundleExecutable</key><string>Tetherfinch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>6</string>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSCameraUseContinuityCameraDeviceType</key><true/>
<key>NSCameraUsageDescription</key><string>Use your iPhone’s Continuity Camera for live preview and virtual webcam output.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
