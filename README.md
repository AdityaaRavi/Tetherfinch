# LensBridge

A native Android rear camera and SwiftUI preview for macOS. The desk setup uses USB debugging. No video files are recorded.

## Run

1. Connect one unlocked Android phone with USB debugging enabled and approve this Mac. Install the Android debug build once with `make install` and grant camera access. On the development Samsung this is already done.
2. Double-click **LensBridge.command** or run `make mac && ./run.sh`. Keep the Mac window open. Once the phone is ready you can lock it. Start each new desk session with the Samsung unlocked. The phone app alone cannot feed OBS.
3. Use **Start camera** for manual preview, or opt in to **Start on launch**. Manual capture stays active until stopped. Selecting Stop during an automatic session suppresses restart until the current request ends. Closing the Mac window ends desk mode.
4. The 1080p30 feed supports camera zoom, EV, exposure lock, rotation, mirroring, fit, fill, crop, pan and tilt. Framing persists across launches. The feed always uses a 1920×1080 canvas. Narrower aspect ratios are centered with black side bars. Increase Crop to get room to pan and tilt.

## Phone controls

Open LensBridge on the phone to see the live camera before Mac-side rotation, cropping and mirroring. The local front preview is mirrored. While the Mac stream is idle, tap **Preview** to position the phone without publishing video. A Mac camera request takes over from that preview.

- Choose **Ultra**, **Main**, or **Front**. Each lens starts at 1×. The Galaxy SM-G781V rejects both telephoto IDs through Camera2, so **3× digital** zooms the main sensor. On devices exposing a compatible telephoto lens, the app offers **Tele** instead.
- Use the zoom slider on either device. Tap **1×** to reset. Zoom is relative to the selected lens.
- **Blackout** hides the controls and viewfinder until you tap the screen. The six-second timer is gone. The normal screen timeout applies. A phone-only preview closes when the phone locks. Once desk mode is armed, the Mac can start a new stream while the phone is locked. A fresh desk session still requires an unlocked phone.
- **Stop desk mode** ends the camera service. The phone can restart that service for the existing Mac connection. Start a fresh connection from the Mac if it has quit. Android controls lock-screen notifications, camera indicators and Always On Display independently of the app.

## Virtual camera

LensBridge checks for its native camera first. The second option uses OBS Studio's signed macOS camera extension. The feed goes directly to the Core Media IO sink. It does not use screen capture or an OBS scene.

- For the bridge install OBS Studio 30+ and approve OBS in System Settings → General → Login Items & Extensions → Camera Extensions. Quit OBS before using LensBridge. Select **OBS Virtual Camera** in the calling app. The direct sink is version dependent. The integration targets OBS 32.2.2 on Apple Silicon.
- For automatic capture, keep LensBridge open with **Start on demand** enabled and **Start on launch** off. Open OBS Virtual Camera in a video app. Preview windows and camera pickers can also request video. **Press Stop camera when finished, even after closing the call.** OBS counts the publisher as a camera user, so capture stays on. The bridge keeps the sink attached continuously to avoid flashes of the OBS placeholder.
- For the native **LensBridge Camera**, the macOS app and extension require matching Apple provisioning profiles. The native source exposes its consumer state separately from the sink. The host listens for demand while desk mode is running. The host must stay open.
- `make check` builds the unsigned bundle, checks CMIO stream configuration and client counts, and verifies rotation, mirror, cropping and padding on a synthetic image. Unsigned builds cannot install a system extension.
- To build a signed development bundle supply TEAM_ID, SIGN_IDENTITY, APP_PROFILE and CAMERA_PROFILE to `make bundle`. Register dev.lensbridge.mac with the system extension install capability and dev.lensbridge.mac.camera with the same team. Both use the app group TEAM_ID.dev.lensbridge.mac.camera. Put the signed LensBridge.app in /Applications. Use `LENSBRIDGE_BIN=/Applications/LensBridge.app/Contents/MacOS/LensBridge ./run.sh` and click Install camera. The native installation and distribution path still needs validation with an enrolled account.

## Development

- Android SDK 34, JDK 17 or 19, Gradle wrapper 8.3. Set ANDROID_HOME or add sdk.dir to android/local.properties.
- Xcode, macOS 14 or newer. Use macOS 14.4+ for displayed pixel verification.
- `make test` decodes 151 frames and submits control changes. `make preview` simulates camera demand twice on the real phone, checks displayed pixel contrast with a lit scene, then releases the camera. `tests/virtual.sh` exercises the registered OBS camera from a separate AVFoundation viewer. Allow camera access for LensBridgeViewer on first use. With a lit scene it compares brightness samples against the host and requests an explicit stop and checks that Android releases the rear camera while the host stays open. Diagnostic logs in build contain statistics only. Set ANDROID_SERIAL if multiple devices are connected. Tests activate the camera and discard frames.
- High-speed capture is experimental and disabled in the normal launcher. On SM-G781V, regular Camera2 offers 30 fps. Constrained sessions produced black frames even with a 60 fps packet rate. The diagnostic target `make preview60` rejects this. Frame counts alone do not measure useful frame rate or latency.
- Use only on a trusted development Mac. The ADB shell-only activity uses an ephemeral local forwarded port. Local processes could connect while it is active. Production pairing, direct USB, store packaging and thermal testing remain outstanding.

## Wire protocol

ADB forwards to a per-launch abstract Unix socket. The phone checks shell UID. The ASCII greeting contains LB1, min and max zoom, min and max exposure indices, EV step and AE lock capability. The receiver sends newline-delimited commands `start` and `set <zoom> <index> <lock 0|1>`. An optional `sync <index> <lock>` command requests phone control updates. A zero-length packet then introduces an ASCII greeting line with the current zoom appended, allowing lens and zoom changes without reconnecting. Each video packet has a big-endian 32-bit length and one Annex B H.264 encoder buffer. Disconnect stops capture.
