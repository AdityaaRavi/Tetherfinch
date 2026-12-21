<img src="assets/finch.png" width="96" alt="Tetherfinch logo">

# Tetherfinch

A wired Android camera for macOS. Video and camera controls use Android Open Accessory (AOA) bulk transfers. The default connection needs no developer mode, ADB, network, account, or cloud service. Tetherfinch does not record the video.

## Run

1. Install the Android app once. For a test device, transfer the APK to the phone and open it in Android's package installer. The development Samsung already has it. Grant Tetherfinch camera permission.
2. Connect one unlocked phone with a USB data cable. Open **Tetherfinch.app** on the Mac. The development launcher **Tetherfinch.command** also builds and opens it. Use **Connect USB** if you plugged in after launch.
3. Accept Android's accessory prompt, then tap **Start USB** in Tetherfinch. If the prompt was dismissed, open Tetherfinch on the phone and tap **Start USB**. Only do this with a trusted host. The accessory identifies the app, not an authenticated Mac. Android can ask again on a new USB attachment.
4. Click **Start camera** or select **OBS Virtual Camera** in a call with Tetherfinch open. The phone can lock after the service is ready. Press **Stop camera** after a call. Unplug or tap **Stop desk mode** on Android to end the USB session. If the phone changes USB modes, reconnect it.
5. The 1080p30 feed supports camera zoom, EV, exposure lock, rotation, mirroring, fit, fill, crop, pan and tilt. Framing persists across launches. The feed always uses a 1920×1080 canvas. Narrower aspect ratios are centered with black side bars. Increase Crop to get room to pan and tilt.

## Mac image controls

Choose Daylight, Evening or Backlit in **Image** and adjust the sliders live. **Split** lets you drag the comparison line without showing it to callers. Save a named preset with **Save as…**. See the [lighting guide and Samsung measurements](releases/v0.2.0.md).

Quit older builds before testing. The host and latency tool use a per-user lock to avoid competing for the USB stream. To repeat the measurements with a ready phone, run the following commands. For the optical run, aim the active lens at the center of the main display. The patch alternates between two gray levels. Logs contain timings and brightness samples only.

```sh
make build/Latency
build/Latency > build/paired.log
build/Latency --optical > build/optical.log
python3 tests/Latency/report.py
```

## Phone controls

Open Tetherfinch on the phone to see the live camera before Mac-side rotation, cropping and mirroring. The local front preview is mirrored. While the Mac stream is idle, tap **Preview** to position the phone without publishing video. A Mac camera request takes over from that preview.

- Choose **Ultra**, **Main**, or **Front**. Each lens starts at 1×. The Galaxy SM-G781V rejects both telephoto IDs through Camera2, so **3× digital** zooms the main sensor. On devices exposing a compatible telephoto lens, the app offers **Tele** instead.
- Use the zoom slider on either device. Tap **1×** to reset. Zoom is relative to the selected lens.
- **Blackout** hides the controls and viewfinder until you tap the screen. The six-second timer is gone. The normal screen timeout applies. A phone-only preview closes when the phone locks. Once desk mode is armed, the Mac can start a new stream while the phone is locked. A fresh desk session still requires an unlocked phone.
- **Stop desk mode** ends the camera service. The phone can restart that service for the existing Mac connection. Start a fresh connection from the Mac if it has quit. Android controls lock-screen notifications, camera indicators and Always On Display independently of the app.

## Virtual camera

Tetherfinch checks for its native camera first. The second option uses OBS Studio's signed macOS camera extension. The feed goes directly to the Core Media IO sink. It does not use screen capture or an OBS scene.

