"""Mutants of TailnetPolicy, RemoteDialPolicy's roads and LaunchConnect: each must make at least one check FAIL."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import module
T, R, L = "iOSClient/TailnetPolicy.swift", "iOSClient/RemoteDialPolicy.swift", "iOSClient/LaunchConnect.swift"
M = [
    ("connected without an address", T, "if let address = r.address, !address.isEmpty { return", "if let address = Optional(r.address ?? \"\") { return"),
    ("a key that ran out reads as a first sign-in", T, "if r.haveKey { return .needsSignIn(again: true) }", "if r.haveKey { return .needsSignIn(again: false) }"),
    ("a first sign-in before its page", T, "if r.authURL?.isEmpty == false || was", "if true || was"),
    ("no grace for a fresh node", T, "if was.isConnected, waited < swapGrace { return was }", ""),
    ("coming up for ever", T, "return waited < patience ? .starting : .failed(unreachable)", "return .starting"),
    ("a finished sign-in signed out again", T, "return r.haveKey || r.authURL?.isEmpty != false", "return r.haveKey"),
    ("a page left alone counts as done", T, "return r.haveKey || r.authURL?.isEmpty != false", "return true"),
    ("a node that is not up blames the Mac", R, "case .tailnet(.notRunning): return .noRoad", "case .tailnet(.notRunning): return .noAnswer"),
    ("a silent Mac is this device's fault", R, "[.signInAgain, .needsApproval, .notOnTailnet, .noRoad].contains(f)", "[.signInAgain, .needsApproval, .notOnTailnet, .noRoad, .noAnswer].contains(f)"),
    ("the page opens by itself", T, "guard asked, r.state", "guard r.state"),
    ("a page without TLS", T, "url.scheme == \"https\", ", ""),
    ("a page after the sign-in", T, "guard asked, r.state == \"NeedsLogin\", ", "guard asked, "),
    ("every device is a Mac", T, "peers.filter { $0.os == \"macOS\" }", "peers"),
    ("offline Macs first", T, "return a.online }", "return b.online }"),
    ("two Macs of one name", T, ".count > 1", ".count > 9"),
    ("a road before packets went", T, "), p.active else", ") else"),
    ("a relay for a device", T, "p.peerRelay ? .peerRelay : ", ""),
    ("a node counted while off", T, "guard expected else { return .off }", ""),
    ("a sign-in not said to a dial", T, "r?.haveKey == true ? .needsSignIn : .off", ".off"),
    ("the node before the app", R, "(tunnel && Tailscale.isDevice(c.host) ? [Step(candidate: c, road: .system)] : [])\n                + (node == .up && nodeReaches(c.host) && (!plain || Tailscale.isDevice(c.host)) ? [Step(candidate: c, road: .node)] : [])",
     "(node == .up && nodeReaches(c.host) && (!plain || Tailscale.isDevice(c.host)) ? [Step(candidate: c, road: .node)] : [])\n                + (tunnel && Tailscale.isDevice(c.host) ? [Step(candidate: c, road: .system)] : [])"),
    ("names by the app's tunnel", R, "tunnel && Tailscale.isDevice(c.host)", "tunnel && nodeReaches(c.host)"),
    ("the node for any address", R, "node == .up && nodeReaches(c.host)", "node == .up"),
    ("three dials of one Mac", R, " && (!plain || Tailscale.isDevice(c.host))", ""),
    ("a remembered address hides the name", R, "candidates.contains { !$0.remembered && ", "candidates.contains { "),
    ("a node that waits is a road", R, "node == .up && nodeReaches", "node != .off && nodeReaches"),
    ("a second pairing after an answer", R, "case .tls, .tlsAfterReady, .notSill, .goodbye, .noWindowList: return false", "case .tls, .tlsAfterReady, .notSill, .goodbye, .noWindowList: return true"),
    ("a refusal tried again", R, "return ![ECONNREFUSED, ", "return ![EPERM, "),
    ("silence ends the dial", R, "case .timeout, .dns: return true", "case .timeout, .dns: return false"),
    ("offline is silence", R, "case .tailnet(.offline): return .macOffline", "case .tailnet(.offline): return .noAnswer"),
    ("a remembered address blames the tailnet", R, "case .tls, .dns, .tailnet(.unknownDevice): return nil", "case .tls, .dns: return nil"),
    ("opened by a link", L, "guard on, !openedByLink, let", "guard on, let"),
    ("a forgotten Mac", L, ", saved.contains(lastMac) else", " else"),
    ("off unless turned on", L, "== nil ? true :", "== nil ? false :"),
]
module.mutate("tailnet", M, sys.argv[1])
