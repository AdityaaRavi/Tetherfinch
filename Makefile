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
