# Sill over Tailscale

Control a Mac from an iPhone or iPad using the two apps built from this checkout.
Sill uses no Sill account, analytics, web service, update feed or package downloads.
It stores device keys locally and uses paired TLS sessions for the picture and input.

## Connect the iPhone Duo

1. Connect both devices to the same tailnet. Allow the phone to reach the Mac on
   TCP 7455, or the port you select in Sill. Leave router port forwarding off.
2. Run `Scripts/make-app.sh` and open `.build/Sill.app`. For a permanent copy,
   run `Scripts/make-app.sh --install --open`. Grant Screen Recording and
   Accessibility to this copy of Sill. Keep the Mac awake.
3. Open `iOSClient/Sill.xcodeproj` in Xcode. Select the Sill target, choose
   your own signing team under Signing & Capabilities, select the iPhone as
   the destination, and run. Apple signing is separate from using Sill.
   Builds with the iOS 26 SDK use size-based layouts. Use the iOS 27.1 SDK
   or later to compile the hinge and fold APIs.
4. In the Mac menu bar, open **Sill → Remote Access**. Remote Access defaults
   to on. Check that a Tailscale IPv4 address appears. Choose **Pair iPhone
   or iPad…**. On the phone, tap **Add a Mac…** and scan the code. You can
   also type the address and 12-digit code. Only scan codes from your own Mac.
5. Select **Desktop** to control the whole screen. On subsequent connections,
   tap the saved Mac. Remove a lost phone under **Settings → Devices**.

## Network boundaries

The apps use numeric IPv4 addresses on a local Apple tunnel interface. They
reject names, public Internet and LAN destinations, and Tailscale service
addresses. There is no Bonjour discovery, automatic USB pairing, router
query or port forwarding. Remote Access off stops the listener. The tunnel
check uses the interface name and address range, so the paired keys remain
essential. IPv6-only and userspace-only Tailscale setups are unsupported.

Tailscale runs separately and can use its own coordination and encrypted
relay services. OS services, Apple provisioning, files you choose from cloud
providers and the Mac applications you control can use the Internet independently.
Rebuild locally to update. This fork has separate app and keychain identifiers.
Earlier release notes, the site and upstream development guides describe the
original distribution.

To check the Mac's tunnel locally, run `swift run SillHost --print-reachability`.
Run `Tests/checks/run-all.sh tailscale door-policy remote-rules origin duo` for
the network policy, pairing and layout checks.

## How it works

- **Sill for Mac** lives in the menu bar. When your device picks a window, or
  the whole desktop, Sill captures it with ScreenCaptureKit and encodes it as
  HEVC with VideoToolbox, on the hardware video encoder in your Mac (or, while
  that is busy, in software). It captures nothing while no device is connected.
- **The picture** goes over an encrypted connection (TLS 1.3) straight to the
  Sill app on your iPhone or iPad, which decodes and shows it. When the
  encoder or the link falls behind, Sill drops frames rather than queue them,
  so the picture stays current.
- **Your input** goes back the same way: taps and clicks, scrolls with
  momentum, the on-screen trackpad, keys and typed text, and Apple Pencil as
  the pointer. Sill for Mac turns it into mouse and keyboard events, which
  needs Accessibility. A keyboard attached to your device types on your Mac as
  soon as the picture shows, Esc included, and a trackpad or a mouse scrolls
  the window under its pointer. Chinese, Japanese, Korean and other languages
  whose input methods compose text are typed with the keyboards you set up on
  your device: you compose and choose there, and what you choose is typed on
  your Mac. Dictation types on your Mac too. Reverse Scrolling, in Settings,
  turns a finger's scroll and the on-screen trackpad's the other way.
  A finger held a moment on the picture and then moved drags what's under it,
  a window, a slider or a selection, and one lifted without moving right-clicks;
  with Hold, Then Drag off, in Settings, a hold right-clicks at once.
  Three fingers swipe and pinch as on a Mac's trackpad: Mission Control, App
  Exposé, the Spaces, Apps and Show Desktop, through the keyboard shortcuts
  your Mac has for them.
  Pinch the picture to zoom it, up to 5×, around the point between your
  fingers; two fingers move a zoomed picture, and a pinch all the way out
  shows the whole picture again. Touch Mode, in Settings, makes the
  whole picture your Mac's trackpad instead: drag to move the pointer, tap to
  click, tap with two fingers to right-click, and drag two fingers to scroll;
  Apple Pencil still clicks where it touches. Pinch, in Settings, can send a
  pinch to the app under your fingers on your Mac instead of zooming the
  picture. On iPad, with Pencil Pressure and Tilt on, Apple Pencil reaches your
  Mac as a tablet pen, with its pressure and tilt, for drawing apps that read
  them. Hold to Lock Modifiers keeps ctrl, opt, cmd or shift on after you hold
  it a second, and on iPhone, Arrow Keys adds the arrows to the key row. Each
  is off unless you turn it on, and the pinch and the Pencil's pressure need
  Sill for Mac 0.7.0 or later.
- **On iPhone**, held upright, the picture is on top with buttons, keys and a
  trackpad below. Larger Picture, in Settings, gives a window's
  picture the room of the window thumbnails, down to where the keyboard comes
  up; the Desktop keeps the usual layout. With the virtual display (on unless
  you turn it off in Sill for Mac), your Mac makes a window fill the taller
  picture; with it off, once you set the window's text size with Aa.
  With Follow the Pointer on, in Settings, moving the pointer with
  the trackpad near an edge of a zoomed picture moves the picture to keep it in
  view, and zooming in slows the trackpad’s pointer movement in proportion, for
  finer control.
