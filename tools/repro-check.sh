#!/bin/bash
# Usage: tools/repro-check.sh <new-folder-a> <new-folder-b>
#
# Builds Proxa twice, once into each folder, then compares the file contents and link targets of the two bundles with shasum.
# It does not compare permissions or extended attributes, and both builds run on one Mac with one module cache.
# Give two folders that are not inside each other: nesting is not checked.
# Both folders must not exist yet. Their parent folders must. Nothing is ever deleted: the builds and
# the two manifests stay where they are for you to look at.
#
# No signing identity, notary profile or update key is passed to build.sh, so both bundles carry the
# ad hoc signature only. Two full builds take time and disk space.
#
# Exit status: 0 file contents match, 1 files differ, 2 bad arguments or a build failed.
set -euo pipefail

usage() { echo "Usage: tools/repro-check.sh <new-folder-a> <new-folder-b>" >&2; exit 2; }
[ "$#" -eq 2 ] || usage
for folder in "$1" "$2"; do
    [ -n "$folder" ] || usage
    if [ -e "$folder" ] || [ -L "$folder" ]; then
        echo "Refusing: $folder already exists. Give two folders that do not exist yet." >&2
        exit 2
    fi
done

mkdir -- "$1" || exit 2
mkdir -- "$2" || { echo "The two folders must be different." >&2; exit 2; }
a=$(cd -- "$1" && pwd)
b=$(cd -- "$2" && pwd)
cd -- "$(dirname "$0")/.."

build() {
    env -u PROXA_SIGN_IDENTITY -u PROXA_NOTARY_PROFILE -u PROXA_DMG -u PROXA_UPDATE_PUBLIC_KEY \
        -u PROXA_CHANNEL -u PROXA_AGENT_DEBUG ./build.sh "$1/Proxa.app" || { echo "Build into $1 failed." >&2; exit 2; }
}

# One line for each file: the hash, two spaces, the path inside the bundle. A link is listed by its target.
manifest() {
    (
        cd -- "$1/Proxa.app"
        find . -type f -exec shasum -a 256 {} +
        find . -type l -exec sh -c 'for l; do printf "%-64s  %s\n" "link:$(readlink "$l")" "$l"; done' sh {} +
    ) | LC_ALL=C sort -k 2
}

build "$a"
build "$b"
manifest "$a" > "$a/manifest.txt"
manifest "$b" > "$b/manifest.txt"
[ -s "$a/manifest.txt" ] || { echo "No files found in the first bundle." >&2; exit 2; }

differences=$(awk '
    { at = index($0, "  "); hash = substr($0, 1, at - 1); path = substr($0, at + 2) }
    NR == FNR { first[path] = hash; next }
    !(path in first) { print "only in the second build: " path; next }
    { if (first[path] != hash) print "differs: " path; delete first[path] }
    END { for (path in first) print "only in the first build: " path }
' "$a/manifest.txt" "$b/manifest.txt" | LC_ALL=C sort)

if [ -n "$differences" ]; then
    printf '%s\n' "$differences"
    echo "NOT REPRODUCIBLE: $(printf '%s\n' "$differences" | wc -l | tr -d ' ') files differ."
    exit 1
fi
echo "Both builds: file contents match, $(wc -l < "$a/manifest.txt" | tr -d ' ') files."
