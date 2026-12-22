# Which identity signs Ship for Mac. Sourced by Scripts/make-app.sh; Tests/checks/signer checks it.
#
# macOS keeps Ship's permissions and pairing for one signer: its designated requirement names the certificate's common
# name. This Mac has identities of more than one team, and "the first valid one" becomes another team's on the day the
# right certificate expires (2026-12-24). So a build is signed by whoever signed the installed Ship, or not at all.

# The common name a designated requirement asks of the leaf certificate, "" when it names none (ad hoc).
#   signer_of 'designated => identifier "…" and … certificate leaf[subject.CN] = "Apple Development: …" …'
signer_of() {
    printf '%s\n' "$1" | sed -n 's/.*certificate leaf\[subject\.CN\] = "\([^"]*\)".*/\1/p' | head -n 1
}

# The SHA-1 of the identity to sign with, from `security find-identity -v -p codesigning`'s output ($1), given the name
# that signed the installed Ship ($2, "" when there is none): that name's, exactly, or status 1 when it has no valid
# certificate. With no installed Ship, the first Apple Development identity, or nothing.
pick_identity() {
    if [ -n "$2" ]; then
        printf '%s\n' "$1" | awk -v want="\"$2\"" '
            { at = index($0, "\""); if (at && substr($0, at) == want) { print $2; found = 1; exit } }
            END { exit !found }'
    else
        printf '%s\n' "$1" | awk '/"Apple Development: / { print $2; exit }'
    fi
}
