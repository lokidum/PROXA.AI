# Proxa first run

21 December 2026, Proxa 0.119.2 (build 127). This is the first run as the code does it now. The decisions are in `core/FirstRun.swift` and `core/FirstRunPractice.swift` (pure Swift, tested by `tests/FirstRunTests.swift`). The page, the controls and the two timers are in `apps/macos/FirstRunFlow.swift`. The drawing is `apps/macos/DesignSystem/FirstRunContent.swift`. Nothing here was run on a real Mac for this document, and no clean-Mac install or outside tester has run it (`docs/ManualTests.md`, "First run by voice, keyboard and one switch").

## What it is

Eight numbered steps and a last page. Progress is text, "Step 3 of 8", and the last page says "All done". Every page can be done three ways: by voice, by keyboard and by one switch with scanning. A spoken word, a button, a key and a scan row all mean the same control (`FirstRunControl`), so the three cannot drift apart.

| Step | Page | What the person does |
| --- | --- | --- |
| 1 | Welcome | Says or chooses Next, or Skip setup to leave. |
| 2 | Microphone and speech | Allows both in the macOS window, or says Not now. |
| 3 | Accessibility (optional) | Allows it in System Settings, or says Not now. |
| 4 | Screen Recording (optional) | Allows it in the macOS window, or says Not now. |
| 5 | Say the name | Says "Proxa" three times, judged by the wake gate. Or skips. |
| 6 | Stop practice | Stops a harmless counting demo twice. Or skips. |
| 7 | What thinks for Proxa | Reads what runs on this Mac. Changes no setting. |
| 8 | Always on | Two questions, both off unless the person says yes. |
| Done | You are set | Five things to say first, then Finish. |

## Rules that hold on every page

- **A permission is only ever the person's own action.** On a permission page, the word "allow" (or the Allow button) opens the system's own prompt, or its Settings pane when macOS will not ask again. The grant itself is the person's choice in that window. Proxa sees it only by reading the permission again (a status call that never prompts). No spoken word, screen text or timeout counts as a grant. Declining is recorded as declining.
- **Next is refused until the page is complete.** On a permission page that means the live reading says granted. "Yes", "Next" and "Continue" on an ungranted page say what is missing and change nothing. Not now, Skip and No go on without it, and the practice pages then say they need voice access.
- **A timeout repeats the page once, then waits in silence.** It never moves on, never skips, never grants and never opens a microphone. A person's next input earns one more repeat.
- **The microphone opens only from a visible control or the main key (Option Space).** Never from a spoken word, a timeout, a page change or launch. Each capture is one utterance, with the same time limit as the existing practice (15 seconds). It uses the push to talk capture the app already has, in its practice mode, which cannot run a command.
- **Stop always works.** The toolbar Stop, Option Escape, the last row of a switch scan and the word "stop" all go through the one Stop path the rest of the app uses. A Stop in the middle of a practice keeps the page open. A Stop on any other page closes it as it always has, and the Proxa menu item Voice setup resumes at the same page.
- **Resume.** The page and what was skipped or declined are saved in `proxa.firstRun.state` (the page and what was skipped, never a grant). Quitting mid run resumes at the same page. A permission turned off while Proxa was closed is read live on resume, so a page never assumes it. Finishing, or leaving setup from the Welcome page, clears the saved place and sets `proxa.voiceSetup.seen` as before.
- **A permission turned off later** uses the existing recovery pages (`core/PermissionChange.swift`, `apps/macos/PermissionRecovery.swift`). Once the first run has finished, the first run takes no more input and does nothing about a lost permission. During the run, losing the microphone or speech closes a capture and stops the practice demo, and the page shows the permission as off.
- **Start again** is a button in Settings, Always on, "Start the first run again". It walks the pages from the welcome page. It changes nothing in the system until a page is used.

## The spoken answers

Ten words, each the whole utterance, with or without "Proxa" first and with "please" allowed at the end: next, continue (same as next), back, skip, repeat, yes, no, allow, not now, stop. Every page accepts Stop and repeat. No spoken word opens a microphone, starts a practice, finishes setup, or turns on a setting except "yes" to the two questions on step 8.

Voice alone has one honest limit. Proxa cannot hear anything until the microphone and speech are allowed, and those two are answered in macOS's own window, which Proxa cannot operate (System Settings is a protected app). A person who cannot use a mouse or keyboard does that part with macOS Voice Control or Switch Control, then does the rest with Proxa's own spoken answers, each opened by the main key or the Answer by voice button. Always listening (step 8) would remove the key press, and it is off until chosen, so it cannot help with the first pass.

## Page by page

Keys: Return is the primary control. Command [ is Back. Command ] is Skip, Not now and No. Command R repeats. Command Return is any other forward control. Command Y is Yes. Command K is Check again. Command O is Open Settings. Option Space is the main key. Option Escape is Stop and is never reused. Every control is also reachable with Tab and is a standard button with a VoiceOver label and hint, at least 44 points tall. Switch rows follow the order shown on the page, then Stop last.

