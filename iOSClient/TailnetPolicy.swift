import Foundation

/// Ship's own connection to a tailnet, as rules and words (no Tailscale code here: TailnetNode has it). Pure:
/// Foundation only, held by Tests/checks/tailnet.
///
/// The phone joins the tailnet from inside Ship, as a device of its own, with no VPN profile: Tailscale's own library
/// runs in the app and only Ship's connection to the Mac goes through it. The person signs in once, on Tailscale's
/// own page.
enum TailnetState: Equatable {
    /// Never turned on, or signed out.
    case off
    /// Coming up: the library starts, or reaches Tailscale.
    case starting
    /// Waiting for the person on Tailscale's sign-in page. `again`: this device was signed in before and its key ran out.
    case needsSignIn(again: Bool)
    /// Signed in; an admin of the tailnet has to let the device in.
    case needsApproval
    /// On the tailnet, under this name and address.
    case connected(name: String, address: String)
    /// It could not start or went down for good; the words say why.
    case failed(String)

    var isConnected: Bool { if case .connected = self { return true } else { return false } }
}

/// How the last connection to a Mac runs through the tailnet.
enum TailnetPath: Equatable {
    case unknown
    /// Straight to the Mac.
    case direct
    /// Through another device of the tailnet.
    case peerRelay
    /// Through Tailscale's relay in this city or region: slower.
    case relayed(String)
}

/// A Mac the tailnet lists, to choose from instead of typing its address.
struct TailnetMac: Identifiable, Equatable {
    var id: String { address }
    let name: String
    let address: String
    let online: Bool
}

/// What Tailscale's library says of itself, polled (TailnetLibrary): `state` is its own word for it.
struct TailnetReport: Equatable, Decodable {
    var state: String
    /// Tailscale's sign-in page, while a sign-in waits.
    var authURL: String?
    /// This device was signed in before.
    var haveKey: Bool
    var name: String?
    var address: String?
    var peers: [Peer]?
    var error: String?

    struct Peer: Equatable, Decodable {
        var host: String?
        var dnsName: String?
        var os: String?
        var address: String
        var online: Bool
        /// Packets went either way lately: only then do the next three mean anything.
        var active: Bool
        var direct: Bool
        var peerRelay: Bool
        /// The place of Tailscale's relay it would use.
        var relay: String?
    }
}

/// TailnetNode's rules.
enum TailnetPolicy {
    /// A node on the tailnet that comes up again (a fresh one after the background, a network that changed) still reads as connected
    /// for this long: the dials wait for it, and a word that flickers would say less than the truth.
    static let swapGrace = 8.0
    /// Without a step forward for this long, the words say that Tailscale cannot be reached. The node goes on trying.
    static let patience = 20.0
    /// How often the library is asked: while something is about to change, and once it runs.
    static func pollInterval(_ state: TailnetState) -> Double { state.isConnected ? 5 : 1 }

    static let unreachable = "Ship couldn’t reach Tailscale. Check this device’s connection. Ship keeps trying."
    static let noKeychain = "Ship couldn’t read its Tailscale key. Unlock this device, then try again."

    /// The state a report means. `was`: the state shown now. `waited`: seconds since the last step forward (a report that said connected, or
    /// that waited for a person; a tap; the return to the foreground).
    static func state(_ r: TailnetReport, was: TailnetState, waited: Double) -> TailnetState {
        switch r.state {
        case "Running":
            if let address = r.address, !address.isEmpty { return .connected(name: r.name ?? "", address: address) }
        case "NeedsMachineAuth":
            return .needsApproval
        case "NeedsLogin":
            // Signed in once: the key ran out, or an admin removed the device. A first sign-in waits for its page, which comes a moment later.
            if r.haveKey { return .needsSignIn(again: true) }
            if r.authURL?.isEmpty == false || was == .needsSignIn(again: false) { return .needsSignIn(again: false) }
        default: break
        }
        if was.isConnected, waited < swapGrace { return was }
        return waited < patience ? .starting : .failed(unreachable)
    }

    /// Whether a person who closed the page of a first sign-in had finished it: the library hears of it a moment later, and until then
    /// all it shows is that the page is spent, or a key.
    static func finishedAfterAll(_ r: TailnetReport) -> Bool {
        switch r.state {
        case "Running", "NeedsMachineAuth", "Starting": return true
        case "NeedsLogin": return r.haveKey || r.authURL?.isEmpty != false
        default: return false
        }
    }

