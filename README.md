<img src="iOSClient/Assets.xcassets/AppIconPreview.imageset/AppIconPreview.png" width="96" alt="Ship’s icon: a porthole with the sun low over the sea">

# Ship

Your Mac on your iPhone. Ship shows one window, or the whole desktop, and turns your touches and keys into the Mac's.
It is made for iPhone Duo first and runs on any iPhone or iPad with iOS 26. It is a personal
app, for its owner's own devices. There is no App Store version, no account with Ship and no Ship server.

## A laptop, on iPhone Duo

Fold the Duo halfway and set it down. The upright half is your Mac. The half on the table is a keyboard and a
trackpad, with a real keyboard's rows, stagger and modifiers. Hold a modifier or tap it for the next key. When you'd
rather point than type, the trackpad takes the whole lower half.

Hold it like a book, open it flat or close it, and the picture and the controls move to suit. Nothing you touch sits
on the fold, and folding never ends the session.

## Make it yours

**Settings › Look and feel** changes how Ship looks while you watch:

- **Nine themes.** Open Sea follows the time of day. Midnight is true black. Northern Lights, Red Sky, Lagoon, Harbor
  Fog, Violet Hour and Lighthouse each have their own sea, sky and glass. Your Own grows from any color you pick.
- **An accent color** and three kinds of glass.
- **The laptop's keyboard**: four finishes, a backlight in your accent or a rainbow, how hard the keys tap back, and
  key sounds.
- **An app icon** for every theme but your own.

## Tailscale, without the VPN

Ship reaches your Mac over [Tailscale](https://tailscale.com), at home and away. The Mac runs the Tailscale app as
usual. The iPhone doesn't have to: tap **Connect to Tailscale** in Ship and sign in once on Tailscale's own page. Ship
then joins your tailnet as a device of its own, with no VPN profile, and only its connection to your Mac goes that way.
If the Tailscale app is already on, Ship uses that instead, which is easier on the battery.

The Mac lets in only devices you have paired, over TLS 1.3 with keys pinned on both sides. Being on your tailnet is not
enough.

## Install

You need a Mac with macOS 14 or later, an iPhone or iPad with iOS 26 or later, Xcode 27.1 or later, your own signing
team, and Tailscale on the Mac. Ship's own Tailscale connection also needs [Go](https://go.dev) 1.27.4 or later to build.

1. **The Mac.** Run `Scripts/make-app.sh --install --open`. It builds Ship, signs it with your Apple Development
   identity and puts it in Applications. A running Ship quits first, so any session ends. Allow Screen Recording
   and Accessibility when it asks.
2. **Tailscale for the iPhone.** Run `Scripts/build-tailscale.sh`. It builds the library from the version pinned in
   `Tailscale/go.mod`. The result is not in git. A build without it still works through the Tailscale app.
3. **The iPhone.** Open `iOSClient/Sill.xcodeproj` and choose your team under Signing & Capabilities. If Xcode says the
   bundle identifier is taken, change it. Choose your iPhone, then Run.
4. **Pair them.** On the Mac, choose the pairing item in Ship's menu. On the iPhone, connect to Tailscale, add your Mac
   and scan the code. A code works once. Only scan one your own Mac shows.

If your tailnet has access rules, let the iPhone's new device reach the Mac on TCP port 7455. Don't forward that port on
your router. To take away a lost iPhone's access, remove it in Ship's Settings on the Mac, under Devices.

## Good to know

- The Mac has to be awake, with Ship running. After a restart, someone has to log in first.
- On a slow or relayed connection, Ship says so. Choose a lower Quality in Settings.
- The virtual display uses a private macOS API. If a macOS update breaks it, Ship streams the window where it is.
- Files you send land in Downloads › Ship on the Mac.
- Updates are yours to build: pull, then run the steps again.

## Why the code says sill

Ship began as a fork of an app called Sill, and the name changed only where a person reads it. The Xcode project, types, bundle identifiers, keychain items, settings
keys, `sill://` links and the wire keep their old names on purpose, so paired devices stay paired and macOS keeps its
permissions.

## Working on it

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) covers building and testing, [docs/LAYOUT.md](docs/LAYOUT.md) says what every
file is, and [docs/BUILD-AND-RUN.md](docs/BUILD-AND-RUN.md) lists every command and test argument. The release scripts
and the older notes in `docs/` are from before the fork and describe Sill.

## Credit and license

Ship is under the [Apache License 2.0](LICENSE). It is based on Sill, copyright 2026 Noah Saffer, which has the same
license. Changed in this fork: the name and icons, the design and its themes, the iPhone Duo laptop, and the way it connects. Tailscale's library, built into the iPhone app, is
under the BSD 3-Clause license. Ship is not affiliated with Tailscale Inc.
