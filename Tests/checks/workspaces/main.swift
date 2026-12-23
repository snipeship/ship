import Foundation

var fails = 0, passes = 0
func check(_ ok: Bool, _ name: String) { if ok { passes += 1 } else { fails += 1; print("FAIL \(name)") } }
typealias P = AeroSpacePlan

/// AeroSpace as its source has it (SummonWorkspaceCommand, FocusCommand…): what each command does, and what it refuses.
struct Fake {
    var monitors: [String]
    var held: [String: Int]                 // workspace → the monitor the person's settings hold it on
    var on: [String: Int]
    var visible: [Int: String]
    var windows: [UInt32: String]
    var focus: Int = 1
    var keys: UInt32? = nil
    var stubs = 0

    var state: P.State {
        P.State(monitors: monitors.enumerated().map { P.Monitor(number: $0 + 1, name: $1) },
                spaces: on.keys.sorted().map { P.Space(name: $0, monitor: on[$0]!, visible: visible[on[$0]!] == $0) },
                windows: windows.keys.sorted().map { P.Window(id: $0, bundleID: "app\($0 % 5)", workspace: windows[$0]!, layout: "h_tiles") })
    }
    mutating func show(_ s: String, on m: Int) -> Bool {
        if let h = held[s], h != m { return false }
        on[s] = m; visible[m] = s
        return true
    }
    mutating func run(_ c: [String]) -> Bool {
        guard let verb = c.first else { return false }
        switch verb {
        case "focus-monitor":
            guard c.count == 3, c[1] == "--", let n = Int(c[2]), n >= 1, n <= monitors.count else { return false }
            focus = n; keys = nil
            return true
        case "summon-workspace":
            guard c.count == 3, c[1] == "--" else { return false }
            let s = c[2], was = on[s]
            if visible[focus] == s { return true }
            let showed = was.map { visible[$0] == s } ?? false
            guard show(s, on: focus) else { return false }
            if showed, let was { stubs += 1; let stub = "stub\(stubs)"; on[stub] = was; visible[was] = stub }
            keys = nil
            return true
        case "workspace":
            guard c.count == 3, c[1] == "--", let m = on[c[2]] else { return false }
            visible[m] = c[2]; focus = m; keys = nil
            return true
        case "focus":
            guard c.count == 3, c[1] == "--window-id", let id = UInt32(c[2]), let s = windows[id], let m = on[s] else { return false }
            visible[m] = s; focus = m; keys = id
            return true
        case "move-node-to-workspace":
            guard c.count == 5, c[1] == "--window-id", c[3] == "--", let id = UInt32(c[2]), windows[id] != nil, on[c[4]] != nil else { return false }
            windows[id] = c[4]
            return true
        default: return false
        }
    }
    /// As AeroSpace.ask runs them.
    mutating func ask(_ steps: [P.Step]) -> Bool {
        for s in steps where !run(s.command) {
            if let other = s.orElse, run(other) { continue }
            if s.needed { return false }
        }
        return true
    }
}

