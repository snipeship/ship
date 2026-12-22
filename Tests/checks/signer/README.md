# `signer`

**Checks:** who signs Ship for Mac: the signer of the installed Ship and nobody else, even when another team's certificate is the first or the only valid one; the first Apple Development identity when no Ship is installed; that make-app.sh settles this before it builds, and checks the finished app before it quits or replaces the running one

**Compiles:** nothing: it sources `Scripts/signer.sh` with made-up `security` and `codesign` output, and reads `Scripts/make-app.sh`

Written on 2026-12-22, two days before the Mac app's certificate expired: from that day the first valid identity on the Mac was the other team's, and a rebuild would have lost Ship its Screen Recording and Accessibility permissions.
