# Engine: technical choices for streaming in two formats

Basis: pages collected up to 2026-12-24. Where something was built since, a line "Built" says what; the choices above it are those made before. Dates in brackets are the dates of the pages; "undated" means none was shown or looked up. "Our judgement" marks a choice that no page supports directly. "macOS 12.3+" means available from that version; TopPresenter needs macOS 15.7 or later.

### 1. Composing the picture in two formats
- **Choice:** an own compositor. One scene holds one list of layers. It is drawn twice per frame, once for 16:9 and once for 9:16, each with its own positions, from one clock. (Our judgement.)
- **Alternative:** the mixer in HaishinKit, one for each format. Its Mac sample has scenes and layers.
- **Reason:** in the HaishinKit code read, one mixer has one canvas, and two canvases are not described. mimoLive's 7.0 beta uses one layer stack for several outputs (2026-10-23).
- **Risk:** the largest own piece of work in this plan. The facts hold nothing on drawing methods or their load, so a small trial must come first.
- **Built:** `PictureComposer`, with Core Image on Metal and without colour management. The parts come from `StreamPainter`: words as pictures that are drawn once, cameras and videos as they come.

### 2. Hardware encoding
- **Choice:** Apple's VideoToolbox, H.264, constant bitrate, keyframe every 2 s, `RealTime = true`. At most three encodes at once: wide, tall, and one extra (YouTube at higher quality, or the recording).
- **Alternative:** HEVC for places that accept it. Kick refuses it, Facebook documents only H.264, and YouTube's own pages disagree about it over RTMP.
- **Reason:** H.264 is the only codec documented for all destinations that name one.
- **How many sessions:** Apple gives no number. Apple lists one encode engine for M6 and M5 Pro, two for M5 Max, four for M5 Ultra (read 2026-12-24). The engines share their capacity between sessions.
- **Measured by users:** M4 Max: 1440p60 wide, 1080x1920p60 tall and a 4K60 recording together without lag, in OBS with patched plug-ins (2026-10). Base M1: 13 conversions from 1080p to 720p at once, the 14th failed to start (2021-09-26).
- **Our calculation:** wide and tall at 1080p60 are half the pixel rate of one 4K60 stream. With a 1080p60 recording it is three quarters.
- **Risk:** no measurement exists for wide plus tall on a base chip, or on any Intel Mac. The setting `ExpectedFrameRate = 60` caused heavy frame loss near 4K60 on an M2 Max (OBS issue, still open 2026-10-16), while Apple's sample sets it. Do not use low-latency rate control: it sends only one keyframe, at the start (undated).
- **Risk, constant bitrate:** Kick accepts only CBR and tells Mac users to take the x264 software encoder for it (undated). Apple's sample names a `ConstantBitRate` setting for such services. Whether Kick accepts the result is UNCLEAR.
- **Intel:** Intel Macs stay on macOS 26 or earlier. Offer them one format only until measured. If a session with required hardware cannot be created, say so before going live.

### 3. RTMP(S) and SRT library
- **Choice:** HaishinKit.swift, only as the sender, without its mixer. Licence BSD-3-Clause. Release 2.3.3 of 2026-11-30, last change 2026-12-20, four releases in November. Swift 6 with strict concurrency. Needs Xcode 26 or later. RTMP and RTMPS; SRT in a separate module, whose bundled libsrt 1.5.7 is under MPL 2.0.
- **Alternative:** Moblin (MIT, very active, 2026-12-23) has RTMP, RTMPS, SRT, RIST and WHIP. It is an app, not a library. Whether parts can be reused was not checked. Ruled out: swift-srt (no change since 2021-10-15) and StreamPack (Android only).
- **Reason:** no second maintained Swift library for macOS with both protocols was found.
- **Risk:** the project's own report covers only 720p30 at about 3 Mbps against MediaMTX and Cloudflare Stream (2026-11-30). No test at 1080p60 or against YouTube, Twitch, Kick, Facebook, TikTok or Telegram was found. Multitrack sending is not implemented, so Twitch Dual Format is out of reach with it.
- **Built instead:** an own sender for RTMP and RTMPS over Network.framework (`RTMPSender`, `RTMPMessages`), without a library. The composer, the encoder and the mixer were there already, and the sender of a library would have brought its own. SRT is not built.

### 4. One encode for several places
- **Choice:** encode once per format and quality, then hand the same compressed picture to every destination in that group. A destination gets its own encode only if its limits demand it.
- **Alternative:** one encode per destination, as HaishinKit's Mac sample does. Load then grows with every destination.
- **Reason:** 1080p60 at 6 Mbps, CBR, keyframe 2 s, profile Main lies inside the published limits of Twitch (advised 6), Kick (1 to 8), Facebook (4.5 to 9) and YouTube (minimum 6, advised 17). For tall, 720x1280 at 30 fps and 4 Mbps is within Instagram's advice. AAC stereo 128 kbps at 44.1 kHz is within the limits of those that give any.
- **Risk:** passing compressed pictures through is read from HaishinKit's code; the project does not document it. A slow destination must not hold back the others, so each needs its own connection and queue. YouTube at 6 Mbps is at its minimum.