| Page | Spoken | Shown | Accepts | Completes when | Timeout |
| --- | --- | --- | --- | --- | --- |
| Welcome | Welcome, three ways to work, microphone is off until you start it, Stop always works. | Four lines, including "Your microphone is off". | next, skip, repeat, stop | Next. Skip setup leaves with the microphone untouched. | Repeats once, then waits. |
| Microphone and speech | Why it is needed, that macOS asks and the person answers there. | State in words: "Microphone and speech are off" or "on". | allow, not now, next, back, repeat, stop | Both read as granted, then Next. Or Not now. A half grant is refused and the missing half is asked for. | Same. |
| Accessibility | Optional. Takes the person to System Settings, where they choose. | "Desktop control is on" or "off". Skipping is stated as fine. | allow, not now, next, back, repeat, stop | Granted, then Next. Or Not now. | Same. |
| Screen Recording | Optional. After allowing it, quit and reopen Proxa. | "Screen reading is on" or "off". | allow, not now, next, back, repeat, stop | Granted, then Next. Or Not now. | Same. |
| Say the name | Choose Start practice, say Proxa, three times. | Three slots (Waiting, Heard, Not heard), the feedback, tips after two misses. | next, back, skip, repeat, stop | Three tries heard, then Next. Or Skip practice. | Same. Never opens the microphone. |
| Stop practice | Start practice, a slow count begins, stop it twice. Stop works even mid sentence. | The count as text, the result and the time in milliseconds, two slots. | next, back, skip, repeat, stop | Two Stops that halted everything, then Next. Or Skip practice. | Same. Silent while the demo runs. |
| What thinks for Proxa | What runs where. | See "Honest content". | next, back, repeat, stop | Next. | Same. |
| Always on | Two optional questions, No is the default. | Both switches shown as off, the flag's own summary and risk sentence. | yes, no, next (same as no), skip, back, repeat, stop | Both answered. An unanswered question stays off. Skip both leaves both off. | Same. |
| Done | Five things to say first. | The five phrases, from the help catalogue. | next, back, repeat, stop | Finish opens Drive. The microphone stays off. | Same. |

## The two practices

**Say the name.** Each try opens one capture from Start practice (or Try again) or the main key. The recognised text goes to the existing wake gate (`WakeGate`) as a final reading with Proxa ready and idle. The gate's decision is the verdict: heard (the exact name first), or not heard with a reason (nothing heard, heard but not clearly, or the name was not first). What was heard is never shown, spoken, stored or logged, so a phrase like "Proxa open Mail" is only a heard. After two misses it shows three tips: "Try a quieter room.", "Move a little closer to the microphone.", "Say it a little slower." A capture that ends with no result is a miss. A spoken "stop" stops and is not a miss. **Choosing a different wake name is not built, because Proxa has one wake name and no setting to change it.** The page says so.

**Stop practice.** Start practice begins a harmless demo: a number that counts up slowly, spoken aloud when speech is on (the lesson voice setting, and not while VoiceOver is running, which announces it instead). The person stops it by voice, Option Escape, the Stop button or a switch. The first run closes what it owns, runs the real `App.stop()` and then reports how long it took from the recognised word, or the press, until the demo, its speech, the practice capture and the main capture were all closed. A Stop that left something running does not count. Two that halted everything finish the step. A slow one (over a second) still counts and says so. The time is shown in words.

Neither practice can trigger any Drive command. The pages only ever return effects from a closed list (speak, open a system prompt, open one capture, start the demo, run Stop, set the two Always on choices, save, close), the practice capture is the existing practice mode, and the two core files are tested not to mention the command grammar. `tests/FirstRunTests.swift` feeds every phrase in the help catalogue to both practices and to every page and checks that nothing runs.

## Honest content

- **What thinks for Proxa.** "On this Mac. Speech is recognised on this Mac only. Proxa plans with the Apple on-device model first." A local model line says either which are installed or that Proxa has not looked and checks only when you press Check for local Ollama in Settings. The cloud line says it is optional and off, that nothing is sent unless Ask Claude (cloud) is turned on with your own key and each request is sent from a preview you click. The page changes no setting, because choosing a local model sits behind the Agent switch, which lets Proxa act.
- **Always on.** The first question is "Always listen for Proxa" (`proxa.wake.listen`, the same switch Settings shows, off by default). The page shows that switch's own summary and risk sentence, which says the microphone stays open and its indicator stays on, even after Stop, until the switch is turned off. Yes turns the switch on only when microphone and speech are already allowed, so it arms. The second is Open Proxa at login (`LoginItem`, the existing path), which may ask for approval in System Settings. Both are off unless the person says yes.
- **Done.** Five phrases from `DefaultCommand.catalogue`, taken from the topics Open and switch, Scroll, Zoom, Windows and Stop, each one checked to parse. They cannot drift from the help list.

## What was removed or kept

The old Welcome card (`SetupContent`), the Accessibility row (`AccessOfferRow`) and the login row (`LoginOfferRow`) are no longer shown on the Welcome page. Their files remain, and the Welcome page now does their jobs on steps 3 and 8. The older Console practice (`Rehearsal.swift`, "What time is it?" then "Proxa stop") remains and is still reachable from the code, but nothing in the first run opens it.

## Still open

| Item | State |
| --- | --- |
| Hands-free permission steps | Not possible. macOS dialogs and System Settings are answered with a mouse, keyboard, or macOS Voice Control or Switch Control. |
| Voice answers with a live microphone | Built on the existing push to talk capture. Not run with a microphone. |
| The Stop time on a real Mac | Measured by the app and shown, never proven. The practice has not been run. |
| One switch scanning on this page | Space chooses the highlighted row only while a scan is on (button "Use one switch"). Simulated key events only. No physical switch. |
| A page driven by VoiceOver, Voice Control and Switch Control | Not tested. |
| Telling a new person about memory and forgetting | Not on a page. Settings, Always on shows it. |
| Telling a new person about the experimental switches | Only the two Always on choices and the cloud line are mentioned. |
