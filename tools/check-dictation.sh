#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'find "$work" -type f -delete; rmdir "$work"' EXIT
swiftc -D DEBUG -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$work/check"
sample() {
    say -v Karen -o "$work/$1.aiff" "$2" || say -v Samantha -o "$work/$1.aiff" "$2"
    afconvert -f WAVE -d LEI16@48000 -c 1 "$work/$1.aiff" "$work/$1.wav"
}
sample draft 'Draft the meeting starts at nine tomorrow. [[slnc 4000]]'
sample interrupt 'Draft the meeting starts [[slnc 200]] Proxa stop. [[slnc 4000]]'
sample held 'What time is it? [[slnc 250]]'
sample change 'Change Tuesday to Thursday. [[slnc 7500]]'
sample words 'Show vocabulary. [[slnc 4000]]'
for number in one two three four five; do
    sample "$number" "Choose $number. [[slnc 5000]]"
done
sample window-controls 'Show window controls. [[slnc 5000]]'
sample window-one 'Choose number one. [[slnc 5000]]'
sample window-two 'Choose number two. [[slnc 5000]]'
sample scan-panels 'Scan panels. [[slnc 5000]]'
sample image 'Read an image. [[slnc 5000]]'
sample plan 'Create a plan draft good morning then new line then draft welcome back. [[slnc 5000]]'
sample paused 'Plan. [[slnc 200]] Draft hello then new line then draft world. [[slnc 5000]]'
sample transfer 'Insert draft. [[slnc 5000]]'
sample scan-window 'Scan window controls. [[slnc 5000]]'
sample choose-zoom 'Choose the zoom button. [[slnc 5000]]'
sample choose-minimise 'Choose minimise. [[slnc 5000]]'
sample find 'Find the meeting in the text editor. [[slnc 5000]]'
sample running-apps 'Show running apps. [[slnc 5000]]'
sample scan-apps 'Scan running apps. [[slnc 5000]]'
sample app-route 'Switch to Preview then Finder. [[slnc 5000]]'
sample open-chrome 'Open Chrome. [[slnc 5000]]'
sample chrome-canva 'Chrome open new tab search Canva open link. [[slnc 5000]]'
sample standalone-stop 'Stop. [[slnc 4000]]'
sample open-canva 'Open Canva. [[slnc 5000]]'
sample posters 'Open Canva poster templates. [[slnc 5000]]'
sample presentations 'Open Canva presentation templates. [[slnc 5000]]'
sample grid 'Proxa, show grid. [[slnc 5000]]'
sample move 'Proxa, move right fifty. [[slnc 5000]]'
sample tab 'Proxa, open a new tab. [[slnc 5000]]'
sample news 'Proxa, browse news. [[slnc 5000]]'
sample coach 'Proxa, guide me through Chrome. [[slnc 5000]]'
sample coastal 'Proxa, search for coastal walks. [[slnc 5000]]'
sample next 'Proxa, next. [[slnc 5000]]'
sample wake-stop 'Proxa stop. [[slnc 4000]]'
sample literal-draft 'Draft bus stop. [[slnc 4000]]'
sample paused-draft 'Draft [[slnc 150]] bus stop. [[slnc 4000]]'
sample literal-search 'Search for bus stop. [[slnc 4000]]'
"$work/check" --dictation-test "$work/draft.wav" "$work/interrupt.wav" "$work/held.wav" "$work/change.wav" "$work/words.wav" "$work/one.wav" "$work/two.wav" "$work/three.wav" "$work/four.wav" "$work/five.wav" \
    "$work/window-controls.wav" "$work/window-one.wav" "$work/window-two.wav" "$work/scan-panels.wav" "$work/image.wav" "$work/plan.wav" "$work/paused.wav" "$work/transfer.wav" "$work/scan-window.wav" "$work/choose-zoom.wav" "$work/choose-minimise.wav" "$work/find.wav" \
    "$work/running-apps.wav" "$work/scan-apps.wav" "$work/app-route.wav" \
    "$work/open-chrome.wav" "$work/chrome-canva.wav" "$work/standalone-stop.wav" "$work/open-canva.wav" "$work/posters.wav" "$work/presentations.wav" "$work/grid.wav" "$work/move.wav" "$work/tab.wav" "$work/news.wav" "$work/coach.wav" "$work/coastal.wav" "$work/next.wav" \
    "$work/wake-stop.wav" "$work/literal-draft.wav" "$work/literal-search.wav" "$work/paused-draft.wav"
