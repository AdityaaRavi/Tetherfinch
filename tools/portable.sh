#!/bin/bash
# Cross-build both architectures with the installed macOS SDK.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/portable
for arch in arm64 x86_64; do
    target="$arch-apple-macos14.0"
    clang -target "$target" -O2 -Wall -c usb/accessory.c -o "build/portable/$arch.o"
    swiftc -target "$target" -O -import-objc-header usb/accessory.h "build/portable/$arch.o" \
        -framework IOKit macos/*.swift -o "build/portable/$arch"
done
lipo -create build/portable/{arm64,x86_64} -output build/portable/Tetherfinch
APP_DIR=build/portable APP_BIN=build/portable/Tetherfinch tools/direct-app.sh
ditto -c -k --keepParent build/portable/Tetherfinch.app build/portable/Tetherfinch-Mac.zip
