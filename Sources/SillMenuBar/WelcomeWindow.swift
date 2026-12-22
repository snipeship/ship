import AppKit
import SwiftUI
import SillHostCore

/// "Welcome to Ship": the one window a new Mac opens by itself, once (WelcomeRule). What Ship does, its two permissions
/// with their live state, whether this Mac can be reached, and Pair Your iPhone. Closing it, in any way, is the end of
/// it; Settings › General opens it again. Shown from a main-actor hop at launch: it runs no modal loop.
@MainActor
final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: WelcomeView.width, height: 600),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = "Welcome to Ship"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        super.init(window: window)
        let host = NSHostingController(rootView: LiveWelcomeView(model: model, close: { [weak self] in self?.close() }))
        host.sizingOptions = [.preferredContentSize]
        window.contentViewController = host
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    func show() {
        guard let window else { return }
        if !window.isVisible {
            window.layoutIfNeeded()
            window.center()
        }
        model.welcomeVisible = true
        WindowPlacement.bringForward(window)
    }

    func windowWillClose(_ notification: Notification) {
        model.welcomeVisible = false
        model.settings.welcomeSeen = true
        // Closed on a missing permission: the menu says so from now on, and Settings does not open by itself for it.
        model.permissions.refresh()
        if !model.permissions.allGranted { model.settings.permissionsOnboardingDismissed = true }
    }
}

