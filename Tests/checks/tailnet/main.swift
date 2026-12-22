import Foundation

var failures = 0
func check(_ what: String, _ ok: Bool) { print(ok ? "ok   \(what)" : "FAIL \(what)"); if !ok { failures += 1 } }
typealias T = TailnetPolicy
typealias R = RemoteDialPolicy

// MARK: What a report means

func report(_ state: String, page: String? = nil, key: Bool = false, name: String? = nil, address: String? = nil) -> TailnetReport {
    TailnetReport(state: state, authURL: page, haveKey: key, name: name, address: address, peers: nil, error: nil)
}
let on = TailnetState.connected(name: "ship-iphone", address: "100.77.3.9")
let login = "https://login.example/a/1"
check("running with an address: connected", T.state(report("Running", key: true, name: "ship-iphone", address: "100.77.3.9"), was: .starting, waited: 1) == on)
check("running with no address yet: still coming up", T.state(report("Running", key: true), was: .starting, waited: 1) == .starting)
check("a first sign-in: coming up until its page is there, then the page's", T.state(report("NeedsLogin"), was: .starting, waited: 1) == .starting
      && T.state(report("NeedsLogin", page: login), was: .starting, waited: 1) == .needsSignIn(again: false))
check("a first sign-in whose page is asked for once more keeps its words", T.state(report("NeedsLogin"), was: .needsSignIn(again: false), waited: 30) == .needsSignIn(again: false))
check("a key that ran out: sign in again, before any page and whatever it was", T.state(report("NeedsLogin", key: true), was: on, waited: 0) == .needsSignIn(again: true)
      && T.state(report("NeedsLogin", key: true), was: .needsSignIn(again: false), waited: 0) == .needsSignIn(again: true))
check("waiting for an admin", T.state(report("NeedsMachineAuth", key: true), was: on, waited: 0) == .needsApproval)
check("a fresh node takes over: still connected for a moment, then coming up", T.state(report("NoState", key: true), was: on, waited: 7.9) == on
      && T.state(report("Starting", key: true), was: on, waited: 8) == .starting)
check("nothing for 20 s: said, and connected as soon as it is", T.state(report("Starting", key: true), was: .starting, waited: 19.9) == .starting
      && T.state(report("Starting", key: true), was: .starting, waited: 20) == .failed(T.unreachable)
      && T.state(report("Running", key: true, name: "ship-iphone", address: "100.77.3.9"), was: .failed(T.unreachable), waited: 90) == on)
check("no page for 20 s: said", T.state(report("NeedsLogin"), was: .starting, waited: 21) == .failed(T.unreachable))
check("a state this build does not know is no connection", T.state(report("Later", key: true), was: .starting, waited: 1) == .starting)
check("a step forward: connected or waiting for a person", [on, .needsApproval, .needsSignIn(again: true)].allSatisfy(T.settled) && ![TailnetState.off, .starting, .failed("")].contains(where: T.settled))
check("asked every second until connected, then every five", T.pollInterval(.starting) == 1 && T.pollInterval(.needsApproval) == 1 && T.pollInterval(on) == 5)

// MARK: The page

check("the page opens for a person who asked", T.page(report("NeedsLogin", page: login), asked: true)?.absoluteString == login)
check("never by itself", T.page(report("NeedsLogin", page: login), asked: false) == nil && T.page(report("NeedsLogin", page: login, key: true), asked: false) == nil)
check("never once the sign-in is done", T.page(report("Running", page: login, key: true), asked: true) == nil)
check("over TLS only, and only a page", T.page(report("NeedsLogin", page: "http://login.example/a/1"), asked: true) == nil
      && T.page(report("NeedsLogin", page: "file:///etc/hosts"), asked: true) == nil && T.page(report("NeedsLogin", page: ""), asked: true) == nil)

// MARK: The Macs

func peer(_ host: String?, _ address: String, os: String = "macOS", online: Bool = true, dns: String? = nil, active: Bool = false,
          direct: Bool = false, through: Bool = false, relay: String? = nil) -> TailnetReport.Peer {
    .init(host: host, dnsName: dns, os: os, address: address, online: online, active: active, direct: direct, peerRelay: through, relay: relay)
}
let peers = [peer("Studio", "100.64.0.4", online: false), peer("nas", "100.64.0.5", os: "linux"), peer("Mac mini", "100.64.0.3"), peer("iPhone", "100.64.0.6", os: "iOS"),
             peer("Air.local", "100.64.0.2")]
check("Macs alone, online first, then by name", T.macs(peers).map(\.name) == ["Air", "Mac mini", "Studio"] && T.macs(peers).map(\.online) == [true, true, false])
check("two of one name: by the tailnet's own names, without its domain", T.macs([peer("MacBook Pro", "100.64.0.2", dns: "macbook-pro.tail1.ts.net"),
      peer("macbook pro", "100.64.0.3", dns: "macbook-pro-1.tail1.ts.net")]).map(\.name) == ["macbook-pro", "macbook-pro-1"])
