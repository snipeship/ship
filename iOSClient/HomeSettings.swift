import SwiftUI

/// Settings before a Mac is on screen: what belongs to Ship itself rather than to a Mac or to the stream, whose own
/// Settings need a session. The same panel as Add a Mac, beside or below the fold where there is one.
struct HomeSettings: View {
    @ObservedObject var node: TailnetNode
    let appOn: Bool
    let style: ConnectionList.Style
    let setStyle: (ConnectionList.Style) -> Void
    /// Opens Tailscale's screen, for a step that needs one.
    let openTailscale: () -> Void
    let close: () -> Void
    @AppStorage(LaunchConnect.key) private var connectAtLaunch = true
    @State private var signingOut = false
    /// Look and feel, over the rest, with its way back.
    @State private var looks = HomeSettings.startsWithLooks

    private static var startsWithLooks: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "SillLooks")
        #else
        return false
        #endif
    }

    private var device: String { StreamClient.deviceWord }

    var body: some View {
        if looks {
            HomeSheet(title: LookCopy.title, symbol: "chevron.backward", closeLabel: "Back", close: { looks = false }) { LookControls().padding(.top, 6) }
        } else {
            settings
        }
    }

    private var settings: some View {
        HomeSheet(title: "Settings", symbol: "checkmark", closeLabel: "Done", close: close) {
            VStack(alignment: .leading, spacing: 22) {
                HomeGroup {
                    Button { looks = true } label: {
                        HStack(spacing: 10) {
                            Text(LookCopy.title).font(.body).foregroundStyle(Palette.text)
                            Spacer(minLength: 8)
                            Circle().fill(Palette.accent).frame(width: 16, height: 16).accessibilityHidden(true)
                            Text(Look.shared.theme.title).font(.body).foregroundStyle(Palette.muted)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted).accessibilityHidden(true)
                        }
                        .modifier(HomeRow())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if TailnetNode.isAvailable { tailscale }
                HomeGroup(foot: "Ship goes back to the last Mac you used. Off, it waits on this screen.") {
                    Toggle(isOn: $connectAtLaunch) { Text("Connect at launch").font(.body) }
                        .tint(Palette.on)
                        .modifier(HomeRow())
                }
                HomeGroup(foot: "Tiles keep a picture of each Mac from when you last used it, on this \(device) only. The list shows none.") {
                    HStack(spacing: 12) {
                        Text("Show Macs as").font(.body)
                        Spacer(minLength: 8)
                        Picker("Show Macs as", selection: Binding(get: { style }, set: setStyle)) {
                            Text("Tiles").tag(ConnectionList.Style.tiles)
                            Text("List").tag(ConnectionList.Style.list)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 124)
                    }
                    .modifier(HomeRow())
                }
                HomeGroup(title: "Privacy", foot: TailnetNode.isAvailable ? TailnetCopy.notAffiliated : nil) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("What you see and type goes between your Mac and this \(device) alone, encrypted. Ship has no servers and collects nothing.")
                        Text("Only devices you pair can connect. Remove one in Ship’s Settings on the Mac.")
                    }
                    .font(.subheadline)
                    .foregroundStyle(Palette.barLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(HomeRow())
                }
                if let version = VersionLabel.shown {
                    VersionLine(label: version)
                        .font(.footnote)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.top, 6)
        }
        .modifier(SignOutQuestion(showing: $signingOut, node: node))
    }

    private var tailscale: some View {
        let capsule = HomePolicy.capsule(node.state, appOn: appOn)
        return HomeGroup(title: "Tailscale", foot: foot) {
            HStack(spacing: 12) {
                StateDot(tone: capsule.tone)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.state == .off && !appOn ? "Not connected" : capsule.words).font(.body.weight(.medium))
                    if case .connected(let name, _) = node.state {
                        Text("As \(name)").font(.subheadline).foregroundStyle(Palette.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .modifier(HomeRow())
            .accessibilityElement(children: .combine)
            if case .connected = node.state {
                if let path = TailnetCopy.path(node.path) {
                    HomeDivider()
                    HStack {
                        Text("Path to your Mac").font(.body)
                        Spacer(minLength: 12)
                        Text(path).font(.body).foregroundStyle(Palette.muted).multilineTextAlignment(.trailing)
                    }
                    .modifier(HomeRow())
                    .accessibilityElement(children: .combine)
                }
                HomeDivider()
                button(TailnetCopy.signOut, tint: Palette.danger) { signingOut = true }
            } else if node.state != .starting {
                HomeDivider()
                button(actionWords, tint: Palette.accent) {
                    if node.state == .off { node.connect() }
                    openTailscale()
                }
            }
        }
    }

    private var actionWords: String {
        switch node.state {
        case .off: return appOn ? "Connect Without the App" : TailnetCopy.connect
        case .needsSignIn: return "Sign In"
        case .failed: return "Try Again"
        default: return "Show Details"
        }
    }

    private var foot: String? {
        switch node.state {
        case .off: return TailnetCopy.promise
        case .connected: return "Ship has its own place on your tailnet, so the Tailscale app can stay off."
        default: return TailnetCopy.detail(node.state, device: device)
        }
    }

    private func button(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body).foregroundStyle(tint)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(HomeRow())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Rows that belong together, on solid ground, with a title over them and a sentence under them.
struct HomeGroup<Content: View>: View {
    var title: String?
    var foot: String?
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.control))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            if let foot {
                Text(foot)
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
        .foregroundStyle(Palette.text)
    }
}

struct HomeRow: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 52)
    }
}

struct HomeDivider: View {
    var body: some View { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5).padding(.leading, 16) }
}
