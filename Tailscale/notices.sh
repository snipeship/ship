#!/bin/bash
# Writes NOTICES.txt: the licences of all the code in the library, which has to come with the app that carries it. Run it after changing go.mod or tags, and commit the result.
#   Tailscale/notices.sh [--check]    --check only compares, and fails when NOTICES.txt is stale
set -euo pipefail
cd "$(dirname "$0")"
new="$(mktemp)"; trap 'rm -f "$new"' EXIT
{
    echo "Ship contains Tailscale's library and the open-source code it is built on. Ship is not made by Tailscale Inc. Their licences follow."
    # As the iPhone's library is built, without cgo's C compiler: go list only reads.
    GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go list -mod=readonly -deps -tags "$(cat tags)" \
        -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}}|{{.Dir}}|{{$.Dir}}{{end}}{{end}}' ./bridge | sort -u | while IFS='|' read -r module root dir; do
        # A package may carry a licence of its own beside its module's: from its folder up to the module's.
        while :; do
            for f in "$dir"/LICENSE* "$dir"/LICENCE* "$dir"/COPYING* "$dir"/NOTICE* "$dir"/PATENTS*; do
                case "$f" in *.go) ;; *) [ ! -f "$f" ] || echo "$module|$root|${f#"$root/"}" ;; esac
            done
            [ "$dir" != "$root" ] || break
            dir="$(dirname "$dir")"
        done
    done | sort -u | while IFS='|' read -r module root f; do printf '\n\n======== %s: %s\n\n' "$module" "$f"; cat "$root/$f"; done
    printf '\n\n======== Go %s\n\n' "$(sed -n 's/^go //p' go.mod)"; cat "$(go env GOROOT)/LICENSE"
} > "$new"
if [ "${1:-}" = --check ]; then cmp -s "$new" NOTICES.txt || { echo "Tailscale/NOTICES.txt is stale: run Tailscale/notices.sh" >&2; exit 1; }; echo "NOTICES.txt is current"; exit 0; fi
cp "$new" NOTICES.txt; echo "NOTICES.txt: $(grep -c '^======== ' NOTICES.txt) texts"
