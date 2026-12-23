"""Mutants of AeroSpacePlan.swift and Workspaces.swift: each changes one place, is compiled with the check and must make it fail.
usage: mutants.py WORKTREE"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import module
A, W = "Sources/SillHost/AeroSpacePlan.swift", "Sources/StreamProtocol/Workspaces.swift"
sys.exit(0 if module.mutate("workspaces", [
    ("a workspace moved the way that blanks the other screen", A, 'command: ["summon-workspace", "--", space], orElse: alone', 'command: ["move-workspace-to-monitor", "--workspace", space, String(to)], orElse: alone'),
    ("summoned without the monitor's focus", A, '            steps.append(Step(command: ["focus-monitor", "--", String(to)]))\n', ''),
    ("a held workspace's window left behind", A, 'orElse: alone', 'orElse: nil'),
    ("the window without the keys", A, 'if let window { steps.append', 'if let window, window == 0 { steps.append'),
    ("sent, and the keys gone with it", A, 'Step(command: ["focus-monitor", "--", String(from)], needed: false)', 'Step(command: ["focus-monitor", "--", String(to)], needed: false)'),
    ("a window out of sight before one in sight", A, 'return s.visible ? 0 : 1', 'return s.visible ? 1 : 0'),
    ("a minimized window chosen", A, '$0.bundleID == bundleID && !$0.away', '$0.bundleID == bundleID'),
    ("floating taken for tiled", A, 'layout.hasSuffix("tiles") || ', 'layout == "floating" || layout.hasSuffix("tiles") || '),
    ("the one in front not put back in front", A, 'if let s = kept.shown, state.space(s) != nil', 'if let s = kept.shown, state.space(s) != nil, missing.isEmpty'),
    ("one refused stops the rest", A, 'command: ["summon-workspace", "--", $0], needed: false', 'command: ["summon-workspace", "--", $0], needed: true'),
    ("a gone Virtual Desktop forgets", A, 'guard let m = state.monitor(named: display) else { return nil }', 'guard let m = state.monitor(named: display) else { return Kept() }'),
    ("half an answer believed", A, '!ss.isEmpty, ss.count == s.count', '!ss.isEmpty'),
    ("sending offered with no Virtual Desktop", A, 'sendsTo: there ? ', 'sendsTo: true ? '),
    ("every empty workspace listed", W, '!$0.windows.isEmpty || $0.shown == true', '$0.name != ""'),
    ("an app's name before the workspace's", W, 'return 2 }', 'return 0 }'),
    ("an empty one found by a part", W, 'guard !w.windows.isEmpty else { return nil }', ''),
], sys.argv[1]) else 1)
