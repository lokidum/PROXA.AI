# Hands-on checks

Things that need a person at the Mac. Each has the exact step and what a pass looks like. Automated checks never count as a pass here. Record the result, build and date beside each item when you run it.

## Setup, once

1. Start the local model: `brew services start ollama`. Check `ollama list` shows `qwen3:8b`.
2. Build a debug trial copy to a folder outside any synced location: `PROXA_AGENT_DEBUG=1 ./build.sh /Users/kiks/Developer/proxa-trial/new/ProxaTrial.app`. Give it its own identity so it cannot disturb the installed Proxa's permissions: set `CFBundleIdentifier` to `co.nunik.proxa.trial` and `CFBundleName` to `Proxa Trial` in its `Info.plist`, then `codesign --force --sign - --identifier co.nunik.proxa.trial` on the bundle.
3. In System Settings, Privacy and Security, Accessibility, switch on Proxa Trial. A rebuilt copy counts as a new app, so remove the old entry and add the new bundle after every rebuild.

## Planner on real screens (reads only, presses nothing)

Run with the target app in front: `open -n -W --stdout out.txt ProxaTrial.app --args --agent-plan-trial "the goal"`.

| App | Goal | Expected step | Result on 21 December 2026 |
| --- | --- | --- | --- |
| Finder | open the Documents folder | menu Go, Documents | Pass |
| Finder | go back | menu Go, Back | Pass |
| Finder | choose View then as List from the menu | menu View, as List | Pass |
| Finder | make this window full screen | fullScreen | Pass |
| Finder | find the file called sample | findFile sample | Pass |
| Finder | search for budget | findInApp or findFile budget | Fail, proposed a web search. Prompt reworded since, not re-run |
| TextEdit | make the text bold | menu Format, Bold | Pass |
| TextEdit | type hello world | type into the text area | Pass |
| TextEdit | save this document | menu File, Save | Pass |
| Chrome, example.org in front | go back, scroll down, click the link | any valid step | Fail, the Chrome reader returned no snapshot. The trial now prints which entry condition failed. Not re-run |
| Notes | make a new note | refusal or a menu step | Stopped at the focus sample. Not diagnosed |

## Open hands-on items

- Re-run the Finder search, Chrome and Notes rows above on the current trial build and paste the printed lines here.
- Turn the plan loop on in the trial copy (`defaults write co.nunik.proxa.trial proxa.agent.loop -bool true`), start Self Drive, and say “Proxa, make the text bold” in TextEdit with a scratch document. Pass: one step is shown, the review appears only for risky steps, the text turns bold, and “Proxa stop” ends it at once.
- Say a goal while a meeting or reading is live. Pass: the loop does not start.

Later sections are added by each feature as it lands.

## Dictation by app

These need a person, a microphone and a build with Accessibility allowed. Start Self Drive with the app in front, click into the field and say the phrase after “Proxa, make a note”. Read the draft, then insert it with “Proxa, insert draft” in TextEdit where the existing review applies. Time each trial from the end of speech to the shaped text appearing in the draft, ten times per app, and note the median.

| App | Field | Say | Pass |
| --- | --- | --- | --- |
| Mail | New message body | “um hi Sam can you send invoice 4471 by 5 pm” | Draft reads “Hi Sam can you send invoice 4471 by 5 pm”, no “um”, number unchanged, wordings list the spoken version first |
| Messages | Message box | “uh running late see you at 6” | “Running late see you at 6”, treated as a message |
| Notes | Note body | “um the plan is to launch on 12 May” | “The plan is to launch on 12 May”, no extra greeting |
| ChatGPT in Chrome | Message ChatGPT box | “write a poem about the sea um in 4 lines” | “Write a poem about the sea in 4 lines”, kept as a prompt |
| Canva in Chrome | A text box on the canvas | “um Summer Sale 50% off.” | “Summer Sale 50% off” with no closing full stop |
| Terminal | Shell prompt | “um ls dash la” | Draft keeps the words exactly as heard. Terminal is a protected app, so nothing is read or shaped |
| Any password field | Password | “um hunter2” | Draft keeps the words exactly as heard, no override and no model |

Also try, in Mail: “as a message, um tell Sam it is fine” (message format), “verbatim, um tell Sam” (literal, “um” kept) and “please send the invoice as an email” (words unchanged, then “show wordings” offers the same text). Try “please call Mr Um at noon” in Notes (name kept). Try a private Chrome window, which must insert exactly as heard.

