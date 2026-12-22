import SwiftUI

/// The first second of a cold launch: the porthole. It rises out of the dark the launch screen shows (Palette.launch), its
/// horizon tips and finds its level, the sea in it comes up to the time of day, and then it opens: the pane grows past
/// the screen's edges, and what is in it is the home screen's own sea, the same drawing at the same place, so there is no
/// cut. When a Mac is already on screen by then, the pane opens onto that instead.
///
/// It is only ever a cover. The home screen and the connection run beneath it from the first frame and know nothing of
/// it; a tap ends it, and once it opens it takes no touches. Under Reduce Motion it is a short fade.
///
/// Everything that moves is a transform, an opacity or one circle's radius over pictures drawn once: no blur, no mask
/// and no glass, whose first use would cost a hitch in the very frames people look at.
struct LaunchSplash: View {
    let layout: HomeLayout
    /// A Mac's picture is what lies beneath.
    let ontoStream: Bool
    let done: () -> Void

    /// Seconds: the porthole opens, the cover goes, and all of it is over.
    static let opensAt = 0.5, opening = 0.48, fadesAt = 0.93, fade = 0.2
    static var length: Double { fadesAt + fade }

    @State private var risen = false
    @State private var level = false
    @State private var open = false
    @State private var gone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let port = layout.porthole
        let full = layout.full
        let r = port.diameter / 2
        // Past the farthest corner, the rim's width included.
        let cover = hypot(max(port.center.x, full.width - port.center.x), max(port.center.y, full.height - port.center.y)) + r * 0.2
        let radius = open ? cover : risen ? r : r * 0.55
        let anchor = UnitPoint(x: port.center.x / max(1, full.width), y: port.center.y / max(1, full.height))
        ZStack(alignment: .topLeading) {
            if reduceMotion {
                Palette.launch
            } else {
                // Dark until the sea is up, and gone at the end only where a Mac's picture is what the pane opens onto.
                Palette.launch.opacity(open && ontoStream ? 0 : 1)
                // The home screen's own sea, with enough of it past the edges for the tilt.
                SeaScene(horizon: layout.horizon, sun: layout.sun, bleed: max(full.width, full.height) * 0.22)
                    .frame(width: full.width, height: full.height)
                    .scaleEffect(open ? 1 : 0.7, anchor: anchor)
                    .rotationEffect(.degrees(level ? 0 : -15), anchor: anchor)
                    .offset(y: level ? 0 : r * 0.35)
                    .opacity(open && ontoStream ? 0 : risen ? 1 : 0)
                // The dark around the pane. It hides the sea's own edges while that is tilted and small.
                Porthole.Around(center: port.center, radius: radius).fill(Palette.launch, style: FillStyle(eoFill: true))
                PortholeRim(diameter: port.diameter)
                    .frame(width: port.diameter, height: port.diameter)
                    .scaleEffect(radius / r)
                    .opacity(open ? 0 : risen ? 1 : 0)
                    .position(port.center)
            }
        }
        .frame(width: full.width, height: full.height)
        .clipped()
        .opacity(gone ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { finish(after: 0.16) }
        .allowsHitTesting(!open && !gone)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        if reduceMotion {
            try? await Task.sleep(for: .seconds(0.15))
            finish(after: 0.35)
            return
        }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { risen = true }
        withAnimation(.spring(response: 0.46, dampingFraction: 0.5)) { level = true }
        try? await Task.sleep(for: .seconds(Self.opensAt))
        guard !Task.isCancelled, !gone else { return }
        withAnimation(.timingCurve(0.5, 0, 0.12, 1, duration: Self.opening)) { open = true }
        try? await Task.sleep(for: .seconds(Self.fadesAt - Self.opensAt))
        finish(after: Self.fade)
    }

    private func finish(after seconds: Double) {
        guard !gone else { return }
        withAnimation(.easeOut(duration: seconds)) { gone = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.02, execute: done)
    }
}

extension Porthole {
    /// Everything but a round opening.
    struct Around: Shape {
        let center: CGPoint
        var radius: CGFloat
        var animatableData: CGFloat {
            get { radius }
            set { radius = newValue }
        }
        func path(in rect: CGRect) -> Path {
            var p = Path(rect)
            p.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            return p
        }
    }
}

/// The splash over the app's first window, once per launch: never on a return from the background, and never in a second
/// window. The harness shows it only with `-SillSplash 1`, so every other photo is of the screen itself.
struct LaunchSplashCover: ViewModifier {
    let ontoStream: Bool
    private static var played = false
    @State private var showing = LaunchSplashCover.starts()
    @Environment(\.duoEnvironment) private var duoEnvironment

    private static func starts() -> Bool {
        guard !played else { return false }
        #if DEBUG
        let d = UserDefaults.standard
        if d.object(forKey: "SillSplash") != nil ? !d.bool(forKey: "SillSplash") : d.string(forKey: "SillLayout") != nil { return false }
        #endif
        return true
    }

    func body(content: Content) -> some View {
        content.overlay {
            if showing {
                GeometryReader { geo in
                    let layout = HomeLayout(geo, duoEnvironment)
                    LaunchSplash(layout: layout, ontoStream: ontoStream) { showing = false }
                        .offset(x: -layout.insets.leading, y: -layout.insets.top)
                        .onAppear { Self.played = true }
                }
                .ignoresSafeArea(.keyboard)
            }
        }
    }
}
