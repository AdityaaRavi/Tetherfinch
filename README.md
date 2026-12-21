<img src="assets/finch.png" width="96" alt="Tetherfinch logo">

# Tetherfinch

Turn your **iPhone or Android phone into a 1080p30 webcam for Mac**. Use Apple Continuity Camera with your iPhone, or install the Tetherfinch Android app for direct control over the camera. Both feeds get the same live framing, color correction and lighting presets on your Mac.

[Download v0.3.0](https://github.com/AdityaaRavi/Tetherfinch/releases/tag/v0.3.0) · [Installation and checksums](releases/v0.3.0.md) · [Latency results](#performance)

| Choose your phone | Install | Camera controls |
| --- | --- | --- |
| [iPhone via Continuity Camera](#iphone-via-continuity-camera) | Mac app only. Connect wirelessly or over USB. | Adjust digital zoom, framing and exposure on the Mac after capture. |
| [Android over USB](#android-over-usb) | Mac app and Android APK. No USB debugging required. | Also switch lenses on the phone, zoom from either device, set camera EV and lock exposure where supported. |

**For video calls**, select **OBS Virtual Camera** to send the edited feed. Choosing the iPhone directly in your calling app bypasses Tetherfinch.

## What you can do

| | Features |
| --- | --- |
| Connect | Android uses a USB data cable without USB debugging or a network. iPhone uses Apple Continuity Camera over USB or wirelessly. Tetherfinch does not record footage. |
| Start a call | Start manually, on Mac app launch, or when a video app requests the virtual camera. Leave the phone locked after setup. |
| Position the phone | On Android, preview locally, switch front and rear lenses, zoom on either device and black out the phone screen. |
| Frame the shot | Rotate, mirror, change aspect ratio, fit or fill, crop, pan, tilt and recenter. Framing persists across launches. |
| Adjust lighting | On Android, set camera exposure compensation and exposure lock. Fine-tune light, color and detail with 12 live Mac controls accelerated by Metal where available. |
| Compare and save | Drag a before/after divider in your preview, bypass edits for the call, and save named lighting presets on your Mac. |
| Monitor the feed | Check connection and virtual camera status, incoming resolution, frame rate and average output render time. |

## Get started

Download the [universal Mac ZIP](https://github.com/AdityaaRavi/Tetherfinch/releases/download/v0.3.0/Tetherfinch-v0.3.0-macOS-universal.zip), extract it and move Tetherfinch to Applications. Quit any older copy first. The app requires macOS 14 or later.

> **Mac installation warning** — This development build is ad-hoc signed and has no Apple notarization. Expect macOS to block the downloaded app on first launch. See the [verification and installation options](releases/v0.3.0.md#mac-installation-options), including how to build from source. Managed Macs may require IT approval.

Stop the camera before switching sources. Tetherfinch remembers the selected input and saves a separate framing layout for each source. Tetherfinch carries video only. Select your microphone separately. For either phone, install [OBS Studio](https://obsproject.com/download), approve its camera extension in macOS and quit OBS. You can use the Tetherfinch preview without OBS.

### iPhone via Continuity Camera

1. Open Tetherfinch on your Mac. No iPhone app is needed. Follow [Apple’s Continuity Camera setup](https://support.apple.com/en-us/102546), including the same Apple Account with two-factor authentication on both devices.
2. Mount the iPhone with its rear cameras facing you. Lock it and keep it near the Mac. For USB, trust the Mac on the iPhone first. For wireless use, keep Wi-Fi and Bluetooth on.
3. In Tetherfinch, stop any active stream and choose **Source → iPhone · Continuity Camera**. Click **Start camera** and allow camera access when prompted. Choose the desired iPhone if there are multiple devices. Tetherfinch remembers your selection and keeps separate framing settings for each source.
4. Use **Digital zoom** and the **Image** panel to adjust the incoming picture. The 12 image controls, presets and comparison preview work with both sources. Digital zoom crops the image and Exposure adjusts the received pixels. Sensor EV, lens switching and exposure lock remain Android-only.
5. In the calling app, choose **OBS Virtual Camera** to send the edited picture. Choosing the iPhone directly bypasses Tetherfinch. Click **Stop camera** in Tetherfinch when finished.

### Android over USB

You need an Android 11+ phone with Android Open Accessory support, a USB data cable and macOS 14+. Initial USB detection supports selected Samsung and Google devices. We tested a Galaxy S20 FE (SM-G781V, Android 13) and an Apple M2 Mac with OBS Studio 32.2.2. The universal Mac build includes Intel support, which still needs hardware testing.

1. **Install the Android app.** Download the [Android APK](https://github.com/AdityaaRavi/Tetherfinch/releases/download/v0.3.0/Tetherfinch-v0.3.0-Android.apk) on the phone, install it and grant camera access.
2. **Choose the input.** Stop any active stream and select **Source → Android USB**.
3. **Connect one unlocked phone.** Open Tetherfinch on the Mac. If you connected the cable after launch, click **Connect USB**. Accept Android’s accessory prompt, open Tetherfinch on the phone and tap **Start USB**. Only connect to a trusted Mac. Android may ask again after reconnection.
4. **Check the picture.** Click **Start camera** on the Mac. Once USB desk mode is ready, you can lock the phone. Open a video app such as Photo Booth and choose **OBS Virtual Camera**. Keep Tetherfinch open and select your microphone separately. Tetherfinch carries video only.
5. **When finished, click Stop camera in Tetherfinch.** Closing the calling app can leave capture running because OBS also counts the publisher as a camera user. To end the USB session, tap **Stop desk mode** on Android or unplug the cable.

### Choose when capture starts

- **Manual** — Turn off both start options and use **Start camera**.
- **Start on demand** — Leave this on and **Start on launch** off. Selecting the virtual camera starts capture. Camera pickers and preview windows can also request video.
- **Start on launch** — Start capture when the Mac app opens. This setting persists across launches.

## Position the Android phone

Tap **Preview** while the Mac stream is idle to line up the shot without sending video to the Mac. A Mac request takes over from the local preview. The phone shows the image before Mac framing and corrections. The front-facing phone preview is mirrored.

- **Lenses** — Choose **Ultra**, **Main**, **Front** or **Tele** where available. On the tested S20 FE, Android’s Camera2 API rejects the telephoto cameras, so **3× digital** crops the main camera image.
- **Zoom** — Move the slider on either device. Each lens starts at 1×. Tap **1×** on the phone to reset zoom.
- **Blackout** — Hide the viewfinder, controls and system bars while streaming. Tap to reveal them. Normal screen timeout still applies. Android controls privacy indicators, lock-screen notifications and Always On Display.
- **Screen lock** — Locking ends a phone-only preview. With USB desk mode ready, streaming can continue or start while locked. Unlock the phone to set up a fresh session.

## Frame the shot on the Mac

Rotate clockwise in 90° steps or turn on **Mirror**. Choose **16:9**, **4:3**, **1:1** or **9:16**. **Fit** keeps the entire image visible. **Fill** crops the edges to cover the selected frame. Output always uses a 1920 × 1080 canvas with black bars around narrower frames.

Use **Crop** on Android or **Digital zoom** on iPhone for additional 1×–4× enlargement. Increase it if you need more room to **Pan** or **Tilt**. **Recenter** resets both offsets. **Reset camera** restores zoom, phone exposure and framing while keeping Mac image edits.

## Tune and save lighting

On Android, start with **Camera EV** to adjust the phone’s exposure compensation. Use **Lock exposure** on supported cameras to hold it steady. Then choose **Daylight**, **Evening**, **Backlit** or **Neutral** in the Mac **Image** panel.

| Group | Live controls |
| --- | --- |
| Light | Exposure (−2 to +2 EV), contrast, highlights, shadows, whites, blacks |
| Color | Warmth, tint, vibrance, saturation |
| Detail | Sharpen, denoise |

Click a slider’s numeric value to reset just that adjustment. **Reset image** clears Mac corrections and keeps camera settings and framing.

**Compare privately.** Choose **Edited**, **Original** or **Split**. Drag the divider to compare the framed original on the left with the edited picture on the right. Callers keep seeing the edited output throughout the comparison. Turn off **Apply to output** to bypass Mac corrections for everyone. Camera EV and framing still apply.

**Save a preset.** Choose **Save as…** and give the lighting condition a name. Presets store all 12 edits and Android camera EV on this Mac. Loading one enables corrections and releases exposure lock. Lens, zoom and framing stay separate. A dot marks unsaved changes to a selected preset. Use **…** to update, rename or delete it. Current adjustments also persist between launches.

## Performance

These measurements cover Android USB. Continuity Camera uses a different capture path.

On the S20 FE and M2 Mac, the USB stream averaged **30.01 fps** at 1920 × 1080. Each of 360 decoded frames was rendered three ways in rotating order.

| Setting | Median render time | Median added time per frame | 95th percentile added time |
| --- | ---: | ---: | ---: |
| Neutral | 1.73 ms | — | — |
| Daylight | 5.17 ms | 3.29 ms | 4.99 ms |
| Evening | 7.66 ms | 5.71 ms | 7.73 ms |

Added time is the difference for each matched frame. The live **Render** value averages framing and output processing through GPU completion. It excludes decoding, extra comparison work and presentation. Return to **Edited** for the lowest overhead.

In a separate display test, median time from requesting a gray change on the Mac display to detecting it in a processed frame was **102.26 ms neutral** and **106.37 ms Evening** across 18 changes each. This includes display scheduling, phone capture, encoding, USB, decoding and rendering. OBS, preview presentation and conferencing latency are outside this measurement. [Measurement details](releases/v0.2.0.md)

## Troubleshooting

- **iPhone unavailable** — Check that the iPhone is locked, available in FaceTime and enabled in Settings → General → AirPlay & Continuity. Close FaceTime before trying again. Check System Settings → Privacy & Security → Camera on the Mac. Select the phone again if its identifier changed, then click **Start camera**.

- **No USB prompt** — Unlock the phone, use a known data cable, disconnect other Android phones and click **Connect USB**. Reconnect if the phone changed USB modes.
- **USB busy** — Quit older copies and test tools. The Mac host and benchmark use a per-user lock to prevent competing sessions.
- **OBS logo** — Allow a few seconds for startup. Check the Mac preview, quit OBS, verify its extension is enabled and reopen the calling app. The direct connection depends on the OBS version.
- **Camera stays on** — Click **Stop camera** after the call. Tetherfinch keeps the OBS connection open during capture to avoid flashes of the idle screen.
- **60 fps** — The normal app uses 30 fps. Experimental high-speed sessions on the S20 FE delivered black frames despite a 60 fps packet rate.

## Coming, eventually

- **A native Mac webcam.** Select Tetherfinch directly in video apps without installing the OBS camera extension.
- **4K and 60 fps.** Add higher resolution and higher frame rates on devices that support them.
- **Automatic rotation and tilt.** Use the phone’s orientation to rotate the feed and level the shot as you reposition it.
- **More iPhone controls, maybe.** Continuity Camera now gives us a feed we can crop and color-correct on the Mac. I’d still like to pick the lens and adjust zoom and exposure on the phone itself, if the iOS APIs allow it.

## Development

Use [develop](https://github.com/AdityaaRavi/Tetherfinch/tree/develop) for ongoing work and pull requests. [main](https://github.com/AdityaaRavi/Tetherfinch/tree/main) tracks the live release.

See the [developer guide](docs/development.md) for the architecture, build requirements, USB protocol, hardware tests and benchmark instructions. The [native camera extension](docs/development.md#native-camera-extension) is experimental and requires Apple provisioning. The downloadable build uses the OBS extension.

With Xcode, Android SDK 34 and a supported JDK installed, run `make verify` from the repository root to build and test both platforms without starting a camera. Use `make direct` for the local Mac app or `make android` for the debug APK.

## License

Tetherfinch uses the [Sustainable Use License (SUL) v1.0](LICENSE.md). You can use and modify Tetherfinch for personal, non-commercial or internal business purposes. Distribution must be free of charge and for non-commercial purposes. See the license for the full terms, including notice requirements.
