#!/bin/bash
set -eu
cd "$(dirname "$0")"
key=$(uuidgen)
adb shell am start -S --user 0 -n dev.tetherfinch/.Desk --es key "$key"
port=$(adb forward tcp:0 "localabstract:tetherfinch.$key")
trap 'adb forward --remove tcp:"$port" || true; adb shell am force-stop --user 0 dev.tetherfinch || true' EXIT
sleep 1
"${TETHERFINCH_BIN:-build/Tetherfinch}" "$port" "$@"
