#!/bin/bash
# Who signs Ship for Mac (Scripts/signer.sh), from made-up `security` and `codesign` output. Reads no keychain.
#   Tests/checks/signer/run.sh             run the check
#   Tests/checks/signer/run.sh --mutants   one-place mutants of signer.sh and make-app.sh; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py"; exit; fi
source "${SIGNER:-Scripts/signer.sh}"
make_app="${MAKE_APP:-Scripts/make-app.sh}"
failed=0; count=0
check() {   # what, got, want
    count=$((count + 1))
    if [ "$2" != "$3" ]; then failed=$((failed + 1)); echo "FAILED: $1: got '$2', want '$3'"; fi
}
picked() { local got; if got="$(pick_identity "$1" "$2")"; then echo "$got"; else echo "refused"; fi; }

mac='Apple Development: A Person (MACMACMACM)'
phone='Apple Development: A Person (PHONEPHONE)'
requirement() { echo "identifier \"local.example.mac\" and anchor apple generic and certificate leaf[subject.CN] = \"$1\" and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */"; }
row() { echo "  $1) $2 \"$3\""; }
both="$(row 1 1111 "$mac"; row 2 2222 "$phone"; echo '     2 valid identities found')"
swapped="$(row 1 2222 "$phone"; row 2 1111 "$mac")"
renewed="$(row 1 2222 "$phone"; row 2 1111 "$mac"; row 3 3333 "$mac")"
expired="$(row 1 2222 "$phone"; echo '     1 valid identities found')"
longer="$(row 1 4444 "$mac 2")"
none='     0 valid identities found'

check "the signer of a certificate's requirement" "$(signer_of "$(requirement "$mac")")" "$mac"
check "the signer codesign prints with its prefix" "$(signer_of "designated => $(requirement "$phone")")" "$phone"
check "ad hoc names nobody" "$(signer_of 'cdhash H"0123456789abcdef"')" ""
check "no installed Ship names nobody" "$(signer_of '')" ""
check "the installed Ship's signer, listed first" "$(picked "$both" "$mac")" 1111
check "the installed Ship's signer, listed second" "$(picked "$swapped" "$mac")" 1111
check "after an early renewal, one of the two" "$(picked "$renewed" "$mac")" 1111
check "expired, with another team's still valid" "$(picked "$expired" "$mac")" refused
check "expired, with none left" "$(picked "$none" "$mac")" refused
check "a longer name is another signer" "$(picked "$longer" "$mac")" refused
check "nothing installed: the first" "$(picked "$swapped" "")" 2222
check "nothing installed, no identity: ad hoc" "$(picked "$none" "")" ""

# make-app.sh settles it before it builds, and checks the finished app before it quits or replaces anything.
line() { grep -nF -- "$1" "$make_app" | head -n 1 | cut -d: -f1; }
before() { local a b; a="$(line "$1")"; b="$(line "$2")"; [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] && echo yes || echo no; }
check "the signer is picked before the build" "$(before 'pick_identity "$(security' 'swift build -c release --product SillMenuBar')" yes
check "the new app is checked before Ship is quit" "$(before '! codesign --verify -R="$installed_requirement" "$app"' 'pkill -TERM')" yes
check "the first identity is picked nowhere else" "$(grep -c '"Apple Development: /' "$make_app" || true)" 0
/bin/bash -n "$make_app"; check "make-app.sh parses" "$?" 0

if [ "$failed" -gt 0 ]; then echo "signer: $failed of $count checks FAILED"; exit 1; fi
echo "signer: $count checks passed"