private struct LiveWelcomeView: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        let permissions = model.permissions
        WelcomeView(screenRecording: permissions.screenRecording, accessibility: permissions.accessibility,
                    askedScreenRecording: model.settings.askedScreenRecording, askedAccessibility: model.settings.askedAccessibility,
                    relaunch: permissions.relaunchSuggested && !permissions.screenRecording,
                    canRelaunch: permissions.canRelaunch, reach: model.presentation.reach, canPair: model.presentation.canPair,
                    paired: model.coordinator?.status.snapshot.remote?.paired.isEmpty == false,
                    actions: WelcomeView.Actions(allowScreenRecording: { permissions.requestScreenRecording() },
                                                 allowAccessibility: { permissions.requestAccessibility() },
                                                 relaunch: { permissions.relaunch() },
                                                 pair: { close(); model.pairDevice() },
                                                 close: close))
            // The permissions change behind Sill's back, in System Settings: read again once a second, only while
            // this window is on screen.
            .task(id: model.welcomeVisible) {
                while model.welcomeVisible, !Task.isCancelled {
                    permissions.refresh()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}

/// Values in, actions out, so the previews can draw every state.
struct WelcomeView: View {
    struct Actions {
        var allowScreenRecording: () -> Void = {}
        var allowAccessibility: () -> Void = {}
        var relaunch: () -> Void = {}
        var pair: () -> Void = {}
        var close: () -> Void = {}
    }

    static let width: CGFloat = 480

    let screenRecording: Bool
    let accessibility: Bool
    var askedScreenRecording = false
    var askedAccessibility = false
    /// Screen Recording was asked for and is not there yet: it may take a new launch.
    var relaunch = false
    var canRelaunch = true
    let reach: MacReach
    let canPair: Bool
    /// A device is paired already: there is nothing left to do here.
    let paired: Bool
    let actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            Harbor()
                .frame(height: 168)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Welcome to Ship")
                    .font(.system(.largeTitle, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Use this Mac from your iPhone, wherever you are.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 22)
            VStack(alignment: .leading, spacing: 18) {
                step("Screen Recording", relaunch ? PermissionWords.relaunch : PermissionWords.screenRecording, done: screenRecording) {
                    if relaunch {
                        Button(canRelaunch ? "Relaunch Ship" : "Quit Ship", action: actions.relaunch)
                    } else {
                        Button(askedScreenRecording ? "Open Settings…" : "Allow…", action: actions.allowScreenRecording)
                    }
                }
                step("Accessibility", PermissionWords.accessibility, done: accessibility) {
                    Button(askedAccessibility ? "Open Settings…" : "Allow…", action: actions.allowAccessibility)
                }
                ReachStep(reach: reach)
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            VStack(spacing: 10) {
                Button(action: paired ? actions.close : actions.pair) {
                    Text(paired ? "Done" : "Pair Your iPhone").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .disabled(!paired && !canPair)
                if !paired {
                    Button("Not Now", action: actions.close)
                        .buttonStyle(.link)
                        .foregroundStyle(.secondary)
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 36)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .frame(width: Self.width)
        .ignoresSafeArea()
    }

    /// One thing to set up: its state in front, its one button behind while there is something to do.
    private func step(_ title: String, _ why: String, done: Bool, @ViewBuilder button: () -> some View) -> some View {
        StepRow(title: title, words: why, state: done ? .good : .needsYou, button: done ? nil : AnyView(button()))
    }

    private struct ReachStep: View {
        let reach: MacReach
        var body: some View {
            StepRow(title: reach.title, words: reach.advice, state: reach.isReady ? .good : reach.isBroken ? .needsYou : .quiet, button: nil)
        }
    }

    private struct StepRow: View {
        let title: String
        let words: String
        let state: StateSymbol.Kind
        let button: AnyView?

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                StateSymbol(state).font(.title3).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(words).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let button { button }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

/// The sea at dusk, the same water the iPhone shows before a Mac is connected. A still picture: a window someone reads
/// once needs no motion.
struct Harbor: View {
    private static func color(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, horizon = h * 0.62
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon + 1)),
                     with: .linearGradient(Gradient(colors: [Self.color(0x27426E), Self.color(0x8B6F93), Self.color(0xF4A183)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            // The sun, half under the horizon, and its light on the sky.
            let sun = CGPoint(x: w * 0.5, y: horizon)
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 120, y: sun.y - 120, width: 240, height: 240)),
                     with: .radialGradient(Gradient(stops: [.init(color: Self.color(0xFFC79A, 0.7), location: 0.15),
                                                            .init(color: Self.color(0xF8A98A, 0.28), location: 0.5),
                                                            .init(color: Self.color(0xF4A183, 0), location: 1)]),
                                           center: sun, startRadius: 0, endRadius: 120))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 26, y: sun.y - 26, width: 52, height: 52)), with: .color(Self.color(0xFFF0D6)))
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                     with: .linearGradient(Gradient(colors: [Self.color(0x5D6F93), Self.color(0x10263F)]),
                                           startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
            // The sun's path on the water: strokes that widen and thin out toward the shore.
            for i in 0..<7 {
                let t = Double(i) / 6, y = horizon + 5 + (h - horizon - 12) * t
                let half = 20 + 46 * t, shift = (i % 2 == 0 ? 1.0 : -1.0) * 5 * t
                let stroke = CGRect(x: sun.x - half + shift, y: y, width: 2 * half, height: 2.2)
                ctx.fill(Path(roundedRect: stroke, cornerRadius: 1.1), with: .color(Self.color(0xFFE2B8, 0.75 - 0.6 * t)))
            }
            // A ship crossing: a hull, a mast, two sails, dark against the light.
            var ship = Path()
            let x = w * 0.66, y = horizon + 3
            ship.move(to: CGPoint(x: x - 21, y: y - 6)); ship.addLine(to: CGPoint(x: x + 21, y: y - 6))
            ship.addQuadCurve(to: CGPoint(x: x + 13, y: y + 2), control: CGPoint(x: x + 19, y: y + 1))
            ship.addLine(to: CGPoint(x: x - 14, y: y + 2)); ship.addQuadCurve(to: CGPoint(x: x - 21, y: y - 6), control: CGPoint(x: x - 19, y: y + 1))
            ship.move(to: CGPoint(x: x + 1, y: y - 9)); ship.addLine(to: CGPoint(x: x + 1, y: y - 44))
            ship.addQuadCurve(to: CGPoint(x: x + 18, y: y - 9), control: CGPoint(x: x + 16, y: y - 26)); ship.closeSubpath()
            ship.move(to: CGPoint(x: x - 2, y: y - 9)); ship.addLine(to: CGPoint(x: x - 2, y: y - 37))
            ship.addQuadCurve(to: CGPoint(x: x - 15, y: y - 9), control: CGPoint(x: x - 5, y: y - 19)); ship.closeSubpath()
            ctx.fill(ship, with: .color(Self.color(0x10263F)))
        }
    }
}
