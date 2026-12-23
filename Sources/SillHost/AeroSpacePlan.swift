import Foundation
import StreamProtocol

/// What AeroSpace (a tiling window manager for the Mac) says of its screens, workspaces and windows, and what Ship asks of
/// it. AeroSpace puts back any window another app moves, and parks the windows of a workspace no screen shows outside all of
/// them, where ScreenCaptureKit draws them at half their pixels: into the picture's top-left quarter (2026-12-22). So while
/// it runs Ship moves no window itself: it asks. Pure; AeroSpace.swift runs the commands.
enum AeroSpacePlan {
    struct Monitor: Equatable { var number: Int; var name: String }
    struct Space: Equatable { var name: String; var monitor: Int; var visible: Bool }
    struct Window: Equatable {
        var id: UInt32
        var bundleID: String
        var workspace: String
        var layout: String
        /// In the tree AeroSpace lays out, so nobody else can size it. A floating window is the person's to place.
        var tiled: Bool { layout.hasSuffix("tiles") || layout.hasSuffix("accordion") }
        /// Minimized, hidden or in a Space of its own: on no workspace's screen whichever is shown.
        var away: Bool { layout.hasPrefix("macos_native") }
    }

    struct State: Equatable {
        var monitors: [Monitor]
        var spaces: [Space]
        var windows: [Window]

        func window(_ id: UInt32) -> Window? { windows.first { $0.id == id } }
        func space(_ name: String) -> Space? { spaces.first { $0.name == name } }
        func monitor(named name: String) -> Monitor? { monitors.first { $0.name == name } }
        func isEmpty(_ space: String) -> Bool { !windows.contains { $0.workspace == space } }
    }

    // MARK: Read

    static let monitorsQuery = ["list-monitors", "--json", "--format", "%{monitor-id}%{monitor-name}"]
    static let spacesQuery = ["list-workspaces", "--all", "--json", "--format", "%{workspace}%{monitor-id}%{workspace-is-visible}"]
    static let windowsQuery = ["list-windows", "--all", "--json", "--format", "%{window-id}%{app-bundle-id}%{workspace}%{window-layout}"]

    /// Nil when any of the three is not what this build knows: Ship then goes on as if AeroSpace did not run.
    static func state(monitors: Data, spaces: Data, windows: Data) -> State? {
        func rows(_ d: Data) -> [[String: Any]]? { (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] }
        guard let m = rows(monitors), let s = rows(spaces), let w = rows(windows) else { return nil }
        let ms = m.compactMap { r -> Monitor? in
            guard let n = r["monitor-id"] as? Int, let name = r["monitor-name"] as? String else { return nil }
            return Monitor(number: n, name: name)
        }
        let ss = s.compactMap { r -> Space? in
            guard let name = r["workspace"] as? String, let n = r["monitor-id"] as? Int, let v = r["workspace-is-visible"] as? Bool else { return nil }
            return Space(name: name, monitor: n, visible: v)
        }
        guard !ms.isEmpty, ms.count == m.count, !ss.isEmpty, ss.count == s.count else { return nil }
        // A window with a field missing (closing as it is listed) is left out alone.
        let ws = w.compactMap { r -> Window? in
            guard let id = (r["window-id"] as? Int).flatMap(UInt32.init(exactly:)), let space = r["workspace"] as? String else { return nil }
            return Window(id: id, bundleID: r["app-bundle-id"] as? String ?? "", workspace: space, layout: r["window-layout"] as? String ?? "")
        }
        return State(monitors: ms, spaces: ss, windows: ws)
    }

    // MARK: Ask

    /// One thing asked, and what is asked instead when AeroSpace refuses.
    struct Step: Equatable {
        var command: [String]
        var orElse: [String]? = nil
        /// Refused with nothing else to ask: the rest is not asked either.
        var needed = true
    }

