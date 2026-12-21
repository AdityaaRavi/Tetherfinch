#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app=build/TetherfinchViewer.app
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.tetherfinch.viewer</string>
<key>CFBundleName</key><string>TetherfinchViewer</string>
<key>CFBundleExecutable</key><string>TetherfinchViewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSCameraUsageDescription</key><string>Verify the OBS Virtual Camera feed locally without recording.</string>
<key>NSCameraUseContinuityCameraDeviceType</key><true/>
</dict></plist>
PLIST
make build/accessory.o
swiftc -O -import-objc-header usb/accessory.h build/accessory.o -framework IOKit macos/Lighting.swift macos/DirectUSB.swift macos/Framing.swift macos/Video.swift tests/Viewer/main.swift -o "$app/Contents/MacOS/TetherfinchViewer"
codesign --force --sign - "$app"
