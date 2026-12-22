import CoreGraphics

/// Settings over the stream: where the pane goes on the stream screen, around the iPhone Duo's fold, and what each way
/// of closing it brings.
///
/// Half folded, the Duo is a laptop or a book, and Settings takes one side of it, so the picture stays in view on the
/// other and a change of Quality shows at once: the page below the fold in the laptop pose, where the keys and the
/// trackpad are, and the page after it in the book pose, where the Settings button is. Everywhere else (the Duo open
/// flat or closed, an iPhone, an iPad) it covers the whole stream screen. Its rows are one column on every screen, in
/// one scroll view, and beside or under them go the jumps to its sections: a list where the pane is wide and there is
/// room for it, a bar at the foot where it is narrow. Nothing lies on the fold.
///
/// Pure (CoreGraphics, and DuoPosture's FoldInfo), so Tests/checks/settings-pane compiles it with
/// DuoPosture.swift and checks it at every size, both ways round and around every fold.
enum SettingsPane {
    // MARK: - Where the pane goes

    /// From the pane's sides to what is in it.
    static let margin: CGFloat = 16
    /// Settings keeps to a book page only where it gives a column of at least this (the Duo's pages give 423.5 pt).
    static let minColumn: CGFloat = 300
    /// No column wider than this, so a row's words and its value stay near each other on an iPad.
    static let maxColumn: CGFloat = 600
    /// The laptop pose's pages: each at least this tall (the lower one above the home indicator), or the
    /// fold is not kept to (no device has such a fold: the Duo's pages are 455.5 and 421.5 pt).
    static let minPage: CGFloat = 200

    /// The list of sections beside the rows: its width, and the wider one where the pane is wide.
    static let list: CGFloat = 168
    static let wideList: CGFloat = 208
    /// Between the list, the rows and Done.
    static let gap: CGFloat = 20
    /// Done's side: a round button, and the least height of anything to touch.
    static let done: CGFloat = 44
    /// A pane at least this wide has the list however tall it is.
    static let wide: CGFloat = 800
    /// A pane less tall than this has the list as soon as it fits: a title and a bar would take a quarter of it.
    static let short: CGFloat = 500
    /// The least room under the bar where the screen has no home indicator.
    static let footGap: CGFloat = 12

    struct Layout: Equatable {
        enum Place: String, Equatable {
            /// The whole stream screen.
            case whole = "the whole screen"
            /// The laptop pose: the page below the fold; the picture stays above it.
            case lowerPage = "the page below the fold"
            /// The book pose: the trailing page; the picture stays on the leading one.
            case trailingPage = "the page after the fold"
        }

        /// Where the jumps to the sections are.
        enum Jumps: String, Equatable {
            /// A list beside the rows, the pane's title over it.
            case list = "a list beside them"
            /// A bar at the pane's foot, over the rows as they scroll under it.
            case bar = "a bar under them"
        }

        let size: CGSize
        let place: Place
        let jumps: Jumps
        /// What the pane covers, in the leading-edge space (x from the screen's leading edge: its left in English,
        /// its right in Arabic or Hebrew). Its scroll view and its ground reach through the safe area beside the
        /// stream screen (an iPhone on its side, by its sensor housing; the Duo's cover, by its camera), so x may be
        /// less than 0 and the far edge past the width. A drag anywhere on it scrolls the rows, beside them too, but for
        /// one on the list, which scrolls itself where it is taller than the pane.
        let pane: CGRect
        /// The part of `pane` in the stream screen, where its title, its rows and its controls go.
        let page: CGRect
        /// The rows' column in that space: x and width; y and height are the page's.
        let column: CGRect
        /// The list's, where there is one; nil with the bar, which has the column's width.
        let list: CGRect?
        /// The fold's band in that space, when the pane keeps off it; nil otherwise.
        let band: CGRect?
        /// What the pane's content keeps clear of at the screen's bottom edge (the home indicator).
        let bottom: CGFloat
        let rightToLeft: Bool

