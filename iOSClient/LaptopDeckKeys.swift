import Foundation
import StreamProtocol

// What fingers on the laptop deck's keys send to the Mac (LaptopDeck.swift hands it every touch, LaptopDeckLayout.swift
// says which key each is on). A key is its HID usage going down and up (`InputEvent.key`), as from a keyboard plugged in,
// so the Mac's own layout says what it types.
//
//   - A key goes down with the touch and comes up with the release, any number at once (rollover). Nothing here repeats a
//     held key: the Mac does, at its own Delay Until Repeat and Key Repeat Rate (KeyRepeat, on the host), so a repeat of
//     ours would double it.
//   - A modifier works both ways. Held while another finger types, it is that chord's: its own key goes down on the Mac
//     just before the first key it changes, or once it has been held `holdDelay` on its own, so a click on the trackpad or
//     the picture is a modified one. Tapped, it is latched for the next key or click (ModifierLock's rule, the key row's),
//     and tapped twice it is locked until it is tapped again. A tap sends nothing, so two taps on command are never the
//     Mac's own double-press of it.
//   - A latched modifier goes down on the Mac around the one key that uses it and comes up with that key, or before the
//     next key if that one comes first (⇧ tapped, then H and I rolled over each other, is "Hi").
//   - fn is this keyboard's own layer and works the same ways; the Mac is never told of it. Caps lock is this keyboard's
//     own state too (ForwardedKeys.carried says why): a letter typed with it carries shift.
//   - A finger that slides off its key lets it go and presses nothing else until it lifts. Slid off a modifier, it
//     latches nothing.
//   - `releaseAll` lets go of everything, newest first. The view calls it whenever a release might never come: the app
//     going to the back, the deck leaving the screen (a fold, a turn), something covering it.
//
// Every event carries exactly the modifiers whose keys are down on the Mac after it, plus caps lock, so the host's own
// bookkeeping (KeyStrokes) never has to let go of anything for this device.
//
// Pure: Foundation, StreamProtocol, KeyChords.swift and LaptopDeckLayout.swift, checked with the host's KeyStrokes in
// Tests/checks/laptop-deck.
struct LaptopDeckKeys {
    typealias Finger = AnyHashable

    /// How long a modifier is held before its own key goes down on the Mac; let go sooner, with no key typed meanwhile, it
    /// was a tap.
    static let holdDelay = 0.2
    /// Two taps on a modifier this close lock it.
    static let doubleTap = 0.4
    /// How long after a key a touch on the trackpad still counts as typing (`brushes`).
    static let typingPause = 0.25

    // MARK: What the caps show

    /// The modifiers waiting for the next key or click, and those of them that stay (ModifierLock's two).
    private(set) var latched: KeyModifiers = []
    private(set) var locked: KeyModifiers = []
    private(set) var fnLatched = false
    private(set) var fnLocked = false
    private(set) var capsLock = false

    /// The modifiers under a finger now, their keys down on the Mac yet or not.
    var held: KeyModifiers { fingers.values.reduce(into: []) { if let flag = $1.flag, !$1.gone { $0.formUnion(flag) } } }
    var fnHeld: Bool { fingers.values.contains { $0.key.role == .fn && !$0.gone } }
    /// Everything the next key goes out with.
    var active: KeyModifiers { held.union(latched) }
    var fnActive: Bool { fnHeld || fnLatched }

    // MARK: State

    private struct Press {
        let key: DeckKey
        let since: Double
        /// The usage that went down for it: the key's, or its fn one. Nil while nothing of it is down on the Mac.
        var sent: UInt16?
        /// A key was typed with this modifier held, or it was held past `holdDelay`: letting go of it latches nothing.
        var used = false
        /// Slid off, or a second finger on a key already down: this finger does nothing more.
        var gone = false

        var flag: KeyModifiers? { LaptopDeckKeys.flag(key) }
    }
    private var fingers: [Finger: Press] = [:]
    /// The modifier keys down on the Mac, in the order they went down.
    private(set) var macModifiers: [UInt16] = []
    /// Of those, the ones a latch put down, and the finger whose key they are down for.
    private var borrowed: [UInt16] = []
    private var borrower: Finger?
    /// The other keys down on the Mac, in the order they went down.
    private(set) var macKeys: [UInt16] = []
    private var lastTap: (role: DeckKey.Role, at: Double)?
    /// When a key that types last went down.
    private var typedAt: Double?

    /// Nothing of this deck's is down on the Mac.
    var isQuiet: Bool { macModifiers.isEmpty && macKeys.isEmpty }

    static func flag(_ key: DeckKey) -> KeyModifiers? {
        switch key.role {
        case .shift: return .shift
        case .control: return .control
        case .option: return .option
        case .command: return .command
        default: return nil
        }
    }

