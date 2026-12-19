# Proxa 0.6.0 | Build record

19 December 2026. Local Apple silicon build. Swift 6.4 compiler, macOS 14 minimum deployment target. The app uses SwiftUI hosted in nonactivating AppKit panels. No external app dependencies. The bundled diagnostic phrase is generated locally using macOS say.

## Reproduce

From the project folder run the following in a graphical Mac session.

```sh
set -e
./test.sh
out=$(mktemp -d)/Proxa.app
./build.sh "$out"
codesign --verify --strict "$out"
"$out/Contents/MacOS/Proxa" --smoke
"$out/Contents/MacOS/Proxa" --stop-benchmark
tools/check-speech.sh "$out"
tools/check-rehearsal.sh
```

The optional command below checks recognition without capturing audio. A separate build may have a separate permission decision. Prefer the Settings button in the installed app.

```sh
app="$HOME/Applications/Proxa.app"
"$app/Contents/MacOS/Proxa" --speech-fixture "$app/Contents/Resources/VoiceCheck.aiff"
```

## Wave controls

The supplied images define the 0.6 design. The rail and activity card have independent window bounds. The insertion marker is click-through. The release contains no sample editor, simulated actions or wallpaper. Debug builds accept `--preview` to render the real controls using sample values and a presentation background. The individual PNGs go to the temporary directory under /tmp/proxa-*.png.

The expanded smoke test covers collapse, cancelled and expired approvals, pause across a timer deadline, Stop after resume, guide isolation, and a simulated sleep and wake. The separate desktop test executable checks bounded document and payload identity, including same-length changes. A muted playback harness exercised replacement, pause, resume, completion and Stop. The OS can still decline playback or access to a document. No live user documents or clipboard content are used in the tests.

## Earlier results and limitations

- The debug-only rehearsal test streamed generated speech at normal speed through the capture buffer, meter, local recogniser, silence detector and guided callbacks. Both phases completed without manual release. The test skipped the physical microphone and hardware input tap.
- Rehearsal regression tests cover wrong phrases, missing buffers, manual cancellation, duplicate Stop, stale results, unsent text and release at 14.9 seconds with a final at 16 seconds. The 15 second recording deadline does not shorten the separate 8 second finalisation window.
- The instance check detected both legacy copies and declined ownership. An isolated lock test refused a concurrent process and succeeded after the first exited. Non-interactive tests skip global shortcut registration.

- 518 local assertions passed, including delayed results across the capture boundary, held final, cancelled callbacks, repeated keys, disconnected input, quiet speech and spoken stop during a phrase.
- Native launch, Stop, blocked stale target, review field, help reset, sample cancellation, draft undo and redo passed. Local Escape was exercised with synthetic AppKit events in a field editor.
- Inspected ready, listening, draft and settings renders. The [listening preview](previews/Listening.png) uses simulated meter samples and words.
- Four streamed Australian English samples passed in the 0.5.0 candidate. Time, Stop, Proxa stop and Open the text editor all reached the intended classification. SpeechAnalyzer used an installed en_AU model on macOS 27.2. The model was selected without downloading assets. The classic Speech Recognition diagnostic on 0.3.0 had previously returned code 2.
- Retained failure. The original synthetic “Open TextEdit” was heard as “Open text dated”, even with vocabulary hints. That transcription is rejected. Use the tested phrase “Open the text editor”. Speech-only Stop recognises “Proxy stop” because the model returned that spelling for the Australian sample.
- The signed build candidate passed 100 synthetic local Escape events with zero misses and 0.013 ms p95 on the test Mac. Timing spans local event dispatch to desktop gate revocation. It excludes physical key input, audio capture and shutdown, recognition and in-flight AX calls. This does not establish the 200 ms end-to-end target.
- Live microphone, physical pedal, VoiceOver, switch, gaze, live TextEdit action and end-to-end Stop remain unverified. There is no background keyword listener. No independent external audit.
- A user-triggered session captures up to 35 seconds. Releasing starts an independent 8 second finalisation window. An early final waits up to 8 seconds for key release. A pause can finish Talk mode after 1.4 seconds of quiet and stable text. A gap of 5 seconds in audio buffers ends capture. Incomplete text goes to review only. A voice edit at 24 seconds goes to review before the 25 second document lease expires.
- Diagnostic return values are 0 match, 1 mismatch, 2 speech permission absent, 3 offline English unavailable, 4 sample invalid, 5 recognition error, 6 no final, 7 cancelled, 8 permission denied, 9 restricted. Code 2 is the classic path before permission has been requested.

## Sources and working practice

Visual references reviewed on 19 December 2026 were [HeyClicky](https://www.heyclicky.com/for-mac), [Smog AI](https://smog-ai.com/) and [Vorssaint](https://github.com/uxuialex/vorssaint). The original panel combines a compact command surface, live listening feedback and grouped secondary actions. No third-party app code or brand artwork is included.

Skill sources checked at Axiom 03db103, rshankras b0ae414, Dimillian 05ba982 and Swift Agent Skills 8d77b24. Selected SwiftUI Pro f2920b6, SwiftData Pro 8051f17, Swift Concurrency Pro bee3f69, Swift Testing Pro 2d6bba1 and Pasquale Vittoriosi's Swift Accessibility Skill 3791850. Codex agents covered the named roles because Claude Code was signed out. See AGENTS.md for precedence.
