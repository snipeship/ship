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

**Black, and the laptop's screen filled** (2026-12-22, the owner, of a photo of the Duo half-folded: "notice the blue
borders/etc., which make it feel like it's not a real laptop"; "can we have a fully black theme"; then "no need for a
laptop-style frame, which would give us less screen space"). The blue was `StreamBackdrop`, the shown window's colours.
- Black, a tenth theme: every ground 0, no hue in any surface, the keyboard's metal and Space Black near black in it, and
  no window colour behind the controls whatever that switch says (`Look.takesWindowColour`).
- Half-folded, the picture goes to the edges of the upper half: 669x455 pt, was 653x439. What a picture of another shape
  leaves is black in every theme. The keyboard's metal comes up over the fold's band to meet it, so no strip is empty.
- Look and feel, Laptop screen, Fill the screen (`Sill.fillScreen`, on): off gives the 8 pt margin back, for the corners.
  The recording and microphone marks stand 8 pt further in when it is on.

Checked: themes (155; 18 of 18 mutants), duo, full-screen, tour, repo-rules, and an iOS build. Installed on the
Duo as build 10 the same day; not looked at on it yet.
