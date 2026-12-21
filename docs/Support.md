# Proxa support matrix

21 December 2026, Proxa 0.119.2 (build 127). Written from the code and the existing docs in this tree. Nothing here was run by the writer.

## What the four labels mean

| Label | Meaning |
| --- | --- |
| Verified on a real Mac | A document in this repository records a real run of that feature in that app, and the cell or note below cites it. A run by typed command or a debug harness is said so. |
| Automated checks only | The feature is built and covered by `./test.sh`, generated audio or synthetic Accessibility fixtures. No real run is recorded. |
| Experimental | Off by default. Settings, section "Experimental: off unless you turn it on", has a switch with the name shown. Turning on a switch that lets Proxa act shows a confirmation sheet. |
| Not supported | The code refuses it, or has no path for it. |

Short forms in the table: **Verified**, **Automated**, **Experimental**, **Not supported**. Most records say the microphone was not used. Readiness 0.21.0 records one live voice run (grid, Stop, a Chrome search). Everything else marked Verified below was typed or run by a debug harness.

## Switches named in the table

| Settings name | Key |
| --- | --- |
| Agent | `proxa.agent.loop` |
| Wider actions (needs Agent) | `proxa.agent.act.wide` |
| Guide me through | `proxa.guide.loop` |

Other switches (Carry on after a switch, Routines, Hint after a pause, Tidy dictated drafts, Meeting commands, Show state in words, Sleep and wake by voice, Always listen for Proxa, Learn my corrections) are listed in `docs/Drive.md`. "Wider actions" has no code that reads it in this tree, so turning it on changes nothing today (see "Known gaps").

## Matrix

Columns: **Fixed** is fixed voice commands, **Agent** is the agent loop (Agent switch), **Wider** is Wider actions, **Guide** is Guide me through, **Shaping** is dictation shaping into Proxa's draft, **Insert** is putting dictation into the app's own field, **Meetings** is meeting captions.

| App | Fixed | Agent | Wider | Guide | Shaping | Insert | Meetings |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Finder | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Notes | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| TextEdit | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Automated | Automated |
| Safari | Automated | Not supported | Not supported | Not supported | Automated | Not supported | Automated |
| Chrome | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Mail | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Messages | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Calendar | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Reminders | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Preview | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Canva in Chrome, opening pages and searching | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Canva in Chrome, template list, text, download | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Premiere Pro | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| CapCut | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Any other app | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |

Protected apps (listed below) are Not supported for everything except Stop.

## Notes behind each cell

**Fixed, Verified.** Scope is narrow in every case.

- Finder: window move and restore on a disposable Finder window, three consecutive cycles, by a DEBUG harness, not by voice (`docs/Build.md`, Builds 124 and 125). Switching to Finder was verified with the installed app (`docs/Readiness.md`, Versions 0.17.0 and 0.18.0).
- Notes: toolbar search entry and cleanup passed on a fresh trial by a DEBUG harness (`docs/Build.md`, Builds 124 and 125). The earlier installed build 111 rejected Search before entry (`docs/Build.md`). The result count is not confirmed.
- Chrome: a new tab and a Google search opened by typed command on the installed app (`docs/Readiness.md`, Versions 0.19.0 and 0.20.0). An isolated-profile trial verified the exact search address in 1.38 seconds (`docs/Build.md`, Build 125). Ordinary browsing status could not be established, so the general Chrome reader stayed disabled.
- Preview: switching to Preview was verified with the installed app (Versions 0.17.0 and 0.18.0). No Preview control was driven.
- Canva, opening pages: the official Canva home page and the poster collection opened in Chrome by typed command (Versions 0.19.0 and 0.20.0; `docs/Build.md`). Proxa cannot read the Canva page to confirm it loaded.

**Fixed, Automated.** `docs/Drive.md` says the Canva template list, text boxes, replace and undo, and download "still need live testing". The README calls the download experimental, but it has no Settings switch and is not off by default, so it is labelled Automated here. Premiere cuts and marks and CapCut or Premiere playback need visible English controls exposed to Accessibility. The installed Premiere and CapCut were found and checked read-only on the development Mac, and no control was driven (`docs/Build.md`). Safari, Mail, Messages, Calendar, Reminders and TextEdit have no recorded real run of a fixed command. A read-only check resolved 12 system apps and Chrome (`docs/Build.md`).

**Agent, Experimental.** Needs the Agent switch, Drive in Self drive, and a local planner (Apple on-device model first, then Ollama on 127.0.0.1). A real-screen read-only trial on 21 December 2026 (`docs/ManualTests.md`, "Planner on real screens") proposed the expected step for five of six Finder goals and three of three TextEdit goals. It pressed nothing. The Chrome row failed (the reader returned no snapshot) and the Notes row stopped at the focus sample, both not re-run. No spoken run of the loop is recorded. In Mail and Messages a press on a Send control needs a review card because its label contains "send". The code gives Mail a review floor on every step. It names `com.apple.messages` and `com.apple.ichat` for Messages, while the writing table uses `com.apple.MobileSMS`, so Messages may not get that floor (unverified).

