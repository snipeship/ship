**The trackpad: a move never clicks, and a double click drags (2026-12-23, branch `ship`, beside docs/steps/2026-12-23-ship-camera.md).**
The owner: "maybe I am moving the mouse and it also clicks, and doing double click + drag doesn't work properly", most of all
on the laptop's trackpad.

**Why.** UIKit's tap forgives a finger some 45 pt of travel, and it ran beside the tracker that moves the pointer: a short
stroke did both. Its long press forgives 10 pt, so a slow, exact stroke pressed the button after 0.45 s. A tap and a drag was
never there: the second finger had to rest 0.45 s first. A short two-finger scroll was a right click too, by the same tap.

**Now.** `PadTouch` (pure) decides from the tracker's own touches: a tap is 5 pt and 0.3 s at most and clicks where the pointer
was before the finger rolled; a tap and then a finger that moves, or rests 0.18 s, holds the button, and the pointer waits until
that is decided; a still finger takes hold after 0.45 s as before, only if the pointer has not moved. Both of the picture's
trackpads have it (the deck's, the upright one's, Trackpad mode's). The Mac counts clicks as one within 0.5 s, macOS's own, not 0.35.

**Verified.** `Tests/checks/pad-touch` with its mutants. **Untested:** on the phone. In Trackpad mode in full screen, a tap in the
strip along the edge where the controls' swipe holds touches back (the tracker, not UIKit's tap, now has to hear of it).

**Installed** on the owner's Mac and Duo (build 13) on 2026-12-24. Left as it was, until the owner says: a finger that rests 0.45 s
and then moves drags, which a MacBook's does not.
