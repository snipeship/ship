# Tailscale's library for the iPhone app

With this library Ship on the iPhone and iPad is a device of the owner's tailnet by itself: nothing to install, no VPN to turn on, and only Ship's own connection to the Mac goes through it. Why it is here, against the rule of Apple frameworks only: docs/BRIEF.md.

```
Scripts/build-tailscale.sh   # builds it into Tailscale/build (needs Go and Xcode); then build the app in Xcode as usual
Tailscale/test.sh            # its tests, on this Mac alone
Tailscale/notices.sh         # NOTICES.txt again, after a change of go.mod or tags
```

Without the first, the app builds just as well and offers the Tailscale app alone (`TailnetNode.isAvailable` is false).

## How it works

- `tsbridge/node.go` runs Tailscale's `tsnet` (the version in `go.mod`), always with Tailscale's own control server, and dials a Mac by its tailnet address or name.
- `tsbridge/relay.go`: the app's TLS connection to the Mac goes in at a port on 127.0.0.1 that takes one connection, from the one source port the app was told, within five seconds; any other is turned away. What passes is Ship's own TLS, which neither the library nor a relay can read, and the Mac's pinned key is checked as on any other road.
- `tsbridge/store.go`: the node's keys are one blob the app keeps in its Keychain, on this device only. A test looks for keys in the library's folder.
- `bridge/` is the C surface, which `iOSClient/TailnetLibrary.swift` calls. The codes of a failed dial are in both; never renumber one side alone.
- On the return to the foreground a node that hears nothing for two seconds is replaced by a fresh one with the same keys: iOS closes a suspended app's sockets, and the library can stay deaf.

## What it never does

- Send logs: the uploader is left out of the build (`tags`), and turned off before anything starts.
- Read an auth key, from a file, the environment or the app. A person signs in, on Tailscale's page.
- Look for this device's or a Mac's own Tailscale. `test.sh` fails when it does.
- Ask the router for a port.

## A new version

Change `tailscale.com` in `go.mod`, `go mod tidy`, then `test.sh`, `notices.sh` and `Scripts/build-tailscale.sh`, and try a real iPhone: sign in, stream, lock it for a minute, change from Wi-Fi to cellular. The tests run with the interface binding of the phone turned off (everything is on 127.0.0.1), so they do not cover that.