**Agent, Safari, Not supported.** The native snapshot reader refuses Safari and the other browsers (`SnapshotReader.privateBundles`), and the web reader is Chrome only (`SnapshotWeb`). Without a snapshot the loop and Guide have nothing to plan from. `docs/ManualTests.md` still lists Safari trials, which the code does not allow.

**Wider.** The Settings switch exists. No code reads `proxa.agent.act.wide` in this tree (`docs/Drive.md` says the same). The executor already allows menu choices and typing into a focused field behind review cards. It refuses keyboard shortcuts, double press, secondary press, hover, drag, zoom and opening a typed address (`apps/macos/AgentExecutor.swift`, default case).

**Guide, Experimental.** It teaches and does not act, except "Proxa, do it for me" which hands one step to the executor and its review card. No live run is recorded. Every trial in the Guide section of `docs/ManualTests.md` says it has not been run.

**Shaping, Automated.** Shapes the draft Proxa holds, using the field label, role and site read when you start speaking. Formats exist for Mail (email), Messages (message), Notes and TextEdit (document), Calendar and Reminders (entry), Chrome and Safari by site (for example Gmail, ChatGPT, Canva) and code editors (literal). Finder, Preview, Premiere and CapCut fall to plain tidy-up. The 40-case formats suite runs in `./test.sh`. The "Dictation by app" table in `docs/ManualTests.md` has no recorded results. Password, card and similar fields, protected apps, secure input and private browser windows get no shaping.

**Insert.** "Insert draft" puts a reviewed draft into a focused TextEdit document only. Live TextEdit acceptance is open (`docs/Readiness.md`). The "insert into the field you were in" key `proxa.dictation.insert` is decided in code, has no Settings switch and is not connected to the app. Mail, Messages, Notes, Chrome and Canva have no verified way to write (`docs/Drive.md`).

**Meetings, Automated.** Captions use the microphone plus one call app you choose, need local English speech on macOS 26 or later, stop at 15 minutes or 7,500 units, and save no audio. No live meeting, call app or call audio has been tested (`docs/Meetings.md`, `docs/ManualTests.md` Meetings). The "Live captions" panel is separate and uses a private Core Audio tap of Mac audio excluding Proxa. The same applies to every row.

## What Proxa will not do

From the code, not from intent.

- **Pay or checkout.** A control whose name contains pay, payment, checkout, creditcard, buy now, place order, wallet, bank, paypal or similar is blocked (`core/RiskTier.swift`).
- **Passwords and sign-in.** Controls named password, passcode, keychain, cvv, otp, authenticate, unlock, autofill or sudo are blocked. Password-like fields are never read, and dictation into them is inserted exactly as heard.
- **Protected apps.** Names containing securityagent, systempreferences, systemsettings, password, keychain, loginwindow, installer, bank, wallet, authenticator, bitwarden, lastpass, dashlane, keepass, terminal, iterm or scripteditor are refused (`DirectControl.isProtected`). This is a name list, so an app not on it is reachable.
- **Sending, deleting, publishing, uploading, installing, quitting.** A planned step on such a control needs a click on Continue on a review card. Speech cannot approve it. The older spoken confirmation for Open and Search ("Proxa confirm open") is the one exception and can open an app or a Chrome search.
- **Sending from dictation.** Insertion never presses Return, Enter or a Send button, and refuses a draft with a line break in a message, search or single-line field.
- **Typing words you did not say.** Text, app names, addresses and paths that are not in your spoken request force a review card.
- **Shell, scripts and coordinate clicks.** The step vocabulary has none.
- **Reading private browser windows or secure text entry.** The loop stops during secure text entry.
- **Acting during a meeting.** The loop refuses while a meeting is live, and meeting speech cannot run commands.
- **Running without limit.** 12 steps, 60 seconds, two failed steps.
- **Deleting files.** No file deletion is enabled (`docs/Drive.md`).
- **Saving audio or identifying speakers.** No audio file is written. The recogniser gives no speaker labels.
- **Doing more than Stop allows.** "Proxa stop", the X button and Option Escape always cancel pending work. A press already sent to another app cannot be recalled.

## Known gaps in this document's sources

- `docs/Security.md` section 4.7 says the encrypted memory file is the only thing stored. The code also keeps saved spellings in plain `vocabulary.json` and seven days of activity labels in preferences. See `docs/Privacy.md`.
- `ExperimentalFlags` describes Wider actions as widening what the agent can press. No code reads it.
- `docs/ManualTests.md` plans Safari agent trials. The code refuses Safari.
- No test with a person using VoiceOver, Switch Control, a physical switch or an outside tester has been run.
