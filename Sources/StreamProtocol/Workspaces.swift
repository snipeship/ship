import Foundation

/// The workspaces of the window manager on the Mac (AeroSpace) as a device shows them: kind 51, to a device whose hello
/// says `workspaces` 1 or more, on connecting and at each change. Empty where none runs, and withheld while locked.
public struct WorkspaceList: Codable, Sendable, Equatable {
    public static let generation = 1

    public struct Workspace: Codable, Sendable, Equatable, Identifiable {
        public var id: String { name }
        public var name: String
        /// Its windows, by the window list's ids. One the list does not have is nothing to a device.
        public var windows: [UInt32]
        /// The name of the display it is on.
        public var display: String?
        /// It is on the Virtual Desktop, so on this device's own screen.
        public var here: Bool?
        /// It is the one its display shows.
        public var shown: Bool?

        public init(name: String, windows: [UInt32], display: String? = nil, here: Bool? = nil, shown: Bool? = nil) {
            self.name = name; self.windows = windows; self.display = display; self.here = here; self.shown = shown
        }
    }

    public var workspaces: [Workspace]
    /// The display a workspace sent off the Virtual Desktop goes to; nil: there is none to send it from.
    public var sendsTo: String?
    /// Why what this device asked did not happen, in words for a person. Only in the answer to that device.
    public var note: String?

    public init(workspaces: [Workspace], sendsTo: String? = nil, note: String? = nil) {
        self.workspaces = workspaces; self.sendsTo = sendsTo; self.note = note
    }

    /// The ones a search finds, best first. Nothing typed: every one with windows or on a screen, in the Mac's order. A
    /// workspace is found by its name (an empty one only by the whole of it), an app's name or a window's title.
    public func found(_ query: String, windows: [WindowInfo]) -> [Workspace] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func has(_ text: String) -> Bool { text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        guard !q.isEmpty else { return workspaces.filter { !$0.windows.isEmpty || $0.shown == true } }
        func rank(_ w: Workspace) -> Int? {
            if w.name.caseInsensitiveCompare(q) == .orderedSame { return 0 }
            guard !w.windows.isEmpty else { return nil }
            if has(w.name) { return 1 }
            let its = w.windows.compactMap { byID[$0] }
            if its.contains(where: { has($0.appName) }) { return 2 }
            return its.contains(where: { has($0.title) }) ? 3 : nil
        }
        return workspaces.enumerated().compactMap { i, w in rank(w).map { ($0, i, w) } }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }
}

/// Kind 52, a device's wish for a workspace, only to a host that sent it a kind 51.
public struct WorkspaceCommand: Codable, Sendable, Equatable {
    /// Onto this device's screen: the Virtual Desktop where there is one, else the display it is on.
    public static let bring = "bring"
    /// Off the Virtual Desktop, to the display `WorkspaceList.sendsTo` names.
    public static let send = "send"

    public var name: String
    public var action: String

    public init(name: String, action: String) { self.name = name; self.action = action }
}