        /// `size`: the stream screen, less its top and side safe areas, down to its bottom edge. `bottomInset`: the
        /// safe area's at the bottom edge. `leadingInset`, `trailingInset`: the safe area's beside the stream screen at
        /// its leading and trailing edges, into which the pane reaches. `fold`: the Duo's fold across the screen
        /// (StreamScreen's `\.duoFold`), in the screen's own space, left to right.
        init(size: CGSize, bottomInset: CGFloat, leadingInset: CGFloat = 0, trailingInset: CGFloat = 0, fold: FoldInfo,
             rightToLeft: Bool = false) {
            let W = max(0, size.width), H = max(0, size.height)
            let m = SettingsPane.margin
            let L = max(0, leadingInset), T = max(0, trailingInset)
            self.size = size
            self.bottom = max(0, bottomInset)
            self.rightToLeft = rightToLeft

            if let across = fold.horizontalBand, across.minY >= SettingsPane.minPage,
               H - across.maxY - max(0, bottomInset) >= SettingsPane.minPage {
                place = .lowerPage
                page = CGRect(x: 0, y: across.maxY, width: W, height: H - across.maxY)
                pane = CGRect(x: -L, y: across.maxY, width: W + L + T, height: H - across.maxY)
                band = Self.leading(across, width: W, rightToLeft: rightToLeft)
            } else if let b = fold.verticalBand.map({ Self.leading($0, width: W, rightToLeft: rightToLeft) }),
                      W - b.maxX - 2 * m >= SettingsPane.minColumn {
                place = .trailingPage
                page = CGRect(x: b.maxX, y: 0, width: W - b.maxX, height: H)
                pane = CGRect(x: b.maxX, y: 0, width: W - b.maxX + T, height: H)
                band = b
            } else {
                place = .whole
                page = CGRect(x: 0, y: 0, width: W, height: H)
                pane = CGRect(x: -L, y: 0, width: W + L + T, height: H)
                band = nil
            }

            // The list where it leaves the rows a column, on a pane that is wide, or short and wide enough.
            let room = max(0, page.width - 2 * m)
            let listWidth = page.width >= SettingsPane.wide ? SettingsPane.wideList : SettingsPane.list
            let beside = room - listWidth - SettingsPane.gap - SettingsPane.gap - SettingsPane.done
            if page.width >= SettingsPane.wide || page.height < SettingsPane.short, beside >= SettingsPane.minColumn {
                jumps = .list
                let width = min(SettingsPane.maxColumn, beside)
                // The list and the rows together in the middle of what is left of Done.
                let from = page.minX + m + (beside - width) / 2
                list = CGRect(x: from, y: page.minY, width: listWidth, height: page.height)
                column = CGRect(x: from + listWidth + SettingsPane.gap, y: page.minY, width: width, height: page.height)
            } else {
                jumps = .bar
                let width = min(SettingsPane.maxColumn, room)
                list = nil
                column = CGRect(x: page.minX + (page.width - width) / 2, y: page.minY, width: width, height: page.height)
            }
        }

        /// Done, round, in the space of `pane`: at the page's trailing corner beside the rows with a list, at the end
        /// of the rows' column, in the title's line, with the bar.
        var doneX: CGFloat { (list == nil ? column.maxX : page.maxX - SettingsPane.margin) - SettingsPane.done }

        /// The room under the bar and under the last row: the home indicator's, `footGap` at least.
        var foot: CGFloat { max(bottom, SettingsPane.footGap) }

        /// A screen rect (left to right) in the leading-edge space.
        private static func leading(_ r: CGRect, width: CGFloat, rightToLeft: Bool) -> CGRect {
            rightToLeft ? CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) : r
        }

        /// A rect of the leading-edge space in the screen's own, left to right (the checks' view of it).
        func onScreen(_ r: CGRect) -> CGRect { Self.leading(r, width: size.width, rightToLeft: rightToLeft) }

