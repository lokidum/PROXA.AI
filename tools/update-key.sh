#!/bin/bash
# The update signing key. Owner only, once, on the owner's own Mac.
#
#   tools/update-key.sh                         Prints these instructions. Generates nothing.
#   tools/update-key.sh generate /abs/path/key  Makes a new Ed25519 key pair. The private key goes to a NEW
#                                               file at that absolute path, outside this repository, with
#                                               mode 0600. It is never printed. The public key is printed
#                                               for PROXA_UPDATE_PUBLIC_KEY.
#
# Keep the private key offline (for example on an encrypted USB drive), make one backup in a second safe
# place, and never commit, upload or paste it. Every release is signed with it (tools/update-sign.sh). If it
# is lost, installed copies cannot verify a new key, so every person must update by hand once from the
# download page; if it leaks, an attacker who also controls the GitHub release could pass the manifest check
# (the Developer ID and notarisation checks still stand). See docs/Build.md, "Publishing an update".
set -eu
cd "$(dirname "$0")/.."

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; }

if [[ $# -eq 0 ]]; then usage; exit 0; fi
if [[ $# -ne 2 || "$1" != generate ]]; then usage >&2; exit 2; fi
target=$2
case "$target" in
    /*) ;;
    *) echo "Give an absolute path for the key, outside this repository." >&2; exit 2 ;;
esac
repo=$(pwd -P)
folder=$(cd "$(dirname "$target")" 2>/dev/null && pwd -P) || { echo "The folder for the key must already exist." >&2; exit 2; }
case "$folder/" in
    "$repo/"*) echo "Refused: that path is inside the repository. Choose a folder outside it." >&2; exit 2 ;;
esac
path="$folder/$(basename "$target")"
if [[ -e "$path" || -L "$path" ]]; then
    echo "Refused: a file already exists there. An existing key is never overwritten." >&2
    exit 2
fi
mkdir -p build.nosync
swiftc -O -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/UpdateCheck.swift core/UpdateManifest.swift \
    tools/UpdateSigner.swift tools/UpdateSignTool.swift -o build.nosync/update-sign-tool
umask 077
build.nosync/update-sign-tool generate "$path"
