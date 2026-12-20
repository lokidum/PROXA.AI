#!/bin/bash
# Each trial must run on its own with the target in front.
set -euo pipefail
app=${1:?Supply a signed DEBUG Proxa bundle}
binary="$app/Contents/MacOS/Proxa"
codesign --verify --strict "$app"
[[ -x "$binary" ]] || exit 2
strings "$binary" | grep -Fx -- '--agent-finder-trial' >/dev/null || { echo 'Use a DEBUG build'; exit 2; }
case "${2:-}" in
    finder)
        folder=$(mktemp -d /private/tmp/proxa-finder.XXXXXX)
        printf 'Fictional Proxa test document.\n' > "$folder/ProxaSampleCobalt462.txt"
        open -a Finder "$folder"
        sleep 1.5
        "$binary" --agent-finder-trial "$folder"
        ;;
    notes)
        open -a Notes
        sleep 1.5
        "$binary" --agent-notes-trial
        ;;
    chrome)
        "$binary" --agent-chrome-trial
        ;;
    *) echo 'Choose finder, notes or chrome'; exit 2 ;;
esac
