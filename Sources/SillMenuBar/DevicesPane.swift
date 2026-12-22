import AppKit
import SwiftUI
import SystemConfiguration
import SillHostCore
import StreamProtocol

/// Settings › Devices, live: the host's remote status (pushed, so nothing polls), its settings and the model's actions.
struct LiveDevicesPane: View {
    let model: AppModel
    @Bindable var settings: HostSettings

    var body: some View {
        let snapshot = model.coordinator?.status.snapshot ?? HostStatusSnapshot()
        DevicesPane(reach: model.presentation.reach, paired: snapshot.remote?.paired ?? [],
                    connected: Set(snapshot.devices.compactMap(\.pairedKey)), address: snapshot.remote?.addresses.first?.host,
                    firewall: snapshot.firewall, canPair: model.presentation.canPair,
                    remoteAccess: $settings.config.remoteAccess, port: settings.config.remotePort,
                    actions: DevicesPane.Actions(pair: { model.pairDevice() },
                                                 remove: { model.removeDevice($0) },
                                                 rename: { model.renameDevice($0, to: $1) },
                                                 setPort: { settings.config.remotePort = $0 }))
    }
}

/// The Devices pane: whether this Mac can be reached from away and what to do when it can't, the switch for it, the
/// paired devices with when each was last here and Remove, and, folded away, what few people change (the port, the Mac's
/// name, sleep). Values in, actions out, so the previews can draw every state. Errors show inline, never in alerts.
struct DevicesPane: View {
    struct Actions {
        var pair: () -> Void = {}
        /// Nil when the device was removed; otherwise why it is still paired.
        var remove: (String) -> String? = { _ in nil }
        var rename: (String, String) -> Void = { _, _ in }
        var setPort: (Int) -> Void = { _ in }
    }

    let reach: MacReach
    let paired: [PairedDeviceSummary]
    /// The connected devices' keys, as `PairedDeviceSummary.keyPrefix` writes them.
    var connected: Set<String> = []
    let address: String?
    var firewall: FirewallRule.Verdict?
    var canPair = true
    /// The Mac's name as devices see it (a stand-in in the previews).
    var macName = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"
    @Binding var remoteAccess: Bool
    /// The configured port (the app's is never 0).
    let port: Int
    let actions: Actions
    /// "Last here 2 minutes ago" counts from here (fixed in the previews).
    var now: Date?
    @State var showsMore = false

    @State private var removedName: String?
    /// A Remove the keychain did not keep: the device's name and why.
    @State private var removeProblem: (name: String, reason: String)?

    /// The key and the trust list live together in the keychain: without them, nothing is known of the paired devices.
    private var keyMissing: Bool { if case .noKey = reach { return true }; return false }
    private var portTaken: Bool { if case .portTaken = reach { return true }; return false }

    var body: some View {
        Form {
            Section {
                ReachRow(reach: reach)
                Toggle("Let devices connect", isOn: $remoteAccess)
                    .disabled(keyMissing)
                if remoteAccess, let address {
                    LabeledContent("Tailscale address") {
                        HStack(spacing: 8) {
                            Text(address).monospacedDigit().textSelection(.enabled)
                            CopyButton(text: address, spoken: "Copy the Tailscale address")
                        }
                    }
                }
                if portTaken { PortRow(port: port, setPort: actions.setPort) }
            }
            if let firewall, firewall.blocksDevices { FirewallSection(verdict: firewall) }
            pairedDevices
            Section(isExpanded: $showsMore) {
                if !portTaken { PortRow(port: port, setPort: actions.setPort) }
                LabeledContent {
                    Button("Change…") { Self.openSettings("com.apple.Sharing-Settings.extension") }
                } label: {
                    Text("Name")
                    Text("Your devices see this Mac as \(macName).")
                }
                LabeledContent {
                    // Battery on a laptop, Energy on a desktop: one System Settings extension.
                    Button("Energy Settings…") { Self.openSettings("com.apple.Battery-Settings.extension") }
                } label: {
                    Text("Sleep")
                    Text("Devices can’t reach this Mac while it’s asleep. Ship keeps it awake while one is connected.")
                }
            } header: {
                Text("More")
            }
        }
    }

    private var pairedDevices: some View {
        Section {
            if let removedName {
                Text("\(removedName) can no longer connect. Pair it again to use it again.")
            }
            if let removeProblem {
                Warning("\(removeProblem.name) is still paired: Ship couldn’t update the keychain (\(withoutFullStop(removeProblem.reason))). Try again.")
            }
            if keyMissing {
                // Unread, not empty.
                Text("Your paired devices show here once Ship can use its key again.").foregroundStyle(.secondary)
            } else if paired.isEmpty {
                Text("No devices yet. Pair your iPhone to use this Mac from anywhere.").foregroundStyle(.secondary)
            }
            ForEach(paired) { device in
                PairedDeviceRow(device: device, title: StateLine.title(device.name, among: paired.map(\.name)), connected: connected.contains(device.keyPrefix), now: now,
                                remove: {
                                    // Said only once the keychain kept it: otherwise the device
                                    // would be trusted again at the next launch.
                                    if let reason = actions.remove(device.id) {
                                        removedName = nil
                                        removeProblem = (device.name, reason)
                                    } else {
                                        removedName = device.name
                                        removeProblem = nil
                                    }
                                },
                                rename: { actions.rename(device.id, $0) })
            }
            HStack {
                Spacer()
                Button("Pair a Device…") { actions.pair() }
                    .disabled(!canPair)
            }
        } header: {
            Text("Paired devices")
        } footer: {
            Footnote("A paired device can see and control this Mac. Remove one you no longer use.")
        }
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }
}

