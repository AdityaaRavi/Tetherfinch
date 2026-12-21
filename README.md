# LensBridge

Use an Android phone as a **1080p30 USB webcam for macOS**. Position the phone with its own viewfinder, adjust the picture live on your Mac, and select **OBS Virtual Camera** in a video app. Once desk mode is ready, the Mac can start the camera while the phone is locked.

[Download v0.2.0](https://github.com/AdityaaRavi/lensbridge/releases/tag/v0.2.0) · [Installation and verification guide](releases/v0.2.0.md) · [Latency results](#performance)

**Upgrading from v0.1.0?** Quit older copies of LensBridge and replace the Mac app. Keep your Android app and approved OBS extension. The v0.2.0 release includes the unchanged v0.1.0 APK for new phones.

## What you can do

| | Features |
| --- | --- |
| Connect | Carry video and controls over one USB data cable. No USB debugging, network, account or cloud service is required. LensBridge does not record footage. |
| Start a call | Start manually, on Mac app launch, or when a video app requests the virtual camera. Leave the phone locked after setup. |
| Position the phone | Preview locally, switch front and rear lenses, zoom on either device and black out the phone screen. |
| Frame the shot | Rotate, mirror, change aspect ratio, fit or fill, crop, pan, tilt and recenter. Framing persists across launches. |
| Adjust lighting | Set phone exposure compensation and exposure lock. Fine-tune light, color and detail with 12 live Mac controls accelerated by Metal where available. |
| Compare and save | Drag a before/after divider in your preview, bypass edits for the call, and save named lighting presets on your Mac. |
| Monitor the feed | Check connection and virtual camera status, incoming resolution, frame rate and average output render time. |

## Get started

You need an Android 11+ phone with Android Open Accessory support, a USB data cable and macOS 14+. Initial USB detection supports selected Samsung and Google devices. We tested a Galaxy S20 FE (SM-G781V, Android 13) and an Apple M2 Mac with OBS Studio 32.2.2. The universal Mac build includes Intel support, which still needs hardware testing.

1. **Install the apps.** Download the APK and universal ZIP from the [private release](https://github.com/AdityaaRavi/lensbridge/releases/tag/v0.2.0). Install the APK and grant camera access. Extract the ZIP and move LensBridge to Applications. These are development builds. The Mac app is ad-hoc signed and unnotarized. See the [setup guide](releases/v0.2.0.md) for verification and installation help.
2. **Enable webcam output.** Install [OBS Studio](https://obsproject.com/download), approve its camera extension in macOS and quit OBS. LensBridge sends frames directly to the extension. You don't need an OBS scene or screen capture. You can use the LensBridge preview without OBS.
3. **Connect one unlocked phone.** Open LensBridge on the Mac. If you connected the cable after launch, click **Connect USB**. Accept Android’s accessory prompt, open LensBridge on the phone and tap **Start USB**. Only connect to a trusted Mac. Android may ask again after reconnection.
4. **Check the picture.** Click **Start camera** on the Mac. Once USB desk mode is ready, you can lock the phone. Open a video app such as Photo Booth and choose **OBS Virtual Camera**. Keep LensBridge open.
5. **When finished, click Stop camera in LensBridge.** Closing the calling app can leave capture running because OBS also counts the publisher as a camera user. To end the USB session, tap **Stop desk mode** on Android or unplug the cable.

### Choose when capture starts

- **Manual** — Turn off both start options and use **Start camera**.
- **Start on demand** — Leave this on and **Start on launch** off. Selecting the virtual camera starts capture. Camera pickers and preview windows can also request video.
- **Start on launch** — Start capture when the Mac app opens. This setting persists across launches.

## Position the phone

Tap **Preview** while the Mac stream is idle to line up the shot without sending video to the Mac. A Mac request takes over from the local preview. The phone shows the image before Mac framing and corrections. The front-facing phone preview is mirrored.

- **Lenses** — Choose **Ultra**, **Main**, **Front** or **Tele** where available. On the tested S20 FE, Android’s Camera2 API rejects the telephoto cameras, so **3× digital** crops the main camera image.
- **Zoom** — Move the slider on either device. Each lens starts at 1×. Tap **1×** on the phone to reset zoom.
- **Blackout** — Hide the viewfinder, controls and system bars while streaming. Tap to reveal them. Normal screen timeout still applies. Android controls privacy indicators, lock-screen notifications and Always On Display.
- **Screen lock** — Locking ends a phone-only preview. With USB desk mode ready, streaming can continue or start while locked. Unlock the phone to set up a fresh session.

## Frame the shot on the Mac

Rotate clockwise in 90° steps or turn on **Mirror**. Choose **16:9**, **4:3**, **1:1** or **9:16**. **Fit** keeps the entire image visible. **Fill** crops the edges to cover the selected frame. Output always uses a 1920 × 1080 canvas with black bars around narrower frames.

Use **Crop** for additional 1×–4× enlargement. Increase it if you need more room to **Pan** or **Tilt**. **Recenter** resets both offsets. **Reset camera** restores zoom, phone exposure and framing while keeping Mac image edits.

## Tune and save lighting

Start with **Camera EV** to adjust the phone’s exposure compensation. Use **Lock exposure** on supported cameras to hold it steady. Then choose **Daylight**, **Evening**, **Backlit** or **Neutral** in the Mac **Image** panel.

| Group | Live controls |
| --- | --- |
| Light | Exposure (−2 to +2 EV), contrast, highlights, shadows, whites, blacks |
| Color | Warmth, tint, vibrance, saturation |
| Detail | Sharpen, denoise |

Click a slider’s numeric value to reset just that adjustment. **Reset image** clears Mac corrections and keeps camera settings and framing.

**Compare privately.** Choose **Edited**, **Original** or **Split**. Drag the divider to compare the framed original on the left with the edited picture on the right. Callers keep seeing the edited output throughout the comparison. Turn off **Apply to output** to bypass Mac corrections for everyone. Camera EV and framing still apply.

**Save a preset.** Choose **Save as…** and give the lighting condition a name. Presets store all 12 edits and phone EV on this Mac. Loading one enables corrections and releases exposure lock. Lens, zoom and framing stay separate. A dot marks unsaved changes to a selected preset. Use **…** to update, rename or delete it. Current adjustments also persist between launches.

## Performance

On the S20 FE and M2 Mac, the USB stream averaged **30.01 fps** at 1920 × 1080. Each of 360 decoded frames was rendered three ways in rotating order.

| Setting | Median render time | Median added time per frame | 95th percentile added time |
| --- | ---: | ---: | ---: |
| Neutral | 1.73 ms | — | — |
| Daylight | 5.17 ms | 3.29 ms | 4.99 ms |
| Evening | 7.66 ms | 5.71 ms | 7.73 ms |

Added time is the difference for each matched frame. The live **Render** value averages framing and output processing through GPU completion. It excludes decoding, extra comparison work and presentation. Return to **Edited** for the lowest overhead.

In a separate display test, median time from requesting a gray change on the Mac display to detecting it in a processed frame was **102.26 ms neutral** and **106.37 ms Evening** across 18 changes each. This includes display scheduling, phone capture, encoding, USB, decoding and rendering. OBS, preview presentation and conferencing latency are outside this measurement. [Measurement details](releases/v0.2.0.md)

## Troubleshooting

- **No USB prompt** — Unlock the phone, use a known data cable, disconnect other Android phones and click **Connect USB**. Reconnect if the phone changed USB modes.
- **USB busy** — Quit older copies and test tools. The v0.2.0 host and benchmark use a per-user lock to prevent competing sessions.
- **OBS logo** — Allow a few seconds for startup. Check the Mac preview, quit OBS, verify its extension is enabled and reopen the calling app. The direct connection depends on the OBS version.
- **Camera stays on** — Click **Stop camera** after the call. LensBridge keeps the OBS connection open during capture to avoid flashes of the idle screen.
- **60 fps** — The normal app uses 30 fps. Experimental high-speed sessions on the S20 FE delivered black frames despite a 60 fps packet rate.

## Development

Build on macOS 14+ with Xcode. For Android, use SDK 34, JDK 17 or 19 and the included Gradle 8.3 wrapper. Set `ANDROID_HOME` or add `sdk.dir` to `android/local.properties`.

| Command | Result |
| --- | --- |
| `make direct` | Build `build/direct/LensBridge.app`. Double-clicking `LensBridge.command` builds and opens it. |
| `make portable` | Package arm64 and x86_64 in `build/portable/LensBridge-Mac.zip`. |
| `make android` | Build the debug APK. `make install` additionally uses ADB to install it. |
| `make check` | Check native camera streams and client counts, framing, lighting, preset storage, orientation and preview-only split. |
| `make test` | Decode 151 real phone frames and send control changes. |
| `make preview` | Simulate demand twice and check displayed pixels on macOS 14.4+ with a lit scene. `make preview60` runs the experimental high-speed diagnostic. |
| `tests/virtual.sh` | Check automatic start, 1080p output and explicit stop with a separate AVFoundation viewer. Allow camera access on first use. |

Quit LensBridge before running tests that use the phone. These tests activate the camera and discard frames. To repeat the benchmarks, prepare USB desk mode and run the commands below. For the optical run, point the active lens at the center of the main display. The patch alternates between two gray levels. Logs contain timings and brightness samples.

```sh
make build/Latency
build/Latency > build/paired.log
build/Latency --optical > build/optical.log
python3 tests/Latency/report.py
```

Initial USB negotiation recognizes Samsung `0x04e8:68xx`, Google `0x18d1:4exx` and accessory IDs `0x18d1:2d00` and `0x18d1:2d01`. Multiple matching phones are rejected. The optional legacy `./run.sh` launcher uses ADB port forwarding. Local processes can access the forwarded port. Use it only on a trusted development Mac.

### Native camera extension

LensBridge checks for **LensBridge Camera** first, then uses the OBS Core Media IO sink. The packaged Mac app relies on the approved OBS extension. The native source exposes consumer demand separately from the publisher. Its installation and distribution still need validation with an enrolled Apple account.

To build a signed development bundle, supply `TEAM_ID`, `SIGN_IDENTITY`, `APP_PROFILE` and `CAMERA_PROFILE` to `make bundle`. Register `dev.lensbridge.mac` with the system extension install capability and `dev.lensbridge.mac.camera` with the same team. Both use the app group `TEAM_ID.dev.lensbridge.mac.camera`. Put the signed LensBridge.app in Applications and click **Install camera**. Unsigned bundles cannot install a system extension.

## Wire protocol

The Mac negotiates Android Open Accessory via IOKit and opens only the accessory bulk interface. Each command has a 16-byte ASCII session tag, a space and a command. `begin` opens a stream, `ping` maintains it, and `end` releases capture. Android stops an abandoned stream after roughly five seconds without commands. Each return transfer carries the tag and a big-endian 16-bit payload length followed by at most 16,366 bytes. Short USB writes ending on a packet boundary include a padding byte. Session tags discard old data and do not authenticate the peer.

The same inner protocol also runs over an optional ADB shell-only socket. The ASCII greeting contains LB1, min and max zoom, min and max exposure indices, EV step and AE lock capability. The receiver sends newline-delimited commands `start` and `set <zoom> <index> <lock 0|1>`. An optional `sync <index> <lock>` command requests phone control updates. A zero-length packet then introduces an ASCII greeting line with the current zoom appended, allowing lens and zoom changes without reconnecting. Each video packet has a big-endian 32-bit length and one Annex B H.264 encoder buffer. Disconnect stops capture.

## Releases

Tags follow `vMAJOR.MINOR.PATCH`. Reserve major versions for very large changes, increment minor for most features and changes, and increment patch for bug fixes. Reset lower components to zero when a higher component changes.

## License

LensBridge uses the [Sustainable Use License (SUL) v1.0](LICENSE.md). You can use and modify LensBridge for personal, non-commercial or internal business purposes. Distribution must be free of charge and for non-commercial purposes. See the license for the full terms, including notice requirements.