A pass is the right shape for each row, every number, name, link and quote unchanged, “Proxa, show wordings” offering the spoken words, “Proxa, undo draft” removing the phrase, and a median of under 1.5 seconds from speech end to text. If the field label is not read (some web fields expose no label) the result falls back to clean prose, which is acceptable. Record any app where the format was wrong.

Optional: `defaults write <app id> proxa.dictation.rewrite -bool true`, then repeat the Mail row. Pass is a tidy rewrite within two seconds that keeps every number and name, or the plain shaped text when the model is off, slow or changes a fact. Switch it off again afterwards.

## Always on and memory

Needs a person at the Mac. Use a copy built to its own path, never the installed Proxa. Nothing here has been run by an agent.

- Login item on a real restart: in Settings, Always on, switch on Open Proxa at login. Restart the Mac and log in. Pass: Proxa appears in the menu bar without being started, and the switch still reads on. Switch it off, restart again. Pass: Proxa does not open.
- Default state: on a fresh copy the switch is off and System Settings, General, Login Items has no Proxa entry until the switch is used.
- Approval state: if macOS asks for approval, the row must read "Requires approval in System Settings" with the switch off. Approve it in System Settings, return to Proxa. Pass: the row reads on without a relaunch. While waiting, the switch shows on with "Waiting for approval" and an Open Login Items settings button, and switching it off withdraws the request. Remove Proxa in System Settings. Pass: the row reads off.
- Smoke and check launches: run `Proxa --smoke`. Pass: no Login Items entry appears.
- Keychain prompt behaviour: on the first save of a snippet or routine, note whether macOS asks for the login keychain. Pass: at most one prompt, Deny leaves Memory reading "unavailable" and nothing is written to Application Support, Always Allow stops later prompts. Repeat with an ad hoc signed copy and a development signed copy, because the prompt differs.
- Key location: after the first save, Settings says whether the key is in the data protection keychain or the login keychain. Note which one an ad hoc build and a development signed build get.
- Encrypted file: after saving a snippet, open `~/Library/Application Support/co.nunik.proxa.local/memory/memory.bin` in a text editor. Pass: no readable words, mode 600.
- Forget everything: save a spelling and a routine, choose Forget everything and confirm. Pass: the file is gone, Keychain Access has no "Proxa memory key" item, the summary reads zero for every kind, and a later save makes a new key.
- Export: choose Export. Pass: readable JSON with the saved items and no key or draft text.
- 8 hour wake soak: leave Proxa asleep and then ready overnight, sleep and wake the Mac at least three times and lock the screen. Pass: no crash, the menu bar item returns each time, memory still loads, and Proxa stop works the moment it is spoken after each wake.
- Stop latency: with the presence states wired (see follow-up below), start an action and say or press Stop in each of thinking, acting and waiting for you. Pass: stopped within the existing Stop budget and the state shows Stopped.

Follow-up not yet built: the presence state machine (core/PresenceState.swift) is not connected to the menu bar item, the bubble, the wake phrase listener, the screen lock, secure input or microphone watchers. The routine store is not connected to the executor, so saved routines are never replayed and no save offer is shown yet.

## Planner

Needs the trial copy from Setup, the plan loop on, Self Drive running and a person at the Mac. Record the result, build and date beside each item.

1. App pack in the prompt. With Finder in front say “Proxa, make a new folder”. Pass: the step shown is a File, New Folder menu step with a review card, and nothing runs until you approve. Repeat in Safari with “Proxa, zoom in”.
2. Pack risk. In TextEdit say “Proxa, close this window”. Pass: a review card appears before anything happens, and Stop or decline leaves the window open.
3. Zoom shortcut. In Safari say “Proxa, press command equals”. Pass: the loop refuses or asks, because shortcuts have no native path yet. Nothing is typed.
4. Answering a question. In Finder with two folders of the same name, say “Proxa, open Projects”. Pass: Proxa asks which one. Within 30 seconds say “Proxa, the first one” and the first folder is chosen. Wait 40 seconds on a second try and say it again. Pass: it is treated as a fresh goal, not an answer. Say “Proxa stop” after a question and then an answer. Pass: the answer is a fresh goal. Ask a question, say a fixed command such as “Proxa, show grid”, then say an answer. Pass: the answer is a fresh goal. Ask a question, switch to another window of the same app, then answer. Pass: a fresh goal.
5. Continuity (not wired natively yet, so this should still end quietly). Say “Proxa, open Notes and make a new note”. Pass for now: Notes opens, the loop ends without a message and nothing else happens. When the native rebind lands, the expected result becomes: the loop carries on in Notes.
