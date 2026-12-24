**The iPhone's microphone and camera on the Mac: the plan, and what phase 0 needs (2026-12-22, branch `ship`, after
93065dda).** The owner: "let's plan all of it, ultracode, research and check what would be SOTA, those branches might not
be using the best architecture", then "ok, let's start building". The plan is docs/iphone-mic-camera-plan.md.

**In the repository.**
- `Scripts/signer.sh`: Ship for Mac is signed by whoever signed the installed Ship, or not built. make-app.sh took the
  first valid Apple Development identity, and from 2026-12-24 22:59 GMT the first one left is the phone's team: a rebuild
  would have lost Ship its Screen Recording and Accessibility. `--install` also checks the finished app against the
  installed one's requirement before it quits anything (`SILL_NEW_SIGNER=1` overrides). `Tests/checks/signer`, 8 mutants.

**Not in the repository** (throwaway, untracked, `.build/av-probes`; `step.sh` lists the supervised steps):
- A test microphone: the microphone branch's plug-in under its own name and ids, and a program that plays numbered samples
  into its feed at 128 frames and checks what comes out, also with the dark screen's speaker tap on.
- A test camera: an extension with a sink, a child that feeds it with no camera permission, and a watcher.
- Ship Test for the Duo: how sound arrives through a sink node, typing noise in three modes, cameras and angles by pose,
  HEVC low latency and long-term references, ten minutes locked, and the network with typing beside a camera's packets.

**Verified.** The guard on this Mac's real certificates and on two real signed builds: the right team accepted, the other
refused. The plug-in's copy against the branch's stand-in audio server. All three probes build and are
signed by the owner's own team, with this Mac registered there for the camera. The network test's answering end, on loopback.

**Phase 0 on this Mac, macOS 27.2, SIP on (2026-12-22, the owner there).** Both devices pass, signed Apple Development,
no notarization:
- The microphone plug-in loaded after one `killall coreaudiod`, no reboot. At 128 frames each side, 60 s: 2,880,640 frames in
  and out, no silence, no jump, 3.3 ms from the feed's callback to the microphone's.
- Ship's speaker tap (`SpeakerTap.swift`: every process, every device) silences the feed wholly: 288,256 frames in, 0 out.
  The same tap made for the speakers' device alone (`initExcludingProcesses:andDeviceUID:withStream:`): every frame through.
- The camera extension activated from /Applications after one approval. The feeder never had camera permission (status 0) and
  was not asked. Colour-tagged pictures arrive when each has its own format description: 281 in 10 s, 1.2 ms median, the
  placeholder before and after. The extension's sandbox lets it read the feeder's path (`proc_pidpath`).
- `client.signingID` is nil there: who feeds must be told by the path.

**Ship for Mac is signed by the owner's own team since 2026-12-22** (the owner's choice), the other team's certificate being
two days from its end. The login keychain's items opened, the Duo is still paired; Screen Recording and Accessibility
were reset for the new signer, for the owner to give again. The copy signed before is in `.build/before-etz`.

**Phase 1, Ship Microphone, built** (`origin/microphone` merged, then repaired; what it did before is
docs/steps/2026-11-19-microphone.md):
- **Phone.** An `AVAudioSinkNode` in Objective-C (`MicrophoneSink`) instead of a tap's 100 ms; one 10 ms packet a message.
  Share Microphone is kept between launches, off until turned on. Mute: a button on the laptop deck beside the trackpad, or
  the sign over the picture elsewhere.
- **Playout** (AudioPlayout, rules 14 to 17). The cover is the 98th percentile. A missing packet is concealed (`Concealer`),
  a late one still plays. Nothing over 200 ms old plays, and what came with it does not raise the delay. It catches up by up
  to four frames a packet. The loopback harness found the last two: the check had measured the delay wanted, not heard, and
  a call kept its first 78 ms for a quarter of a minute, and 125 ms after a stall. The check now measures what is heard.
- **Mac.** Nobody is refused for a minute any more: too many offers are dropped. In a call the microphone moves to another
  device only when its person turns it on there. The feed runs at 128 frames; a start that failed is tried each second; a
  restart of the Mac's sound is heard. The installer moves the old plug-in aside and refuses while any app records.
- **Speakers.** The dark screen's silence taps the output device alone, so it no longer mutes the microphone. While the
  iPhone hears and plays a call, the Mac's own speakers go silent, where System Audio Recording is already allowed.

**Measured** on loopback (`Scripts/mic-check/live.py`, a test sink 10 ms ahead): 78 ms at a call's start, 48 ms from its
fifth second, 48 ms at once after a 3 s stall with none of the old sound; twenty dictations in under a minute all heard.
The phone's own capture and Wi-Fi come on top, and only the real devices can say how much.

**Installed on both, 2026-12-22, and repaired with the owner there:**
- **The first two recordings were silent, the Duo's button orange and blinking.** A new voice engine turns voice processing
  on, which is itself a configuration change, on which Ship made another new engine, and so on for ever. The phone now lets
  the same engine go on in its new configuration (`startAgain`), and makes a new one only if that fails.
- **The feed has an IO thread of its own** (`Sources/SillFeed`, C; `SillMicrophoneFeed` writes it) in place of an
  AVAudioEngine. Each packet goes to its own place on the timeline, late sound is counted and never heard twice
  (`Tests/checks/mic-feed`). The cover is held for a while after a stall (MicrophonePolicy's `held`).
- **A call went silent on both sides.** The Mac's speakers went quiet for the iPhone to play the call, and the iPhone was
  muted, which it never tells the Mac. They now go quiet only while the device reports that it plays the sound, by its own
  report each second (`DarkenPolicy.Speakers.PhoneSound`; two reports without end it).
- `aud.silent` in the log counts the buffers of the Mac's sound that hold only silence, to tell a quiet Mac from a broken
  capture. In the call's first minute 665 of 3,001: macOS still hands Ship the sound while a tap silences the speakers.
- **It works:** recordings, then a real call ("it worked perfectly!").

**Not yet.** The mute button, Zoom, FaceTime, Meet and dictation by name, the dark screen, the delay measured, half an hour
in one go, whether others' voices leak back; the Duo's own tests (Ship Test is on it), the probes' removal. Phases 2 to 4, the
camera: docs/steps/2026-12-23-ship-camera.md.
