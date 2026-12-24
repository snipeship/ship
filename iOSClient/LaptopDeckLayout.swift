import CoreGraphics
import Foundation

// The laptop deck's keys and where everything on it sits: the lower half of the half-folded iPhone Duo, under the
// window bar, drawn as a MacBook's (LaptopDeck.swift paints it, LaptopDeckKeys.swift is what a finger on it sends).
//
// The keyboard is a MacBook's, unit for unit: every row is 14.5 keys wide with the stagger of the real one, so on
// the Duo's 669 pt a key's cell is 44.6 pt across. Two things differ, and both keep every key one touch away:
//   - there is no function row, which at this size would be a strip of 22 pt slivers taken from the trackpad. Esc
//     sits at the left of the number row, and F1 to F12 are the number row while fn is on;
//   - the key esc displaced, ` and ~, sits between the left shift and Z, where Apple's own international keyboards
//     have it, so ⌘` stays a thumb's reach.
// The arrows are the inverted T with half-height caps; their cells take the empty room around them.
//
// Every rect comes from `size` alone. A cap's edges fall on whole pixels and the gap between two caps is the same
// everywhere. The cells (where a touch counts) have no gaps at all: each reaches halfway to its neighbours and, at
// the outside, to the edge of the deck.
//
// Pure: Foundation and CoreGraphics only, checked with swiftc (Tests/checks/laptop-deck).

/// One key of the deck.
struct DeckKey: Hashable {
    enum Role: Hashable {
        /// Types: goes down on the Mac with the touch, up with the release.
        case key
        case shift, control, option, command
        /// This keyboard's own layer (F1 to F12, Home, End…); the Mac is never told of it.
        case fn
        case capsLock
        /// Calls the system keyboard, for other languages, emoji and dictation.
        case systemKeyboard
        /// Brings the whole keyboard back from the large trackpad.
        case fullKeyboard
    }

    /// What the cap says, as a MacBook's does.
    enum Legend: Hashable {
        case letter(String)
        /// The shifted character over the plain one.
        case pair(String, String)
        /// A word in the cap's lower corner, on the side of the keyboard the key is on.
        case word(String, trailing: Bool)
        /// A modifier's word with its symbol over it.
        case modifier(String, symbol: String, trailing: Bool)
        /// An SF Symbol.
        case symbol(String)
        case blank
    }

    let id: String
    /// The USB HID usage the Mac is sent (the key's place, not its character: the Mac's own layout says what it types);
    /// 0 for a key that sends none.
    let usage: UInt16
    let role: Role
    let legend: Legend
    /// For VoiceOver.
    let name: String
    /// With fn: another usage and what the cap then says.
    var fnUsage: UInt16? = nil
    var fnLegend: Legend? = nil
    var fnName: String? = nil

    var isModifier: Bool {
        switch role {
        case .shift, .control, .option, .command, .fn: return true
        default: return false
        }
    }
    /// The two keys that act on this device, when the finger lifts on them.
    var isButton: Bool { role == .systemKeyboard || role == .fullKeyboard }
}

struct LaptopDeckLayout: Equatable {
    enum Mode: String { case keyboard, largeTrackpad }

    struct Cap: Equatable {
        let key: DeckKey
        /// What is drawn.
        let rect: CGRect
        /// Where a touch counts.
        let cell: CGRect
    }

    // MARK: Numbers

    /// The window bar's side margin (PortraitMetrics.regular.padSide): the outer caps line up with its buttons.
    static let side: CGFloat = 14
    static let gap: CGFloat = 5
    /// The dark well the caps stand in reaches this far past them.
    static let wellPad: CGFloat = 5
    static let capRadius: CGFloat = 8
    /// Concentric with the caps in it.
    static var wellRadius: CGFloat { capRadius + wellPad }
    static let units: CGFloat = 14.5
    /// Under the trackpad: clear of the home indicator, as the front lip of a MacBook.
    static let bottom: CGFloat = 21
    /// Between the well and the trackpad.
    static let padGap: CGFloat = 11
    /// The bottom row is a little taller, as a MacBook's was for years: the space bar is the thumbs', and the up and
    /// down arrows share the height. The large trackpad's one row is as tall.
    static let bottomRowExtra: CGFloat = 5
    /// The trackpad under the keyboard is this many keys wide, a MacBook's from about the left command to the right.
    static let padUnits: CGFloat = 8
    static let buttonSize: CGFloat = 44
    static let buttonGap: CGFloat = 8

