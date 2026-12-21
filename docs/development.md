# Developing Tetherfinch

[User guide](../README.md) · [Wire protocol](#wire-protocol) · [Native camera extension](#native-camera-extension)

## Branches

Start work on `develop` and target it with pull requests. The default branch, `main`, represents the live release. When shipping, verify the release candidate, promote it to `main`, then tag and publish the same commit. Merge any release-only changes back into `develop`.

## How frames reach a call

1. Android’s [CaptureService](../android/src/main/java/dev/tetherfinch/CaptureService.kt) owns the active camera session. Camera2 supplies frames to the H.264 encoder. The phone viewfinder can also run locally without a Mac stream.
2. The Mac [USB adapter](../usb/accessory.c) negotiates accessory mode. [DirectUSB](../macos/DirectUSB.swift) manages session tags and heartbeats. [Receiver](../macos/Video.swift) validates lens capabilities and converts Annex B packets to Core Media samples.
3. For iPhone, [ContinuityInput](../macos/Continuity.swift) discovers only AVFoundation Continuity Camera devices. It requests video access when starting, prefers 1080p30 and hands the latest uncompressed frame to the renderer. A slow renderer skips superseded frames. Stop wakes a blocked reader and the capture worker tears down the session.
4. [Monitor](../macos/Monitor.swift) coordinates camera demand, connection lifetime and preview state. It decodes and renders on a worker queue. A generation counter prevents a stopped session from updating its replacement.
5. [PicturePipeline](../macos/Framing.swift) applies [lighting adjustments](../macos/Lighting.swift) before framing. The edited sample goes to the [virtual camera](../macos/VirtualCamera.swift). Original and split comparisons render a separate sample for the local preview only.

Keep preview decorations and comparison modes out of the published sample. For OBS, preserve explicit stop behavior. Device-wide activity includes the publisher, so inferring that a call ended from that signal can interrupt a live feed.

## Build and verify

Build on macOS 14+ with Xcode. For Android, use SDK 34, JDK 17 or 19 and the included Gradle 8.3 wrapper. Set `ANDROID_HOME` or add `sdk.dir` to `android/local.properties`.

From the repository root, run `make verify` to build both apps, run the Mac tests and Android lint, compile the benchmark, and check the OBS log verifier against synthetic examples. This requires no phone, camera permission, signing profiles or OBS installation. The first Android build may download Gradle and dependencies. Set `JAVA_HOME` to a supported JDK if your default differs.

| Command | Result |
| --- | --- |
| `make direct` | Build `build/direct/Tetherfinch.app`. Double-clicking `Tetherfinch.command` builds and opens it. |
| `make portable` | Package arm64 and x86_64 in `build/portable/Tetherfinch-Mac.zip`. |
| `make android` | Build the debug APK. `make install` additionally uses ADB to install it. |
| `make check` | Check native camera streams and client counts, framing, lighting, preset storage, orientation and preview-only split. |
| `make test` | Decode 151 real phone frames and send control changes. |
| `make preview` | Simulate demand twice and check displayed pixels on macOS 14.4+ with a lit scene. `make preview60` runs the experimental high-speed diagnostic. |
| `tests/virtual.sh` | Check automatic start, 1080p output and explicit stop with a separate AVFoundation viewer. Allow camera access on first use. |

### Hardware checks

Quit all copies of Tetherfinch before running tests that use a phone. Point the camera at a well-lit scene. Leave OBS Studio closed. Run each check separately.

For iPhone, [prepare Continuity Camera](../README.md#iphone-via-continuity-camera). Run `make direct` and open the built app once to grant camera access. Quit it, then run `open -W build/direct/Tetherfinch.app --args --iphone --check-preview` for two live cycles or `tests/virtual.sh --iphone` to check automatic activation and OBS output. The test uses the bundled host so macOS can read the Continuity Camera declaration. To inspect preview statistics, add `--stdout "$PWD/build/iphone-preview.log"` before the app path.

For Android, connect the phone and enable USB desk mode.

- Run `make preview` after changing the decoder, image pipeline or preview. Test both camera orientations and confirm that saved settings survive relaunch.
- Run `tests/virtual.sh` after changes to demand or publishing. The test compares sparse brightness samples and flags the known OBS 32.2.2 idle pattern after video starts. This is a heuristic. Confirm suspected dropouts in a real video app.
- For phone controls, switch lenses with a nonzero Camera EV, adjust zoom from both devices and check the Mac display. Lock the phone, start a new stream from the Mac, then stop it explicitly. Verify that USB disconnection releases the camera.

### Latency measurements

These tests activate the camera and discard frames. To repeat the benchmarks, prepare USB desk mode and run the commands below. For the optical run, point the active lens at the center of the main display. The patch alternates between two gray levels. Logs contain timings and brightness samples.

```sh
make build/Latency
build/Latency > build/paired.log
build/Latency --optical > build/optical.log
python3 tests/Latency/report.py
```

### Device compatibility

Initial USB negotiation recognizes Samsung `0x04e8:68xx`, Google `0x18d1:4exx` and accessory IDs `0x18d1:2d00` and `0x18d1:2d01`. Multiple matching phones are rejected. The optional legacy `./run.sh` launcher uses ADB port forwarding. Local processes can access the forwarded port. Use it only on a trusted development Mac.

### Native camera extension

Tetherfinch checks for **Tetherfinch Camera** first, then uses the OBS Core Media IO sink. The packaged Mac app relies on the approved OBS extension. The native source exposes consumer demand separately from the publisher. Its installation and distribution still need validation with an enrolled Apple account.

To build a signed development bundle, supply `TEAM_ID`, `SIGN_IDENTITY`, `APP_PROFILE` and `CAMERA_PROFILE` to `make bundle`. Register `dev.tetherfinch.mac` with the system extension install capability and `dev.tetherfinch.mac.camera` with the same team. Both use the app group `TEAM_ID.dev.tetherfinch.mac.camera`. Put the signed Tetherfinch.app in Applications and click **Install camera**. Unsigned bundles cannot install a system extension.

## Wire protocol

The Mac negotiates Android Open Accessory via IOKit and opens only the accessory bulk interface. Each command has a 16-byte ASCII session tag, a space and a command. `begin` opens a stream, `ping` maintains it, and `end` releases capture. Android stops an abandoned stream after roughly five seconds without commands. Each return transfer carries the tag and a big-endian 16-bit payload length followed by at most 16,366 bytes. Short USB writes ending on a packet boundary include a padding byte. Session tags discard old data and do not authenticate the peer.

The same inner protocol also runs over an optional ADB shell-only socket. The ASCII greeting contains TF1, min and max zoom, min and max exposure indices, EV step and AE lock capability. The receiver sends newline-delimited commands `start` and `set <zoom> <index> <lock 0|1>`. An optional `sync <index> <lock>` command requests phone control updates. A zero-length packet then introduces an ASCII greeting line with the current zoom appended, allowing lens and zoom changes without reconnecting. Each video packet has a big-endian 32-bit length and one Annex B H.264 encoder buffer. Disconnect stops capture.

## Releases

Before tagging, run `make verify`, complete the hardware checks on the builds you intend to ship and run `make portable`. Check the app version in both Mac packaging tools. If shipping a new APK, check its version and signing identity against the previous release. Include setup notes, checksums and the [license](../LICENSE.md) with the distribution. Keep signing keys, provisioning profiles, phone identifiers and camera images out of commits and release assets.

Tags follow `vMAJOR.MINOR.PATCH`. Reserve major versions for very large changes, increment minor for most features and changes, and increment patch for bug fixes. Reset lower components to zero when a higher component changes.
