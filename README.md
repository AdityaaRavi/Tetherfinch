# LensBridge

A wired Android rear-camera preview for Mac. Development milestone 1 runs a native SwiftUI preview using a Kotlin Camera2 capture app. No cloud service or recording.

## Try the wired preview

Connect one unlocked Android phone with USB debugging enabled and approve this Mac. Install the Android debug build once with `make install`. On this development Mac the app is already installed.

Double-click **LensBridge.command** or run `make mac && ./run.sh`. Grant camera access on the phone if prompted. Keep LensBridge in the foreground. Mount the phone in landscape. Click **Start camera** on the Mac. Adjust zoom and EV, then lock exposure if desired. Stop releases capture. Closing the window also ends desk mode. Tap the phone screen to exit immediately. Relaunch the command after unplugging or leaving the Android activity.

Use only on a trusted development Mac. The launcher uses an ADB shell-only Android activity and an ephemeral local port. Local processes on the Mac could connect to that port while active. The development transport is unsuitable for public distribution.

## Development

- Android SDK 34, JDK 17 or 19, Gradle wrapper 8.3. Set ANDROID_HOME or add sdk.dir to android/local.properties. Set JAVA_HOME to the selected JDK.
- Xcode and macOS 14 or later. Tested on Apple Silicon with macOS 26.5.2.
- Run `make test` on a connected device after installation to decode 151 frames via VideoToolbox and exercise controls. Run `make preview` to verify two automatic start and stop cycles with the display renderer. These tests activate the camera and discard frames.
- Set ANDROID_SERIAL if multiple devices are connected. The launcher targets Android user 0.

## Wire format

ADB forwards a dynamically allocated local TCP port to a per-launch abstract Unix socket. The Android app verifies the shell peer UID. Each connection starts with an ASCII line containing LB1, minimum and maximum zoom, minimum and maximum compensation indices, EV step and AE lock support. The receiver sends newline-delimited commands `start` and `set <zoom> <compensation index> <lock 0|1>`. After start, each server packet is a big-endian 32-bit length followed by one H.264 Annex B encoder buffer. Disconnect stops capture.

## First hardware results

Samsung SM-G781V running Android 13, camera 0. Reported 1–8× zoom and ±2 EV in 0.1 EV steps with AE lock. The decoder measured 29.9 fps at 1920×1080. Preview reported 30 fps twice and Android reported camera 0 closed afterward. Throughput does not measure end-to-end latency. Camera requests were submitted, actual sensor settings still need capture-result verification.

## Remaining work

Measure glass-to-glass latency and thermal stability, validate 60 fps and manual controls, prototype Android Open Accessory transport with pairing, add a signed Core Media IO camera extension and demand-driven capture, then address store packaging and review. The debug preview currently does not register a system webcam.
