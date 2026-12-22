import SwiftUI
import StreamProtocol

/// Pair This iPad… (docs/remote-access-plan.md §7.7, §7.10): over the stream while this device is
/// connected at home, in the view hierarchy (never a presentation, which the Duo harness could not
/// hold and which could cross the crease). Opening it asks the Mac to show its code (kind 21); the
/// scanner reads it, or the code is typed (the address comes from this connection's kind 18). A
/// pairing here never moves the session: the pairing connection closes and the home session goes
/// on. Also where an outside sill://pair link is confirmed while connected, and its pairing then
/// runs to its end.
struct PairingOverlay: View {
    @ObservedObject var client: StreamClient
    let scannerMode: CodeScanner.Mode
    let close: () -> Void
    @State private var typed: Bool
    @State private var code = ""
    @State private var asked = false
    /// An outside link confirmed here: the name of its Mac, whose pairing this overlay now shows.
    @State private var linkName: String?
    @FocusState private var codeFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The Duo's fold across the stream screen (StreamScreen, iOS 27.1): the overlay keeps off it.
    @Environment(\.duoFold) private var duoFold

    init(client: StreamClient, scannerMode: CodeScanner.Mode, typed: Bool = false, close: @escaping () -> Void) {
        self.client = client
        self.scannerMode = scannerMode
        self.close = close
        _typed = State(initialValue: typed || (scannerMode == .live && !CodeScanner.isSupported))
    }

    private var mac: String { client.macName.isEmpty ? "your Mac" : client.macName }
    private var working: Bool { if case .working = client.pairing { return true }; return false }
    /// Under way or just done: no scanner, which would find the same code again.
    private var busy: Bool { if case .paired = client.pairing { return true }; return working }

    var body: some View {
        GeometryReader { geo in
            let i = geo.safeAreaInsets
            let layout = HomeLayout(size: geo.size, insets: .init(top: i.top, leading: i.leading, bottom: i.bottom, trailing: i.trailing), fold: duoFold)
            ZStack(alignment: .topLeading) {
                // The same sea as before a Mac is connected: solid, so nothing of the stream is under the words, and
                // still, so the glass over it costs nothing. No tap gesture here: one on this backdrop took the taps
                // meant for the buttons in front of it (measured on the simulator). What is under the overlay is not
                // hit-testable anyway (StreamScreen), so a touch on the backdrop does nothing.
                HomeSea(layout: layout)
                if let link = client.pendingLink {
                    LinkConfirmation(layout: layout, link: link, pair: {
                        // The overlay stays, now for this link's pairing (StreamScreen holds it open).
                        linkName = link.name
                        client.confirmPendingLink()
                    }, cancel: cancel)
                } else if let linkName {
                    // An outside link's pairing, once confirmed. No scanner: the link may name another Mac than the one
                    // this session streams.
                    HomeSheet(title: "Pair with \(linkName)", close: cancel) { PairingStatus(pairing: client.pairing, typed: false) }
                        .place(in: layout.sheet, alignment: layout.sheetAnchor())
                } else {
                    PairingPanes(layout: layout, title: typed ? "Enter the Code from \(mac)" : "Scan the Code on \(mac)", typed: typed,
                                 scanning: !busy, scanner: CodeScanner(mode: scannerMode, onLink: { client.scanned($0, tapped: $1, overlay: true) },
                                                                       retryNeedsTap: client.scanRetryNeedsTap),
                                 other: CodeScanner.isSupported || scannerMode != .live ? { other() } : nil,
                                 pairing: client.pairing, close: cancel) {
                        // Over a door that speaks TLS, what the Mac answered this overlay's ask; over a plain
                        // one, which always opens a window for kind 21, that a code is showing.
                        Text(client.overlayAskLine ?? DiscoveryPolicy.HomeCopy.overlayShowing(mac: mac))
                    } fields: {
                        codeField
                    }
                }
            }
        }
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, cancel)
        .background(EscapeKey(action: cancel))
        .onAppear {
            // "Show your pairing code": the Mac opens its pairing window by itself (a plain door), or
            // its ask rule says whether it does (a door that speaks TLS: the line under the title).
            if !asked, client.pendingLink == nil, client.connected { asked = true; client.requestPairingCode(mac: mac) }
        }
        // The Mac's answer to that ask, spoken: VoiceOver's focus is on the title, and a line that
        // says no code is showing, or why, must be heard.
        .onChange(of: client.overlayAskLine) { _, line in
            if let line, line != DiscoveryPolicy.HomeCopy.overlayAsking(mac: mac) { AccessibilityNotification.Announcement(line).post() }
        }
        .task(id: client.pairing) {
            // Paired: says so, then fades after a second; the stream never stopped.
            guard case .paired = client.pairing else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { close() }
                client.pairing = .idle
                client.endOverlayAsk(withdraw: false)      // its window closed as used
            }
        }
    }

    /// Cancel, Esc and the escape gesture: a pairing still dialing stops (as the connect screen's
    /// card does), an outside link waiting here is dropped rather than shown again later, and a code
    /// the Mac showed for this overlay's ask is withdrawn rather than left up for its 5 minutes.
    private func cancel() {
        client.cancelPendingLink()
        client.cancelPairing()
        client.endOverlayAsk(withdraw: true)
        close()
    }

    private func other() {
        client.pairing = .idle
        codeFocused = false
        typed.toggle()
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: 10) {
            PairingField(prompt: "0000 0000 0000", label: "Code", text: $code, keyboard: PairingField.codeKeyboard, submit: .go)
                .focused($codeFocused)
                .onSubmit(pairTyped)
                .onChange(of: code) { _, typed in
                    let grouped = PairingField.grouped(typed)
                    if grouped != typed { code = grouped }
                }
            if case .failed(let p) = client.pairing, p.field != .card { ProblemLine(text: p.text).padding(.horizontal, 8) }
            Button("Pair", action: pairTyped)
                .buttonStyle(.shipPrimary)
                .disabled(working)
        }
    }

    /// The typed path here needs only the code: over a session at home that speaks TLS it goes to
    /// the session's own row, pinned to the key the session saw (docs/home-pairing-plan.md §7.5);
    /// over any other, to the address from this connection's kind 18 (StreamClient.pairOverlayTyped).
    private func pairTyped() {
        guard !working else { return }
        codeFocused = false
        client.pairOverlayTyped(code: code, mac: mac)
    }
}
