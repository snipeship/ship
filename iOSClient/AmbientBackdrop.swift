import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// What the stream's glass controls sit on: a still, soft picture of the streamed window, deep under water. Glass over
/// plain black is only grey; this gives it colour to bend, and never the live video, which would make the system
/// redraw every piece of glass with every frame.
///
/// The picture is made once per window (and again at most every `refresh` seconds as its thumbnail changes) by shrinking
/// the thumbnail to 48 pixels and blurring that, off the main thread, then cross-faded. With no thumbnail (the Desktop,
/// a locked Mac, the first moments) it is the water alone.
struct AmbientBackdrop: View {
    /// The streamed window's thumbnail, and which window it is of.
    let image: UIImage?
    let source: AnyHashable

    static let refresh: TimeInterval = 20

    /// The last picture made, for the next backdrop to start with: full screen's swipe in draws the controls on a
    /// backdrop of their own, which must be the one they land on, not water that turns into it.
    @MainActor private static var last: (picture: UIImage, source: AnyHashable)?

    @State private var shown: UIImage?
    @State private var shownFor: AnyHashable?
    @State private var madeAt = Date.distantPast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.deep
            if let shown, !reduceTransparency {
                // Its own size never counts: a tall backdrop must not push its screen wider.
                Color.clear.overlay { Image(uiImage: shown).resizable().scaledToFill() }.clipped()
                    .transition(.opacity)
                    .id(ObjectIdentifier(shown))
            }
            LinearGradient(colors: [Palette.veilTop.opacity(0.74), Palette.veilLow.opacity(0.86)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if shown == nil, let last = Self.last, last.source == source { (shown, shownFor) = (last.picture, source) }
        }
        .task(id: Key(source: source, image: image.map(ObjectIdentifier.init))) { await follow() }
    }

    private struct Key: Hashable { let source: AnyHashable; let image: ObjectIdentifier? }

    private func follow() async {
        guard let image else {
            if shownFor != source {
                withAnimation(fade) { shown = nil; shownFor = source }
                Self.last = nil
            }
            return
        }
        // The same window's newer thumbnail waits its turn; another window's comes at once.
        if shownFor == source, shown != nil {
            let wait = madeAt.addingTimeInterval(Self.refresh).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
        }
        let made = await Task.detached(priority: .utility) { Self.soften(image) }.value
        guard !Task.isCancelled, let made else { return }
        withAnimation(fade) { shown = made; shownFor = source }
        Self.last = (made, source)
        madeAt = Date()
    }

    private var fade: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.6) }

    /// The thumbnail at 48 pixels, blurred past recognising, more saturated and darker. Enlarged it is smooth by itself.
    nonisolated static func soften(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return nil }
        let small = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 48 / CGFloat(cg.width), y: 48 / CGFloat(cg.width)))
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = small.clampedToExtent()
        blur.radius = 5
        let color = CIFilter.colorControls()
        color.inputImage = blur.outputImage
        color.saturation = 1.8
        // Most windows are white pages: a stop and a half down, or the water over them turns grey.
        let dim = CIFilter.exposureAdjust()
        dim.inputImage = color.outputImage
        dim.ev = -1.5
        guard let out = dim.outputImage?.cropped(to: small.extent),
              let made = CIContext(options: [.cacheIntermediates: false]).createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: made)
    }
}

/// The stream screen's backdrop: the streamed window's thumbnail, softened. The Desktop has no thumbnail of its own, so
/// it takes the first window's on it; a locked Mac, which shows nothing of itself, is water alone.
struct StreamBackdrop: View {
    @ObservedObject var client: StreamClient

    var body: some View {
        let seen = look
        AmbientBackdrop(image: seen.image, source: seen.source)
    }

    private var look: (image: UIImage?, source: AnyHashable) {
        if client.lockWhy != nil, !client.lockView { return (nil, "locked") }
        if !Look.shared.takesWindowColour { return (nil, "water") }
        if case .window(let id) = client.active { return (client.thumbnails[id], id) }
        return (client.windows.first.flatMap { client.thumbnails[$0.id] }, "desktop")
    }
}
