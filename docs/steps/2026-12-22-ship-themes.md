**Themes, and no more ties to Sill (2026-12-22, branch `ship`, after 9df746e5).** The owner: "can we add some cool
themes/etc. and make it more customizeable, so that it feels ***GREAT*** — Also remove all the links to community/etc.
(if there are), so that we are not tied to Sill at all".

**What there is.** Settings, Look and feel (the same page on the home screen and in a session):
- Nine themes: Open Sea (as it was, by the clock or held at an hour), Midnight (true black), Northern Lights, Red Sky,
  Lagoon, Harbor Fog, Violet Hour, Lighthouse, and Your Own, grown from one picked color. A theme is the sea scene, the
  splash, the glass, Settings, the keyboard and the porthole's metal together.
- An accent (the theme's, eight others, or any color), three kinds of glass, and whether the controls take color from
  the Mac's windows.
- The laptop keyboard: four finishes, a backlight (accent or rainbow), key feel, key sounds.
- Eight app icons, one a theme but for Your Own. A theme never changes the icon by itself: iOS puts up an alert each time.

**How.** `SeaThemes.swift` is every colour as numbers, in OKLCH: a theme names its water, and its surfaces keep Open Sea's
steps from deep to light. A picked colour is lightened until it reads. `Look.shared` is observable and `Palette`'s colours
are read through it, so any view redraws when a theme changes. Rule: never keep a Palette colour in a `static let`.

**Found on the way.**
- `Tests/checks/themes` found words under 4.5:1 that looked fine in pictures: accents on the stream's veil, the bar's words
  on snow's metal, fn on sand, the rainbow on Lagoon's caps. The backlight now brightens until it reads on its cap.
- Pictures found what the check then did not hold: the first run's headline on Lagoon's turquoise (now checked, 3:1 for
  large type), and the home card over Red Sky's horizon. Glass softens a tint, so the card has a shade of its own.

**Gone.** Sill's eleven other icons and their credits, the source link under Licenses, `site/`, the sponsor button, the issue
forms, the support address and the links in README. Neither app holds a web link now. What stays: the license and its
copyright line (Apache 2.0, section 4, asks for them), the hidden `sill` names (CLAUDE.md), these notes, and the release
scripts, which nothing here runs and which still name Sill's repository.

**Not tried on a device yet:** the haptics' two strengths and the key sounds; how the glass styles look on the Duo's own
screen; iOS's alert when an icon changes.
