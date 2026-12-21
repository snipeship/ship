import AppKit
import SwiftUI
import SillHostCore
import StreamProtocol

/// Settings › Remote Access, live: the host's remote status (pushed, so nothing polls) and the
/// app's settings, with the model's actions.
struct LiveRemoteAccessPane: View {
    let model: AppModel
    @Bindable var settings: HostSettings

    var body: some View {
        RemoteAccessPane(status: model.coordinator?.status.snapshot.remote ?? RemoteStatus(),
                         remoteAccess: $settings.config.remoteAccess,
                         port: settings.config.remotePort,
                         actions: RemoteAccessPane.Actions(
                             setPort: { settings.config.remotePort = $0 },
                             showDevices: { model.showSettings?(.devices) }))
    }
}

/// The Remote Access pane (docs/remote-access-plan.md §6.1): the switch, the Mac's addresses and
/// its port, how many devices are paired (the list itself is in Settings › Devices,
/// docs/home-pairing-plan.md §6.2), and sleep. Values in, actions out, so the
/// previews can draw every state. Errors show inline, never in alerts.
struct RemoteAccessPane: View {
    struct Actions {
        var setPort: (Int) -> Void = { _ in }
        /// Show Devices…: Settings on the Devices tab.
        var showDevices: () -> Void = {}
    }

    let status: RemoteStatus
    @Binding var remoteAccess: Bool
    /// The configured port (the app's is never 0).
    let port: Int
    let actions: Actions

    @State private var editingPort = false
    @State private var portText = ""
    @State private var portSaved = false

    private var available: Bool { status.identityProblem == nil }
    private var on: Bool { remoteAccess && available }

    var body: some View {
        Form {
            Section {
                Toggle("Remote access", isOn: $remoteAccess)
                    .disabled(!available)
                if let problem = status.identityProblem {
                    // The system's messages end with a full stop of their own.
                    let reason = problem.hasSuffix(".") ? String(problem.dropLast()) : problem
                    Warning("Remote access isn’t available: Sill couldn’t use the keychain (\(reason)).")
                }
            } footer: {
                Footnote("Only paired devices can control this Mac. Connect both devices to Tailscale and use the address below to pair.")
            }
            if on { addresses }
            pairedDevices
            Section {
                LabeledContent {
                    Button("Open Energy Settings…") { Self.openEnergySettings() }
                } label: {
                    Text("Sleep")
                    Text("This Mac can’t be reached while it’s asleep. While a device is connected from away, Sill keeps it from going to sleep by itself.")
                }
            }
        }
    }

    // MARK: Addresses

    @ViewBuilder private var addresses: some View {
        Section {
            switch status.listener {
            case .portInUse(let p):
                LabeledContent {
                    Button("Change…") { startEditingPort() }
                } label: {
                    Warning("Port \(p) is in use by another app, so devices can’t reach this Mac remotely. Sill tries again every 30 seconds.")
                }
            case .failed(let error):
                Warning("Remote access couldn’t start (\(error)). Sill tries again every 30 seconds.")
            case .off, .listening:
                EmptyView()
            }
            if let address = status.addresses.first {
                LabeledContent("Tailscale IPv4") {
                    Text(address.host).textSelection(.enabled)
                    CopyButton(text: address.host, spoken: "Copy the Tailscale address")
                }
            } else {
                Text("Connect Tailscale on this Mac to get a pairing address.")
                    .foregroundStyle(.secondary)
            }
            portRow
        } header: {
            Text("Addresses")
        } footer: {
            Footnote("Choose Pair iPhone or iPad… in the Sill menu and scan the code on your device.")
        }
    }

    @ViewBuilder private var portRow: some View {
        if editingPort {
            let problem = Self.portProblem(portText)
            LabeledContent("Port") {
                HStack(spacing: 8) {
                    TextField("Port", text: $portText)
                        .labelsHidden()
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .onSubmit { savePort() }
                        .onExitCommand { editingPort = false }
                    Button("Save") { savePort() }
                        .disabled(problem?.blocks ?? false)
                        .keyboardShortcut(.defaultAction)
                    Button("Cancel") { editingPort = false }
                }
            }
            if let problem {
                if problem.blocks { Warning(problem.message) } else { Text(problem.message).foregroundStyle(.secondary) }
            }
        } else {
            LabeledContent("Port") {
                HStack(spacing: 8) {
                    Text(String(port)).monospacedDigit().textSelection(.enabled)
                    Button("Change…") { startEditingPort() }
                }
            }
            if portSaved {
                Text("Paired devices learn the new port the next time they connect at home.").foregroundStyle(.secondary)
            }
        }
    }

    private func startEditingPort() {
        portText = String(port)
        portSaved = false
        editingPort = true
    }

    private func savePort() {
        if let problem = Self.portProblem(portText), problem.blocks { return }
        guard let p = Int(portText.trimmingCharacters(in: .whitespaces)) else { return }
        editingPort = false
        if p != port {
            actions.setPort(p)
            portSaved = true
        }
    }

    /// What is wrong with a port typed into the field: blocking (it cannot be saved), or only a
    /// warning. Nil when it is fine.
    static func portProblem(_ text: String) -> (message: String, blocks: Bool)? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && $0.isNumber }), t.count <= 5, let p = Int(t), (1024...65535).contains(p) else {
            return ("Choose a port from 1024 to 65535.", true)
        }
        if p == 5000 || p == 7000 { return ("Port \(p) belongs to AirPlay Receiver. Choose another.", true) }
        if p >= 49152 { return ("Ports from 49152 up can be taken by any app at any moment.", false) }
        return nil
    }

    // MARK: Paired devices

    /// One row: the list, Remove and Pair iPhone or iPad… are in Settings › Devices, since the same
    /// devices connect at home too.
    private var pairedDevices: some View {
        Section {
            LabeledContent("Paired devices") {
                HStack(spacing: 8) {
                    Text(status.paired.isEmpty ? "None" : "\(status.paired.count)").monospacedDigit()
                    Button("Show Devices…") { actions.showDevices() }
                }
            }
        } footer: {
            Footnote("The devices you pair in Devices can connect from afar while Remote Access is on.")
        }
    }

    // MARK: Helpers

    /// Battery on a laptop, Energy on a desktop: one System Settings extension on macOS 27
    /// (/System/Library/ExtensionKit/Extensions/PowerPreferences.appex).
    static func openEnergySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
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