// Read.
let mj = Data(#"[{"monitor-id":1,"monitor-name":"Ship Desktop"},{"monitor-id":2,"monitor-name":"InnoView"}]"#.utf8)
let sj = Data(#"[{"monitor-id":1,"workspace":"1","workspace-is-visible":true},{"monitor-id":2,"workspace":"T","workspace-is-visible":false}]"#.utf8)
let wj = Data(#"[{"window-id":7,"app-bundle-id":"a.b","workspace":"T","window-layout":"v_tiles"},{"window-id":8,"workspace":"1","window-layout":"floating"},{"window-id":-1,"workspace":"1"},{"app-bundle-id":"x"}]"#.utf8)
let read = P.state(monitors: mj, spaces: sj, windows: wj)
check(read?.monitors == [.init(number: 1, name: "Ship Desktop"), .init(number: 2, name: "InnoView")], "the monitors")
check(read?.spaces == [.init(name: "1", monitor: 1, visible: true), .init(name: "T", monitor: 2, visible: false)], "the workspaces")
check(read?.windows == [.init(id: 7, bundleID: "a.b", workspace: "T", layout: "v_tiles"), .init(id: 8, bundleID: "", workspace: "1", layout: "floating")],
      "the windows, one with no id or no workspace left out")
for bad in ["", "{}", "[1]", #"[{"monitor-id":"1","monitor-name":"x"}]"#, "[]"] {
    check(P.state(monitors: Data(bad.utf8), spaces: sj, windows: wj) == nil, "monitors \(bad): nothing is believed")
}
check(P.state(monitors: mj, spaces: Data(#"[{"monitor-id":1,"workspace":"1","workspace-is-visible":true},{"workspace":"2","monitor-id":1}]"#.utf8), windows: wj) == nil, "a workspace without its field: nothing is believed")
check(P.state(monitors: mj, spaces: sj, windows: Data("no".utf8)) == nil && P.state(monitors: mj, spaces: sj, windows: Data("[]".utf8))?.windows == [], "no windows is an answer, no list is not")
func layout(_ l: String) -> P.Window { P.Window(id: 1, bundleID: "", workspace: "", layout: l) }
check(["h_tiles", "v_tiles", "h_accordion", "v_accordion"].allSatisfy { layout($0).tiled && !layout($0).away }, "what AeroSpace lays out")
check(!layout("floating").tiled && !layout("floating").away, "a floating window is the person's")
check(["macos_native_fullscreen", "macos_native_window_of_hidden_app", "macos_native_minimized"].allSatisfy { !layout($0).tiled && layout($0).away }, "in full screen, hidden, minimized: away")

// The Duo's day: the Virtual Desktop first (it is to the left), 1 to 9 held there, T and N free.
let desk = "Ship Desktop"
let day = Fake(monitors: [desk, "InnoView"], held: ["1": 1, "2": 1, "Z": 2], on: ["1": 1, "2": 1, "T": 2, "N": 2, "Z": 2], visible: [1: "1", 2: "N"],
               windows: [10: "1", 11: "T", 12: "T", 13: "N", 14: "Z", 15: "2"], focus: 2)
var f = day
check(f.ask(P.bring("T", to: 1, window: 11, in: f.state)) && f.on["T"] == 1 && f.visible == [1: "T", 2: "N"] && f.keys == 11 && f.focus == 1,
      "a parked workspace brought: on the Duo, its window with the keys, the InnoView as it was \(f.visible)")
f = day
check(f.ask(P.bring("N", to: 1, in: f.state)) && f.visible[1] == "N" && f.visible[2] != "N" && f.focus == 1, "one the InnoView shows brought")
f = day
check(f.ask(P.bring("2", to: 1, window: 15, in: f.state)) && f.visible[1] == "2" && f.keys == 15 && f.visible[2] == "N", "one there already comes forward")
f = day
check(f.ask(P.bring("2", to: 1, in: f.state)) && f.visible[1] == "2" && f.focus == 1, "…with no window named too")
check(!P.bring("2", to: 1, window: 15, in: day.state).contains { $0.command[0] == "summon-workspace" }, "…with nothing summoned")
f = day
check(!f.ask(P.bring("Z", to: 1, in: f.state)) && f.on["Z"] == 2 && f.windows[14] == "Z", "one held on the InnoView: refused, nothing of it moved")
f = day
check(f.ask(P.bring("Z", to: 1, window: 14, in: f.state)) && f.windows[14] == "1" && f.keys == 14 && f.focus == 1 && f.on["Z"] == 2, "…its window alone comes, onto what the Duo shows")
f = day
check(f.ask(P.bring("T", to: 1, in: f.state)) && f.ask(P.send("T", to: 2, from: 1)) && f.on["T"] == 2 && f.visible[2] == "T" && f.focus == 1, "brought and sent back, the keys still the Duo's")
f = day
check(!f.ask(P.send("1", to: 2, from: 1)) && f.on["1"] == 1, "one held on the Duo is not sent")
check(![P.bring("T", to: 1, window: 11, in: day.state), P.send("T", to: 2, from: 1), P.back(.init(names: ["T"], shown: "T"), to: 1, in: day.state)].joined()
    .contains { $0.command[0] == "move-workspace-to-monitor" }, "never move-workspace-to-monitor")

// An app's window.
func w(_ id: UInt32, _ s: String, _ l: String = "h_tiles") -> P.Window { P.Window(id: id, bundleID: "rex", workspace: s, layout: l) }
var st = day.state
st.windows = [w(1, "T"), w(2, "2"), w(3, "1"), w(4, "1")]
check(P.window(of: "rex", on: 1, order: [1, 2, 4, 3], in: st)?.id == 4, "one in sight on the Duo, the frontmost of them")
st.windows = [w(1, "T"), w(2, "2")]
check(P.window(of: "rex", on: 1, order: [1, 2], in: st)?.id == 2, "then one on the Duo out of sight")
st.windows = [w(5, "N"), w(1, "T")]
check(P.window(of: "rex", on: 1, order: [1, 5], in: st)?.id == 1 && P.window(of: "rex", on: 1, order: [], in: st)?.id == 1, "then the frontmost anywhere")
st.windows = [w(1, "1", "macos_native_minimized")]
check(P.window(of: "rex", on: 1, order: [1], in: st) == nil && P.window(of: "other", on: 1, order: [], in: st) == nil, "none minimized, none of another app's")

// The Virtual Desktop goes and returns.
f = day
_ = f.ask(P.bring("N", to: 1, in: f.state)); _ = f.ask(P.bring("T", to: 1, in: f.state)); _ = f.ask(P.bring("2", to: 1, in: f.state)); _ = f.ask(P.bring("T", to: 1, in: f.state))
let kept = P.kept(on: desk, in: f.state)!
check(Set(kept.names) == ["1", "2", "N", "T"] && kept.shown == "T", "what it had \(kept)")
var alone = f.state; alone.monitors = [.init(number: 1, name: "InnoView")]
check(P.kept(on: desk, in: alone) == nil, "gone: nothing new to keep")
var g = day; g.visible = [1: "1", 2: "T"]
check(g.ask(P.back(kept, to: 1, in: g.state)) && g.on["N"] == 1 && g.on["T"] == 1 && g.visible[1] == "T" && g.focus == 1, "back as it was, the one in front in front")
check(P.back(.init(names: ["gone"], shown: "gone2"), to: 1, in: day.state).isEmpty && P.back(.init(), to: 1, in: day.state).isEmpty, "nothing that is there no more, nothing for nothing")
g = day
check(g.ask(P.back(.init(names: ["Z", "T"], shown: "2"), to: 1, in: g.state)) && g.on["T"] == 1 && g.on["Z"] == 2 && g.visible[1] == "2", "one held elsewhere meanwhile does not stop the rest")

// Random sessions: whatever is asked, a brought workspace is in front on the Duo or was held elsewhere, and no window is lost.
struct Rng { var s: UInt64; mutating func below(_ n: Int) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return Int((s >> 33) % UInt64(n)) } }
var rng = Rng(s: 20261222)
for n in 0..<3000 {
    let names = ["1", "2", "3", "A", "B", "C"]
    var x = Fake(monitors: [desk, "InnoView"], held: [:], on: [:], visible: [:], windows: [:])
    for s in names { x.on[s] = 1 + rng.below(2); if rng.below(4) == 0 { x.held[s] = x.on[s] } }
    for m in 1...2 { let its = names.filter { x.on[$0] == m }; if its.isEmpty { x.on["e\(m)"] = m; x.visible[m] = "e\(m)" } else { x.visible[m] = its[rng.below(its.count)] } }
    for i in 1...UInt32(1 + rng.below(9)) { x.windows[i] = names[rng.below(6)] }
    for _ in 0..<6 {
        let s = names[rng.below(6)], ids = x.windows.filter { $0.value == s }.keys.sorted(), before = x
        let id = ids.isEmpty || rng.below(2) == 0 ? nil : ids[rng.below(ids.count)]
        if rng.below(4) == 0, x.on[s] == 1 {
            let ok = x.ask(P.send(s, to: 2, from: 1))
            check(ok == (x.held[s] != 1) && (!ok || x.visible[2] == s && x.focus == 1), "session \(n): sent")
        } else {
            let ok = x.ask(P.bring(s, to: 1, window: id, in: x.state)), heldAway = before.held[s] == 2
            check(ok == (!heldAway || id != nil), "session \(n): \(s) brought or refused")
            if ok, !heldAway { check(x.visible[1] == s && x.focus == 1, "session \(n): \(s) in front on the Duo") }
            if ok, let id { check(x.keys == id && x.visible[1] == x.windows[id], "session \(n): its window in sight with the keys") }
            if before.visible[2] != s { check(x.visible[2] == before.visible[2], "session \(n): the InnoView left as it was") }
        }
        check(Set(x.windows.keys) == Set(before.windows.keys), "session \(n): every window still there")
    }
}

// What a device is sent, and finds.
var list = P.list(day.state, desktop: desk, main: "InnoView")
check(list.workspaces.map(\.name) == ["1", "2", "N", "T", "Z"] && list.workspaces[0] == .init(name: "1", windows: [10], here: true, shown: true)
      && list.workspaces[3] == .init(name: "T", windows: [11, 12], display: "InnoView") && list.sendsTo == "InnoView", "the list")
check(P.list(.init(monitors: [.init(number: 1, name: "InnoView")], spaces: [.init(name: "1", monitor: 1, visible: true)], windows: []), desktop: desk, main: "InnoView")
      == .init(workspaces: [.init(name: "1", windows: [], display: "InnoView", shown: true)]), "no Virtual Desktop: nothing here, nowhere to send from")
list.workspaces.append(.init(name: "9", windows: [], display: "InnoView"))
let infos = [WindowInfo(id: 10, title: "Plan", appName: "Safari", bundleID: "s", width: 1, height: 1), WindowInfo(id: 11, title: "zsh: Tide", appName: "Rex", bundleID: "r", width: 1, height: 1),
             WindowInfo(id: 13, title: "Notes", appName: "Tides", bundleID: "t", width: 1, height: 1)]
func found(_ q: String) -> [String] { list.found(q, windows: infos).map(\.name) }
check(found("") == ["1", "2", "N", "T", "Z"] && found("  ") == found(""), "nothing typed: those with windows, no empty one")
check(found("t") == ["T", "N"], "by its name first, then an app's \(found("t"))")
check(found("rex") == ["T"] && found("tide") == ["N", "T"] && found("PLAN") == ["1"] && found("qqq") == [], "an app before a title, any case")
list.workspaces.append(.init(name: "95", windows: []))
check(found("9") == ["9"], "an empty one by its whole name, never by a part of it")
check(WorkspaceList(workspaces: [.init(name: "5", windows: [], shown: true)]).found("", windows: []).map(\.name) == ["5"], "an empty one a screen shows")

// The wire.
func json<T: Encodable>(_ v: T) -> String { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return String(decoding: try! e.encode(v), as: UTF8.self) }
check(json(WorkspaceCommand(name: "T", action: WorkspaceCommand.bring)) == #"{"action":"bring","name":"T"}"# && WorkspaceCommand.send == "send", "kind 52's bytes")
check(json(WorkspaceList(workspaces: [.init(name: "T", windows: [1], here: true)], sendsTo: "InnoView")) == #"{"sendsTo":"InnoView","workspaces":[{"here":true,"name":"T","windows":[1]}]}"#, "kind 51's bytes")
check((try? JSONDecoder().decode(WorkspaceList.self, from: Data(#"{"workspaces":[{"name":"T","windows":[],"later":1}],"more":2}"#.utf8)))?.workspaces.first?.name == "T", "a later host's extra fields are skipped")
check(P.refused("R", stays: "InnoView") == "AeroSpace’s settings keep workspace R on InnoView.", "why not, for a person")
print("workspaces: \(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
