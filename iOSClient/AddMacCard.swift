import SwiftUI
import StreamProtocol

/// Pairing's two arrangements, for every place it happens (Add a Mac, the card of a Mac that shows its code, and
/// PairingOverlay over the stream): the viewfinder is the stage and its words the deck, or the typed code is a panel.
/// A panel with a field goes on the upright half in the Duo's laptop pose, whose keyboard takes the lower one; the
/// viewfinder and the panel are solid ground, never glass.
struct PairingPanes<Words: View, Fields: View>: View {
    let layout: HomeLayout
    let title: String
    let typed: Bool
    /// Gone while a pairing runs, back after a failure: the new scanner finds the code still in view, which
    /// StreamClient.scanned holds until it is tapped.
    let scanning: Bool
    let scanner: CodeScanner
    /// The other way ("Enter the Code Instead"), nil where there is none.
    let other: (() -> Void)?
    let pairing: PairingPhase
    let close: () -> Void
    @ViewBuilder let words: Words
    @ViewBuilder let fields: Fields

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !typed, layout.shape != .column {
                viewfinder.place(in: layout.stage)
            }
            HomeSheet(title: title, close: close) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) { words }
                        .font(.body)
                        .foregroundStyle(Palette.barLabel)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                    if typed {
                        fields
                    } else if layout.shape == .column {
                        viewfinder.frame(height: min(layout.sheet.width - 32, layout.size.height * 0.46))
                    }
                    PairingStatus(pairing: pairing, typed: typed)
                    if let other {
                        Button(typed ? "Scan the Code Instead" : "Enter the Code Instead", action: other)
                            .buttonStyle(SheetButtonStyle())
                            .disabled(isWorking)
                    }
                }
            }
            .place(in: typed && layout.formOnStage ? layout.formRect : layout.sheet, alignment: layout.sheetAnchor(typing: typed))
        }
    }

    private var isWorking: Bool {
        switch pairing {
        case .working, .paired: return true
        default: return false
        }
    }

    @ViewBuilder private var viewfinder: some View {
        if scanning {
            scanner
        } else {
            RoundedRectangle(cornerRadius: CodeScanner.radius, style: .continuous).fill(Palette.deep)
                .overlay {
                    if case .paired = pairing {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Palette.good)
                    } else {
                        ProgressView().controlSize(.large).tint(Palette.text)
                    }
                }
                .accessibilityHidden(true)
        }
    }
}

/// How a pairing goes: under way, done, or why it failed. An error that belongs to a field is under that field instead.
struct PairingStatus: View {
    let pairing: PairingPhase
    let typed: Bool
    var body: some View {
        switch pairing {
        case .working(let text):
            HStack(spacing: 10) {
                ProgressView().tint(Palette.muted)
                Text(text)
            }
            .font(.subheadline)
            .foregroundStyle(Palette.barLabel)
            .padding(.horizontal, 8)
            .accessibilityElement(children: .combine)
        case .paired(let name):
            Label("Paired with \(name).", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 8)
                .onAppear { AccessibilityNotification.Announcement("Paired with \(name).").post() }
        case .failed(let p) where p.field == .card || !typed:
            ProblemLine(text: p.text).padding(.horizontal, 8)
        default:
            EmptyView()
        }
    }
}

/// Add a Mac (docs/remote-access-plan.md §7.7–7.8, §7.10), in the place of the home screen's deck. Scanning the code on
/// the Mac is the default; Enter the Code Instead types its address and 12-digit code. Progress and every error show in
/// the panel, never in an alert.
///
/// The home card (docs/home-pairing-plan.md §7.5, §7.7–7.8) is the same panel for a row whose Mac shows its code because
/// a tap asked (`home`, the row's name): the scanner, or the code alone, both going to the door the ask reached
/// (StreamClient.pairHome, the scanner through `scanned`). A Mac chosen from the tailnet (`chosen`) needs the code alone
/// too: its address is known.
struct AddMacCard: View {
    @ObservedObject var client: StreamClient
    let layout: HomeLayout
    /// The scanner, or the typed path; the connect screen keeps it so the harness can start there.
    @Binding var typed: Bool
    let scannerMode: CodeScanner.Mode
    /// Folds the card back (Cancel, Esc, the VoiceOver escape gesture).
    let close: () -> Void
    /// The home card's Mac, as its row names it; nil for Add a Mac.
    var home: String? = nil
    var chosen: TailnetMac? = nil

    @State private var address = ""
    @State private var code = ""
    @FocusState private var focus: Field?
    @Environment(\.dynamicTypeSize) private var typeSize
    enum Field: Hashable { case address, code }

