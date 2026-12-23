import StreamProtocol
import SwiftUI

/// The Mac's workspaces at the top of the Apps list, side by side: a key for each, the apps on it, and where it is. A tap
/// brings one to this device's screen; held, one that is here can be sent back to the Mac's own. The search finds them too.
struct WorkspaceTiles: View {
    @ObservedObject var client: StreamClient
    let list: WorkspaceList
    let found: [WorkspaceList.Workspace]
    let close: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { ForEach(found) { tile($0) } }
                .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func tile(_ w: WorkspaceList.Workspace) -> some View {
        let apps = self.apps(of: w), showing = w.here == true && w.shown == true && client.active == .desktop
        return Button { go(w) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(w.name)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(showing ? Palette.accent : Palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    HStack(spacing: -6) {
                        ForEach(apps.prefix(3), id: \.bundleID) { a in
                            AppIcon(image: client.icons[a.bundleID], name: a.name, size: 24, radius: 7, fontSize: 9)
                        }
                    }
                    if apps.count > 3 {
                        Text("+\(apps.count - 3)").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }
                Text(place(w))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: 138, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: AppDrawer.rowRadius, style: .continuous))
        }
        .buttonStyle(WorkspaceTileStyle(on: showing))
        .contextMenu {
            Button("Show on this \(StreamClient.deviceWord)", systemImage: "arrow.down.left.square") { go(w) }
            if w.here == true, let to = list.sendsTo {
                Button("Send to \(to)", systemImage: "display") { client.workspace(w.name, WorkspaceCommand.send) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Workspace \(w.name)")
        .accessibilityValue(([place(w)] + apps.map(\.name)).joined(separator: ", "))
        .accessibilityAddTraits(showing ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { go(w) }
        .accessibilityActions {
            if w.here == true, let to = list.sendsTo {
                Button("Send to \(to)") { client.workspace(w.name, WorkspaceCommand.send) }
            }
        }
    }

    private func go(_ w: WorkspaceList.Workspace) {
        client.workspace(w.name, WorkspaceCommand.bring)
        close()
    }

    private func place(_ w: WorkspaceList.Workspace) -> String {
        w.here == true ? "This \(StreamClient.deviceWord)" : w.display ?? "Your Mac"
    }

    /// Its apps once each, in the window list's front-to-back order.
    private func apps(of w: WorkspaceList.Workspace) -> [(bundleID: String, name: String)] {
        var seen = Set<String>()
        return client.windows.filter { w.windows.contains($0.id) && seen.insert($0.bundleID).inserted }.map { ($0.bundleID, $0.appName) }
    }
}

private struct WorkspaceTileStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: AppDrawer.rowRadius, style: .continuous)
                .fill(Color.white.opacity(configuration.isPressed ? 0.24 : on ? 0.18 : 0.09)))
    }
}
