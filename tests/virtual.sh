#!/bin/bash
# Exercise OBS with an independent AVFoundation client. Camera authorization
# may be requested for the local viewer the first time it runs.
set -eu
cd "$(dirname "$0")/.."
make mac
app=build/TetherfinchViewer.app
for file in tests/Viewer/main.swift macos/Lighting.swift macos/Framing.swift macos/Video.swift macos/DirectUSB.swift usb/accessory.{c,h} tests/viewer.sh; do
    if [[ "$file" -nt "$app/Contents/MacOS/TetherfinchViewer" ]]; then
        tests/viewer.sh
        break
    fi
done
build/Tetherfinch --probe | grep 'Camera OBS active false'
log=$(mktemp -d "$PWD/build/camera.XXXXXX")
echo "Diagnostics in $log"
build/Tetherfinch --check-virtual --stop-marker "$log/stop" >"$log/host" 2>&1 &
parent=$!
trap 'wait "$parent" || true' EXIT
sleep 5
open -W --stdout "$log/client" --stderr "$log/errors" "$app"
touch "$log/stop"
sleep 4
kill -0 "$parent"
build/Tetherfinch --probe | grep 'Camera OBS active false'
wait "$parent"
trap - EXIT
python3 tests/verify_virtual.py "$log"
