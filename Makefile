.PHONY: mac android install test preview
mac: build/LensBridge

build/LensBridge: macos/*.swift
	mkdir -p build
	swiftc -O macos/*.swift -o $@

android:
	cd android && ./gradlew assembleDebug

install: android
	adb install --user 0 -r android/build/outputs/apk/debug/LensBridge-debug.apk

test: mac
	./run.sh --test

preview: mac
	./run.sh --check-preview

.PHONY: bundle preview60
build/LensBridgeCamera: camera/main.swift
	mkdir -p build
	swiftc -O $< -o $@

bundle: mac build/LensBridgeCamera
	python3 tools/package.py

preview60: mac
	./run.sh --check-preview --60

.PHONY: check
check: bundle
	build/LensBridgeCamera --self-test
	swiftc macos/Video.swift macos/Framing.swift tests/main.swift -o build/FramingTests
	build/FramingTests
