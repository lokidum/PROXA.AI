#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'find "$work" -type f -delete; rmdir "$work"' EXIT
swiftc -j 4 -D DEBUG -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$work/check"
sample() {
    say -v Karen -o "$work/$1.aiff" "$2"
    afconvert -f WAVE -d LEI16@48000 -c 1 "$work/$1.aiff" "$work/$1.wav"
}
sample long 'Proxa stop'
sample short 'Stop'
sample separate 'Search for coastal walks. [[slnc 850]] Stop.'
sample launch 'Open Chrome, Proxa stop.'
sample note 'Draft the meeting is tomorrow, Proxa stop.'
sample tabs 'New tab, Proxa stop.'
sample literal 'Search for bus stop.'
sample time 'What time is it'
sample chrome 'Open Chrome'
sample confirmSearch 'Confirm search now'
sample confirmOpen 'Confirm open now'
sample crime 'Open crime'
sample cream 'Open cream'
sample prime 'Open prime'
sample draftChrome 'Draft open Chrome'
sample polite 'Open Chrome, Proxa stop please.'
sample urgent 'New tab, Proxa stop now.'
sample pausedPlease 'Search for coastal walks. [[slnc 850]] Stop please.'
sample pausedNow 'Search for coastal walks. [[slnc 850]] Stop now.'
sample pausedPolite 'Search for coastal walks. [[slnc 850]] Please stop.'
python3 - "$work" <<'PY'
import array
import pathlib
import random
import sys
import wave

root = pathlib.Path(sys.argv[1])
with wave.open(str(root / "empty.wav"), "wb") as silent:
    silent.setparams((1, 2, 48000, 0, "NONE", "not compressed"))
    silent.writeframes(bytes(48000))
random.seed(32)
# Append new samples so existing seeded noise stays identical.
for name in ("time", "long", "short", "chrome", "confirmSearch", "confirmOpen", "separate", "literal", "launch", "note", "tabs",
             "crime", "cream", "prime", "draftChrome", "polite", "urgent", "pausedPlease", "pausedNow", "pausedPolite"):
    with wave.open(str(root / (name + ".wav")), "rb") as source:
        assert (source.getframerate(), source.getnchannels(), source.getsampwidth()) == (48000, 1, 2)
        frames = array.array("h", source.readframes(source.getnframes()))
        params = source.getparams()

    def write(kind, samples, tail=b""):
        with wave.open(str(root / (kind + "-" + name + ".wav")), "wb") as out:
            out.setparams(params)
            out.writeframes(samples.tobytes() + tail)

    noisy = array.array("h", (int(0.75*x + random.uniform(-175, 175)) for x in frames))
    if name.startswith("paused"):
        write("interrupt", noisy, bytes(192000))
    elif name in ("launch", "note", "tabs", "polite", "urgent"):
        write("interrupt", noisy, bytes(192000))
        # The same PCM ends without a synthetic silence tail. Release closes
        # input explicitly, while lost input leaves the session watchdog in charge.
        write("release-interrupt", noisy)
        write("lost-interrupt", noisy)
    elif name in ("long", "short"):
        room = random.Random(32)
        noise = array.array("h", (int(room.uniform(-175, 175)) for _ in range(48000)))
        write("clean", frames, bytes(96000))
        write("lost", noisy)
        write("release", noisy)
        write("silence", noisy, bytes(96000))
        write("room", noisy, noise.tobytes())
        write("quiet", array.array("h", (int(0.13*x) for x in frames)), bytes(96000))
    else:
        write("control", frames if name.startswith("confirm") else noisy, bytes(384000))
PY
"$work/check" --noisy-stop-test "$work"