/// Whether this Mac can be reached from away, and what to do when it can't: Settings › Devices' first row and the
/// welcome window's last. The same words the menu's first line comes from (MacReach).
struct ReachRow: View {
    let reach: MacReach

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StateSymbol(reach.isReady ? .good : reach.isBroken ? .needsYou : .quiet)
            VStack(alignment: .leading, spacing: 2) {
                Text(reach.title).font(.headline)
                Text(reach.advice).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One paired device: its picture, its name (Rename… in its menu, or a double-click: Return saves, Esc cancels), when it
/// was last here, and Remove, with no confirmation since it only takes access away.
struct PairedDeviceRow: View {
    let device: PairedDeviceSummary
    /// Its name as shown (StateLine.title).
    let title: String
    var connected = false
    let now: Date?
    let remove: () -> Void
    let rename: (String) -> Void

    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    private var isPad: Bool { (device.model ?? device.name).localizedCaseInsensitiveContains("ipad") }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isPad ? "ipad" : "iphone")
                .font(.title2)
                .foregroundStyle(connected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    TextField("Name", text: $text)
                        .labelsHidden()
                        .focused($focused)
                        .onSubmit {
                            rename(text)
                            editing = false
                        }
                        .onExitCommand { editing = false }
                } else {
                    Text(title)
                        .onTapGesture(count: 2) { startEditing() }
                        .accessibilityAction(named: "Rename") { startEditing() }
                }
                Text(LastSeen.words(device.lastSeen, connected: connected, now: now ?? Date()))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Remove", action: remove)
                .accessibilityLabel("Remove \(title)")
        }
        .contentShape(Rectangle())
        .help(Self.paired(device, now: now ?? Date()))
        .contextMenu {
            Button("Rename…") { startEditing() }
            Button("Remove", action: remove)
        }
    }

    private func startEditing() {
        text = device.name
        editing = true
        focused = true
    }

    /// The row's help: "Paired September 24 with the QR code".
    static func paired(_ device: PairedDeviceSummary, now: Date) -> String {
        let sameYear = Calendar.current.component(.year, from: device.pairedAt) == Calendar.current.component(.year, from: now)
        let day = device.pairedAt.formatted(sameYear ? .dateTime.month(.wide).day() : .dateTime.month(.wide).day().year())
        return "Paired \(day)" + (device.displayMethod.map { " \($0)" } ?? "")
    }
}

/// The port devices connect to: shown, and typed over with Change….
struct PortRow: View {
    let port: Int
    let setPort: (Int) -> Void

    @State private var editing = false
    @State private var text = ""
    @State private var saved = false

    var body: some View {
        if editing {
            let problem = Self.problem(text)
            LabeledContent("Port") {
                HStack(spacing: 8) {
                    TextField("Port", text: $text)
                        .labelsHidden()
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .onSubmit { save() }
                        .onExitCommand { editing = false }
                    Button("Save") { save() }
                        .disabled(problem?.blocks ?? false)
                        .keyboardShortcut(.defaultAction)
                    Button("Cancel") { editing = false }
                }
            }
            if let problem {
                if problem.blocks { Warning(problem.message) } else { Text(problem.message).foregroundStyle(.secondary) }
            }
        } else {
            LabeledContent("Port") {
                HStack(spacing: 8) {
                    Text(String(port)).monospacedDigit().textSelection(.enabled)
                    Button("Change…") {
                        text = String(port)
                        saved = false
                        editing = true
                    }
                }
            }
            if saved {
                Text("Pair your devices again so they learn the new port.").foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        if let problem = Self.problem(text), problem.blocks { return }
        guard let p = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
        editing = false
        if p != port {
            setPort(p)
            saved = true
        }
    }

    /// What is wrong with a port typed into the field: blocking (it cannot be saved), or only a
    /// warning. Nil when it is fine.
    static func problem(_ text: String) -> (message: String, blocks: Bool)? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && $0.isNumber }), t.count <= 5, let p = Int(t), (1024...65535).contains(p) else {
            return ("Choose a port from 1024 to 65535.", true)
        }
        if p == 5000 || p == 7000 { return ("Port \(p) belongs to AirPlay Receiver. Choose another.", true) }
        if p >= 49152 { return ("Ports from 49152 up can be taken by any app at any moment.", false) }
        return nil
    }
}

/// Copy, then "Copied" for 1.5 s.
private struct CopyButton: View {
    let text: String
    let spoken: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
        .accessibilityLabel(copied ? "Copied" : spoken)
    }
}