    /// `space` onto monitor `to` and in front there, `window` with the keys if one is given. Never `move-workspace-to-monitor`:
    /// it leaves the monitor it takes from on an empty workspace even when that one showed another. A workspace the person's
    /// settings hold on another monitor is refused; one window of it can still come, into what `to` shows.
    static func bring(_ space: String, to: Int, window: UInt32? = nil, in state: State) -> [Step] {
        var steps: [Step] = []
        if let s = state.space(space), s.monitor == to {
            if window == nil { steps.append(Step(command: ["workspace", "--", space])) }
        } else {
            steps.append(Step(command: ["focus-monitor", "--", String(to)]))
            let shown = state.spaces.first { $0.monitor == to && $0.visible }?.name
            let alone = window.flatMap { id in shown.map { ["move-node-to-workspace", "--window-id", String(id), "--", $0] } }
            steps.append(Step(command: ["summon-workspace", "--", space], orElse: alone))
        }
        if let window { steps.append(Step(command: ["focus", "--window-id", String(window)])) }
        return steps
    }

    /// `space` to monitor `to`, the keys staying on monitor `from`.
    static func send(_ space: String, to: Int, from: Int) -> [Step] {
        [Step(command: ["focus-monitor", "--", String(to)]), Step(command: ["summon-workspace", "--", space]),
         Step(command: ["focus-monitor", "--", String(from)], needed: false)]
    }

    /// The app's window to show: one on `monitor`'s shown workspace, then one elsewhere on `monitor`, then any; of equals
    /// the frontmost (`order`, front to back). Nil: it has none a workspace could show.
    static func window(of bundleID: String, on monitor: Int, order: [UInt32], in state: State) -> Window? {
        func rank(_ w: Window) -> Int {
            guard let s = state.space(w.workspace), s.monitor == monitor else { return 2 }
            return s.visible ? 0 : 1
        }
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return state.windows.filter { $0.bundleID == bundleID && !$0.away }
            .min { (rank($0), place[$0.id] ?? .max, $0.id) < (rank($1), place[$1.id] ?? .max, $1.id) }
    }

    // MARK: The Virtual Desktop's own workspaces

    /// What was on the Virtual Desktop as it went, to be put back when it returns.
    struct Kept: Equatable { var names: [String] = []; var shown: String? = nil }

    /// Read while it is there (nil: it is not, and what was kept stays). Empty ones are not kept, but the one in front is.
    static func kept(on display: String, in state: State) -> Kept? {
        guard let m = state.monitor(named: display) else { return nil }
        let on = state.spaces.filter { $0.monitor == m.number }
        return Kept(names: on.map(\.name).filter { !state.isEmpty($0) }, shown: on.first { $0.visible }?.name)
    }

    /// Back onto monitor `to`: those not there already, the one that was in front last. One refused does not stop the rest.
    static func back(_ kept: Kept, to: Int, in state: State) -> [Step] {
        let missing = kept.names.filter { n in n != kept.shown && state.space(n).map { $0.monitor != to } ?? false }
        var steps = missing.map { Step(command: ["summon-workspace", "--", $0], needed: false) }
        if let s = kept.shown, state.space(s) != nil { steps.append(Step(command: ["summon-workspace", "--", s], needed: false)) }
        return steps.isEmpty ? [] : [Step(command: ["focus-monitor", "--", String(to)])] + steps
    }

    // MARK: Say

    /// What a device is sent. `desktop`: the Virtual Desktop's display; `main`: where a workspace sent off it goes.
    static func list(_ state: State, desktop: String, main: String?) -> WorkspaceList {
        let names = Dictionary(state.monitors.map { ($0.number, $0.name) }, uniquingKeysWith: { a, _ in a })
        let byspace = Dictionary(grouping: state.windows, by: \.workspace)
        let there = state.monitor(named: desktop) != nil
        return WorkspaceList(workspaces: state.spaces.map { s in
            let here = names[s.monitor] == desktop
            return .init(name: SafeText.label(s.name, limit: 32), windows: (byspace[s.name] ?? []).map(\.id),
                         display: here ? nil : names[s.monitor].map { SafeText.label($0, limit: 64) }, here: here ? true : nil, shown: s.visible ? true : nil)
        }, sendsTo: there ? main.map { SafeText.label($0, limit: 64) } : nil)
    }

    static func refused(_ space: String, stays display: String?) -> String {
        "AeroSpace’s settings keep workspace \(space) on \(display ?? "its own display")."
    }
}