    /// Whether a report is a step forward: connected, or waiting for a person and not for the network.
    static func settled(_ s: TailnetState) -> Bool {
        switch s {
        case .connected, .needsSignIn, .needsApproval: return true
        case .off, .starting, .failed: return false
        }
    }

    /// The page to open: Tailscale's, over TLS, and only for a person who asked (`asked`: a tap on Connect or Try again), never by itself at launch.
    static func page(_ r: TailnetReport, asked: Bool) -> URL? {
        guard asked, r.state == "NeedsLogin", let text = r.authURL, let url = URL(string: text), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// The node as a dial needs to know it. `expected`: it runs, or is about to with its key.
    static func forDial(_ r: TailnetReport?, expected: Bool) -> RemoteDialPolicy.Node {
        guard expected else { return .off }
        switch r?.state {
        case "NeedsLogin"?: return r?.haveKey == true ? .needsSignIn : .off
        case "NeedsMachineAuth"?: return .needsApproval
        default: return .up
        }
    }

    /// The Macs of the tailnet: online first, then by name. A name two of them share, or an empty one, gives way to the tailnet's own (which is unique),
    /// without its domain.
    static func macs(_ peers: [TailnetReport.Peer]) -> [TailnetMac] {
        let macs = peers.filter { $0.os == "macOS" }
        func own(_ p: TailnetReport.Peer) -> String { p.host.map { $0.hasSuffix(".local") ? String($0.dropLast(6)) : $0 } ?? "" }
        return macs.map { p in
            var name = own(p)
            if name.isEmpty || macs.filter({ own($0).lowercased() == name.lowercased() }).count > 1 {
                name = p.dnsName?.split(separator: ".").first.map(String.init) ?? name
            }
            return TailnetMac(name: name.isEmpty ? p.address : name, address: p.address, online: p.online)
        }.sorted { a, b in
            if a.online != b.online { return a.online }
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.address < b.address : order == .orderedAscending
        }
    }

    /// The road of a session that runs through the node with the Mac at `host` (nil: no such session).
    static func path(_ peers: [TailnetReport.Peer], to host: String?) -> TailnetPath {
        guard let host = host.map({ $0.lowercased() }),
              let p = peers.first(where: { $0.address == host || $0.dnsName?.lowercased() == host }), p.active else { return .unknown }
        if p.direct { return .direct }
        return p.peerRelay ? .peerRelay : .relayed(p.relay ?? "")
    }
}

enum TailnetCopy {
    static let connect = "Connect to Tailscale"
    static let useApp = "Use the Tailscale App Instead"
    static let signOut = "Sign Out of Tailscale"
    /// On the first screen, under its title.
    static let promise = "Ship joins your tailnet by itself. There is no VPN to turn on."
    static let notAffiliated = "Ship is not made by Tailscale Inc."

    /// The capsule on the home screen, and Settings' first line.
    static func short(_ state: TailnetState) -> String {
        switch state {
        case .off: return connect
        case .starting: return "Connecting to Tailscale…"
        case .needsSignIn(let again): return again ? "Sign in to Tailscale again" : "Sign in to Tailscale"
        case .needsApproval: return "Waiting for approval"
        case .connected: return "Tailscale connected"
        case .failed: return "Tailscale isn’t connected"
        }
    }

    /// One sentence on what to do next; nil when there is nothing to do.
    static func detail(_ state: TailnetState, device: String) -> String? {
        switch state {
        case .off, .starting, .connected: return nil
        case .needsSignIn(let again):
            return again ? "Tailscale signs devices out after a while. Sign in again to reach your Mac."
                : "Finish signing in on Tailscale’s page."
        case .needsApproval: return "An admin of your tailnet has to approve this \(device). Ship connects by itself once they do."
        case .failed(let why): return why
        }
    }

    static func path(_ path: TailnetPath) -> String? {
        switch path {
        case .unknown: return nil
        case .direct: return "Direct"
        case .peerRelay: return "Through one of your devices"
        case .relayed(let place): return place.isEmpty ? "Relayed" : "Relayed through \(place)"
        }
    }
}
