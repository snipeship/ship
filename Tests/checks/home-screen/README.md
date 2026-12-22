# `home-screen`

**Checks:** the screens before a Mac is on screen. `HomeLayout`: the shape of each pose (the Duo as a laptop, as a book, flat both ways, its cover both ways, phones both ways, iPads both ways), nothing on the fold's band, stage and deck inside the safe area and apart, the panel and the splash's porthole clear of the fold and on the horizon, the horizon on the upright half, the sun over the stage, forms on the upright half of the laptop only, tiles or rows for the Macs after the first, a picture never larger than its room. `HomePolicy`: which Mac stands first, what each one's state says and never more than Ship knows, how a day is named, the Tailscale capsule, the first run's step, and which status lines are worth a note.

**Compiles:** `HomeLayout.swift`, `HomePolicy.swift`, `DuoPosture.swift`, `TailnetPolicy.swift`, `ConnectionList.swift` and `KeyframeRecovery.swift` (iOSClient). `run.sh --mutants` changes the first two one line at a time.
