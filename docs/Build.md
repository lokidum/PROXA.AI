# Proxa 0.3.0 | Build record

19 December 2026. Local Apple silicon build. Swift 6.4 compiler, macOS 14 minimum deployment target. The app uses SwiftUI hosted in an AppKit panel. No external app dependencies. The bundled diagnostic phrase is generated locally using macOS say.

## Reproduce

From the project folder run the following in a graphical Mac session.

```sh
set -e
./test.sh
out=$(mktemp -d)/Proxa.app
./build.sh "$out"
codesign --verify --strict "$out"
"$out/Contents/MacOS/Proxa" --smoke
```

The optional command below checks recognition without capturing audio. A separate build may have a separate permission decision. Prefer the Settings button in the installed app.

```sh
app="$HOME/Applications/Proxa.app"
"$app/Contents/MacOS/Proxa" --speech-fixture "$app/Contents/Resources/VoiceCheck.aiff"
```

## Results

- 459 local assertions passed, including delayed results across the capture boundary, held final, cancelled callbacks, repeated keys, disconnected input, quiet speech and spoken stop during a phrase.
- Native launch, Stop, blocked stale target, review field, help reset, sample cancellation, draft undo and redo passed. Local Escape was exercised with synthetic AppKit events in a field editor.
- Inspected ready, listening, draft and settings renders. The [listening preview](previews/Listening.png) uses simulated meter samples and words.
- The installed sample test returned code 2, indicating absent Speech Recognition permission in that process. No successful live audio test is claimed. A microphone, actual pedal, VoiceOver, switch, gaze, TextEdit interaction and physical stop latency still need live checks. The under 200 ms goal has no measurement yet. No independent always-listening keyword service or external audit.
- A user-triggered session captures up to 35 seconds. Releasing starts an independent 8 second finalisation window. An early final waits up to 8 seconds for key release. A pause can finish Talk mode after 1.4 seconds of quiet and stable text. A gap of 5 seconds in audio buffers ends capture. Incomplete text goes to review only. A voice edit at 24 seconds goes to review before the 25 second document lease expires.
- Diagnostic return values are 0 match, 1 mismatch, 2 speech permission absent, 3 offline English unavailable, 4 sample invalid, 5 recognition error, 6 no final, 7 cancelled.

## Sources and working practice

Visual references reviewed on 19 December 2026 were [HeyClicky](https://www.heyclicky.com/for-mac), [Smog AI](https://smog-ai.com/) and [Vorssaint](https://github.com/uxuialex/vorssaint). The original panel combines a compact command surface, live listening feedback and grouped secondary actions. No third-party app code or brand artwork is included.

Skill sources checked at Axiom 03db103, rshankras b0ae414, Dimillian 05ba982 and Swift Agent Skills 8d77b24. Selected SwiftUI Pro f2920b6, SwiftData Pro 8051f17, Swift Concurrency Pro bee3f69, Swift Testing Pro 2d6bba1 and Pasquale Vittoriosi's Swift Accessibility Skill 3791850. Codex agents covered the named roles because Claude Code was signed out. See AGENTS.md for precedence.