- **The clipboard** goes both ways while Share Clipboard is on, in both apps:
  text you copy on your Mac is ready to paste on your device, and Paste in
  Sill pastes what you copied on your device where your Mac's cursor is (with
  Paste on … Right Away off, it only goes to your Mac's clipboard, where you
  press ⌘V). Images go too once you turn on Include Images under it on your
  device (Include images in Sill for Mac is on unless you turn it off). Sill
  never reads your device's clipboard by itself.
- **Sound from your Mac** is a beta, on by default; Send Audio (Beta) in the
  Sill menu or Sill's Settings on your Mac, or in Settings in Sill on
  your iPhone or iPad, turns it off and on. Sill for Mac captures the sound of
  the window's app, or of every app for the Desktop, and every connected device
  plays it a moment behind the picture, never ahead of it. Your Mac keeps
  playing it too, and Mute in a device's Settings silences it on that
  device alone.
- **On iPhone Duo**, Sill follows the hinge: open it flat and your Mac fills
  the inner display; half open, the picture is above the fold with a trackpad
  and keys below; closed, Sill runs on the cover display. Nothing you touch
  sits on the fold.
- **The Desktop** on a Mac with more than one screen: tap Desktop while it
  shows to step to the next screen, starting from your main one. The button
  shows which screen is up.
- **The Virtual Desktop** gives your device a desktop of its own, after your
  Mac's screens: turn on Add a desktop for your devices in Sill's Settings ›
  Displays on your Mac (off unless you turn it on), or Virtual Desktop in
  Settings on a device you paired, then tap Desktop to step to it. It takes
  your device's size and refresh rate, follows it as it turns, and goes 5
  seconds after no device shows it. An app you open from Apps while you're
  there opens on it, unless you turn off Open apps on the Virtual Desktop.
  A Mac with no working screen, such as a MacBook with its lid closed or a Mac
  mini with no monitor, gets a display of Sill's own when a device shows the
  Desktop, so even its login screen streams (Make a display when this Mac has
  no screen, in the same place, is on unless you turn it off).
- **Recording**: Start Recording, in Settings on your device, saves the
  picture your Mac sends as a video in Files › On My iPad (On My iPhone) ›
  Sill › Sill Recordings, with its sound while Send Audio and Record Sound are
  on. Sill for Mac shows in its menu that a device is recording.
- **Files and photos** go from your device to your Mac: Send Files and Send
  Photos in Settings, or Sill in another app's share sheet. They land in
  Downloads › Sill, or a folder you choose, marked as downloaded so macOS
  checks them before they open, never while your Mac is locked. Share files
  with devices, in Sill's Settings › General on your Mac, is on unless you
  turn it off. Both apps need 0.7.0 or later.
- **Your Mac, kept private**: in Sill's Settings › Devices on your Mac, Darken
  this Mac's screen keeps every display black while a device uses it, and a
  key or click there locks it; Lock this Mac when the last device leaves locks
  it 30 seconds after your last device disconnects. Both are off unless you
  turn them on.
- **The menus** of the app you use reach your device too: in the iPad's own
  menu bar on iPadOS 26 or later, and behind the Menus button in Sill's bar.
  Sill for Mac reads each menu from the app as you open it and chooses the
  item you pick, through Accessibility. When someone moves the mouse at your
  Mac, your device shows the pointer where it is.
- **The connect screen** on your device shows each Mac as a tile, a paired Mac
  with its screen as your last session with it ended. The picture stays on
  your device until you remove it or forget the Mac. The button beside
  "Connect to a Mac" lists them instead, and Sill remembers which you chose.
- **A short tour** shows Sill's controls the first time your device shows a
  Mac's picture, one part of the screen at a time; after an update, What's New
  shows once what it adds and where to turn it on. Take the Tour and What's New,
  at the end of Settings, show them again.
- **Remote quality** applies to every Tailscale session. Adjust it under
  Settings → Streaming → Away from home on the Mac or from the phone.
- **When the link can't keep up**, Sill for Mac notices that it is holding
  frames back and tells your device, which says so over the picture and, in
  its Settings, offers a quality the link can carry.
- **Text size**: Aa on your device resizes the window you stream, through
  Accessibility, so its text shows at the size you pick, and keeps it at that
  size while it streams, on the virtual display or, with that off, on your
  Mac's screen. The window goes back to its own size and place when Sill stops
  showing it: you pick another window or the Desktop, your last device
  disconnects, or you quit Sill. With the virtual display off, a window you
  moved on your Mac meanwhile keeps its new place, and Aa starts at Off, which
  leaves the window as it is: slide Aa back to Off and a window Sill resized
  goes back at once. Aa sizes a window, so it's dimmed while the Desktop shows.
- **The virtual display**, on unless you turn it off in the Sill menu or in
  Sill's Settings on your Mac, or in Settings in Sill on your iPhone
  or iPad, moves the window you stream onto a display of
  its own on your Mac, sized for your device, so it keeps updating when other
  windows cover it. The window leaves your Mac's screen while it streams and
  comes back where it was. The display uses a private macOS API. If a macOS
  update breaks it, Sill streams the window where it is.

Good to know: Sill shows one window, or the whole desktop, at a time, and it
plays your Mac's sound on your device as a beta, on by default. While the
virtual display is on, the window your device shows isn't on your Mac's screen
until you stop. The clipboard carries text up to 256 KB and, with Include Images on, images up to
8 MB, 2 MB away from home (a bigger one is made smaller to fit), and only between apps that both
have it. Your Mac needs to be awake, with Sill
open. Sill may not be able to wake it. After a restart Sill opens only once
someone logs in, with Launch at Login on.

## License

Sill is licensed under the [Apache License 2.0](LICENSE).
Copyright 2026 Noah Saffer.
