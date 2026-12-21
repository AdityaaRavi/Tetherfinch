#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app=build/LensBridgeViewer.app
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.lensbridge.viewer</string>
<key>CFBundleName</key><string>LensBridgeViewer</string>
<key>CFBundleExecutable</key><string>LensBridgeViewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSCameraUsageDescription</key><string>Verify the OBS Virtual Camera feed locally without recording.</string>
<key>NSCameraUseContinuityCameraDeviceType</key><true/>
</dict></plist>
PLIST
make build/accessory.o
swiftc -O -import-objc-header usb/accessory.h build/accessory.o -framework IOKit macos/Lighting.swift macos/DirectUSB.swift macos/Framing.swift macos/Video.swift tests/Viewer/main.swift -o "$app/Contents/MacOS/LensBridgeViewer"
codesign --force --sign - "$app"
