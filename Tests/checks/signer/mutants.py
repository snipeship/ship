#!/usr/bin/env python3
"""One-place mutants of Scripts/signer.sh and of make-app.sh's use of it; each must fail run.sh."""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
OUT = os.path.join(ROOT, ".build", "checks", "signer")
SIGNER, APP = "Scripts/signer.sh", "Scripts/make-app.sh"
MUTANTS = [
    ("any valid identity will do", SIGNER, "END { exit !found }'", "END { exit 0 }'"),
    ("part of a name is enough", SIGNER, "substr($0, at) == want", "index($0, substr(want, 1, length(want) - 1))"),
    ("the installed signer is ignored", SIGNER, 'if [ -n "$2" ]; then', "if false; then"),
    ("the last identity when none is installed", SIGNER, "{ print $2; exit }'\n    fi", "{ last = $2 } END { print last }'\n    fi"),
    ("the row's number, not its hash", SIGNER, "{ print $2; found = 1; exit }", "{ print $1; found = 1; exit }"),
    ("the issuer's field, not the leaf's", SIGNER, "'s/.*certificate leaf", "'s/.*certificate 1"),
    ("the finished app is not checked", APP, '! codesign --verify -R="$installed_requirement" "$app"', "false"),
    ("the first identity again", APP, 'pick_identity "$(security', 'awk \'/"Apple Development: / { print $2 }\' <<<"$(security'),
]
caught = 0
for title, path, old, new in MUTANTS:
    source = open(os.path.join(ROOT, path)).read()
    if source.count(old) != 1:
        sys.exit(f"mutant '{title}': its text occurs {source.count(old)} times in {path}")
    mutant = os.path.join(OUT, "mutant.sh")
    with open(mutant, "w") as f:
        f.write(source.replace(old, new))
    env = dict(os.environ, **{"SIGNER" if path == SIGNER else "MAKE_APP": mutant})
    failed = subprocess.run([os.path.join(HERE, "run.sh")], env=env, capture_output=True).returncode != 0
    caught += failed
    print(("caught  " if failed else "MISSED  ") + title)
print(f"{caught} of {len(MUTANTS)} mutants caught")
sys.exit(caught != len(MUTANTS))
