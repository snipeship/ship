# The iPhone's microphone and camera, on the Mac

Plan, 2026-12-22. Phase 0's tools are ready, none has been run (docs/steps/2026-12-22-ship-mic-camera.md). The aim: any Mac app can pick **Ship Microphone** and **Ship Camera**,
at home or away, while the iPhone goes on showing Ship. No Continuity Camera.

It replaces the plans on the two unfinished branches, `origin/microphone` (tip 5e218f42) and `origin/camera`
(tip 99dd9309). It comes from two audits of their code, four studies of the state of the art, two competing designs
and one attempt to break both.

How sure each fact is: **[checked]** read in Apple's headers, this Mac or the code, or run in a small test;
**[reported]** someone credible says so; **[estimate]** reasoned or calculated. Nothing has yet been measured on an
iPhone, and neither Mac device has ever been loaded on this Mac.

## 1. Were the branches right?

**Right at the Mac end, wrong between the phone and the Mac.**

| Part | Branch | This plan | Why |
|---|---|---|---|
| Virtual microphone | Audio plug-in, plus a hidden device Ship plays into | **Keep** | No newer way exists in macOS 26 or 27 [checked]. Krisp is described as working the same way [reported] |
| Virtual camera | Camera extension; the Mac app decodes and feeds it | **Keep the shape** | Apple's supported way, and what OBS does. Nothing without an extension reaches FaceTime, Zoom and browsers [reported] |
| Runs only when a Mac app asks | Yes | **Keep** | Right for privacy, heat and battery |
| Echo removal | Apple's, in the engine that plays the Mac's sound | **Keep** | It can only cancel what it plays itself |
| Codecs | AAC-ELD; HEVC | **Keep** | AAC-ELD is within about 1 ms of Opus [checked]. AV1 has no encoder on these devices |
| Capturing sound | In 100 ms pieces, ten packets a message | **Replace** | 100 ms is that API's documented minimum [checked]. It is most of the branch's 140 ms |
| Carrying live sound and picture | On the connection that carries typing | **Replace** | A camera there can hold up keys by seconds on a poor link (§4) |
| Pacing | Counts bytes the local socket took | **Replace** | With Ship's own Tailscale that socket is inside the phone, so it says nothing about the link [checked] |
| Limits on the phone | Refused for 60 s after six recordings in a minute, or after a stall of over 1.1 s | **Remove** | It would mute the owner's own phone [checked] |
| Who may feed the camera | Private macOS calls | **Replace** | Far more than one owner needs, and it can break with any macOS update |
| Extension inside the main app | Yes, replaced at every build | **Replace** | A small separate app, replaced only when its own code changes |

Faults found that would have stopped them working in Ship:

- **Camera:** each picture is dropped inside the extension, because the placeholder's format description is reused for
  it. macOS answers -12743 [checked in memory]. Apps would have seen only the placeholder.
- **Both:** they accept sound and pictures only from Sill's bundle id, not Ship's [checked].
- **Microphone:** if the Mac's sound engine fails to start once, it is never tried again [checked].
- **Microphone:** Ship's "silence this Mac's speakers while its screen is dark" covers every app, Ship included, so it
  probably silences the microphone too [estimate].

## 2. The design

```
 iPHONE                                                    MAC
 mic -> echo removal -> 10 ms AAC-ELD --+                  +-> Ship -> hidden feed -> Ship Microphone -> apps
                                        +== live lane ====>|
 camera -> skip if late -> HEVC --------+   (sealed UDP)   +-> feeder (child of Ship) -> Ship Camera -> apps
 typing, trackpad, control <======= today's connection (TLS) =======> demand, lease, keys
```

### Microphone
- **Phone.** `AVAudioSinkNode` in a small Objective-C file (its real-time form cannot be called from Swift) writes to a
  ring; an ordinary thread encodes. One 10 ms packet a message, mono.
- **Speaker:** `.playAndRecord` / `.voiceChat` with voice processing and the least ducking.
- **Headphones:** decided by recording on the Duo, in three modes, while typing. No processing keeps the Mac's sound at
  its best but may let key taps into the call.
- **Mac.** The branch's plug-in almost verbatim, allowing Ship's bundle id. The feed uses a 128-frame buffer. Jitter
  cover is the 98th percentile, not the worst of ten seconds. Lost sound is concealed; sound over 200 ms old is
  dropped. A failed start is retried each second.
- **Dark screen.** `SpeakerTap.swift` is limited to the real output device, or excludes Ship.
- **Second echo.** While the microphone is in use and the phone plays the Mac's sound, the Mac's built-in speakers are
  silent. The phone cannot cancel a sound it did not play.
- **Not shared memory:** it saves about 3 ms and would let any program on the Mac hear the microphone without asking.

### Camera
- **Phone.** The front camera by default (on a Duo, the one that follows folding), the rear as a choice. 16:9 taken
  from the square sensor where the format offers it. 720p30 at 2.5 Mbit/s at most in version one.
