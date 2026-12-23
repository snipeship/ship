import CoreAudio
import Foundation
import SillFeed

/// Sill.app's MicrophoneOutput (docs/microphone-plan.md §3.2, §5.3): plays a device's microphone into Ship
/// Microphone's hidden feed device, which the plug-in loops back to the Ship Microphone every app can choose. The feed is
/// found by its UID, never the default output, so the Mac's speakers never play it; its own IO thread reads a timeline of
/// 48 kHz mono float samples (SillFeed, in C) that the playout writes at its sample times. With no feed (Ship Microphone not
/// installed or not loaded) it plays nothing and says not ready.
///
/// Every call is on `queue` (`sill.mic`), as MicrophoneReceiver makes them; the device watcher calls back there too.
///
/// Only Sill.app has one (StreamCoordinator, `microphoneFeed`): the plug-in takes the feed only from Sill.app's
/// bundle ID, so the CLI never says it takes microphones. Nothing here can be tried on a Mac without Ship Microphone
/// installed; it is Noah's first step (the pull request's steps).
final class SillMicrophoneFeed: MicrophoneOutput {
    private let queue: DispatchQueue
    private let app: URL?
    private(set) var ready = false
    private(set) var appUses = false
    var onReady: ((Bool) -> Void)?
    var onApp: ((Bool) -> Void)?
    /// What Settings shows; read on any thread through `snapshot`.
    var onState: ((MicrophoneSetup.State) -> Void)?
    private(set) var state = MicrophoneSetup.State.unavailable
    private var feed: AudioObjectID?
    private var watcher: SillMicrophoneDevice.Watcher?
    private var line: OpaquePointer?
    /// Where the next samples without a place of their own go.
    private var lastEnd: Int64?
    var running: Bool { line != nil }
    private(set) var ioBuffer = 0.010
    static let bufferFrames: UInt32 = 128
    let outputLatency = 0.0

    init(queue: DispatchQueue, app: URL?) {
        self.queue = queue
        self.app = app
        let r = SillMicrophoneDevice.read(app: app)
        state = r.state
        ready = MicrophoneSetup.ready(r.state)
        appUses = r.appUses
        feed = r.feed
    }

    deinit {
        watcher?.stop()
        teardown()
    }

    func watch() {
        guard watcher == nil else { return }
        let w = SillMicrophoneDevice.Watcher(queue: queue) { [weak self] restarted in
            guard let self else { return }
            // The Mac's sound restarted: an engine from before it plays nowhere, even into a feed of the same number.
            if restarted, self.running { self.teardown() }
            self.reread()
        }
        watcher = w
        w.start()
        onState?(state)
    }

    /// The state, the feed and the apps again; each change said.
    private func reread() {
        let r = SillMicrophoneDevice.read(app: app)
        if r.state != state { state = r.state; onState?(r.state) }
        if r.feed != feed {
            // Another feed device (Ship Microphone reinstalled or its server restarted): the old engine is gone.
            if running { teardown() }
            feed = r.feed
        }
        let isReady = MicrophoneSetup.ready(r.state) && r.feed != nil
        if isReady != ready { ready = isReady; onReady?(isReady) }
        if r.appUses != appUses { appUses = r.appUses; onApp?(r.appUses) }
    }

    func start() -> Bool {
        if running { return true }
        guard ready, let feed, let line = SillFeedMake() else { return false }
        // The least delay the feed gives: 2.7 ms at a time. Ours alone.
        if SillMicrophoneDevice.bufferFrames(feed) != Self.bufferFrames { SillMicrophoneDevice.setBufferFrames(feed, Self.bufferFrames) }
        let status = SillFeedStart(line, feed)
        guard status == noErr else {
            SillFeedFree(line)
            print("Microphone: could not play into Ship Microphone (\(status)).")
            return false
        }
        if let frames = SillMicrophoneDevice.bufferFrames(feed) { ioBuffer = Double(frames) / 48_000 }
        lastEnd = nil
        self.line = line
        return true
    }

    func stop() { teardown() }

    private func teardown() {
        if let line { SillFeedFree(line) }
        line = nil
    }

    func reading() -> (sample: Double, time: Double)? {
        var sample: Int64 = 0, ticks: UInt64 = 0
        guard let line, SillFeedReading(line, &sample, &ticks) else { return nil }
        return (Double(sample), MicrophoneClock.seconds(ticks))
    }

    func schedule(_ samples: [Float], at: Double?) {
        guard let line, !samples.isEmpty else { return }
        // A place the playout could only make of a broken stamp: dropped, never a trap.
        if let at, !(at.isFinite && abs(at) < 1e12) { return }
        let start = at.map { Int64($0.rounded()) } ?? max(lastEnd ?? 0, SillFeedNext(line))
        lastEnd = start + Int64(samples.count)
        let late = SillFeedWrite(line, samples, UInt32(samples.count), start)
        if late > 0 { Stats.shared.bump("mic.lateFrames", by: Int(late)) }
    }
}
