import CoreGraphics
import Foundation

/// Where the screens before a Mac is on screen put things: home, the first run, Tailscale's screens and pairing.
///
/// Every one of them has two parts. The stage is what one looks at: the Mac's picture, the viewfinder, the open sea.
/// The deck is what one touches: names, buttons, lists. The iPhone Duo decides the arrangement, and every other screen
/// is one of its poses:
/// - `lid`: half-folded and upright, like a laptop. The stage is the upright half, the deck the half on the table.
/// - `pages`: held sideways. The stage is the leading page and the deck the trailing one, either side of the fold when
///   the Duo is half-folded (the book), side by side on any other wide screen.
/// - `column`: everything else (the cover, a phone, the Duo and an iPad upright). The two share one column.
///
/// Nothing is ever placed on the fold's band. Pure: Foundation and CoreGraphics (with DuoPosture's fold), held by
/// Tests/checks/home-screen. All rectangles are in the screen's safe area, as its GeometryReader measures it.
struct HomeLayout: Equatable {
    enum Shape: Equatable { case column, lid, pages }

    /// The screen's safe area, and what surrounds it: the sea runs under both.
    let size: CGSize
    let insets: Insets
    let shape: Shape
    let stage: CGRect
    let deck: CGRect

    struct Insets: Equatable {
        var top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0
    }

    /// Room between the fold's band and anything beside it.
    static let foldGap: CGFloat = 14
    /// The widest a column gets, on an iPad and the Duo open flat and upright.
    static let widestColumn: CGFloat = 560
    /// The title's row, and the round buttons in it.
    static let header: CGFloat = 48

    init(size: CGSize, insets: Insets = Insets(), fold: FoldInfo = .inferred) {
        self.size = size
        self.insets = insets
        let narrow = size.width < 600 || size.height < 520
        let margin: CGFloat = narrow ? 16 : 24
        // Off the home indicator where there is one, off the screen's edge where there is not.
        let foot: CGFloat = insets.bottom > 0 ? 4 : 16
        let head: CGFloat = insets.top > 0 ? 4 : 12
        if let crease = DuoPosture.crease(size, fold) {
            shape = .lid
            stage = CGRect(x: margin, y: head, width: size.width - 2 * margin, height: max(0, crease.top - head - Self.foldGap))
            let top = crease.bottom + Self.foldGap
            deck = CGRect(x: margin, y: top, width: size.width - 2 * margin, height: max(0, size.height - top - foot))
        } else if let band = fold.verticalBand {
            shape = .pages
            stage = CGRect(x: margin, y: head, width: max(0, band.minX - Self.foldGap - margin), height: size.height - head - foot)
            let left = band.maxX + Self.foldGap
            // The trailing page is the narrower one where the status bar's strip is beside it: a smaller margin there.
            deck = CGRect(x: left, y: head, width: max(0, size.width - left - (insets.trailing > 0 ? 8 : margin)), height: size.height - head - foot)
        } else if size.width > size.height, size.width >= 560 {
            shape = .pages
            let gap: CGFloat = narrow ? 18 : 28
            let room = size.width - 2 * margin - gap
            let controls = min(max(room * 0.4, 260), 400)
            stage = CGRect(x: margin, y: head, width: room - controls, height: size.height - head - foot)
            deck = CGRect(x: stage.maxX + gap, y: head, width: controls, height: size.height - head - foot)
        } else {
            shape = .column
            let width = min(size.width - 2 * margin, Self.widestColumn)
            stage = CGRect(x: ((size.width - width) / 2).rounded(), y: head, width: width, height: size.height - head - foot)
            deck = stage
        }
    }

    /// The whole screen, the sea's own size.
    var full: CGSize {
        CGSize(width: size.width + insets.leading + insets.trailing, height: size.height + insets.top + insets.bottom)
    }

    /// Where the horizon lies, as a part of the whole screen's height: on the upright half in the laptop pose, whose
    /// lower half is then all water; elsewhere a little above the middle, so words and buttons stand on dark water.
    var horizon: CGFloat {
        switch shape {
        // The Duo's cover and a small phone: higher, or the first run's words would start above it, on the bright sky.
        case .column: return full.height < 740 ? 0.36 : 0.44
        case .pages: return 0.42
        case .lid: return (insets.top + stage.minY + stage.height * 0.56) / max(1, full.height)
        }
    }

    /// Where the sun stands across the whole screen: over the stage, never on the fold.
    var sun: CGFloat {
        shape == .pages ? (insets.leading + stage.minX + stage.width * 0.66) / max(1, full.width) : 0.72
    }

    /// The splash's porthole, in the whole screen: on the horizon, in the middle of the stage, clear of the fold.
    var porthole: (center: CGPoint, diameter: CGFloat) {
        let center = CGPoint(x: insets.leading + stage.midX, y: full.height * horizon)
        let below = shape == .lid ? insets.top + stage.maxY - center.y : .infinity
        return (center, min(200, stage.width * 0.55, below * 2 * 0.86, full.height * 0.46))
    }

    /// The largest `aspect` (width over height) rectangle in `room`.
    static func fit(aspect: CGFloat, in room: CGSize) -> CGSize {
        guard aspect > 0, room.width > 0, room.height > 0 else { return .zero }
        return room.width / room.height > aspect ? CGSize(width: (room.height * aspect).rounded(.down), height: room.height)
                                                 : CGSize(width: room.width, height: (room.width / aspect).rounded(.down))
    }

    /// A panel over the deck (Settings, Add a Mac): in a column the whole width less a hand's breadth of sea, down past
    /// the home indicator; beside or below the fold, the deck itself.
    var sheet: CGRect {
        switch shape {
        case .column:
            let width = min(size.width - 16, Self.widestColumn + 32)
            return CGRect(x: ((size.width - width) / 2).rounded(), y: 4, width: width, height: size.height - 4 + sheetOverhang)
        case .lid, .pages:
            return CGRect(x: deck.minX - 8, y: shape == .lid ? deck.minY - 4 : 8, width: deck.width + (insets.trailing > 0 ? 8 : 16),
                          height: size.height + sheetOverhang - (shape == .lid ? deck.minY - 4 : 8))
        }
    }

    /// How far a panel reaches under the home indicator (and short of the edge without one).
    var sheetOverhang: CGFloat { insets.bottom - 8 }

    /// How many tiles stand side by side for the Macs after the first; 0 for compact rows, where a tile would be larger
    /// than the first Mac's own card or push everything else out of a short half.
    func tileColumns(accessibleText: Bool) -> Int {
        guard shape != .lid, !short, !accessibleText else { return 0 }
        let fit = ConnectionList.columns(forWidth: deck.width, accessibleText: false)
        return fit > 1 ? fit : 0
    }

    /// A form with a keyboard under it goes on the upright half in the laptop pose, whose keyboard is the lower one.
    var formOnStage: Bool { shape == .lid }
    /// That panel's room: the stage, and most of the gap to the fold.
    var formRect: CGRect { CGRect(x: stage.minX, y: 0, width: stage.width, height: stage.maxY + 8) }
    /// A screen too short for a picture over words.
    var short: Bool { size.height < 520 }
}
