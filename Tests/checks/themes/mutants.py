"""Mutants of SeaThemes.swift: each changes it in one place, is compiled with the check and must make it fail.
usage: mutants.py WORKTREE"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import module
MUTANTS = [
    ("an accent as picked, read or not", "t.accent = Tone.readable(Tone.readable(accent, on: row), on: veilTop)", "t.accent = accent"),
    ("an accent judged on the rows alone", "Tone.readable(Tone.readable(accent, on: row), on: veilTop)", "Tone.readable(accent, on: row)"),
    ("contrast without its black", "+ 0.05) / (", "+ 0.0) / ("),
    ("a backlight too dim for its cap", "return Tone.readable(light, on: cap)", "return light"),
    ("the rainbow one colour", "h: 20 + 320 * min(max(across, 0), 1)", "h: 20 + 0 * min(max(across, 0), 1)"),
    ("the rainbow past its end", "320 * min(max(across, 0), 1)", "320 * across"),
    ("Lagoon's water too bright for the headline", "waterTop: 0x14948D", "waterTop: 0x27BDB3"),
    ("Midnight nearly black", "case .midnight: return Scenery(skyTop: 0x000000", "case .midnight: return Scenery(skyTop: 0x050709"),
    ("Black nearly black", "case .black: return Water(hue: 0, chroma: 0, depth: 0,", "case .black: return Water(hue: 0, chroma: 0, depth: 0.2,"),
    ("Black with a colour in it", "case .black: return Water(hue: 0, chroma: 0,", "case .black: return Water(hue: 250, chroma: 0.4,"),
    ("Black's keyboard on grey metal", "case .theme where unlit, .black where unlit:", "case .theme where unlit:"),
    ("Space Black black in every theme", "let unlit = deep == 0", "let unlit = deep < 2"),
    ("a stored theme this build lacks", "raw.flatMap(SeaTheme.init) ?? standard", "raw.flatMap(SeaTheme.init) ?? .midnight"),
    ("the old haptics switch forgotten", "(old == false ? .off : .light)", ".light"),
    ("day at five in the afternoon", "9..<17", "9..<18"),
    ("snow's words white", "(d.ink, d.lightCaps) = (0x1B2126, true)", "(d.ink, d.lightCaps) = (0xF4F6F8, true)"),
    ("sand not known as light", "(d.ink, d.lightCaps) = (0x2E261B, true)", "(d.ink, d.lightCaps) = (0x2E261B, false)"),
    ("snow's metal as light as its keys", "= (0x596066, 0x40474C", "= (0xC9D0D6, 0x40474C"),
]
module.mutate("themes", [(name, "iOSClient/SeaThemes.swift", old, new) for name, old, new in MUTANTS], sys.argv[1])
