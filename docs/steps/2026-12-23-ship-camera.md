**Ship Camera: the iPhone's camera as a camera of the Mac (2026-12-23, branch `ship`, after c60bd5d9).** The owner: "lets do
that please, make it ***GREAT***". Phases 2 to 4 of docs/iphone-mic-camera-plan.md; what each file does is in docs/LAYOUT.md.

**How it goes.** An app on the Mac opens Ship Camera. The extension tells the feeder who watches, the feeder tells Ship, Ship
opens a UDP port on the address the iPhone's connection came to and sends the iPhone its number and a fresh key (kind 46).
The iPhone opens its camera, encodes HEVC and sends it there; Ship puts the pictures together and hands them to the feeder,
which decodes them into the camera. The app closes it: 0.7 s later the port, the camera and both lights are gone.

**Decided.**
- The pictures never share the connection with the keys: a lane of its own (`CameraLane`), with a pace that leaves a quarter
  of the link free, parts sent again when missed, and a whole picture only when there is no other way.
- The iPhone's camera films only on the Mac's word, which lapses after ten seconds; only for a paired device, an unlocked Mac and
  an app that watches. Camera Off is remembered for the call. A second device takes over only by its person's own hand.
- The feeder is a process of its own with no permission: what comes from the network is decoded there, CoreMediaIO's calls may
  hang there, and Ship starts it again. The extension only passes pictures on, so that it seldom has to be replaced.
- Long-term reference pictures were left out: small whole pictures did as well in the simulated links, and are simpler.
- Through Ship's own Tailscale the lane goes by a relay on 127.0.0.1 inside the app (`ship_ts_lane`), else straight.

**Found on the way.**
- An encoder's creation and first picture took up to 2 s on the lane's queue and stopped its reports: it has its own queue.
- An IPv4 address of a connection may carry its interface ("100.64.0.1%utun4"), which `inet_pton` refuses: cut off.
- The feeder ended with Ship only when macOS's calls returned; now after 2 s whatever they do.
- The deck's third button came within a point of the trackpad on decks narrower than the Duo's: the trackpad gives way there.

**Verified** (this Mac, on loopback, no camera, no hardware encoder; `Scripts/camera-check/live.py`): the first picture 0.6 to
0.75 s after the app opens the camera; 30 to 60 ms from made to shown, most of it the test's software encoder; none of the
pictures let go by the link; a killed feeder back in 0.8 s, a hung one in 6 s; 1 Mbit/s and 2% loss without a stop over 0.15 s;
the lock, an unpaired device, two devices, no word to a Mac without a camera. `camera-lane` and `camera-policy` with their
mutants; the deck's.

**Untested, for the owner:** all of it with a real iPhone and the real extension. That macOS takes the extension and the setup
in Settings reads right; Zoom, FaceTime, Meet, Safari, QuickTime; the plan's gates (first picture 1.2 s, 130 ms, half an hour's
heat, typing beside it, the lights); which way round the Duo's front camera is, folded as a laptop; the panel and the button on
the Duo, which no picture was taken of.

**Installed** on the owner's Mac and Duo on 2026-12-23, the extension allowed in System Settings. The first try, in Raycast, said
"No AVVideoCaptureSource": Raycast had run since before the extension was installed. Probably an app that was open then has to be
opened again; not confirmed, and no picture has been seen from a real iPhone yet.
