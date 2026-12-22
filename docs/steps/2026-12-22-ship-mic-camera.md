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

**Not yet.** The Duo's own tests (Ship Test is on it), the probes' removal, phase 1.
