#!/bin/bash
set -eu
app="${1:-$HOME/Applications/Proxa.app}"
exe="$app/Contents/MacOS/Proxa"
work=$(mktemp -d)
trap 'rm -f "$work"/sample.aiff && rmdir "$work"' EXIT
"$exe" --speech-fixture "$app/Contents/Resources/VoiceCheck.aiff"
echo "Time matched"
for phrase in "Stop" "Proxa stop" "Open the text editor"; do
    say -v Karen -o "$work/sample.aiff" "$phrase"
    expected=--expect-stop
    if [ "$phrase" = "Open the text editor" ]; then expected=--expect-editor; fi
    "$exe" --speech-fixture "$work/sample.aiff" "$expected"
    echo "$phrase matched"
done
if [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ]; then
    "$exe" --speech-fixture "$app/Contents/Resources/VoiceCheck.aiff" --rolling-captions
    "$exe" --speech-fixture "$app/Contents/Resources/StopCheck.aiff" --rolling-captions --expect-stop
    echo "Rolling captions matched generated speech including spoken Stop"
fi
