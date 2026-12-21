#!/bin/bash
# Exercise OBS with an independent AVFoundation client. Camera authorization
# may be requested for the local viewer the first time it runs.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
    "") make mac ;;
    --iphone) make direct ;;
    *) echo "Usage: tests/virtual.sh [--iphone]" >&2; exit 2 ;;
esac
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
if [[ "${1:-}" == --iphone ]]; then
    open -W --stdout "$log/host" --stderr "$log/host-errors" build/direct/Tetherfinch.app \
        --args --iphone --check-virtual --stop-marker "$log/stop" &
else
    build/Tetherfinch --check-virtual --stop-marker "$log/stop" >"$log/host" 2>&1 &
fi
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
