import os, sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import module

M = [
    ('no tag over the header', 'Sources/StreamProtocol/CameraLane.swift', 'using: key, nonce: n, authenticating: h)', 'using: key, nonce: n)'),
    ('a packet twice', 'Sources/StreamProtocol/CameraLane.swift', 'let counter = p.take(UInt64.self, &at), !wasSeen(counter),', 'let counter = p.take(UInt64.self, &at),'),
    ('any lane', 'Sources/StreamProtocol/CameraLane.swift', 'guard p.take(UInt32.self, &at) == lane, let', 'guard p.take(UInt32.self, &at) != nil, let'),
    ('the window forgets 64', 'Sources/StreamProtocol/CameraLane.swift', 'else if by >= 64 { seen = (0, seen.0 << (by - 64)) }', 'else if by >= 64 { seen = (0, 0) }'),
    ('200 behind taken', 'Sources/StreamProtocol/CameraLane.swift', 'if back >= 128 { return true }', 'if back >= 200 { return true }; if back >= 128 { return false }'),
    ('one part more', 'Sources/StreamProtocol/CameraLane.swift', 'guard count > 0, count <= CameraLane.maxParts else', 'guard count > 0, count <= CameraLane.maxParts + 1 else'),
    ('an empty part', 'Sources/StreamProtocol/CameraLane.swift', 'index < count, d.count > at,', 'index < count, d.count >= at,'),
    ('the pace never narrows', 'Sources/StreamProtocol/CameraSending.swift', 'if stretch > 0.04 {', 'if stretch > 40 {'),
    ('a standing line ignored', 'Sources/StreamProtocol/CameraSending.swift', 'if now >= heldUntil, line > Self.stands || loss > 0.1 {', 'if now >= heldUntil, loss > 0.1 {'),
    ('the pictures fill it all', 'Sources/StreamProtocol/CameraSending.swift', 'static let fills = 0.75', 'static let fills = 1.3'),
    ('it never grows', 'Sources/StreamProtocol/CameraSending.swift', 'static let grow = 1.07', 'static let grow = 1.0'),
    ('a refresh for every report', 'Sources/StreamProtocol/CameraSending.swift', 'else { return }\n        if let s = sent, inFlight ||', 'else { return }\n        if let s = sent, false, inFlight ||'),
    ('two packets at once', 'Sources/StreamProtocol/CameraSending.swift', 'credit = min(credit + (now - (at ?? now)) * rate, 1)', 'credit = min(credit + (now - (at ?? now)) * rate, 9_000)'),
    ('old parts behind a whole picture', 'Sources/StreamProtocol/CameraSending.swift', '        if parts[0].flags & LanePart.key != 0 { line = []; again = [] }\n', ''),
    ('the next taken at any time', 'Sources/StreamProtocol/CameraSending.swift', '* 8 / Double(pace) < 0.02', '* 8 / Double(pace) < 20'),
    ('asked for twice, sent twice', 'Sources/StreamProtocol/CameraSending.swift', 'if !again.contains(p) { again.append(p) }', 'again.append(p)'),
    ('silent never', 'Sources/StreamProtocol/CameraSending.swift', 'heardAt.map { now - $0 > 1 }', 'heardAt.map { now - $0 > 100 }'),
    ('too weak never said', 'Sources/StreamProtocol/CameraSending.swift', 'now - f > 4 { tooWeak = true }', 'now - f > 4 { tooWeak = false }'),
    ('up two rungs', 'Sources/StreamProtocol/Camera.swift', '* 5 / 4 { return r - 1 }', '* 5 / 4 { return 0 }'),
    ('up at once', 'Sources/StreamProtocol/Camera.swift', 'ladder[r - 1].from * 5 / 4', 'ladder[r - 1].from'),
]
sys.exit(0 if module.mutate("camera-lane", M, sys.argv[1]) else 1)
