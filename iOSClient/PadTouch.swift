import CoreGraphics
import Foundation

/// One finger on the trackpad, and when it presses the Mac's button, as a MacBook's trackpad with Tap to Click has it:
/// a quick tap clicks; a tap and then a finger that lands again and moves, or stays a moment, holds the button for as long
/// as it is down (a double-click's drag: a window, a file, a selection by words); a finger held still before it has moved
/// anything takes hold too. A finger that moves the pointer never clicks, however short its stroke.
///
/// UIKit's own tap and long press did this before (until 2026-12-23): the tap forgives a finger some 45 pt of travel, so
/// a short stroke moved the pointer and clicked, the long press 10 pt, so a slow, exact one pressed the button; and a second
/// tap dragged nothing until it had rested for the long press's time.
///
/// Pure (Tests/checks/pad-touch): TrackpadSurface feeds it and sends what it says.
struct PadTouch {
    /// A finger that moves no more than this, in points, and lifts this soon, taps: a fingertip rolls a little.
    static let tapTravel: CGFloat = 5
    static let tapTime = 0.3
    /// How far a finger goes before the pointer follows it, in points. Once it follows, only a tap's quick lift clicks.
    static let slop: CGFloat = 2
    /// The second landing: this soon after a tap's lift, and this near to it.
    static let again = 0.3
    static let againNear: CGFloat = 70
    /// How long a finger rests before it takes hold: after a tap, and by itself.
    static let holdAgain = 0.18
    static let hold = 0.45

    enum Act: Equatable {
        /// Down and up, where the pointer was as the finger landed.
        case click
        case press
        case release
    }

    private var start: CGPoint?, startedAt = 0.0
    private var travel: CGFloat = 0
    private var second = false, spoiled = false
    private var tapped: (at: CGPoint, time: Double)?
    /// The button is down.
    private(set) var pressed = false

    /// How far the finger goes before the pointer follows: on a second landing not before it is a drag, so that a double click
    /// stays where it is.
    var slop: CGFloat { second && !pressed ? Self.tapTravel : Self.slop }

    mutating func landed(at p: CGPoint, time: Double) {
        second = tapped.map { time - $0.time <= Self.again && hypot(p.x - $0.at.x, p.y - $0.at.y) <= Self.againNear } ?? false
        tapped = nil
        start = p; startedAt = time
        travel = 0
        spoiled = false
        pressed = false
    }

    /// When to ask `rested`, if nothing has happened by then.
    var restsAt: Double { startedAt + (second ? Self.holdAgain : Self.hold) }

    /// Before the pointer follows to `p`.
    mutating func moved(to p: CGPoint) -> Act? {
        guard let start else { return nil }
        travel = max(travel, hypot(p.x - start.x, p.y - start.y))
        guard second, !pressed, !spoiled, travel > Self.tapTravel else { return nil }
        pressed = true
        return .press
    }

    mutating func rested(at time: Double) -> Act? {
        guard start != nil, !pressed, !spoiled, time >= restsAt - 0.001, travel <= slop else { return nil }
        pressed = true
        return .press
    }

    mutating func lifted(at time: Double) -> Act? {
        guard let from = start else { return nil }
        start = nil
        if pressed { pressed = false; return .release }
        guard !spoiled, travel <= Self.tapTravel, time - startedAt <= Self.tapTime else { return nil }
        tapped = (from, time)
        return .click
    }

    /// iOS took the touch away.
    mutating func cancelled() -> Act? {
        start = nil
        defer { pressed = false }
        return pressed ? .release : nil
    }

    /// A second finger, a palm, a hand that types: nothing more comes of this touch but the button's release.
    mutating func spoil() { spoiled = true; tapped = nil }
}
