**Ship's own Tailscale connection on the iPhone, and opening Ship goes straight to the Mac (2026-12-21, branch `ship-tailscale` from 482423ef).** The phone can join the tailnet from inside Ship, with Tailscale's own library: no VPN profile, no other app. Why a third-party library: docs/BRIEF.md, "Architecture decisions". How it works: Tailscale/README.md.

Decisions:
- **A road, not a door.** The library brings a TCP connection to the Mac's port 7455 and nothing else. Ship's TLS runs from the app to the Mac through it, with the same pins and the same pairing. The Mac needs no change.
- **Optional.** `iOSClient/Sill.xcconfig` includes `Tailscale/build/Tailscale.xcconfig` with `#include?`, so the project builds without Go and before Scripts/build-tailscale.sh ran; `#if canImport(CShipTailscale)` does the rest.
- **Both roads at once.** With the Tailscale app's tunnel up it goes first, the node a second later (`RemoteDialPolicy.steps`). A pairing tries them one after the other, and never the second after an answer.
- **The keys are one blob in the Keychain**, on this device only, readable once it was unlocked after a restart. A Keychain that cannot be read stops the start: starting with nothing would write over the key. They outlast a reinstall of Ship, as every Keychain item does; Sign Out deletes them.
- **The page opens only for a tap**, never at launch. Closing it on a first sign-in is off again; on a key that ran out it leaves "Sign in to Tailscale again".
- **Back in the foreground**, a node that hears nothing for 2 s gives way to a fresh one with the same key. A dial made meanwhile waits for whichever it is.
- **A dial nobody wants ends** (`ship_ts_cancel`), its way in with it: the Mac's door has two places for one device, and an abandoned connection held one for five seconds.
- **Sign Out is finished at the next start** when the app did not live to finish it (`Sill.tailnetSigningOut`).
- **A closed port says two things.** Ship not open and Remote Access off look the same from outside: the Mac's system answers, not Ship. The words name both. A Mac that turns Remote Access off during a session still says so itself.
- **The wait before an automatic remote dial is gone** (`remoteWait`, and with it `directWait` and the network's grace there). In this version only saved Macs over Tailscale are listed, so it waited for a search that finds nothing.
- **Opening Ship** dials the last Mac once per cold launch (`LaunchConnect`, `connectAtLaunch`), as a tap would: no retry beyond what a tap does.

Not covered by any test, so for a real iPhone and a real tailnet: the sign-in page, the Keychain, Wi-Fi to cellular, a real suspension, relays and NAT, and the library's sockets tied to the phone's interface (the tests turn that off: everything is on 127.0.0.1).
