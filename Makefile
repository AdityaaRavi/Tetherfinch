.PHONY: mac android install test preview
mac: build/Tetherfinch

USB_FLAGS = -import-objc-header usb/accessory.h build/accessory.o -framework IOKit

build/accessory.o: usb/accessory.c usb/accessory.h
	mkdir -p build
	clang -O2 -Wall -c $< -o $@

build/Tetherfinch: macos/*.swift build/accessory.o
	mkdir -p build
	swiftc -O $(USB_FLAGS) macos/*.swift -o $@

android:
	cd android && ./gradlew assembleDebug

install: android
	adb install --user 0 -r android/build/outputs/apk/debug/Tetherfinch-debug.apk

test: mac
	build/Tetherfinch --test

preview: mac
	build/Tetherfinch --check-preview

.PHONY: bundle preview60
build/TetherfinchCamera: camera/main.swift
	mkdir -p build
	swiftc -O $< -o $@

bundle: mac build/TetherfinchCamera
	python3 tools/package.py

preview60: mac
	build/Tetherfinch --check-preview --60

.PHONY: check
check: bundle
	build/TetherfinchCamera --self-test
	swiftc $(USB_FLAGS) macos/Lighting.swift macos/DirectUSB.swift macos/Video.swift macos/Framing.swift tests/main.swift -o build/FramingTests
	build/FramingTests

.PHONY: direct
direct: build/direct/Tetherfinch.app/Contents/MacOS/Tetherfinch

build/direct/Tetherfinch.app/Contents/MacOS/Tetherfinch: build/Tetherfinch tools/direct-app.sh assets/Tetherfinch.icns LICENSE.md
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