    private var macFlags: KeyModifiers {
        macModifiers.reduce(into: []) { if let f = KeyModifiers.flag(forKey: $1) { $0.formUnion(f) } }
    }

    // MARK: Fingers

    /// A finger landed on `key` at `time` (seconds of system uptime).
    mutating func down(_ key: DeckKey, finger: Finger, at time: Double) -> [InputEvent] {
        var out = up(finger, at: time, cancelled: true)
        let twice = fingers.values.contains { $0.key.id == key.id && !$0.gone }
        var press = Press(key: key, since: time)
        press.gone = twice
        defer { fingers[finger] = press }
        guard !twice else { return out }

        switch key.role {
        case .key:
            lastTap = nil
            typedAt = time
            out += holdModifiers { _ in true }
            // The key before this one keeps only the modifiers this one has too.
            let wanted = latched.subtracting(macFlagsHeld)
            out += letGoOfBorrowed { flag in !wanted.contains(flag) }
            for modifier in wanted.keys where !macFlags.contains(modifier.flag) {
                borrowed.append(modifier.usage)
                out.append(modifierDown(modifier.usage))
            }
            if !borrowed.isEmpty { borrower = finger }

            let usage = fnActive ? key.fnUsage ?? key.usage : key.usage
            press.sent = usage
            macKeys.append(usage)
            out.append(.key(hidUsage: usage, down: true, modifiers: carried(usage)))

            for (other, var held) in fingers where held.key.isModifier && !held.gone {
                held.used = true
                fingers[other] = held
            }
            latched = ModifierLock.spent(locked: locked)
            fnLatched = fnLocked
        case .capsLock:
            capsLock.toggle()
        case .shift, .control, .option, .command, .fn, .systemKeyboard, .fullKeyboard:
            break
        }
        return out
    }

    /// The finger left its key: lifted, or `cancelled` (slid off, or taken by the system).
    mutating func up(_ finger: Finger, at time: Double, cancelled: Bool = false) -> [InputEvent] {
        guard let press = fingers.removeValue(forKey: finger), !press.gone else { return [] }
        var out: [InputEvent] = []
        if press.key.isModifier {
            if let usage = press.sent { out.append(modifierUp(usage)) }
            if !press.used, !cancelled, time - press.since < Self.holdDelay { tap(press.key.role, at: time) }
        } else if let usage = press.sent {
            macKeys.removeAll { $0 == usage }
            out.append(.key(hidUsage: usage, down: false, modifiers: macFlags.rawValue))
            if borrower == finger { out += letGoOfBorrowed { _ in true } }
        }
        return out
    }

    /// The finger slid off its key: the key comes up, and the finger does nothing more until it lifts.
    mutating func slidOff(_ finger: Finger, at time: Double) -> [InputEvent] {
        guard let press = fingers[finger], !press.gone else { return [] }
        let out = up(finger, at: time, cancelled: true)
        var gone = press
        gone.gone = true
        gone.sent = nil
        fingers[finger] = gone
        return out
    }

    /// When `elapsed` next has something to do: the first modifier under a finger that is not down on the Mac yet.
    var nextHold: Double? {
        fingers.values.filter { $0.flag != nil && $0.sent == nil && !$0.gone && !$0.used }.map { $0.since + Self.holdDelay }.min()
    }

    /// The modifiers held `holdDelay` by `time` go down on the Mac.
    mutating func elapsed(at time: Double) -> [InputEvent] {
        holdModifiers { $0.since + Self.holdDelay <= time }
    }

    /// Everything up, and nothing latched: caps lock alone stays, as on a keyboard, and its light says so.
    mutating func releaseAll() -> [InputEvent] {
        var out: [InputEvent] = []
        while let usage = macKeys.popLast() { out.append(.key(hidUsage: usage, down: false, modifiers: macFlags.rawValue)) }
        while let usage = macModifiers.last { out.append(modifierUp(usage)) }
        borrowed = []
        borrower = nil
        for finger in fingers.keys { fingers[finger]?.gone = true; fingers[finger]?.sent = nil }
        (latched, locked, fnLatched, fnLocked, lastTap) = ([], [], false, false, nil)
        return out
    }

    /// A whole press with no finger on the key (VoiceOver, Switch Control, Voice Control).
    mutating func press(_ key: DeckKey, at time: Double) -> [InputEvent] {
        let finger: Finger = "assistive"
        return down(key, finger: finger, at: time) + up(finger, at: time)
    }

    // MARK: Shared with the rest of the screen

    /// The latch changed elsewhere: a click on the trackpad or the picture spent it.
    mutating func adopt(latched: KeyModifiers, locked: KeyModifiers) {
        self.latched = latched
        self.locked = locked.intersection(latched)
    }