        /// The DEBUG console's line: "the page below the fold, 0–669 by 495.5–951, rows 365 pt wide at 204, a list
        /// beside them (669×951, 34 pt kept at the bottom)".
        var description: String {
            func n(_ v: CGFloat) -> String { abs(v - v.rounded()) < 0.01 ? "\(Int(v.rounded()))" : String(format: "%.1f", Double(v)) }
            let kept = bottom > 0 ? ", \(n(bottom)) pt kept at the bottom" : ""
            return "\(place.rawValue), \(n(pane.minX))–\(n(pane.maxX)) by \(n(pane.minY))–\(n(pane.maxY)), rows \(n(column.width)) pt wide at "
                + "\(n(column.minX)), \(jumps.rawValue) (\(n(size.width))×\(n(size.height))\(kept)\(rightToLeft ? ", right to left" : ""))"
        }
    }

    // MARK: - Its sections

    /// The sections, in their order, and the word and symbol each jump has.
    enum Section: String, CaseIterable, Identifiable {
        case mac, picture, sound, controls, tailscale, device, about

        var id: String { rawValue }

        /// The section's title over its rows; the jump's word, which must stay short.
        func title(device: String) -> String {
            switch self {
            case .mac: return "This Mac"
            case .picture: return "Picture"
            case .sound: return "Sound"
            case .controls: return "Controls"
            case .tailscale: return "Tailscale"
            case .device: return "This \(device)"
            case .about: return "About"
            }
        }
        func jump(device: String) -> String {
            switch self {
            case .mac: return "Mac"
            case .device: return device
            default: return title(device: device)
            }
        }

        /// The sections this build has: Tailscale's only with its library in the app.
        static func shown(tailscale: Bool) -> [Section] { allCases.filter { $0 != .tailscale || tailscale } }

        /// The section in view: the last whose title has reached the top of the rows (`passed`), the first before any
        /// has; at the end of rows that scroll, the last one, since a short last section never reaches the top.
        static func current(passed: Set<Section>, atEnd: Bool, of shown: [Section]) -> Section {
            if atEnd, let last = shown.last { return last }
            return shown.last { passed.contains($0) } ?? shown.first ?? .mac
        }
    }

    // MARK: - Closing

    /// The pane's motion: up from the bottom edge as it opens, down as it closes; a fade under Reduce Motion.
    static let openSeconds: Double = 0.35
    static let closeSeconds: Double = 0.25

    /// The ways the pane closes, by what comes after it (StreamScreen's `closeSettings`).
    enum Close: String, CaseIterable {
        /// Done, Esc, ⌘. or VoiceOver's escape gesture: the person is done with it.
        case done
        /// DEBUG `-SillSettingsCloseAt`: Done's stand-in.
        case harness
        /// The pairing overlay or the tour covers the stream next (Pair This iPad…, an outside sill://pair link,
        /// a tour's start).
        case overlay
        /// Take the Tour: the tour of the layout on screen runs next.
        case tour
        /// Full Screen: the controls hide next.
        case fullScreen
        /// A bar's control decides about the keyboard itself: the Menus pull-down opening, Apps, Keyboard, the Aa
        /// ruler, a thumbnail's lights (all under the pane while it shows; their own paths and the harness's
        /// keyboard toggle).
        case bar

        /// The stream screen is what shows next, as it was: the keyboard the pane took down comes back, and
        /// VoiceOver reads the screen afresh. Not where something else takes the screen or the keyboard (the
        /// overlay and the tour keep it down and put it back at their end, full screen brings it back with the
        /// controls, a bar's control does what it does).
        var backToStream: Bool { self == .done || self == .harness }

        /// What comes next waits for the pane's motion, so it never runs under the closing pane: the tour's
        /// card and full screen's hide. The pairing overlay comes over it at once, as it did over the panel.
        var waitsForClose: Bool { self == .tour || self == .fullScreen }
    }
}
