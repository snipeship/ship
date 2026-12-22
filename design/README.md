# Design sources

- `Packaging/AppIcon.icon` — Ship's icon since 2026-12-21, the Porthole: both
  apps' own icon, an Icon Composer document with no flat original beside it. A
  metal rim, the sun a third under the horizon, its glints on deep water: the
  scene `iOSClient/SeaScene.swift` draws in the app. Front to back it has three
  groups on the hull's blue: the rim (glass; its two turned edges are lit from
  opposite sides, so it reads as metal without bolts), the sun's glints (glass)
  and the view (sea, sun and sky, flat, so the picture stays clean under the
  glass). The rim is 430 of the grid's 512 in radius, so the sea still reads
  at 29 pt. The Dark look is the same view at night, a moon in place of the
  sun, and the Tinted and Clear looks have greys of their own: both are fills in
  `icon.json`, over the same pictures. The document has no plain `fill` beside
  its `fill-specializations`: with one, Icon Composer 27 drew the Dark look on its
  own black instead of the document's blue.
- `theme-icons.py` — writes the seven icons that go with the themes, `Packaging/AppIcon<Theme>.icon`: the same porthole,
  each with its theme's sea and sight. Then `Scripts/app-icon-previews.sh` for the pictures Look and feel shows.
- `AppIcon.svg` — Sill's old icon, only the menu bar glyph's geometry and make-app.sh's fallback now.

- Ship for Mac's icon is the Porthole (`Scripts/make-app.sh` compiles it with `actool` into `Assets.car` and a masked
  `AppIcon.icns` for macOS 14–15; a plain `.icns` shows up on macOS 27 shrunk inside a grey tile), and so is the iOS
  app's primary icon. Render any look of any icon with Icon Composer's command-line tool:

  ```
  "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" \
      Packaging/AppIcon.icon --export-image --output-file out.png --platform iOS \
      --rendition Default --width 1024 --height 1024 --scale 1   # Dark, ClearLight, ClearDark, TintedLight, TintedDark; macOS
  Scripts/app-icon-previews.sh   # the Settings picker's previews of every icon (Default look), from the documents
  ```
- `DMGBackground.svg` — the window of Sill.dmg, the Mac download: 660 x 400
  points of white, an arrow from where Sill.app sits (170, 180) to
  Applications (490, 180) in the app icon's greys, and "To install Sill, drag
  it to Applications." under them. `Scripts/make-dmg.sh` renders it with Quick
  Look at 1x and 2x into one TIFF and puts the icons on it with a `.DS_Store`;
  moving either icon means changing the SVG's arrow and the script's `--item`
  lines together (`Tests/checks/dmg-layout` holds the same numbers). Keep
  every edge white: the window is sized for macOS 27's title bar, so under
  macOS 14's and 15's shorter one it shows 4 points below the picture.
- The menu bar glyph is drawn in code from the same geometry
  (`Sources/SillMenuBar/StatusGlyph.swift`): the iMac outline with the tilted
  iPad, as a template image. `SillMenuBar -SillRenderPreviews <dir>` writes
  `glyphs.png` with every state on light and dark bars.
- `screenshots/`: the App Store's iPad screenshots that the README shows, at
  half size (1032 × 1376, JPEG). Open-source app lists link these files, so
  keep their names.
