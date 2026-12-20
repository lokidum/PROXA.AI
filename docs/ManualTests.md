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