    private var device: String { StreamClient.deviceWord }
    private var mac: String? { home ?? chosen?.name }
    private var working: Bool { if case .working = client.pairing { return true }; if case .paired = client.pairing { return true }; return false }
    private var problem: PairingProblem? { if case .failed(let p) = client.pairing { return p }; return nil }

    var body: some View {
        PairingPanes(layout: layout, title: mac.map { DiscoveryPolicy.HomeCopy.cardTitle(mac: $0) } ?? "Add a Mac", typed: typed, scanning: !working,
                     scanner: CodeScanner(mode: scannerMode, onLink: { client.scanned($0, tapped: $1, overlay: false) },
                                          retryNeedsTap: client.scanRetryNeedsTap, mac: mac),
                     other: CodeScanner.isSupported || scannerMode != .live ? { other() } : nil,
                     pairing: client.pairing, close: close) {
            words
        } fields: {
            fields
        }
    }

    private func other() {
        client.pairing = .idle
        focus = nil
        typed.toggle()
    }

    @ViewBuilder private var words: some View {
        if let home {
            // The Mac shows its code now, and the typed path needs no address.
            Text(typed ? DiscoveryPolicy.HomeCopy.typeCode(mac: home) : DiscoveryPolicy.HomeCopy.showing(mac: home, device: device))
        } else if let chosen {
            Text(typed ? "Type the code \(chosen.name) shows. No code yet? Choose Pair a Device… in its Ship menu."
                       : "On \(chosen.name), choose Pair a Device… in the Ship menu. Then point this \(device) at the code.")
        } else if typed {
            Text("On your Mac, choose Pair a Device… in the Ship menu. Type the address and code it shows.")
        } else {
            Text("On your Mac, choose Pair a Device… in the Ship menu. Then point this \(device) at the code.")
        }
    }

    // MARK: The typed path

    private var fields: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The home card dials the door its ask reached, and a chosen Mac's address is known: the code alone.
            // Side by side on the laptop's upright half, which is wide and has a keyboard below it.
            let fields = layout.formOnStage && !typeSize.isAccessibilitySize ? AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                                                                             : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            fields {
                if mac == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        PairingField(prompt: "100.101.102.103", label: "Address", text: $address,
                                     keyboard: .URL, submit: .next)
                            .focused($focus, equals: .address)
                            .onSubmit { focus = .code }
                        if let problem, problem.field == .address { ProblemLine(text: problem.text).padding(.horizontal, 8) }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    PairingField(prompt: "0000 0000 0000", label: "Code", text: $code, keyboard: PairingField.codeKeyboard, submit: .go)
                        .focused($focus, equals: .code)
                        .onSubmit(pair)
                        .onChange(of: code) { _, typed in
                            let grouped = PairingField.grouped(typed)
                            if grouped != typed { code = grouped }
                        }
                    if let problem, problem.field == .code || (problem.field == .address && mac != nil) { ProblemLine(text: problem.text).padding(.horizontal, 8) }
                }
            }
            Button("Pair", action: pair)
                .buttonStyle(.shipPrimary)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 2)
        }
        .disabled(working)
    }

    private func pair() {
        guard !working else { return }
        focus = nil
        if home != nil {
            client.pairHome(code: code)
        } else {
            client.pairTyped(code: code, address: chosen?.address ?? address, overlay: false)
        }
    }
}

/// A field on a panel, in the control colour.
struct PairingField: View {
    let prompt: String
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var submit: SubmitLabel = .done

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundColor(Palette.muted))
            .font(.title3.monospacedDigit())
            .foregroundStyle(Palette.text)
            .textFieldStyle(.plain)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(submit)
            .accessibilityLabel(label)
            .frame(height: 54)
            .padding(.horizontal, 18)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.control))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// The number pad on a phone (the Duo's is what the digits are for). On an iPad the number pad
    /// floats as a popover that swallows the next tap outside it, so Pair took two taps (measured
    /// on the simulator): the docked keyboard's numbers and punctuation instead, whose Return
    /// pairs.
    static var codeKeyboard: UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad
    }

    /// "4829 1355 7208" as it is typed or pasted: digits only, at most 12, in groups of 4.
    static func grouped(_ text: String) -> String {
        let digits = text.filter { $0.isASCII && $0.isNumber }.prefix(12)
        return stride(from: 0, to: digits.count, by: 4).map { i -> String in
            let start = digits.index(digits.startIndex, offsetBy: i)
            return String(digits[start..<digits.index(start, offsetBy: min(4, digits.count - i))])
        }.joined(separator: " ")
    }
}

