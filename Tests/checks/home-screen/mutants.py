"""Mutants of HomeLayout.swift and HomePolicy.swift: each changes one of them in one place, is compiled with the
check and must make it fail. usage: mutants.py WORKTREE"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import module
L, P = "HomeLayout", "HomePolicy"
MUTANTS = [
    (L, "the deck on the fold", "let top = crease.bottom + Self.foldGap", "let top = crease.top"),
    (L, "the lid down to the fold's far side", "crease.top - head - Self.foldGap", "crease.bottom - head"),
    (L, "the book's page across the fold", "let left = band.maxX + Self.foldGap", "let left = band.minX"),
    (L, "the leading page across the fold", "band.minX - Self.foldGap - margin", "band.maxX - margin"),
    (L, "a phone sideways as a column", "size.width >= 560 {", "size.width >= 1000 {"),
    (L, "a column as wide as an iPad", "min(size.width - 2 * margin, Self.widestColumn)", "size.width - 2 * margin"),
    (L, "the laptop's horizon as elsewhere", "return (insets.top + stage.minY + stage.height * 0.56) / max(1, full.height)", "return 0.44"),
    (L, "the sun in the middle of a book", "shape == .pages ? (insets.leading", "shape == .lid ? (insets.leading"),
    (L, "the porthole over the crease", "insets.top + stage.maxY - center.y : .infinity", "CGFloat.infinity : .infinity"),
    (L, "the porthole in the middle of the screen", "CGPoint(x: insets.leading + stage.midX", "CGPoint(x: full.width / 2"),
    (L, "the cover's horizon as a phone's", "full.height < 740 ? 0.36 : 0.44", "0.44"),
    (L, "a form under the keyboard", "var formOnStage: Bool { shape == .lid }", "var formOnStage: Bool { false }"),
    (L, "tiles on the laptop's lower half", "guard shape != .lid, !short", "guard !short"),
    (L, "tiles on a short screen", "guard shape != .lid, !short", "guard shape != .lid"),
    (L, "one tile across", "return fit > 1 ? fit : 0", "return fit"),
    (L, "a picture past its room", "room.width / room.height > aspect ?", "room.width / room.height < aspect ?"),
    (P, "a failed try forgotten", "if failed { return .unreachable(last: last) }", ""),
    (P, "an old list believed", "if tailnet.isConnected, let listed {", "if let listed {"),
    (P, "online without being listed", "{ return .known(last: last) }", "{ return .online }"),
    (P, "the app's tunnel ignored", "if appOn || tailnet.isConnected", "if tailnet.isConnected"),
    (P, "looking for ever", "tailnet == .starting ? .looking : .tailscaleOff", ".looking"),
    (P, "yellow for a Mac that is off", ".looking, .unreachable, .known, .tailscaleOff: return .quiet",
     ".looking, .known, .tailscaleOff: return .quiet\n        case .unreachable: return .needsYou"),
    (P, "the same weekday a week ago", "days < 7 ?", "days < 8 ?"),
    (P, "a day in the future", "if days <= 0 {", "if days == 0 {"),
    (P, "hours for days", "from: calendar.startOfDay(for: date)", "from: date"),
    (P, "the first opened, not the last", "last > best!.last", "last < best!.last"),
    (P, "the one being opened stays below", "if let opening, let mac", "if false, let opening, let mac"),
    (P, "a stranger's Mac first", "best?.id ?? saved.first?.id ?? macs.first?.id", "best?.id ?? macs.first?.id"),
    (P, "online when any is listed", "mine.contains(where: \\.online)", "true"),
    (P, "connect again though the app carries it", "if state == .off, appOn {", "if false {"),
    (P, "the first run stops at Tailscale", "case .connected: return .choose", "case .connected: return .tailscale"),
    (P, "progress as a note", "return !(opening && [", "return !(false && ["),
    (P, "the line of rest as a note", "!idle.contains(status) else", "true else"),
]
module.mutate("home-screen", [(name, f"iOSClient/{file}.swift", old, new) for file, name, old, new in MUTANTS], sys.argv[1])