    let size: CGSize
    let mode: Mode
    /// Pixels in a point.
    let scale: CGFloat
    /// From one row's top to the next.
    let rowPitch: CGFloat
    let caps: [Cap]
    /// The dark well behind the caps.
    let well: CGRect
    /// The room touches belong to the keys in: the deck's full width, from its top to just under the well.
    let keyArea: CGRect
    let trackpad: CGRect
    let trackpadRadius: CGFloat
    /// In the palm rests either side of the trackpad, while the keyboard shows; nil with the large trackpad, whose row
    /// of keys has both at its ends.
    let systemKeyboardButton: CGRect?
    let trackpadSizeButton: CGRect?
    /// Mute, beside the system keyboard's button: shown only while the Mac hears this device's microphone, so its place is
    /// kept clear and no other button moves when a call begins.
    let microphoneButton: CGRect?
    /// The camera's, on the other side of it, by the same rule.
    let cameraButton: CGRect?

    /// `rowPitch`: nil for the deck's own choice from its height. The harness draws others beside it.
    init(size: CGSize, mode: Mode, scale: CGFloat = 3, rowPitch chosen: CGFloat? = nil) {
        self.size = size
        self.mode = mode
        self.scale = scale
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }

        let pitch = snap(chosen ?? Self.rowPitch(height: size.height))
        rowPitch = pitch
        let unit = max(1, (size.width - 2 * Self.side + Self.gap) / Self.units)
        let rows = mode == .keyboard ? Self.keyboardRows : Self.trackpadRows
        let top = Self.wellPad
        let rowTop = { (row: Int) in top + CGFloat(row) * pitch }
        let last = rows.count - 1
        let lastHeight = pitch - Self.gap + Self.bottomRowExtra
        let capsBottom = rowTop(last) + lastHeight
        let area = CGRect(x: 0, y: 0, width: size.width, height: capsBottom + Self.wellPad + Self.padGap / 2)

        var caps: [Cap] = []
        for (index, row) in rows.enumerated() {
            let y = rowTop(index)
            let height = index == last ? lastHeight : pitch - Self.gap
            let cellTop = index == 0 ? 0 : y - Self.gap / 2
            let cellBottom = index == last ? area.maxY : y + height + Self.gap / 2
            var at: CGFloat = 0
            for slot in row {
                let left = snap(Self.side + at * unit)
                let right = snap(Self.side + (at + slot.width) * unit) - Self.gap
                let cellLeft = at == 0 ? 0 : left - Self.gap / 2
                at += slot.width
                let cellRight = at >= Self.units - 0.001 ? size.width : right + Self.gap / 2
                let rect = CGRect(x: left, y: y, width: right - left, height: height)
                let cell = CGRect(x: cellLeft, y: cellTop, width: cellRight - cellLeft, height: cellBottom - cellTop)
                switch slot.keys.count {
                case 2:
                    // Up over down: two half-height caps with a hairline between them. The up arrow's cell reaches a
                    // little into the shift above it, the down arrow's to the foot of the area, so each is a target
                    // near 27 pt tall under a cap of 18.
                    let half = snap((height - Self.arrowGap) / 2)
                    let middle = y + height / 2
                    let reach = index == 0 ? 0 : Self.upArrowReach
                    caps.append(Cap(key: slot.keys[0], rect: CGRect(x: left, y: y, width: rect.width, height: half),
                                    cell: CGRect(x: cell.minX, y: cellTop - reach, width: cell.width, height: middle - cellTop + reach)))
                    caps.append(Cap(key: slot.keys[1], rect: CGRect(x: left, y: y + height - half, width: rect.width, height: half),
                                    cell: CGRect(x: cell.minX, y: middle, width: cell.width, height: cellBottom - middle)))
                default:
                    // The left and right arrows: half-height caps at the row's foot, the whole cell theirs.
                    let half = snap((height - Self.arrowGap) / 2)
                    let drawn = slot.half ? CGRect(x: left, y: y + height - half, width: rect.width, height: half) : rect
                    caps.append(Cap(key: slot.keys[0], rect: drawn, cell: cell))
                }
            }
        }
        self.caps = caps
        well = CGRect(x: Self.side - Self.wellPad, y: 0, width: size.width - 2 * (Self.side - Self.wellPad), height: capsBottom + Self.wellPad)
        keyArea = area

