.PHONY: mac android install test preview
mac: build/LensBridge

USB_FLAGS = -import-objc-header usb/accessory.h build/accessory.o -framework IOKit

build/accessory.o: usb/accessory.c usb/accessory.h
	mkdir -p build
	clang -O2 -Wall -c $< -o $@

build/LensBridge: macos/*.swift build/accessory.o
	mkdir -p build
	swiftc -O $(USB_FLAGS) macos/*.swift -o $@

android:
	cd android && ./gradlew assembleDebug

install: android
	adb install --user 0 -r android/build/outputs/apk/debug/LensBridge-debug.apk

test: mac
	build/LensBridge --test

preview: mac
	build/LensBridge --check-preview

.PHONY: bundle preview60
build/LensBridgeCamera: camera/main.swift
	mkdir -p build
	swiftc -O $< -o $@

bundle: mac build/LensBridgeCamera
	python3 tools/package.py

preview60: mac
	build/LensBridge --check-preview --60

.PHONY: check
check: bundle
	build/LensBridgeCamera --self-test
	swiftc $(USB_FLAGS) $(TEST_PIPELINE) tests/main.swift -o build/FramingTests
	build/FramingTests
	python3 -B -m unittest discover -s tests

.PHONY: direct
direct: build/direct/LensBridge.app/Contents/MacOS/LensBridge

build/direct/LensBridge.app/Contents/MacOS/LensBridge: build/LensBridge tools/direct-app.sh
	tools/direct-app.sh

.PHONY: portable
portable:
	tools/portable.sh

TEST_PIPELINE = macos/Lighting.swift macos/DirectUSB.swift macos/Video.swift macos/Framing.swift
build/Latency: tests/Latency/main.swift $(TEST_PIPELINE) build/accessory.o
	swiftc -O $(USB_FLAGS) $(TEST_PIPELINE) $< -o $@

.PHONY: benchmark
benchmark: build/Latency
	build/Latency

# Both platforms, without opening a camera or installing anything on a device.
.PHONY: verify
verify: check build/Latency
	cd android && ./gradlew assembleDebug lintDebug
