import Foundation

// This device's camera as a camera on the Mac (kind 46, docs/iphone-mic-camera-plan.md; 2026-12-23). Both ways, JSON, over
// the paired connection: what the Mac wants and what the device gives. The pictures themselves go beside it, sealed, over
// the live lane (CameraLane.swift), so that they never stand in front of a key.
//
// • A device's hello says `camera` 1 or more; only then does a host send kind 46, and only a device that got one sends any.
// • Every field optional, strings never enums, never renamed or retyped. A new codec or layout is a new generation.
// • `CameraWord.lane` stands for `CameraWord.lease` seconds: the Mac says it again every `repeats` while an app there
//   watches, so a camera never stays on behind a connection that died.

/// Host → device: what this Mac does with this device's camera now.
public struct CameraWord: Codable, Equatable, Sendable {
    public static let generation = 1
    /// How long a word that wants pictures holds, and how often it is said again.
    public static let lease = 10.0
    public static let repeats = 3.0

    /// One of the states below.
    public var state: String
    /// The app that watches ("Zoom"), when there is one to name.
    public var app: String?
    /// The device whose camera it is now, for `another`.
    public var device: String?
    /// With `wanted`: where the pictures go.
    public var lane: CameraLane.Address?

    /// The Mac's switch is off.
    public static let off = "off"
    /// Ship Camera is not set up on that Mac.
    public static let notReady = "notReady"
    /// This connection's key is not on the Mac's list.
    public static let unpaired = "unpaired"
    /// Nothing on the Mac watches Ship Camera, or this device has not offered its camera.
    public static let idle = "idle"
    /// Another device is Ship Camera.
    public static let another = "another"
    /// An app watches and this device is it: film and send.
    public static let wanted = "wanted"

    public init(state: String, app: String? = nil, device: String? = nil, lane: CameraLane.Address? = nil) {
        self.state = state; self.app = app; self.device = device; self.lane = lane
    }

    /// The device films only for a whole one.
    public var isWanted: Bool { state == Self.wanted && lane?.isValid == true }
}

/// Device → host: the device's camera is offered (its switch is on), or no longer.
public struct CameraOffer: Codable, Equatable, Sendable {
    public var on: Bool
    /// The person just turned it on here: this device takes the camera from another.
    public var claim: Bool?
    /// Offered, but no pictures come now, and why.
    public var pause: String?

    public static let background = "background"
    public static let busy = "busy"
    public static let hot = "hot"
    public static let link = "link"
    public static let unavailable = "unavailable"
    /// The person's own Camera Off.
    public static let hidden = "hidden"
    public static let pauses = [background, busy, hot, link, unavailable, hidden]

    public init(on: Bool, claim: Bool? = nil, pause: String? = nil) { self.on = on; self.claim = claim; self.pause = pause }

    /// A reason this build does not know reads as `unavailable`.
    public var knownPause: String? { pause.map { Self.pauses.contains($0) ? $0 : Self.unavailable } }
}

/// The pictures' own numbers.
public enum CameraFormat {
    /// What the Mac's camera always shows; smaller ones a weak link brings are drawn at this size.
    public static let width = 1280, height = 720, fps = 30
    public static let maxBitrate = 2_500_000, startBitrate = 1_200_000, minBitrate = 150_000

    /// One rung of the ladder a weak link climbs down: smaller first, then slower.
    public struct Rung: Equatable, Sendable {
        public var width: Int, height: Int, fps: Int
        /// Kept from this many bits a second.
        public var from: Int
    }
    public static let ladder = [Rung(width: 1280, height: 720, fps: 30, from: 1_100_000), Rung(width: 960, height: 540, fps: 30, from: 600_000),
                                Rung(width: 640, height: 360, fps: 30, from: 300_000), Rung(width: 640, height: 360, fps: 15, from: 0)]

    /// The rung for `bitrate`, coming from `rung`: down at once, up only a quarter past the next one's floor.
    public static func rung(for bitrate: Int, from rung: Int) -> Int {
        let r = min(max(0, rung), ladder.count - 1)
        if bitrate < ladder[r].from { return ladder.firstIndex { bitrate >= $0.from } ?? ladder.count - 1 }
        if r > 0, bitrate >= ladder[r - 1].from * 5 / 4 { return r - 1 }
        return r
    }
}