    /// A key event of the trackpad's (it presses the latched modifiers around a click) as it goes out while modifiers are
    /// held on the deck: with those too, or the Mac would take them for let go. Nothing for the key of a modifier the deck
    /// holds already, whose release here would let go of the finger's. Everything else as it is.
    ///
    /// Before anything that presses, scrolls or pinches, a modifier under a finger goes down first, however short a time it
    /// has been held: a quick ⌘-click is one, and lifting that ⌘ latches nothing.
    mutating func carry(_ event: InputEvent) -> [InputEvent] {
        var out = Self.starts(event) ? holdModifiers { _ in true } : []
        guard case .key(let usage, let down, let modifiers) = event else { return out + [event] }
        if !macModifiers.contains(usage) {
            out.append(.key(hidUsage: usage, down: down, modifiers: modifiers | macFlags.rawValue))
        }
        return out
    }

    private static func starts(_ event: InputEvent) -> Bool {
        switch event {
        case .pointer(let action, _, _): return action == .leftDown || action == .rightDown
        case .scroll: return true
        case .scrollGesture(let phase, _, _): return phase == .began
        case .key(_, let down, _): return down
        case .magnify(let phase, _, _, _), .rotate(let phase, _, _, _): return phase == .began
        case .text: return false
        }
    }

    /// Whether a touch on the trackpad that began at `began` is the side of a hand that types: a key went down just before
    /// it, or since. Such a touch still moves the pointer; it clicks and drags nothing.
    func brushes(touchBegan began: Double) -> Bool { typedAt.map { $0 >= began - Self.typingPause } ?? false }

    // MARK: Parts

    private var macFlagsHeld: KeyModifiers {
        macModifiers.filter { !borrowed.contains($0) }.reduce(into: []) { if let f = KeyModifiers.flag(forKey: $1) { $0.formUnion(f) } }
    }

    /// The modifiers under a finger and not yet down on the Mac that `ready` picks go down, the first touched first.
    private mutating func holdModifiers(_ ready: (Press) -> Bool) -> [InputEvent] {
        let waiting = fingers.filter { $0.value.flag != nil && $0.value.sent == nil && !$0.value.gone && !$0.value.used && ready($0.value) }
            .sorted { ($0.value.since, $0.value.key.usage) < ($1.value.since, $1.value.key.usage) }
        var out: [InputEvent] = []
        for (finger, press) in waiting {
            fingers[finger]?.sent = press.key.usage
            fingers[finger]?.used = true
            if borrowed.contains(press.key.usage) {
                borrowed.removeAll { $0 == press.key.usage }      // down already, for a latch: the finger has it now
            } else {
                out.append(modifierDown(press.key.usage))
            }
        }
        return out
    }

    private mutating func letGoOfBorrowed(_ which: (KeyModifiers) -> Bool) -> [InputEvent] {
        var out: [InputEvent] = []
        for usage in borrowed.reversed() where which(KeyModifiers.flag(forKey: usage) ?? []) {
            borrowed.removeAll { $0 == usage }
            out.append(modifierUp(usage))
        }
        if borrowed.isEmpty { borrower = nil }
        return out
    }

    private mutating func modifierDown(_ usage: UInt16) -> InputEvent {
        macModifiers.append(usage)
        return .key(hidUsage: usage, down: true, modifiers: macFlags.rawValue)
    }

    private mutating func modifierUp(_ usage: UInt16) -> InputEvent {
        macModifiers.removeAll { $0 == usage }
        return .key(hidUsage: usage, down: false, modifiers: macFlags.rawValue)
    }

    /// What a key's down carries: the modifiers down on the Mac, and with caps lock on its flag and, for a letter that is
    /// no shortcut, shift (ForwardedKeys.carried, a hardware keyboard's rule).
    private func carried(_ usage: UInt16) -> UInt64 {
        ForwardedKeys.carried(usage, modifiers: macFlags.union(capsLock ? .capsLock : []).rawValue)
    }

    private mutating func tap(_ role: DeckKey.Role, at time: Double) {
        let again = lastTap.map { $0.role == role && time - $0.at <= Self.doubleTap } ?? false
        lastTap = again ? nil : (role, time)
        if role == .fn {
            if fnLatched, again, !fnLocked { fnLocked = true } else { fnLatched.toggle(); fnLocked = false }
            return
        }
        let flag: KeyModifiers
        switch role {
        case .shift: flag = .shift
        case .control: flag = .control
        case .option: flag = .option
        default: flag = .command
        }
        if again, latched.contains(flag), !locked.contains(flag) {
            (latched, locked) = ModifierLock.held(flag, latched: latched, locked: locked)
        } else {
            (latched, locked) = ModifierLock.tapped(flag, latched: latched, locked: locked)
        }
    }
}
