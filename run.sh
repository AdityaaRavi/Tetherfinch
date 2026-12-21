#!/bin/bash
set -eu
cd "$(dirname "$0")"
key=$(uuidgen)
adb shell am start -S --user 0 -n dev.lensbridge/.Desk --es key "$key"
port=$(adb forward tcp:0 "localabstract:lensbridge.$key")
trap 'adb forward --remove tcp:"$port" || true; adb shell am force-stop --user 0 dev.lensbridge || true' EXIT
sleep 1
"${LENSBRIDGE_BIN:-build/LensBridge}" "$port" "$@"
