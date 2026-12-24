// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Sill",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "StreamProtocol", targets: ["StreamProtocol"]),
        // The sound's code both apps share: AAC-ELD's encoder and decoder, the packetizer and the
        // playout. The iOS project links it beside StreamProtocol; SillHostCore depends on it.
        .library(name: "SillAudio", targets: ["SillAudio"]),
        // The CLI keeps the product name SillHost, so `swift run -c release SillHost …` and
        // .build/release/SillHost are what they always were.
        .executable(name: "SillHost", targets: ["SillHostCLI"]),
        // Sill.app's executable. Scripts/make-app.sh wraps it into the bundle and signs it.
        .executable(name: "SillMenuBar", targets: ["SillMenuBar"]),
        .executable(name: "SillCameraFeeder", targets: ["SillCameraFeeder"]),
        // No product for SillHostCore: the iOS project links this package and must never see it.
    ],
    targets: [
        .target(name: "StreamProtocol"),
        // AudioToolbox and Foundation only, and nothing of the wire, so the checks and the sound's
        // harness compile its files as they are (Tests/checks/audio-*, Scripts/audio).
        .target(name: "SillAudio"),
        // The Mac host itself (capture, encode, network, input, virtual display), shared by the CLI
        // and the menu bar app; they reach it through `package` access. The folder keeps its old
        // name (Sources/SillHost) so the paths in the docs and the VirtualDisplayProbe symlink to
        // ../SillHost/VirtualDisplay.swift stay valid.
        .target(name: "SillHostCore", dependencies: ["StreamProtocol", "SillAudio", "SillFeed"], path: "Sources/SillHost"),
        // A device's microphone into Ship Microphone's hidden feed, on the audio device's own thread: C (Tests/checks/mic-feed).
        .target(name: "SillFeed", linkerSettings: [.linkedFramework("CoreAudio")]),
        // The command-line host: flags, the run loop, the Terminal permission hint.
        .executableTarget(name: "SillHostCLI", dependencies: ["SillHostCore", "StreamProtocol"]),
        // Ship Camera's feeder: a small program inside Ship.app that decodes the iPhone's camera and hands it to the camera
        // extension (Packaging/Camera, built by Scripts/build-camera.sh).
        .executableTarget(name: "SillCameraFeeder", dependencies: ["StreamProtocol"]),
        // The menu bar app: status item, Settings and Log windows (AppKit lifecycle, SwiftUI panes).
        .executableTarget(name: "SillMenuBar", dependencies: ["SillHostCore", "StreamProtocol"]),
        // Milestone 3 spike: virtual display + window move + capture. Its VirtualDisplay.swift
        // is a symlink to the host's copy. Not shipped.
        .executableTarget(name: "CaptureProbe"),
        .executableTarget(name: "VirtualDisplayProbe"),
        // Step 0 of docs/pencil-pressure-plan.md: posts test strokes of synthesized tablet events
        // (PenEvents), to see whether drawing apps take their pressure and tilt. Posts to the Mac
        // only with --post-to-this-mac. Not shipped.
        .executableTarget(name: "PenProbe", dependencies: ["SillHostCore"]),
    ]
)