### 5. Reconnecting
- **Choice:** own logic per destination: a new connection object, growing pauses, a keyframe first, a visible state (green, yellow, red). One failure never stops the others or the recording.
- **Alternative:** backup addresses, documented by YouTube and Facebook, for a second connection. This costs upload twice.
- **Reason:** HaishinKit lists recovery after a network loss and reuse of a connection as not verified, and the reconnect request of Enhanced RTMP as not implemented.
- **Risk:** platforms end or pause a broadcast by themselves. Instagram marks it INTERRUPTED after about 30 s without picture. YouTube's `enableAutoStop` ends it about one minute after the picture stops, so leave it off. Facebook does not allow settings to change during a broadcast, so size and frame rate must stay fixed.
- **Built:** `Broadcast`: pauses of 1, 2, 4, 8, 16 and 30 s, a new connection each time. A refusal at the first attempt ends it with the platform's words; after it was on the air the same refusal is tried again.

### 6. Recording
- **Choice:** write the already encoded wide and tall pictures to two local files. No extra encode. The recording runs on its own, also without a stream.
- **Alternative:** a separate recording encode with higher quality, offered as an option. Ecamm Live added separate encoders for stream and recording in 4.5 (2026-03-31).
- **Reason:** base chips have one encode engine.
- **Risk:** the file is only as good as the stream. vMix advises a crash-tolerant file format (undated). Which Apple interface gives that is not in the facts.
- **Built:** `StreamRecorder`, an `AVAssetWriter` that writes the pictures of the stream into a QuickTime film in pieces of a few seconds (`movieFragmentInterval`).

### 7. Cameras
- **Choice:** AVFoundation with `AVCaptureSession`. Several cameras at once are supported on the Mac (Apple, 2019). `synchronizationClock` (macOS 12.3+) gives all inputs one time base. An iPhone appears as a normal camera through Continuity Camera.
- **Alternative:** ScreenCaptureKit with Apple's own picker, for a window or a screen as a source.
- **Reason:** Apple's own interface, no extra licence. `AVCaptureMultiCamSession` does not exist for native Mac apps and is not needed.
- **Risk:** Continuity Camera takes ONE iPhone per Mac, and a phone call pauses the picture. Hand gestures can put effects into the live picture; the app can see this switch but not change it, so warn before going live.

### 8. Capture cards
- **Choice:** first only devices that appear as a USB webcam, for example the ATEM Mini series (undated).
- **Alternative:** Blackmagic's Desktop Video SDK 16.6 (2026-12-01) for DeckLink cards, later.
- **Reason:** these use the camera path of point 7. DeckLink needs a second path.
- **Risk:** the sound of an HDMI card is a separate device, often with another name. SDK licence and use from a sandboxed app were not found.

### 9. NDI
- **Choice:** not in the first version. Later: load the NDI runtime that the user installs, as DistroAV does for OBS (6.2.2, 2026-10-14).
- **Alternative:** ship the NDI library inside the app.
- **Reason:** shipping demands our licence text to carry NDI's terms, no reverse engineering, and at each release an SDK version less than 30 days old, if there is one (licence of November 2024). The header files alone are under MIT.
- **Risk:** loading a library signed by another team needs `disable-library-validation`, which brings extra Gatekeeper checks. Loading from `/usr/local/lib` in a sandbox is UNCLEAR. So is fitness with an open source licence, above all the GPL. Links to ndi.video and the trademark text are required.

### 10. PTZ control
- **Choice:** VISCA over IP, own small module, UDP port 52381: recall preset, store preset, home, zoom, pan and tilt. The module must repeat lost commands itself (Sony, 2025-06-06).
- **Alternative:** Blackmagic's camera REST API with live changes over WebSocket (August 2025). USB cameras through IOKit as uvc-util shows (MIT, 2024-02-28); AVFoundation has no zoom control on the Mac.
- **Reason:** VISCA over IP is documented by Sony and BirdDog, and needs no library.
- **Risk:** makers write preset numbers differently, so each maker needs a test. No sign-in is mentioned for Blackmagic's API. USB control from a sandboxed app is UNCLEAR.
- **Built:** `Core/Cameras/`. VISCA over UDP (1259), TCP (5678) and with Sony's header (52381); ONVIF (ports 80, 8080, 8899, 2020; digest sign-in, the camera's own clock); USB cameras (UVC) through
  IOKit with the entitlement `com.apple.security.device.usb`; the picture of a network camera over RTSP in H.264 or H.265; search with WS-Discovery. Cameras without a motor are moved and coloured in
  the app. Tried against stand-ins that answer as the papers say, not against a real camera. PTZOptics' own list writes some direct commands with other bytes than Sony's: to be looked at on a real one.

