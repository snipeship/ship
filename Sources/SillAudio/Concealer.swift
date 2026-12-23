import Foundation

/// What fills a device's microphone where a packet came too late or never (AudioPlayout's microphone mode, rule 15): the
/// last sound repeated by its own period, fading to nothing over the longest run the playout conceals (30 ms), and
/// blended into the packet that comes after it. One channel at 48 kHz. Pure (Foundation only), checked by
/// Tests/checks/concealer.
///
/// Threads: every call on one queue; nothing here locks.
public struct Concealer {
    /// The sound kept to repeat from: the longest period and the stretch it is compared over.
    static let kept = 1200
    /// The periods looked at: 2.5 to 15 ms, a voice's 67 to 400 Hz.
    static let periods = 120...720
    static let compared = 480
    /// The frames a run fades out over.
    public let longest: Int

    private var past: [Float] = []
    private var cycle: [Float] = []
    private var made = 0

    public init(longest: Int = AudioPlayout.concealedLimit * 480) { self.longest = max(1, longest) }

    /// Sound handed to the output, in order: what a run repeats.
    public mutating func played(_ x: [Float]) {
        past.append(contentsOf: x.suffix(Self.kept))
        if past.count > Self.kept { past.removeFirst(past.count - Self.kept) }
        cycle = []
        made = 0
    }

    /// The next `count` frames of the run: silence when there is nothing to repeat.
    public mutating func next(_ count: Int) -> [Float] {
        guard count > 0 else { return [] }
        if cycle.isEmpty { cycle = Array(past.suffix(Self.period(of: past))) }
        guard !cycle.isEmpty else { made += count; return [Float](repeating: 0, count: count) }
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let gain = max(0, 1 - Float(made + i) / Float(longest))
            out[i] = cycle[(made + i) % cycle.count] * gain
        }
        made += count
        return out
    }

    /// The first sound after a run, already faded in: the run goes on under it, fading out as it fades in, so the join
    /// has no dip.
    public mutating func blend(into x: inout [Float], frames: Int = AudioPlayout.fadeFrames) {
        guard made > 0 else { return }
        var rest = next(min(frames, x.count))
        AudioPlayout.fade(&rest, in: false, frames: rest.count)
        for i in rest.indices { x[i] += rest[i] }
    }

    /// The period of the end of `x` in frames: the lag its last 10 ms look most like themselves at. All of `x` when it is
    /// too short to tell.
    static func period(of x: [Float]) -> Int {
        guard x.count >= compared + periods.upperBound else { return x.count }
        return x.withUnsafeBufferPointer { p in
            let end = p.count
            var best = periods.upperBound, score = -Float.infinity
            for lag in periods {
                var product: Float = 0, energy: Float = 1e-9
                for i in (end - compared)..<end {
                    product += p[i] * p[i - lag]
                    energy += p[i - lag] * p[i - lag]
                }
                let s = product / energy.squareRoot()
                // Two periods repeat as well as one.
                if s > score { score = s; best = lag }
            }
            return best
        }
    }
}