/// An inline problem, in the one yellow, under the field it belongs to; VoiceOver announces it.
struct ProblemLine: View {
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(Palette.signal)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
        .onAppear { AccessibilityNotification.Announcement(text).post() }
        .onChange(of: text) { _, t in AccessibilityNotification.Announcement(t).post() }
    }
}

/// Esc on a hardware keyboard, also while a field has the keyboard. The text system may claim a
/// key before any key command sees it, and SwiftUI's `.cancelAction` shortcut does not ask for
/// priority, so while this view is on screen a key command that does sits on the hosting
/// controller, which every responder chain in the window passes through. ⌘. stays with the
/// Cancel buttons' shortcuts (verified in the simulator). XCUITest's Escape never reaches the app on
/// the iPadOS 27 simulator, but a virtual keyboard's does (Tests/keyrig): there this command closed the
/// Settings panel and skipped the tour, with nothing sent to the Mac (docs/hardware-keyboard-plan.md).
/// A real keyboard on a device decides (R12).
struct EscapeKey: UIViewRepresentable {
    let action: () -> Void

    /// An EscapeKey is on screen in `window` (the tour, the pairing overlay, the Settings panel, the Add a
    /// Mac card): Esc pressed there is its, and the stream's input view in that window leaves Esc alone
    /// (InputOverlayView.keyCommands; docs/hardware-keyboard-plan.md §1). Only that window's: each Sill
    /// window has its own responder chain, and a key pressed in one never reaches an EscapeKey's command
    /// in another, so Settings open in a window behind leaves Esc to the stream in front.
    static func onScreen(in window: UIWindow?) -> Bool {
        guard let window else { return false }
        return Anchor.live.contains { $0.window === window }
    }

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ anchor: Anchor, context: Context) { anchor.action = action }
    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) { anchor.detach() }

    /// A zero-size view that finds its view controller when it joins a window.
    final class Anchor: UIView {
        var action: (() -> Void)?
        /// The anchors on screen in every Sill window, newest last: in one window the pairing overlay
        /// over a card answers first.
        fileprivate static var live: [Anchor] = []
        private weak var host: UIViewController?
        private let command: UIKeyCommand = {
            let command = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [],
                                       action: #selector(UIViewController.sillEscapeKey(_:)))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { attach() }
        }

        private func attach() {
            guard host == nil else { return }
            var responder: UIResponder? = next
            while let r = responder, !(r is UIViewController) { responder = r.next }
            guard let controller = responder as? UIViewController else { return }
            host = controller
            controller.addKeyCommand(command)
            Self.live.append(self)
        }

        func detach() {
            host?.removeKeyCommand(command)
            host = nil
            Self.live.removeAll { $0 === self }
        }

        /// Esc pressed in `window`: the newest anchor there answers, never one in another Sill window,
        /// whose panel the person is not looking at.
        fileprivate static func fire(in window: UIWindow?) {
            guard let window, let anchor = live.last(where: { $0.window === window }) else {
                #if DEBUG
                print("escape: Esc, and no EscapeKey in its window: nothing")
                #endif
                return
            }
            #if DEBUG
            let elsewhere = live.filter { $0.window !== window }.count
            print("escape: Esc to what is on screen in its window (its EscapeKey), not to the Mac"
                  + (elsewhere == 0 ? "" : "; \(elsewhere) in other windows, left alone"))
            #endif
            anchor.action?()
        }
    }
}

extension UIViewController {
    /// EscapeKey's command: the chain from whichever responder has the keyboard reaches a view
    /// controller in the window where the key was pressed, which hands the key to the newest anchor in
    /// that window.
    @objc fileprivate func sillEscapeKey(_ sender: UIKeyCommand) {
        EscapeKey.Anchor.fire(in: viewIfLoaded?.window)
    }
}

/// A sill://pair link from outside the app, waiting for the person (§7.7): over the home screen, or over the stream.
/// Never acted on by itself: a poster or a message could otherwise add a look-alike "Mac" that collects keystrokes.
struct LinkConfirmation: View {
    let layout: HomeLayout
    let link: PairLink
    let pair: () -> Void
    let cancel: () -> Void

    private var at: String { link.addresses.first?.text ?? "its address" }

    var body: some View {
        SetupScreen(layout: layout, title: "Pair with \(link.name)?",
                    text: "At \(at). Only pair with a code your own Mac shows.", back: cancel) {
            Button("Pair", action: pair).buttonStyle(.shipPrimary)
            Button("Cancel", action: cancel).buttonStyle(.shipSecondary)
        }
    }
}