### 11. Sound
- **Choice:** `AVAudioEngine` as mixer, with a stream mix separate from the room mix. Each device is captured on its own and fed into the mixer. Channels of a desk, for example 3 and 4, are picked with a channel map.
- **Alternative:** one aggregate device made of all sound devices.
- **Reason:** one engine has a single input node, but its mixer takes any number of inputs. It can also render without a sound device, which suits a stream mix.
- **Delay:** `AVAudioUnitDelay`, 0 to 2 s per input, set by hand with a test picture. If the sound is late instead, the picture must wait. No guidance for automatic matching was found.
- **Level:** libebur128 (MIT) as loudness meter. No platform publishes a target; about -14 LUFS is an observation by third parties, not for live. Peak at most -1 dBTP is advised (second-hand, 2026-11-05).
- **Risk:** sending playback twice. ProPresenter's own article describes it: playback goes to the desk and comes back in the house mix. Sound of other apps through Core Audio taps needs its own permission, and no public call can check it.
- **Built instead:** `SoundMixer`, which adds up samples by the time they were heard, so that a device that starts late or runs fast does not push the others about. `AVAudioEngine` follows the clock of one device. What the app plays is taken with an audio tap from its players. Each input has a strip of its own (low cut, gate, four-band equalizer, softener for sharp S sounds, compressor); the
  sum has a loudness ride (LUFS after ITU-R BS.1770, target -14 to begin with) and a limiter with true peak. No library: the filters are calculated with Accelerate.

### 12. Virtual camera
- **Choice:** last step, as an optional part: a camera extension (CMIOExtension, macOS 12.3+) fed through a sink stream.
- **Alternative:** no virtual camera; other programs take a clean output window or a second display.
- **Reason:** it helps only for calls and other programs, not for streaming.
- **Risk:** the app must be in /Applications, and an administrator must allow the extension in System Settings. It needs a paid developer team. Apple's guide gives the host app the sandbox entitlement too. The profile steps outside the App Store, and what happens when Sparkle updates the app, are UNCLEAR.

## Permissions

| Key | For | When |
|---|---|---|
| `network.client`, `network.server` | Sending; the second one also for replies over UDP (SRT, VISCA) and probably for Google's sign-in on 127.0.0.1 | From the start |
| `device.camera`, `device.audio-input` | Cameras, microphones | From the start |
| `NSCameraUsageDescription`, `NSMicrophoneUsageDescription` | Without them macOS ends the app when it asks | From the start |
| `NSLocalNetworkUsageDescription`, `NSBonjourServices` | PTZ, NDI, local servers. macOS 15 asks once; the first attempt may fail, so repeat it | With PTZ |
| `NSScreenCaptureUsageDescription` / `NSAudioCaptureUsageDescription` | Screen as a source / sound of other apps | With that feature |
| `device.usb` | USB camera control | With that feature |
| `cs.disable-library-validation` | NDI runtime of another team | Only with NDI |
| `system-extension.install`, app group, `NSSystemExtensionUsageDescription` | Virtual camera | Only with it |

The keys are shortened: `com.apple.developer.system-extension.install`, all other lower-case ones start with `com.apple.security.`. The facts do not say whether TopPresenter is sandboxed; that decides which of them are needed.

Stream keys and tokens belong in the Keychain. Apple advises the data protection keychain, which needs a provisioning profile (2026-09-24); this affects builds by other people. Google's sign-in on the Mac uses the browser, PKCE and a loopback address; web views are blocked (2026-12-10).

## Upload arithmetic

Our calculation, in Mbps, with 0.128 for sound per destination and without protocol overhead. YouTube advises a line of 1.5 to 2 times the sum (undated).

| Destinations (added one by one) | Best advised quality: sum | Line needed | Shared 6 Mbps wide: sum | Line needed |
|---|---|---|---|---|
| 1: YouTube 1080p60 (17 / 6) | 17.1 | 26 to 34 | 6.1 | 9 to 12 |
| 2: + Facebook 1080p60 (9 / 6) | 26.3 | 39 to 53 | 12.3 | 18 to 25 |
| 3: + Instagram tall (4 / 4) | 30.4 | 46 to 61 | 16.4 | 25 to 33 |
| 4: + Twitch 1080p60 (6 / 6) | 36.5 | 55 to 73 | 22.5 | 34 to 45 |

With a relay server, the Mac sends one wide (6) and one tall (4) picture: 10.3 in sum, a line of 15 to 21. More destinations then load the server's line, not the church's. YouTube also gets only 6 in this case.

**A relay of one's own makes sense when** (our judgement) the measured upload is below the "line needed", when three or more destinations are used every week, or when a server is needed anyway (Kick chat and sign-in, perhaps X chat). It is not for the first version: someone must run it, it then holds the stream keys, and it is one more point that can fail.

**Which one:** MediaMTX is the only one the facts cover. It takes RTMP, SRT and WebRTC, records, and lists forwarding to other servers (undated). SRS and nginx-rtmp were NOT researched, so no comparison can be made here. A paid relay is the other way; Restream takes one format at a time, according to Ecamm (undated).
