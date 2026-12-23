# The Mac's workspaces (AeroSpace) on the Duo (2026-12-22, branch `ship`)

The owner, after a day with the Virtual Desktop and AeroSpace, a tiling window manager: "can we make it so that we have a
native aerospace-like thing where similar to finding apps I can find workspaces and also like if I want to bring a workspace
from the innoview to my duo it would be possible"; a picked window "showed up fine, but then it got super small and to the
top left"; "I tried opening rex and it didn't open up in the duo's view".

**Why it broke** (Ship.log, 20:03:29). A window picked from the strip was moved to a display of its own; AeroSpace puts back
any window another app moves, so that failed (`moveRefused`) and the window streamed where it was. Nothing showed the
Virtual Desktop any more, so it went five seconds later, and AeroSpace parked the window with its hidden workspace, outside
every display, where ScreenCaptureKit draws at 1x: into the picture's top-left quarter. That last step is read from the log
and the code's own note on 1x displays, not seen again.

**Now, while AeroSpace runs,** Ship moves no window itself, it asks AeroSpace (`AeroSpacePlan`, run by `AeroSpace`):
- A window or an app picked while the Duo shows the Virtual Desktop: its workspace comes there, and the Duo stays on it. A
  new app's first window opens there. Open Apps on the Virtual Desktop off: as below.
- A window picked otherwise streams where it is, its workspace shown first; none that AeroSpace tiles is staged or resized.
- The Virtual Desktop goes: AeroSpace takes its workspaces, Ship moves nothing. It returns: they come back, the one that was
  in front in front.
- The Apps list has Workspaces at its top, and the search finds them by name, app and window title. A tap brings one to the
  device (the Virtual Desktop, or with that off the display it is on); held, Send to the Mac's display.
- A workspace AeroSpace's settings hold on another display cannot come: one picked window of it comes alone, and for the
  workspace the device is told why.

`summon-workspace` after `focus-monitor`, never `move-workspace-to-monitor`: AeroSpace's source leaves the display it takes
from on an empty workspace even when that one showed another. The wire: kinds 51 and 52 (docs/COMPATIBILITY.md). A test host
never asks the Mac's AeroSpace anything.

Installed on the Mac and the Duo (build 11) on 2026-12-22. The owner tried it the same day: "worked perfect".