- For the bridge install OBS Studio 30+ and approve OBS in System Settings → General → Login Items & Extensions → Camera Extensions. Quit OBS before using Tetherfinch. Select **OBS Virtual Camera** in the calling app. The direct sink is version dependent. The integration targets OBS 32.2.2 on Apple Silicon.
- For automatic capture, keep Tetherfinch open with **Start on demand** enabled and **Start on launch** off. Open OBS Virtual Camera in a video app. Preview windows and camera pickers can also request video. **Press Stop camera when finished, even after closing the call.** OBS counts the publisher as a camera user, so capture stays on. The bridge keeps the sink attached continuously to avoid flashes of the OBS placeholder.
- For the native **Tetherfinch Camera**, the macOS app and extension require matching Apple provisioning profiles. The native source exposes its consumer state separately from the sink. The host listens for demand while desk mode is running. The host must stay open.
- `make check` builds the unsigned bundle, checks CMIO stream configuration and client counts, and verifies rotation, mirror, cropping and padding on a synthetic image. Unsigned builds cannot install a system extension.
- To build a signed development bundle supply TEAM_ID, SIGN_IDENTITY, APP_PROFILE and CAMERA_PROFILE to `make bundle`. Register dev.tetherfinch.mac with the system extension install capability and dev.tetherfinch.mac.camera with the same team. Both use the app group TEAM_ID.dev.tetherfinch.mac.camera. Put the signed Tetherfinch.app in /Applications. Open the signed app and click Install camera. The native installation and distribution path still needs validation with an enrolled account.

## Development

- `make direct` creates the local app in `build/direct`. `make portable` creates `build/portable/Tetherfinch-Mac.zip` for arm64 and x86_64, targeting macOS 14+. These are ad-hoc signed development builds. A downloaded copy may be blocked by Gatekeeper. Public distribution needs Developer ID signing and notarization or the App Store. The receiving Mac needs the approved OBS camera extension for webcam output.
- Initial USB negotiation currently recognizes Samsung 0x04e8:68xx and Google 0x18d1:4exx phones, plus standard accessory IDs 0x18d1:2d00 and 2d01. Tested with Samsung SM-G781V. Multiple matching phones are rejected.
- Android SDK 34, JDK 17 or 19, Gradle wrapper 8.3. Set ANDROID_HOME or add sdk.dir to android/local.properties.
- Xcode, macOS 14 or newer. Use macOS 14.4+ for displayed pixel verification.
- `make test` decodes 151 frames and submits control changes. `make preview` simulates camera demand twice on the real phone, checks displayed pixel contrast with a lit scene, then releases the camera. `tests/virtual.sh` exercises the registered OBS camera from a separate AVFoundation viewer. Allow camera access for TetherfinchViewer on first use. With a lit scene it compares brightness samples against the host and requests an explicit stop while the host stays open. Diagnostic logs in build contain statistics only. Tests activate the camera and discard frames.
- High-speed capture is experimental and disabled in the normal launcher. On SM-G781V, regular Camera2 offers 30 fps. Constrained sessions produced black frames even with a 60 fps packet rate. The diagnostic target `make preview60` rejects this. Frame counts alone do not measure useful frame rate or latency.
- `./run.sh` remains an explicit legacy development launcher with ADB port forwarding. `make install` uses ADB only for developer installation. Neither runs when you open the Mac app. Local processes can access the legacy forwarded port. Use that mode only on a trusted development Mac.

## Wire protocol

The Mac negotiates Android Open Accessory via IOKit and opens only the accessory bulk interface. Each command has a 16-byte ASCII session tag, a space and a command. `begin` opens a stream, `ping` maintains it, and `end` releases capture. Android stops an abandoned stream after roughly five seconds without commands. Each return transfer carries the tag and a big-endian 16-bit payload length followed by at most 16,366 bytes. Short USB writes ending on a packet boundary include a padding byte. Session tags discard old data and do not authenticate the peer.

The same inner protocol also runs over an optional ADB shell-only socket. The ASCII greeting contains TF1, min and max zoom, min and max exposure indices, EV step and AE lock capability. The receiver sends newline-delimited commands `start` and `set <zoom> <index> <lock 0|1>`. An optional `sync <index> <lock>` command requests phone control updates. A zero-length packet then introduces an ASCII greeting line with the current zoom appended, allowing lens and zoom changes without reconnecting. Each video packet has a big-endian 32-bit length and one Annex B H.264 encoder buffer. Disconnect stops capture.

## Releases

[Download v0.2.0 and read setup instructions](https://github.com/AdityaaRavi/tetherfinch/releases/tag/v0.2.0) or read the [local setup guide](releases/v0.2.0.md).

Tags follow `vMAJOR.MINOR.PATCH`. Reserve major versions for very large changes, increment minor for most features and changes, and increment patch for bug fixes. Reset lower components to zero when a higher component changes.