- **Late pictures** are skipped before encoding, never queued.
- **Refreshes are limited by time, not size:** no picture may hold the link longer than about 40 ms (some 25 KB at
  5 Mbit/s). It starts soft and sharpens. Low-latency encoding with long-term references is used if the Duo supports
  it with HEVC, which the headers leave unclear.
- **Mac.** A small child program of Ship decodes and feeds the camera. If macOS's camera list goes stale or a call
  hangs, Ship restarts the child and the stream is untouched.
- **`Ship Camera.app`** in /Applications holds only the extension and its profile, so an expired profile can never stop
  Ship. The extension makes a new format description for every picture, and takes a feeder only when none is feeding
  and its program is Ship's.
- **Effects.** Center Stage is the app's to set. Portrait, Studio Light and Voice Isolation are the owner's, in
  Control Center; Ship can open that panel [checked].

### The live lane
- One UDP flow to the Mac's Tailscale address. The Tailscale library already in the app can carry it; it needs a small
  datagram twin of `relay.go` [checked]. No new dependency.
- The Mac sends a fresh key over today's paired connection, and every packet is sealed with CryptoKit. At most 1,200
  bytes a packet.
- Each sound packet carries the one before it. A missing piece of a picture is asked for once, then replaced by a
  small refresh.
- Order of importance: typing, microphone, camera. On a weak link the camera gets smaller, then slower, then pauses.
- If UDP is blocked, the microphone uses today's connection and the camera says it cannot run.
- Not Apple's QUIC: with a camera beside it at 50 ms and 1% loss, the microphone took 149 ms against 26 on plain UDP
  [checked, simulated].
- Wire: kinds 48 and 46, already held for these; 51 is new, for the lane's offer, demand and lease. Each goes only to
  a peer that said it takes it.

## 3. What it is like to use

**Once, on the Mac.** Settings, "iPhone microphone and camera", two Set Up buttons. Microphone: an administrator
password, and all Mac sound stops for a moment. Camera: one switch in System Settings. Setup also says to turn off
Continuity Camera on the iPhone, or apps list the phone twice and the wrong choice pushes Ship aside.

**Once, on the iPhone.** Two switches, off at first, and iOS's own permission questions.

**Daily.** Join a call on the Mac. A pill appears above the keyboard, "Zoom is using the microphone and camera", with
Mute, Camera Off, Flip and Rotate. It goes when the call ends.

**The rule for both sensors.** One runs only while its switch is on, a Mac app has the device open, this is the chosen
iPhone, the Mac is unlocked, and the Mac has confirmed all that in the last 10 seconds. iOS shows its own dot throughout.

| When | Microphone | Camera |
|---|---|---|
| Half-folded, camera on the upright half | works | works |
| Half-folded, the other way round | works | "Turn your iPhone around", or use the rear camera |
| Ship left for another app | goes on if already running; cannot start | pauses; later, goes on in Picture in Picture |
| iPhone locked | goes on if already running (to be proven) | pauses; iOS allows nothing else |
| Phone call on the iPhone | pauses, then resumes | pauses, then resumes |
| Mac locked or asleep, or link lost over 10 s | off | off |
| A second iPhone or iPad | never moves by itself | never moves by itself |

## 4. What to expect

| | Branch | This plan, at home | Away |
|---|---|---|---|
| Microphone, phone's audio callback to Mac app | about 140 ms | 40-60 ms | 75-100 ms |
| Camera, light to Mac app | not measured | 55-125 ms | 25-60 ms more |

All estimates. Voice processing's own delay (perhaps 10-25 ms) comes on top for the microphone.

**Typing beside a 2.5 Mbit/s camera**, added delay for the slowest 5% of keys [checked, simulated, not our networks]:

| Link | Same connection | Second TCP connection | Live lane |
|---|---|---|---|
| 1% loss, 50 ms | 103-135 ms at best, seconds as built | about 0 | about 0 |
| 5 Mbit/s uplink | not run | 19 ms | 2.3 ms |
| 3 Mbit/s uplink | not run | 31 ms | 5.1 ms |

One 100 KB refresh every 3 s undoes that: 83-88 ms at 5 Mbit/s, even on the live lane. Hence the 40 ms rule.

**Continuity Camera stays better** for the rear camera close to the Mac. Ship's place is the front
camera while the iPhone is the laptop, and any distance.

## 5. Order of work, each with a gate

Each phase stops if its gate fails. Sizes are estimates of new or changed lines, beyond what is merged.

**0. Prove the ground** (about 600 throwaway lines; Ship unchanged except the build guard)
- Renew the Mac app's signing certificate **before 2026-12-24 22:59 GMT**. Make `make-app.sh` refuse any other team:
  today it takes the first valid identity, which after that date is the phone's team [checked]. Ship would then lose
  its Screen Recording and Accessibility permissions. Done: `Scripts/signer.sh`.
- Both devices are signed by the owner's own team, the phone app's (the owner, 2026-12-22), not the one that signs Ship for
  Mac. This Mac is registered there: a camera extension's development profile lists the Macs it may run on.
