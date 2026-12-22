import SwiftUI

/// A full screen over the open sea with one thing to do: the first run and Tailscale's steps. Its words and its buttons
/// stand on the dark water at the foot of the screen, under the thumb; in the laptop pose the words are on the upright
/// half and the buttons on the half on the table; held sideways each has its side of the fold.
struct SetupScreen<Actions: View>: View {
    let layout: HomeLayout
    let title: String
    var text: String?
    var busy = false
    /// Nil on the first screen, which has nowhere to go back to.
    var back: (() -> Void)?
    /// On the first screens, which have no home screen to reach Settings from.
    var settings: (() -> Void)?
    /// Something else to say, above the buttons (why the last pairing failed).
    var note: String?
    @ViewBuilder let actions: Actions
    @AccessibilityFocusState private var titleFocused: Bool
    private static var space: String { "setup" }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch layout.shape {
            case .column:
                scrolling(VStack(alignment: .leading, spacing: 26) { words; buttons })
                    .place(in: layout.deck)
            case .lid:
                words.frame(maxWidth: 520, alignment: .leading)
                    .padding(.bottom, 22)
                    .place(in: layout.stage, alignment: .bottom)
                scrolling(buttons.frame(maxWidth: 520), foot: .center)
                    .place(in: layout.deck)
            case .pages:
                words.padding(.bottom, 8)
                    .place(in: layout.stage, alignment: .bottomLeading)
                scrolling(buttons.padding(.bottom, 8))
                    .place(in: layout.deck)
            }
            if let back {
                ShipRoundButton(symbol: "chevron.backward", label: "Back", action: back)
                    .keyboardShortcut(.cancelAction)
                    .place(in: layout.stage)
            }
            if let settings {
                ShipRoundButton(symbol: "gearshape", label: "Settings", action: settings)
                    .place(in: layout.deck, alignment: .topTrailing)
            }
        }
        .coordinateSpace(.named(Self.space))
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { back?() }
        .onAppear { titleFocused = true }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .shipTitle()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                if busy { ProgressView().tint(Palette.text).accessibilityHidden(true) }
            }
            if let text {
                Text(text)
                    .font(.body)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // The water goes deep behind the words, from edge to edge: the sun's track on it would run through them. From the
        // horizon at the highest, so the sky stays clean, unless a long list pushed the words up into it.
        .background {
            GeometryReader { geo in
                let deep = Look.shared.scenery.colors.waterDeep
                let top = geo.frame(in: .named(Self.space)).minY
                let line = layout.full.height * layout.horizon - layout.insets.top
                let start = top >= line ? max(line, top - 56) : top - 90
                LinearGradient(stops: [.init(color: deep.opacity(0), location: 0), .init(color: deep.opacity(0.9), location: 0.12),
                                       .init(color: deep, location: 0.3)], startPoint: .top, endPoint: .bottom)
                    .frame(width: layout.full.width * 2, height: layout.full.height)
                    .position(x: geo.size.width / 2, y: start - top + layout.full.height / 2)
            }
            .allowsHitTesting(false)
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if let note { HomeNote(symbol: "exclamationmark.circle", tint: Palette.signal, text: note) }
            actions.multilineTextAlignment(.center)
        }
    }

    /// At the foot of its room, and scrolling only when large type outgrows that.
    private func scrolling(_ content: some View, foot: Alignment = .bottomLeading) -> some View {
        GeometryReader { geo in
            ScrollView(.vertical) {
                content.frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: foot)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// A link under the buttons: a quieter way to the same place.
struct SetupLink: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The first launch, with no Mac yet.
struct WelcomeScreen: View {
    let layout: HomeLayout
    /// The Tailscale app's tunnel is up here: Ship can use it as it is, so the next step is the Mac.
    let appOn: Bool
    let note: String?
    let settings: () -> Void
    let connect: () -> Void
    let useApp: () -> Void
    let scan: () -> Void

    var body: some View {
        SetupScreen(layout: layout, title: "Your Mac,\nfrom anywhere.",
                    text: appOn ? "Tailscale is on here. Pair with your Mac once, then open it from anywhere."
                        : TailnetNode.isAvailable ? TailnetCopy.promise
                        : "Ship reaches your Mac over Tailscale. Turn it on here and on your Mac, then pair them once.",
                    settings: settings, note: note) {
            if appOn {
                Button("Add Your Mac", action: scan).buttonStyle(.shipPrimary)
                if TailnetNode.isAvailable { Button("Connect Without the Tailscale App", action: connect).buttonStyle(.shipSecondary) }
            } else if TailnetNode.isAvailable {
                Button(TailnetCopy.connect, action: connect).buttonStyle(.shipPrimary)
                Button(TailnetCopy.useApp, action: useApp).buttonStyle(.shipSecondary)
                SetupLink("Scan a Code from Your Mac", action: scan)
            } else {
                Button("Add Your Mac", action: scan).buttonStyle(.shipPrimary)
                Button("How to Set Up Tailscale", action: useApp).buttonStyle(.shipSecondary)
            }
        }
    }
}

/// The other way: Tailscale's own app carries Ship, with its VPN on.
struct TailscaleAppScreen: View {
    let layout: HomeLayout
    let appOn: Bool
    let back: () -> Void
    let add: () -> Void
    let connect: () -> Void

    var body: some View {
        let device = StreamClient.deviceWord
        SetupScreen(layout: layout, title: "Use the Tailscale app",
                    text: appOn ? "Tailscale is on here. Next, pair with your Mac."
                        : "Install Tailscale on this \(device) and on your Mac. Sign in to both with the same account, and turn it on. Then come back here.",
                    back: back) {
            Button("Add Your Mac", action: add).buttonStyle(.shipPrimary)
            if TailnetNode.isAvailable {
                Button("Connect Without the App", action: connect).buttonStyle(.shipSecondary)
            }
        }
    }
}

/// Ship's own connection to Tailscale, from its first moment to signed out: one screen that follows the node's state.
/// Tailscale's sign-in page is Tailscale's own and opens over this by itself; nothing here looks like it or asks for
/// what it asks for.
struct TailscaleScreen: View {
    let layout: HomeLayout
    @ObservedObject var node: TailnetNode
    let back: () -> Void
    let useApp: () -> Void
    /// Connected: on to the Macs on the first run, else back to the home screen.
    let next: String
    let finished: () -> Void
    @State private var signingOut = false

    var body: some View {
        let device = StreamClient.deviceWord
        SetupScreen(layout: layout, title: title, text: text(device), busy: busy, back: back) {
            switch node.state {
            case .off:
                Button(TailnetCopy.connect) { node.connect() }.buttonStyle(.shipPrimary)
                Button(TailnetCopy.useApp, action: useApp).buttonStyle(.shipSecondary)
            case .starting:
                Button("Cancel", action: back).buttonStyle(.shipSecondary)
            case .needsSignIn:
                Button("Open the Sign-In Page") { node.connect() }.buttonStyle(.shipPrimary)
                Button(TailnetCopy.useApp, action: useApp).buttonStyle(.shipSecondary)
            case .needsApproval:
                Button("Check Again") { node.retry() }.buttonStyle(.shipSecondary)
                SetupLink(TailnetCopy.signOut) { signingOut = true }
            case .failed:
                Button("Try Again") { node.retry() }.buttonStyle(.shipPrimary)
                Button(TailnetCopy.useApp, action: useApp).buttonStyle(.shipSecondary)
            case .connected:
                Button(next, action: finished).buttonStyle(.shipPrimary)
                SetupLink(TailnetCopy.signOut) { signingOut = true }
            }
        }
        .modifier(SignOutQuestion(showing: $signingOut, node: node))
        .onChange(of: node.state) { _, state in
            AccessibilityNotification.Announcement(TailnetCopy.short(state)).post()
        }
    }

    private var busy: Bool { node.state == .starting || node.state == .needsApproval }

    private var title: String {
        switch node.state {
        case .off: return "Connect to Tailscale"
        case .starting: return "Connecting…"
        case .needsSignIn(let again): return again ? "Sign in again" : "Sign in to Tailscale"
        case .needsApproval: return "Waiting for approval"
        case .failed: return "Tailscale isn’t connected"
        case .connected: return "You’re connected"
        }
    }

    private func text(_ device: String) -> String? {
        switch node.state {
        case .off: return TailnetCopy.promise
        case .starting: return "Ship is joining your tailnet. This takes a few seconds."
        case .connected(let name, _):
            return "This \(device) is on your tailnet as \(name)." + (TailnetCopy.path(node.path).map { " Path to your Mac: \($0.prefix(1).lowercased() + $0.dropFirst())." } ?? "")
        default: return TailnetCopy.detail(node.state, device: device)
        }
    }
}

/// "Sign out?", said once in one place: nothing could reach the Macs afterwards but the Tailscale app.
struct SignOutQuestion: ViewModifier {
    @Binding var showing: Bool
    let node: TailnetNode
    func body(content: Content) -> some View {
        content.alert("Sign out of Tailscale?", isPresented: $showing) {
            Button("Sign Out", role: .destructive) { node.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Ship can’t reach your Macs until you sign in again or turn on the Tailscale app. Your Macs stay paired.")
        }
    }
}

/// The Macs there are to pair with: those the tailnet lists, those on this network, each with what to do next.
struct ChooseMacScreen: View {
    let layout: HomeLayout
    let macs: [TailnetMac]
    /// Rows of this network that are not paired yet.
    let nearby: [FoundMac]
    let note: String?
    /// Nil when there is no home screen yet to go back to; Settings is then here.
    let back: (() -> Void)?
    let settings: (() -> Void)?
    let choose: (TailnetMac) -> Void
    let ask: (FoundMac) -> Void
    let scan: () -> Void

    private var empty: Bool { macs.isEmpty && nearby.isEmpty }

    var body: some View {
        SetupScreen(layout: layout, title: empty ? "Now, your Mac" : "Choose your Mac",
                    text: empty ? "No other Mac is on your tailnet yet. Open Tailscale on your Mac, sign in with the same account, and it shows up here."
                        : "On your Mac, open Ship and choose Pair a Device… in its menu. Then pick it here.",
                    back: back, settings: settings, note: note) {
            if !empty {
                VStack(spacing: 0) {
                    ForEach(nearby) { mac in
                        ChooseRow(name: mac.name, detail: "On this network", tone: .good, first: mac.id == nearby.first?.id) { ask(mac) }
                    }
                    ForEach(macs) { mac in
                        ChooseRow(name: mac.name,
                                  detail: mac.online ? "Online" : "Offline. Wake this Mac and open Tailscale on it.",
                                  tone: mac.online ? .good : .quiet, enabled: mac.online,
                                  first: nearby.isEmpty && mac.id == macs.first?.id) { choose(mac) }
                    }
                }
                .modifier(HomePlate(radius: 28))
            }
            Button("Scan a Code Instead", action: scan).buttonStyle(.shipSecondary)
        }
    }

    private struct ChooseRow: View {
        let name: String
        let detail: String
        let tone: MacPresence.Tone
        var enabled = true
        let first: Bool
        let action: () -> Void
        var body: some View {
            Button(action: action) {
                HStack(spacing: 14) {
                    MacBadge(name: name)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.body.weight(.semibold)).foregroundStyle(Palette.text)
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            StateDot(tone: tone).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
                            Text(detail).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Palette.barLabel)
                    }
                    Spacer(minLength: 8)
                    if enabled { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted) }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 68)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .overlay(alignment: .top) { if !first { Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5).padding(.leading, 72) } }
            .accessibilityElement(children: .combine)
        }
    }
}

/// A Mac's round badge, at the head of a row.
struct MacBadge: View {
    let name: String
    var body: some View {
        Image(systemName: MacPicture.symbol(name))
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Palette.text)
            .frame(width: 42, height: 42)
            .background(Circle().fill(.white.opacity(0.14)))
            .accessibilityHidden(true)
    }
}
