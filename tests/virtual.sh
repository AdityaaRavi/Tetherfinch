#!/bin/bash
# Exercise OBS with an independent AVFoundation client. Camera authorization
# may be requested for the local viewer the first time it runs.
set -eu
cd "$(dirname "$0")/.."
make mac
app=build/LensBridgeViewer.app
for file in tests/Viewer/main.swift macos/Framing.swift macos/Video.swift tests/viewer.sh; do
    if [[ "$file" -nt "$app/Contents/MacOS/LensBridgeViewer" ]]; then
        tests/viewer.sh
        break
    fi
done
build/LensBridge --probe | grep 'Camera OBS active false'
log=$(mktemp -d "$PWD/build/camera.XXXXXX")
echo "Diagnostics in $log"
./run.sh --check-virtual --stop-marker "$log/stop" >"$log/host" 2>&1 &
parent=$!
trap 'wait "$parent" || true' EXIT
sleep 5
open -W --stdout "$log/client" --stderr "$log/errors" "$app"
touch "$log/stop"
sleep 4
kill -0 "$parent"
build/LensBridge --probe | grep 'Camera OBS active false'
adb shell dumpsys media.camera | grep 'Device 0 is closed' | head -1 | grep closed
wait "$parent"
trap - EXIT
python3 - "$log" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
host = (root/"host").read_text()
client = (root/"client").read_text()
def means(log):
    return [int(x) for x in re.findall(r'min/avg/max \d+/(\d+)/\d+',log)]
sent = means(host)
received = means(client)
assert 'Source client released, camera idle' in host
assert 'width: 1920, height: 1080' in client
assert len(sent) >= 5 and len(received) >= 12
# Exclude the OBS 32 placeholder, then compare sampled brightness to the host.
matched = [v for v in received if v != 43 and any(abs(v-s) <= 2 for s in sent)]
assert len(matched) >= 10, (sent,received)
print('Independent 1080p reader matched',len(matched),'samples. Automatic start and explicit stop passed.')
PY