- With the owner present and nothing streaming: load the plug-in; activate a throwaway camera extension.
- On the Duo, a debug screen: sound buffer sizes and delay, camera position and angle both ways round, formats, encoder
  support. Five minutes of numbered UDP packets on Wi-Fi, cellular and relayed.
- *Gate:* both sound devices appear after one sound restart (or one full restart); the test camera shows in QuickTime.
  If the plug-in is refused with a valid signature, the microphone stops. If the extension is refused, one try with a
  Developer ID certificate and notarization, then the camera stops.

**1. Ship Microphone, on today's connection** (merge the branch, 9 conflicting files; then about 1,100 lines)
- *Gate:* 60 ms or less at the median at home (over 90: stop and find it). Under 1% concealed in 30 minutes. Twenty
  short dictations in five minutes all work. After a 3 s stall no old sound plays and it is back within 3.5 s. Works
  with the screen dark. Zoom, FaceTime, Meet in Chrome and dictation each record it. No echo at the far end.

**2. The live lane** (about 1,500 lines, some 300 of them Go). Built 2026-12-23; the gate met in the simulated links.
- Rate control is tuned in the narrow-link simulation first, then with a dummy camera on the real phone.
- *Gate:* typing's slowest 5% gain 5 ms or less at 5 Mbit/s and above, two packet times or less below that. The Mac's
  own picture keeps its delay and frame rate. Sound is back within 1 s of a stall. If typing misses, no camera ships.

**3. Ship Camera on the Mac, with a test pattern** (about 1,500 lines, half from the branch). Built 2026-12-23; not yet
installed (docs/steps/2026-12-23-ship-camera.md).
- *Gate:* shows in Zoom, FaceTime, Meet, Safari and QuickTime. Killing the feeder heals in 2 s. Under 0.5% of a core
  when unused. The placeholder, a picture and the placeholder again all arrive.

**4. The iPhone's camera** (about 2,000 lines, over half from the branch; port the files, do not merge). Built 2026-12-23;
not yet run on a phone.
- *Gate:* first picture within 1.2 s, 130 ms or less at the median. A 30-minute call beside a live Mac stream without
  serious heat. Typing's gate still met. Both dots off within 1 s of the Mac app closing.

**5. Beyond the first version**, each only if wanted: the microphone behind other apps and when locked, the camera in
Picture in Picture (needs `voip` in the app's background modes, no entitlement [checked]), 1080p, measured lip sync,
handing over between devices, expiry reminders.

Version one is phases 0 to 4 for **one iPhone at a time**: front or rear camera at 720p30, set up, remove, one error line.

## 6. What could still go wrong

1. **This Mac may refuse either device.** The camera rule in macOS 27.2 accepts an Apple Development signature without
   notarization [checked], and others run that way with SIP on [reported]. For the plug-in the evidence is thinner: no
   third-party audio driver appears to be loaded here today. Phase 0 answers both.
2. **Rate control** is the one large part with no proven code behind it, and typing depends on it.
3. **The Duo.** The inner camera is on the upright half only one way round, by the simulator's table.
4. **Mac encoder load.** A call app encodes video on the same Mac that is encoding Ship's stream. Phase 4 measures it.
5. **Restarting the Mac's sound** can freeze an app that is using it, so set-up refuses while anything is recording.
6. **Accepted:** a program already running as the owner could feed false sound or pictures into these devices. It
   could not listen or watch that way.
7. **Yearly:** the camera's profile must be renewed.

## 7. Decided here, unless the owner says otherwise

- Microphone first, camera second.
- Both switches start off. Nothing moves to another device by itself.
- The Mac's built-in speakers go quiet while the iPhone is both microphone and speaker.
- No 4K or 60 fps, and no Developer ID unless macOS insists.

## 8. Main sources

- iOS and macOS 27.3 SDK headers: `AVAudioNode.h`, `AVAudioSinkNode.h`, `AVCaptureSession.h`, `AVCaptureDevice.h`,
  `VTCompressionProperties.h`, `CATapDescription.h`, `AudioServerPlugIn.h`; on this Mac, `sysextd`'s signing rule.
- Camera extensions: https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o ,
  https://developer.apple.com/forums/thread/710046 , https://github.com/thtbee/nectarlink/pull/527 ,
  https://github.com/obsproject/obs-studio/pull/7777
- Virtual microphones: https://github.com/ExistentialAudio/BlackHole ,
  https://github.com/naga-pavan12/sotto/blob/main/docs/krisp-architecture.md ,
  https://github.com/dizzysound/Nativerate/issues/132
- iPhone capture: https://developer.apple.com/videos/play/wwdc2019/510/ ,
  https://developer.apple.com/videos/play/wwdc2025/251/ ,
  https://developer.apple.com/documentation/avkit/adopting-picture-in-picture-for-video-calls
- Transport: https://webrtchacks.com/red-improving-audio-quality-with-redundancy/ ,
  https://www.usenix.org/system/files/nsdi23-rudow.pdf
- The simulations behind §4 are kept, untracked, in `.build/av-sims/`.