check("no name at all: its tailnet name, else its address", T.macs([peer("", "100.64.0.2", dns: "mini.tail1.ts.net"), peer(nil, "100.64.0.3")]).map(\.name) == ["100.64.0.3", "mini"])
check("the library's JSON is read, absent fields too", (try? JSONDecoder().decode(TailnetReport.self, from: Data("""
    {"state":"Running","haveKey":true,"name":"ship-iphone","address":"100.64.0.9","peers":[{"address":"100.64.0.2","online":true,"active":true,"direct":false,"peerRelay":false,"relay":"Madrid"}]}
    """.utf8)))?.peers?.first?.relay == "Madrid" && (try? JSONDecoder().decode(TailnetReport.self, from: Data(#"{"state":"Stopped","haveKey":false}"#.utf8))) != nil)

// MARK: The road to a Mac

func road(_ p: TailnetReport.Peer, to host: String? = "100.64.0.2") -> TailnetPath { T.path([p], to: host) }
check("direct, through a device, relayed", road(peer("a", "100.64.0.2", active: true, direct: true, relay: "Madrid")) == .direct
      && road(peer("a", "100.64.0.2", active: true, through: true, relay: "Madrid")) == .peerRelay && road(peer("a", "100.64.0.2", active: true, relay: "Madrid")) == .relayed("Madrid"))
check("unknown without a session, for another Mac, and before packets went", road(peer("a", "100.64.0.2", active: true, direct: true), to: nil) == .unknown
      && road(peer("a", "100.64.0.3", active: true, direct: true)) == .unknown && road(peer("a", "100.64.0.2", direct: true)) == .unknown)
check("by the name dialed", road(peer("a", "100.64.0.2", dns: "Mini.tail1.ts.net", active: true, direct: true), to: "mini.tail1.ts.net") == .direct)
check("the road's words", TailnetCopy.path(.direct) == "Direct" && TailnetCopy.path(.relayed("Madrid")) == "Relayed through Madrid" && TailnetCopy.path(.relayed("")) == "Relayed" && TailnetCopy.path(.unknown) == nil)

// MARK: The roads of a dial

func at(_ host: String, remembered: Bool = false) -> R.Candidate { .init(host: host, port: 7455, kind: "vpn", via: "Tailscale", remembered: remembered) }
func steps(_ c: [R.Candidate], tunnel: Bool, node: R.Node) -> [String] { R.steps(c, tunnel: tunnel, node: node).map { "\($0.candidate.host) \($0.road)" } }
let mini = at("100.64.0.2"), name = at("mini.tail1.ts.net"), six = at("fd7a:115c:a1e0::2")
check("the app's tunnel alone, as before: plain addresses only", steps([name, mini, six], tunnel: true, node: .off) == ["100.64.0.2 system"])
check("the node alone: the plain address, once for one Mac", steps([name, mini, six], tunnel: false, node: .up) == ["100.64.0.2 node"])
check("…names and IPv6 when there is none", steps([name, six], tunnel: true, node: .up) == ["mini.tail1.ts.net node", "fd7a:115c:a1e0::2 node"]
      && steps([name, at("100.64.0.2", remembered: true)], tunnel: false, node: .up) == ["mini.tail1.ts.net node", "100.64.0.2 node"])
check("both: the app's first at each address", steps([mini, at("100.64.0.3")], tunnel: true, node: .up) == ["100.64.0.2 system", "100.64.0.2 node", "100.64.0.3 system", "100.64.0.3 node"])
check("a node that waits for a person is no road", [R.Node.off, .needsSignIn, .needsApproval].allSatisfy { steps([mini], tunnel: false, node: $0).isEmpty })
check("nothing outside the tailnet by either", steps([at("192.168.1.20"), at("203.0.113.9"), at("100.100.100.100"), at("example.com"), at("127.0.0.1"), at("fd00::1")], tunnel: true, node: .up).isEmpty)
check("no road: what to do about it", R.noRoad(.off) == .noRoad && R.noRoad(.needsSignIn) == .signInAgain && R.noRoad(.needsApproval) == .needsApproval)
check("silence on one road: the other is tried", [R.End.timeout, .posix(ENETUNREACH), .posix(EHOSTUNREACH), .tailnet(.offline), .tailnet(.timeout)].allSatisfy(R.otherRoadHelps))
check("an answer on one road: the other would hear the same, and a pairing would spend a try", ![R.End.tls(-9808), .tls(-9825), .posix(ECONNREFUSED), .posix(ECONNRESET), .notSill,
      .tlsAfterReady(-9825), .goodbye("busy"), .tailnet(.refused)].contains(where: R.otherRoadHelps))

check("the node for a dial: off unless it runs with a key or is about to", T.forDial(nil, expected: false) == .off && T.forDial(report("Running", key: true), expected: false) == .off
      && T.forDial(nil, expected: true) == .up && T.forDial(report("Starting", key: true), expected: true) == .up && T.forDial(report("Running", key: true), expected: true) == .up)
check("…and waiting for a person is said", T.forDial(report("NeedsLogin", key: true), expected: true) == .needsSignIn && T.forDial(report("NeedsLogin"), expected: true) == .off
      && T.forDial(report("NeedsMachineAuth", key: true), expected: true) == .needsApproval)

// MARK: What the node's failures say

func says(_ e: R.TailnetEnd, _ c: R.Candidate = mini) -> R.Failure? { R.classify(.tailnet(e), candidate: c, usedTunnel: true) }
check("each has its own failure", says(.unknownDevice) == .notOnTailnet && says(.offline) == .macOffline && says(.blocked) == .blocked && says(.refused) == .notListening
      && says(.needsSignIn) == .signInAgain && says(.needsApproval) == .needsApproval && says(.timeout) == .noAnswer && says(.other) == .noAnswer)
check("a node that did not come up says nothing of the Mac", says(.notRunning) == .noRoad)
check("a reconnect says what is this device's to do, and only that", R.Failure.allCases.filter(R.isThisDevices) == [.signInAgain, .needsApproval, .notOnTailnet, .noRoad])
check("a sign-in finished just before its page was closed counts", T.finishedAfterAll(report("Running")) && T.finishedAfterAll(report("NeedsMachineAuth")) && T.finishedAfterAll(report("Starting"))
      && T.finishedAfterAll(report("NeedsLogin")) && T.finishedAfterAll(report("NeedsLogin", key: true)))
check("…and one left on its page does not", !T.finishedAfterAll(report("NeedsLogin", page: login)) && !T.finishedAfterAll(report("NoState")) && !T.finishedAfterAll(report("Stopped")))
check("an address the Mac no longer lists, unknown to the tailnet, counts for nothing", says(.unknownDevice, at("100.64.0.2", remembered: true)) == nil && says(.offline, at("100.64.0.2", remembered: true)) == .macOffline)
check("the same port closed is the same by either road", R.classify(.posix(ECONNREFUSED), candidate: mini, usedTunnel: true) == says(.refused))
check("the Mac's own answers come before the tailnet's, the tailnet's before silence", R.worst([.macOffline, .revoked]) == .revoked && R.worst([.notListening, .remoteOff]) == .remoteOff
      && R.worst([.noAnswer, .macOffline]) == .macOffline && R.worst([.vpnOff, .blocked]) == .blocked && R.worst([.notOnTailnet, .notListening]) == .notListening)
check("every failure has a place in the order", R.Failure.allCases.allSatisfy(R.priority.contains) && R.priority.count == R.Failure.allCases.count)
func words(_ f: R.Failure) -> String { RemoteCopy.dialFailure(f, mac: "Mini", candidate: mini, vpnName: "Tailscale", device: "iPhone") }
check("offline", words(.macOffline) == "Tailscale says Mini is offline. Wake it and check that Tailscale is on there, then tap Mini.")
check("Ship not open, or Remote Access off", words(.notListening) == "Mini is on, but Ship isn’t open there or isn’t letting devices connect. Open Ship on the Mac, then tap Mini.")
check("another tailnet", words(.notOnTailnet) == "Mini isn’t on the tailnet this iPhone is signed in to. Sign in to the same one on both, then tap Mini.")
check("access rules, with the port to allow", words(.blocked) == "Mini is on your tailnet, but doesn’t let this iPhone in. Check your tailnet’s access rules and the Mac’s firewall: they have to allow port 7455.")
check("no Tailscale here", words(.noRoad) == "This iPhone isn’t connected to Tailscale. Connect it, then tap Mini.")
let pairing: [R.Failure] = [.macOffline, .notOnTailnet, .blocked, .signInAgain, .needsApproval, .noRoad]
let pairWords = pairing.map { RemoteCopy.pairingFailure($0, mac: "Mini", port: 7455, device: "iPhone") }
check("pairing's words: each its own, none of a row to tap", Set(pairWords).count == pairing.count && !pairWords.contains { $0.contains("tap ") })

// MARK: Opening Ship

check("opening Ship: the last Mac, while it is saved", LaunchConnect.target(on: true, lastMac: "A", saved: ["B", "A"], openedByLink: false) == "A")
check("not when turned off, forgotten, never connected, or opened by a link", LaunchConnect.target(on: false, lastMac: "A", saved: ["A"], openedByLink: false) == nil
      && LaunchConnect.target(on: true, lastMac: "A", saved: ["B"], openedByLink: false) == nil && LaunchConnect.target(on: true, lastMac: nil, saved: ["B"], openedByLink: false) == nil
      && LaunchConnect.target(on: true, lastMac: "A", saved: ["A"], openedByLink: true) == nil)
let d = UserDefaults(suiteName: "ship.check.tailnet.\(getpid())")!
let unset = LaunchConnect.isOn(d); d.set(false, forKey: LaunchConnect.key); let off = LaunchConnect.isOn(d); d.removePersistentDomain(forName: "ship.check.tailnet.\(getpid())")
check("on unless turned off", unset && !off)

print(failures == 0 ? "all ok" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
