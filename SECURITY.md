# Security

Ship lets an iPhone or iPad see and control a Mac, so a flaw in it matters. It is a personal app: it is built from this
repository, for its owner's own devices, and nobody else receives it.

## What lets a device in

- The Mac answers only over Tailscale, on TCP port 7455. Never forward that port on a router.
- Being on the tailnet is not enough. A device must be paired: a code or a QR code from the Mac's own screen, once.
- The connection is TLS 1.3, with keys pinned on both sides.
- A locked Mac, or one switched to another user, shows nothing. Only a paired device's typing at its own lock screen acts.

## If a device is lost

1. On the Mac: Ship's Settings, Devices, and remove it.
2. In Tailscale's admin console: remove the device, and Ship's own entry beside it.

## If you find a flaw

Fix it here and rebuild. A flaw in code that Ship shares with the project it was forked from is worth telling that project
too, privately.
