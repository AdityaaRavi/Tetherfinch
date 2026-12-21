#!/bin/bash
# Launch an independent CMIO client, verify image delivery and release after it exits.
set -eu
cd "$(dirname "$0")/.."
make mac
build/LensBridge --probe
./run.sh --check-virtual &
parent=$!
trap 'wait "$parent" || true' EXIT
sleep 4
build/LensBridge --probe --read-camera
wait "$parent"
trap - EXIT