        let padTop = well.maxY + Self.padGap
        let padHeight = max(0, snap(size.height - Self.bottom - padTop))
        if mode == .keyboard {
            // Never so wide that the three buttons of a palm rest come nearer to it than 4 pt: on the Duo that takes nothing.
            let rest = Self.side + 3 * Self.buttonSize + 13
            let width = snap(min(Self.padUnits * unit - Self.gap, size.width - 2 * rest))
            let pad = CGRect(x: snap((size.width - width) / 2), y: padTop, width: width, height: padHeight)
            trackpad = pad
            trackpadRadius = Self.wellRadius
            // Centred in the palm rests, both ways: out of the way of a thumb on its way to the trackpad.
            let s = Self.buttonSize
            let y = snap(pad.midY - s / 2)
            systemKeyboardButton = CGRect(x: snap((Self.side + pad.minX) / 2 - s / 2), y: y, width: s, height: s)
            trackpadSizeButton = CGRect(x: snap((size.width - Self.side + pad.maxX) / 2 - s / 2), y: y, width: s, height: s)
            // Closer together on the narrowest decks, so that the camera's stays clear of the trackpad.
            let gap = max(0, min(Self.buttonGap, (pad.minX - Self.side) / 2 - s * 1.5 - 4.5))
            microphoneButton = CGRect(x: snap((Self.side + pad.minX) / 2 - s / 2 - gap - s), y: y, width: s, height: s)
            cameraButton = CGRect(x: snap((Self.side + pad.minX) / 2 + s / 2 + gap), y: y, width: s, height: s)
        } else {
            trackpad = CGRect(x: well.minX, y: padTop, width: well.width, height: padHeight)
            trackpadRadius = Self.wellRadius + 9
            systemKeyboardButton = nil
            trackpadSizeButton = nil
            microphoneButton = nil
            cameraButton = nil
        }
    }

    /// Between the up and the down arrow: a hairline, as on the real ones.
    static let arrowGap: CGFloat = 2
    /// How far the up arrow's cell reaches into the shift key above it.
    static let upArrowReach: CGFloat = 4

    /// A row's pitch for a deck of `height`: 43 pt at the Duo's 380, never under 38 or over 46. The keys take the larger
    /// share, since the trackpad has a size of its own a tap away; what is left over 320 pt goes to both.
    static func rowPitch(height: CGFloat) -> CGFloat {
        min(46, max(38, 38 + (height - 320) / 12))
    }

    /// What the pad's vertical strokes are measured against (`TrackpadSurface.verticalSpan`): the pad's width at 16:10, so
    /// the pointer moves as far down as across for the same stroke, however flat the pad is.
    var trackpadSpan: CGFloat { trackpad.width / 1.6 }

    // MARK: Touches

    /// The key a touch at `point` lands on: the one whose cell it is in, so there is no dead spot between two caps. The
    /// arrows come before the shift key the up arrow's cell reaches into. Nil outside `keyArea`.
    func key(at point: CGPoint) -> Cap? {
        guard keyArea.contains(point) else { return nil }
        return caps.last { $0.cell.contains(point) }
    }

    /// How far a finger may roll out of its key's cell and still hold it: enough for a fingertip that rolls as it presses.
    static let slack: CGFloat = 12

    /// Whether a finger that pressed `cap` still holds it at `point`. Past it the key comes up (so it stops repeating) and
    /// the finger presses nothing else until it lifts.
    func holds(_ cap: Cap, at point: CGPoint) -> Bool {
        cap.cell.insetBy(dx: -Self.slack, dy: -Self.slack).contains(point)
    }

    // MARK: The keys

    struct Slot { let width: CGFloat; let keys: [DeckKey]; var half = false }

    private static func slot(_ width: CGFloat, _ key: DeckKey) -> Slot { Slot(width: width, keys: [key]) }

    private static func letters(_ row: String) -> [Slot] {
        row.map { c in
            slot(1, DeckKey(id: String(c), usage: UInt16(c.asciiValue! - 65) + 0x04, role: .key, legend: .letter(String(c)), name: String(c)))
        }
    }

    private static func pair(_ shifted: String, _ plain: String, _ usage: UInt16, _ name: String,
                             fn: (UInt16, String)? = nil) -> DeckKey {
        DeckKey(id: plain, usage: usage, role: .key, legend: .pair(shifted, plain), name: name,
                fnUsage: fn?.0, fnLegend: fn.map { .letter($0.1) }, fnName: fn?.1)
    }

    static let escape = DeckKey(id: "esc", usage: 0x29, role: .key, legend: .word("esc", trailing: false), name: "Escape")
    static let tab = DeckKey(id: "tab", usage: 0x2B, role: .key, legend: .word("tab", trailing: false), name: "Tab")
    static let space = DeckKey(id: "space", usage: 0x2C, role: .key, legend: .blank, name: "Space")
    static let delete = DeckKey(id: "delete", usage: 0x2A, role: .key, legend: .word("delete", trailing: true), name: "Delete",
                                fnUsage: 0x4C, fnLegend: .symbol("delete.right"), fnName: "Forward delete")
    static let returnKey = DeckKey(id: "return", usage: 0x28, role: .key, legend: .word("return", trailing: true), name: "Return")
    static let capsLock = DeckKey(id: "caps", usage: 0, role: .capsLock, legend: .word("caps lock", trailing: false), name: "Caps lock")
    static let leftShift = DeckKey(id: "lshift", usage: 0xE1, role: .shift, legend: .word("shift", trailing: false), name: "Shift")
    static let rightShift = DeckKey(id: "rshift", usage: 0xE5, role: .shift, legend: .word("shift", trailing: true), name: "Right shift")
    static let fn = DeckKey(id: "fn", usage: 0, role: .fn, legend: .word("fn", trailing: false), name: "Function")
    static let control = DeckKey(id: "ctrl", usage: 0xE0, role: .control, legend: .modifier("control", symbol: "control", trailing: false), name: "Control")
    static let leftOption = DeckKey(id: "lopt", usage: 0xE2, role: .option, legend: .modifier("option", symbol: "option", trailing: false), name: "Option")
    static let leftCommand = DeckKey(id: "lcmd", usage: 0xE3, role: .command, legend: .modifier("command", symbol: "command", trailing: false), name: "Command")
    static let rightCommand = DeckKey(id: "rcmd", usage: 0xE7, role: .command, legend: .modifier("command", symbol: "command", trailing: true), name: "Right command")
    static let rightOption = DeckKey(id: "ropt", usage: 0xE6, role: .option, legend: .modifier("option", symbol: "option", trailing: true), name: "Right option")
    static let left = DeckKey(id: "left", usage: 0x50, role: .key, legend: .symbol("arrowtriangle.left.fill"), name: "Left arrow",
                              fnUsage: 0x4A, fnLegend: .symbol("arrow.up.left"), fnName: "Home")
    static let right = DeckKey(id: "right", usage: 0x4F, role: .key, legend: .symbol("arrowtriangle.right.fill"), name: "Right arrow",
                               fnUsage: 0x4D, fnLegend: .symbol("arrow.down.right"), fnName: "End")
    static let up = DeckKey(id: "up", usage: 0x52, role: .key, legend: .symbol("arrowtriangle.up.fill"), name: "Up arrow",
                            fnUsage: 0x4B, fnLegend: .symbol("arrow.up.to.line"), fnName: "Page up")
    static let down = DeckKey(id: "down", usage: 0x51, role: .key, legend: .symbol("arrowtriangle.down.fill"), name: "Down arrow",
                              fnUsage: 0x4E, fnLegend: .symbol("arrow.down.to.line"), fnName: "Page down")
    static let systemKeyboard = DeckKey(id: "globe", usage: 0, role: .systemKeyboard, legend: .symbol("globe"), name: "System keyboard")
    static let fullKeyboard = DeckKey(id: "keyboard", usage: 0, role: .fullKeyboard, legend: .symbol("keyboard"), name: "Show the full keyboard")

    private static let arrows: [Slot] = [Slot(width: 1, keys: [left], half: true), Slot(width: 1, keys: [up, down]),
                                         Slot(width: 1, keys: [right], half: true)]

    static let keyboardRows: [[Slot]] = [
        [slot(1, escape)] + zip("!@#$%^&*()", "1234567890").enumerated().map { i, c in
            slot(1, pair(String(c.0), String(c.1), 0x1E + UInt16(i), String(c.1), fn: (0x3A + UInt16(i), "F\(i + 1)")))
        } + [slot(1, pair("_", "-", 0x2D, "Hyphen", fn: (0x44, "F11"))), slot(1, pair("+", "=", 0x2E, "Equals", fn: (0x45, "F12"))),
             slot(1.5, delete)],
        [slot(1.5, tab)] + letters("QWERTYUIOP") + [slot(1, pair("{", "[", 0x2F, "Left bracket")), slot(1, pair("}", "]", 0x30, "Right bracket")),
                                                    slot(1, pair("|", "\\", 0x31, "Backslash"))],
        [slot(1.75, capsLock)] + letters("ASDFGHJKL") + [slot(1, pair(":", ";", 0x33, "Semicolon")), slot(1, pair("\"", "'", 0x34, "Quote")),
                                                         slot(1.75, returnKey)],
        [slot(1.25, leftShift), slot(1, pair("~", "`", 0x35, "Grave accent"))] + letters("ZXCVBNM")
            + [slot(1, pair("<", ",", 0x36, "Comma")), slot(1, pair(">", ".", 0x37, "Period")), slot(1, pair("?", "/", 0x38, "Slash")),
               slot(2.25, rightShift)],
        [slot(1, fn), slot(1, control), slot(1, leftOption), slot(1.25, leftCommand), slot(5, space), slot(1.25, rightCommand),
         slot(1, rightOption)] + arrows,
    ]

    /// Over the large trackpad: what a hand on a trackpad wants beside it.
    static let trackpadRows: [[Slot]] = [
        [slot(1.25, systemKeyboard), slot(1, escape), slot(1.25, tab), slot(1.25, leftShift), slot(1, control), slot(1, leftOption),
         slot(1.25, leftCommand), slot(2.25, space)] + arrows + [slot(1.25, fullKeyboard)],
    ]
}
