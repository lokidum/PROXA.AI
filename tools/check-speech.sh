#!/bin/bash
set -eu
app="${1:-$HOME/Applications/Proxa.app}"
exe="$app/Contents/MacOS/Proxa"
work=$(mktemp -d)
trap 'rm -f "$work"/sample.aiff && rmdir "$work"' EXIT
status=0
check_fixture() {
    local label="$1" code
    shift
    if "$exe" --speech-fixture "$@"; then
        echo "$label matched"
    else
        code=$?
        if [ "$code" = 10 ]; then
            echo "$label cancelled safely, exact phrase unconfirmed"
        else
            echo "$label failed with code $code"
        fi
        if [ "$status" = 0 ] || [ "$status" = 10 ]; then status=$code; fi
    fi
}
check_fixture "Time" "$app/Contents/Resources/VoiceCheck.aiff"
for phrase in "Stop" "Proxa stop" "Open the text editor"; do
    say -v Karen -o "$work/sample.aiff" "$phrase"
    expected=--expect-stop
    if [ "$phrase" = "Proxa stop" ]; then expected=--expect-wake-stop; fi
    if [ "$phrase" = "Open the text editor" ]; then expected=--expect-editor; fi
    check_fixture "$phrase" "$work/sample.aiff" "$expected"
done
if [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ]; then
    # Hold the recording constant across readers and delivery speeds.
    short="$app/Contents/Resources/ShortStopCheck.aiff"
    check_fixture "General Stop (accelerated)" "$short" --expect-stop
    check_fixture "Drive Stop (accelerated)" "$short" --drive-recognition --expect-stop
    check_fixture "General Stop (paced)" "$short" --paced --expect-stop
    check_fixture "Drive Stop (paced)" "$short" --paced --drive-recognition --expect-stop
    wake="$app/Contents/Resources/StopCheck.aiff"
    check_fixture "General Proxa stop (accelerated)" "$wake" --expect-wake-stop
    check_fixture "Drive Proxa stop (accelerated)" "$wake" --drive-recognition --expect-wake-stop
    check_fixture "General Proxa stop (paced)" "$wake" --paced --expect-wake-stop
    check_fixture "Drive Proxa stop (paced)" "$wake" --paced --drive-recognition --expect-wake-stop
    check_fixture "Practice Proxa stop" "$wake" --practice-recognition --expect-wake-stop
    check_fixture "Rolling time" "$app/Contents/Resources/VoiceCheck.aiff" --rolling-captions
    check_fixture "Rolling Proxa stop (final transcript)" "$wake" --rolling-captions --expect-wake-stop
fi
exit "$status"
