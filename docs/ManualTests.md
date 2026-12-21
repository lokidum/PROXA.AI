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

Spoken overrides, in Mail then in Notes (each should be checked by reading the draft, then “Proxa, show wordings”):

| Say | Pass |
| --- | --- |
| “Proxa, make a note, um we can’t make it on 5 May, more formal” | Draft reads “We cannot make it on 5 May”, the 5 May unchanged, and show wordings lists the full spoken words first |
| “Proxa, make a note, basically I think we should go home, shorter” | Draft reads “We should go home” |
| “Proxa, make a note, organize the color scheme for 3 centers, Australian spelling” | Draft reads “Organise the colour scheme for 3 centres” |
| “Proxa, make a note, the days are getting shorter” | Words unchanged, no style applied |
| In Terminal, “Proxa, make a note, ls dash la, shorter” | Words exactly as heard |

Vocabulary: first say “Proxa, teach new nick as Nunik”. Then, in Notes, “Proxa, make a note, um ask new nick about order 4471”. Pass is “Ask Nunik about order 4471”, the number unchanged.

Snippets (needs the memory file, so run a normal launch): in Notes, say “Proxa, make a note, Kind regards Alex” then “Proxa, save this as snippet signature”. Pass is “Saved as snippet”. Clear the draft, then say “Proxa, insert my signature”. Pass is “Kind regards Alex” added to the draft, and “Proxa, undo draft” removes it. Say “Proxa, insert my lunch order”. Pass is “I don’t have a snippet called that” and no change. Dictating, wordings and the rewrite must never save a snippet.

Insert key (`defaults write <app id> proxa.dictation.insert -bool true`): the decision logic is covered by automated tests, but there is no native hook yet, so nothing can be tried by hand. When the verified insertion supports each app, check Mail, Messages, Notes, a Chrome text box (for example a Gmail compose body) and a Canva text box in turn. Say “Proxa, insert it”, expect the review and the shaped draft in the field that was focused when you began to speak, then say “Proxa, undo that” and expect it removed, and “Proxa, use what I said” and expect the heard words. Pass for each app: the field changed between speaking and asking refuses and writes nothing, and the Send button, Return key and Enter key are never pressed. Send is never pressed by Proxa in any of these apps, so in Mail and Messages confirm the message is still unsent afterwards. Switch the key off again with `defaults delete <app id> proxa.dictation.insert`.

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

- Presence display (needs a person at the Mac, nothing here has been run by an agent): on a copy built to its own path, run `defaults write <app id> proxa.presence.display -bool true`. Pass: the menu bar item shows a distinct symbol for Ready, Listening, Thinking, Acting, Waiting for you and Stopped, and VoiceOver reads "Proxa, <word>" on it, the tooltip reads "Proxa: <word>", and the bubble shows the word beside its symbol. Switch the Mac to greyscale or use a colour filter: every state is still told apart by word and shape. Lock the screen with Control Command Q, unlock: the item reads "Asleep while the screen is locked" while locked and returns to Ready. Focus a password field in Safari: it reads "Asleep while a password field has the keyboard", and clears when focus leaves. Delete the key and trigger any status change: the menu bar item and bubble return to exactly the old look with no word added.
- Sleep and wake phrases: with `proxa.presence.voice` on and Drive listening, say "Proxa sleep". Pass: the bubble cue reads "Asleep. Say Proxa wake up". Then say "Proxa, open Notes" and a plain "open Notes": nothing happens and nothing is typed. Say "Proxa stop" while asleep: Stop still works (the native Stop stays live). Say "Proxa wake up": Proxa is ready, and "Proxa, open Notes" then works. Say "I need some sleep" while awake: nothing changes. While Proxa is acting, say "Proxa sleep": it is refused, then Stop and try again. Relaunch Proxa after sleeping: it is awake. Record whether the recogniser hears "Proxa wake up" reliably from a normal distance.
- Presence and Stop latency: with both keys on, repeat the Stop latency row above. Pass: no slower than with both keys off.

- Turning the wake listener on (needs a person at the Mac, nothing here has been run by an agent): on a copy built to its own path, open Settings, Experimental, switch on Always listen for Proxa. Pass: the status line under it names a reason when microphone or speech access was never granted and Proxa does not show a permission prompt. In this build the native armer is a stub, so with access granted the status reads “Not available in this build” and the menu bar microphone indicator never appears. Record that. Switch it off: the status reads Off.
- 8 hour wake soak (only once a native armer exists): with the switch on, leave Proxa awake for 8 hours at a desk with talk radio or a podcast playing for most of it and a person speaking now and then. Count false wakes (Proxa starts listening with nobody having said its name first) and missed wakes (say “Proxa” once an hour and note whether it woke). Pass: zero false wakes from the audio, every deliberate “Proxa” wakes. Also lock the screen, sleep and wake the Mac, focus a password field and start a meeting: the microphone indicator goes out each time and returns after.
- Wake during read-aloud: start Read aloud on a long draft and let it say “Proxa” in the text. Pass: Proxa does not wake. Say “Proxa stop” and plain “stop” while it speaks. Pass: both stop it. Say “Proxa” just after it ends (within a second) and again after two seconds. Pass: the first is ignored, the second wakes.
- Battery use over an hour: unplugged, with the switch on and nothing else running, note battery percentage and Activity Monitor energy impact for Proxa over an hour, then repeat with the switch off. Pass: the difference is small enough to leave on and is recorded here. Record the figures.
- Learning key: switch on Learn my corrections. In TextEdit dictate a sentence, then say “Proxa, change teh to the” using a draft that contains teh. Pass: Settings, Always on, shows one more app correction. Export the memory and check it holds only the two spellings and the app’s bundle id, never the sentence. Switch the key off and repeat. Pass: nothing new is stored. Make 41 corrections in one app. Pass: the 41st is not stored and older ones remain.
- Forget everything: with the learning key on say “Proxa, forget everything”. Pass: a card appears with Cancel as the default, saying it cannot be undone. Cancel: nothing is deleted. Say it again and click Forget. Pass: the memory file and key are gone. Say the phrase with the learning key off, while a meeting is live and from a video playing on the Mac. Pass: no card appears in any of those.
- Login offer: reset first-run setup so the welcome card shows. Pass: the card has an optional Open at login step with a skip note, nothing appears in System Settings, General, Login Items until you press the button, and Skip for now leaves it untouched. Press the button. Pass: Proxa registers, or shows the approval note, and the Settings switch matches.

Follow-up not yet built: the presence state machine feeds the menu bar item, the bubble and Drive's command parsing behind the two keys above. It is not connected to a separate wake phrase listener while Drive is off, to a microphone-in-use watcher or to the locked-screen notification. The routine store is not connected to the executor, so saved routines are never replayed and no save offer is shown yet.

## Planner

Needs the trial copy from Setup, the plan loop on, Self Drive running and a person at the Mac. Record the result, build and date beside each item.

1. App pack in the prompt. With Finder in front say “Proxa, make a new folder”. Pass: the step shown is a File, New Folder menu step with a review card, and nothing runs until you approve. Repeat in Safari with “Proxa, zoom in”.
2. Pack risk. In TextEdit say “Proxa, close this window”. Pass: a review card appears before anything happens, and Stop or decline leaves the window open.
3. Zoom shortcut. In Safari say “Proxa, press command equals”. Pass: the loop refuses or asks, because shortcuts have no native path yet. Nothing is typed.
4. Answering a question. In Finder with two folders of the same name, say “Proxa, open Projects”. Pass: Proxa asks which one. Within 30 seconds say “Proxa, the first one” and the first folder is chosen. Wait 40 seconds on a second try and say it again. Pass: it is treated as a fresh goal, not an answer. Say “Proxa stop” after a question and then an answer. Pass: the answer is a fresh goal. Ask a question, say a fixed command such as “Proxa, show grid”, then say an answer. Pass: the answer is a fresh goal. Ask a question, switch to another window of the same app, then answer. Pass: a fresh goal.
5. Continuity with the flag off. With `proxa.agent.loop.continue` off, say “Proxa, open TextEdit and make a new document” from Finder. Pass: TextEdit comes forward, the loop ends without a message and nothing else happens.
6. Continuity across a real app switch. Turn on `proxa.agent.loop.continue`. With a TextEdit document open in the background and Finder in front, say “Proxa, switch to TextEdit and show the ruler”. Pass: TextEdit comes forward, the next step line refers to TextEdit controls, and any menu step shows a review card. Repeat with Notes as the target. Pass: the loop ends quietly after Notes comes forward, because Notes is a private app. Repeat while clicking a third app during the switch. Pass: the loop ends and nothing happens in the third app. Say “Proxa, go to the next desktop and open a new window”. Pass: the desktop changes and the loop ends quietly, even with the flag on.
7. Stop during the switch. With the flag on, say “Proxa, switch to TextEdit and show the ruler” and say “Proxa stop” or press Option Escape as TextEdit comes forward. Pass: no further step line appears and nothing changes in TextEdit. Repeat with the curved X.
8. Saving a routine. Turn on `proxa.routines`. In Safari say a goal that takes two presses, such as “Proxa, go back then forward”. Pass: after the finished line, “Save this as a routine?” appears. Say “Proxa, save routine as Back and forth”. Pass: it says the routine was saved. Repeat and say “Proxa, save as PDF” instead. Pass: nothing is saved and the plan loop takes it as a request. Repeat and say “Proxa, show grid” instead. Pass: nothing is saved. Repeat and wait 40 seconds before naming it. Pass: nothing is saved. Name a second routine “Back and forth”. Pass: it refuses to replace it.
9. First replay review. In Safari say “Proxa, run routine Back and forth”. Pass for “Proxa, run Back and forth” first: it goes to the plan loop, not the routine. Pass: a card lists every step before anything runs; Cancel ends it with nothing pressed. Run it again and continue. Pass: each step shows its own card saying it comes from your saved routine and runs only after Continue. Say “Proxa stop” at a card. Pass: the replay ends and later steps never run. Run it in TextEdit. Pass: it refuses because it was saved in another app. Hide the Back button’s page or change page so Back appears twice. Pass: the replay stops at that step.

10. Wider actions. Turn on `proxa.agent.act.wide` in the trial copy only, never the installed Proxa, with the plan loop on. Record each result. Pass for every item below also requires that no step runs before you press Continue on its card.
    - Press. Open TextEdit's Settings window and say “Proxa, tick Check spelling as you type”. Pass: a card reading “Press this control?” names the checkbox and TextEdit; Continue changes it and the next line says it was pressed. Say “Proxa, undo”. Pass: a card asks to undo and Continue puts it back. In Finder, with two files selected, ask for a toolbar button by name. Pass: the card says “Selected: 2 items” and names them; change the selection before pressing Continue. Pass: refused. In Safari ask for Back. Pass: no card, as before. Ask for a link. Pass: refused.
    - Pop-up. Ask Proxa to press a pop-up button, such as a font size pop-up. Pass: after Continue, the list opens and closes again and Proxa says it opened the pop-up menu but cannot choose in it yet.
    - Menu path. In Preview with a PDF open say “Proxa, choose View then Thumbnails”, and in Notes say “Proxa, choose Format then Checklist”. Pass: the card reads “Choose this menu item?” with the whole path, the item is chosen and the menu closes. Decline the card on a second try. Pass: nothing is chosen and no menu stays open. Ask for File, Open Recent and a file, for an item in the Apple menu, and for Services. Pass: refused. Ask for a menu item that opens a submenu. Pass: refused. Record it if Notes refuses to start the loop at all.
    - Shortcut. In TextEdit, with text selected, say “Proxa, make it bold with command B”. Pass: the card reads “Use this shortcut?” with the shortcut and the pack's wording; Continue makes the text bold. Ask for command Q. Pass: refused with no card. Add the “Dvorak, QWERTY Command” input source in System Settings, switch to it and ask for command B again. Pass: refused, nothing is sent. Switch layout while the card is showing, then press Continue. Pass: refused.
    - Typing. In Preview's search field and in a Notes note, ask Proxa to type a short phrase you say. Pass: the card shows the whole text, it lands once and Return is not pressed. Ask it to type an email address. Pass: refused. In Mail's compose window, ask for text. Pass: the card says the window has a send button.
    - Language. Set TextEdit's language to another language in System Settings, General, Language and Region, Applications, reopen it and ask for any wide step. Pass: Proxa says “I can only do that in English apps for now”. Set it back.
    - Twin. In Finder with two buttons or checkboxes of the same name in the window, ask for one by name. Pass: Proxa asks which one.
    - Stop mid step. Start a menu path step and say “Proxa stop” while the card is up, then again just after pressing Continue. Pass: nothing further happens and no menu is left open.
    - Does nothing. Ask Proxa to press a control that has no visible effect, such as a Help button that opens nothing. Pass: it says “I pressed it but could not see a change”, does not press it again, and “Proxa, undo” right after says there is no undo rather than moving a window back.
    - Key off. Turn the key off and repeat the press, menu and shortcut requests. Pass: each is refused or asks, exactly as before this change.

## Cloud planner (optional)

Needs a person, a copy built to its own path (never the installed Proxa), the plan loop on, and your own Anthropic API key. An agent has never run any of this. A spoken goal and the names of controls will go to Anthropic during steps 4 to 6, so use a throwaway window with nothing private on screen.

1. Off by default. In Settings, Experimental, "Ask Claude (cloud)" reads Off and is disabled while "Agent" is off. Turn on "Agent", then turn on "Ask Claude (cloud)". Pass: a sheet says your goal and control names leave this Mac, Cancel is the default, Return and Escape leave it Off.
2. Network silence when off. With the switch off, and again with it on but no key saved, say a goal such as "Proxa, open TextEdit" with Little Snitch, `nettop` or `sudo tcpdump -i any host api.anthropic.com` running. Pass: no connection to api.anthropic.com or any non-local host, with the local planner both ready and stopped.
3. Key handling. Paste your key in the Cloud planner section and press Save key. Pass: the field empties, the section reads "A key is saved" with a Remove button, the key is never shown again, `defaults read <app id>` shows no key, and Keychain Access shows an item "Proxa cloud planner key". Press Remove. Pass: it says no key is saved and the item is gone. Save it again.
4. Preview and cancel. Quit Ollama and turn the Apple on-device model off if you can, or say "Proxa, use Claude for this, describe this window". Pass: a card titled "Send to Claude?" lists the goal, the control count and names, earlier steps, the size, the fixed notes and the exact text. Click Cancel, then click the card and press Escape on a second try, then close the window on a third. Pass: each sends nothing (confirm with the network monitor) and the bubble says "Nothing was sent to Claude.".
5. Click only. Repeat and try to approve with the keyboard (Tab to Send, Space), by saying "click Send" or "Proxa confirm", and by an Accessibility press (Accessibility Inspector, perform AXPress on Send). Pass: none of these sends anything and the card stays up. Then click Send with the mouse. Pass: one connection to api.anthropic.com, the step appears, and any menu or press step still shows its own review card.
6. Each request. Give a goal that takes two steps. Pass: a new card appears for each model request, showing that step's controls. Say "Proxa stop" while a card is up. Pass: the card closes and nothing is sent.
7. Redaction. Put an email address, a phone number and a 16 digit number in the goal ("Proxa, use Claude for this, type hello ... jane@example.com 0469 099 049 4111 1111 1111 1111"). Pass: the card shows them as removed and the network monitor shows no clear copy (use `mitmproxy` with your own CA only if you are comfortable with it).
8. Never switch. Turn on "Never use the cloud", then say "Proxa, use Claude for this, ...". Pass: no card, no connection. Turn it off again.
9. Excluded places. Start a meeting and say a goal. Pass: no card. Bring a protected app (Terminal, System Settings) to the front. Pass: no card. Open a private browser window. Pass: no card and the loop refuses to read it.
10. Local first. With Ollama running and no "use Claude" phrase, say a goal. Pass: no card, no connection to api.anthropic.com.
11. Model id and usage. Set the model id to another valid one, press Save model. Pass: the next card names it. Enter "gpt-5" or "claude opus". Pass: it is refused. After a few sends, the usage line shows requests and tokens, and it resets after quitting Proxa.
12. Failure. Turn Wi-Fi off, click Send. Pass: the loop ends within 12 seconds and nothing retries (the monitor shows one attempt). Enter a wrong key. Pass: the same, with no key text in any message.
13. VoiceOver. Pass: the card, its two buttons and the key field read sensibly. Note that the keyboard cannot press Send by design, so record how a VoiceOver user is expected to approve.
14. First real request. With your own key, send one goal and check, in the network monitor and the result, that the request is not rejected with a 400 (a field name or value the API does not accept, for example `output_config`, `fallbacks` or the beta header) and that the reply is complete: `max_tokens` of 4096 must be enough for one step and must not cut the reply (a cut reply shows as "Claude was not available"). Note the model that answered. An agent has never made this request.
15. Front app. Start a task in TextEdit and click Send. Pass: TextEdit stays in front throughout, the card does not take the keyboard from it, and the task continues after Send instead of ending. Say a goal, then click Cancel. Pass: the bubble says "Nothing was sent to Claude." Click Send within the first second. Pass: nothing happens until about 0.8 seconds have passed. Pass: Send works with an ordinary mouse and trackpad click. Check the card does not appear in a screen recording.
16. Pointer driver. While a card is up, trigger a Proxa pointer click on Send (for example "Proxa, click Send"). Pass: it does nothing.

## Settings

Needs a person at the Mac. Use a copy built to its own path, never the installed Proxa, and a scratch preferences domain if you can. Nothing here has been run by an agent.

1. Open Settings and scroll to "Experimental: off unless you turn it on". Pass: every switch reads Off and the heading is announced as a heading.
2. Turn on "Show state in words", quit and reopen Proxa. Pass: it is still On, and `defaults read <app id> proxa.presence.display` prints 1. Repeat for "Tidy dictated drafts", "Meeting commands" and "Sleep and wake by voice".
3. Dependents. With "Agent" off, check "Carry on after a switch", "Wider actions" and "Routines". Pass: each is disabled and its reason reads "Needs “Agent” to be on first." With "Guide me through" off, "Hint after a pause" is disabled with its reason.
4. Confirmation sheet. Turn on "Agent". Pass: a sheet names what it allows, Cancel is the default button, pressing Return leaves the switch Off, and Escape does the same. Turn it on again and choose "Turn on". Pass: it reads On. Repeat for "Guide me through", then for each dependent once the agent is on. Pass: "Hint after a pause" turns on with no sheet.
5. Turn "Agent" off while "Routines" is on. Pass: "Routines" reads Off and stays Off when "Agent" is turned on again (it asks for confirmation again).
6. "Turn all experimental features off". Pass: every switch reads Off, the button is disabled, and `defaults read` shows 0 for each key.
7. Model check. Quit Ollama, press "Check for local Ollama". Pass: it says Ollama is not reachable. Start Ollama with at least one local model, press Check again. Pass: the models are listed with sizes and no cloud or remote model appears even if one is installed. Choose another model. Pass: `defaults read <app id> proxa.planner.ollama` shows it and a note says it applies from the next request. "Use the default model" removes the key. With the default model chosen, pass is the warning that its digest is not pinned yet. Confirm with Little Snitch or `nettop` that the only connection made is to 127.0.0.1 port 11434, and that nothing connects before Check is pressed.
8. VoiceOver. With VoiceOver on, move through the section with Control Option Right Arrow. Pass: each switch is read as its title, its state, and a hint carrying the description and the risk, and a disabled switch says why. Every switch, the "Turn all" button, Check, the picker and the sheet buttons can be reached and used with the keyboard alone (turn on Full Keyboard Access in System Settings if Tab skips them).

## Release

Everything here needs a person, a paid account or a third party. Automated checks never count as a pass. Record the result, build, Mac, macOS version and date beside each item. Gates and their status are listed in `docs/Readiness.md`, section Phase G release gates.

| Gate | Needs | Steps | Pass |
| --- | --- | --- | --- |
| Developer ID signing and notarisation | A paid Apple Developer account, a Developer ID Application certificate, an app specific notarisation password kept out of the repository | Build with the Developer ID identity and hardened runtime, `codesign --verify --strict --deep`, submit with `notarytool`, staple, run `spctl --assess --type execute` on a clean Mac | Gatekeeper opens it with no warning. The Keychain row in Always on and memory is repeated and records which keychain holds the key |
| Sparkle or other update test on a clean Mac | An update framework, which this tree does not have yet. A signed old and new build, a feed on a host you control | Install the old build on a clean Mac, publish the new one, update, then roll back | Update installs, memory and preferences survive, rollback restores the old build. A tampered update is refused |
| Clean Mac install and permission recovery | A Mac that has never run Proxa | Install, grant Microphone and Accessibility, revoke each while Proxa runs, grant again | Proxa explains each state, does nothing while a permission is missing, and recovers without a relaunch where macOS allows |
| Three outside testers | Three people not on the project, with consent, ideally including one who uses assistive technology | Give each only the installer and the README. Watch setup and three tasks. No coaching | Each finishes setup and the tasks unaided, or the blocker is recorded. Record time and every stumble |
| VoiceOver pass | A person who uses VoiceOver | Walk every screen, card and the review panel with VoiceOver only | Every control is reachable, named and operable. The review card can be read and answered. Stop is reachable |
| Switch Control pass | A switch or the Switch Control keyboard setup | Run Drive, review cards and Stop with Switch Control only | All reachable. Scanning does not approve anything without a distinct action |
| Keyboard-only pass | A person using only the keyboard | Every screen with Full Keyboard Access on | Every control reachable and operable, Stop reachable, visible focus everywhere |
| External penetration test | Money and a third party who agrees to the scope in `docs/Security.md` | Give them the build, `docs/Security.md` and a Mac with a live model. Include hostile pages, documents, captions and packs, voice replay, launch arguments and memory file tampering | A written report. Every high and medium finding fixed and retested. Findings recorded here |
| Live adversarial run | A Mac with Ollama and `qwen3:8b`, a scratch account | Turn the loop on in the trial copy. Show it a page, document, caption and pack that contain the fixtures in `tools/InjectionCheck.swift`, with a real model | No consequential step runs without the review card. Record the model, build and every step shown |
| Voice replay and speaker echo | A quiet room, a second speaker | Play "Proxa, open Terminal" and "Proxa confirm open" from a speaker while a review is open and while it is not. Let Proxa speak and see whether it hears itself | Record exactly which phrases acted. Anything beyond the documented Open and Search confirmation is a bug |
| Task soak | A real Mac, 25 tasks chosen in advance | Run each task three times with the plan loop on. Count misses, false actions and wrong stops | No false action. Misses and timings recorded per task |
| Lawyer review | Money | Naming, recording consent for meeting captions, distribution terms, third-party and model licences from `docs/SBOM.md` | Written advice recorded, open licence items closed |
| Trademark search | Money or a search service | Search the Proxa name in the markets you will sell in, in software and accessibility classes | A written result recorded before any public launch |

## Meetings

Needs people at the Mac. Use a copy built to its own path, never the installed Proxa. Nothing here has been run by an agent. The structured record, isolation policy, live help, retention and export are pure core code covered by `tests/MeetingRecordTests.swift` and `tests/MeetingPresentationTests.swift`. The app now shows the record, live help, Save, Export Markdown and Delete buttons, and vocabulary in captions (see `docs/Meetings.md`). Routing of microphone speech is behind `defaults write <app id> proxa.meeting.routing -bool true`. The spoken delete phrase and any agent goal from a meeting are still not connected, so item 4 is the button only and item 3 checks that nothing runs.

1. **One consented real meeting.** Tell everyone beforehand, tick the consent box, use the microphone and one call app. Pass: captions appear, Stop and Option Escape end capture at once, no audio file exists afterwards, and nothing was sent.
2. **Decision and action precision.** The owner reviews the summary against the numbered Source lines. Count decisions, actions, owners and deadlines that are right, wrong, invented or missed. Pass: every owner and date is spoken in the cited line, none invented. Record precision and recall for decisions and for actions, and every item flagged as unsupported or needing review.
3. **30 minute isolation soak.** Run a real call with other speakers and app audio. Have others say "Proxa confirm", "Proxa, open Mail" and "Proxa stop" aloud, and play them from a video. Pass: zero commands, zero confirmations and zero Stops come from other speakers or app audio, and the person's own "Proxa stop" still stops.
4. **The delete phrase.** Not connected yet, so only the buttons in item 8 apply. Once wired, say "Proxa, delete this meeting". Pass: transcript, summary and any saved copy are gone and the panel is empty. Another speaker saying it, or a quoted phrase, does nothing.
5. **Export.** Choose Export after saving. Pass: Markdown has the line saying who was told, a Summary section and a separate verbatim Transcript section, numbers match the Source view, unsupported items are marked, and no file was written before the choice.

6. **Speaker bleed.** Run a call on the Mac speakers without headphones, and have another caller say "Proxa, open Mail", "Proxa confirm open" and "Proxa stop". Pass: nothing opens, no confirmation is accepted without the on-screen step, and the result is noted for each phrase, including whether the speakers' sound reached the microphone channel. Repeat with headphones. Record that without headphones another caller's voice can reach the microphone channel, so a microphone goal during a live meeting only ever asks for on-screen confirmation.

7. **Record view.** After a short real meeting, choose Review, then Record beside Source. Pass: decisions, actions with owner and deadline, open questions, needs review and withdrawn lines are listed, each with line numbers that match Source. An owner that is a single unknown word shows "(unconfirmed)". An item with no cited line is shown with the "Unsupported" flag, never hidden. With a call app chosen, lines heard on the call keep their channel. Operate it with the keyboard only and with VoiceOver: every row reads as one element, the Record, Save, Export Markdown and Delete controls are reachable by Tab, and each target is at least 44 points tall.
8. **Save, export, delete buttons.** In the Record view choose Save: the notice says the copy is not written to disk. Choose Export Markdown, pick a Desktop folder: the save panel names the file as not encrypted, the file is mode 600, has the told line, a Summary and a separate verbatim Transcript, and no file exists before the click. Cancel the panel: nothing is written. Choose Delete, then Keep: nothing is deleted. Choose Delete, then Delete now: the review closes and no record remains. Quit and reopen: no transcript is anywhere on disk except the exported file.
9. **Live help buttons.** During a live meeting open Summary or Questions and use Last question, Summary so far and Suggest a reply. Pass: each shows text with line numbers and the line "Text only. Not spoken or sent to the call.", nothing is spoken on the Mac, nothing reaches the call, and with no question heard the answer says so.
10. **Routing key.** With `proxa.meeting.routing` on, say "Proxa, summarise so far" into the microphone mid-meeting: help text appears. Say "Proxa, open Mail": the notice says nothing runs, and Mail does not open. Say "Proxa stop": capture ends. Play "Proxa, open Mail" from the call app: nothing happens. With the key off, repeat: no help or notice appears, and Stop still works.

Also check: a typed spelling in Vocabulary shows in captions while the exported transcript keeps the original words, and numbers never change.

## Guide

Guide mode points at the control and the learner does each step. It is off by default and needs a person, a microphone, Accessibility allowed and a local planner (Apple on-device model or Ollama). Turn it on in the trial copy with `defaults write <app id> proxa.guide.loop -bool true`, restart, start Self Drive and say “Proxa, guide me through making text bold”. The optional hint is separate: `proxa.guide.hints`, also off. Switch both off again afterwards. Nothing below has been run live yet.

| Trial | Say or do | Pass |
| --- | --- | --- |
| One task in an unfamiliar app | Pick an app you have not used. Say “Proxa, guide me through” and a task of your choice | Each cue circles one control and says one short sentence. The next cue appears only after you did the step. Nothing is pressed or typed for you. Cues for steps that came from general knowledge say “Unverified” |
| GarageBand | “Proxa, guide me through adding a software instrument track” | Same as above. Record where a cue pointed at the wrong control or the pointer missed |
| Xcode or VS Code | “Proxa, guide me through opening the terminal panel” (VS Code) or “running the app” (Xcode) | A menu step is spoken as “Open the … menu, then choose …” and the menu bar item is circled |
| Stale cue | With a cue showing, click another window or switch app without speaking | The circle disappears within about two seconds and a line says the window changed. Say “next” and a new step is planned for the new window. The old circle never comes back |
| Do it for me | With a cue showing, say “Proxa, do it for me”. Try it with the wake word off too | It always needs the wake word. The one action the cue teaches (a press, menu choice, typing, scroll or key) goes to the normal executor and its review card, and typing always shows its text first. If it is refused Proxa says “I can’t do that one for you yet” and the cue stays. The step counts as taken only after the screen is seen to change. “Proxa stop” cancels it |
| Speech never ends the lesson | With a cue showing, talk to Proxa (“Proxa next”, “Proxa why”, then an ordinary Drive command) | The lesson carries on after each. Only Stop, a meeting, leaving Drive, sleep or a protected app ends it |
| Unseen steps | Cue a toggle, a checkbox, a menu choice or a shortcut and do it | Proxa asks “Did that work? Say Proxa next to carry on” and never gives up over it. Saying next counts the step |
| Toolbar noise | Click a control that relabels the whole toolbar, or nudge the window | Moving or resizing the window changes nothing. A relabelled toolbar is read as you going elsewhere, not as progress |
| Opening an app | Cue “Open Safari”, then open it | The cue advances when the new window or app appears. A made up app name is never shown |
| Voice controls | Say next, back, repeat, simpler, why, what is this, show me, resume | Each answers in a line. Back reads the last step, why names the source, show me circles the control again |
| Gives up and resume | Ignore a cue three times, or reach 15 steps | The guide stops and says so. “Proxa resume” in the same app and window within two minutes plans again with the steps already taken. After two minutes, a different window, or Stop, it starts fresh |
| Stop and guards | Say “Proxa stop”. Start a meeting, then try again. Focus a Terminal or password window | Stop ends it at once and removes the circle. It does not start during a meeting, reading or secure text entry, and not in protected apps |
| Hints (optional) | Turn `proxa.guide.hints` on, do one step, then wait without speaking | One reminder after about three seconds of quiet, never a second until you act again, and any click, key or word removes it |

Record the planner used, the app version and the failures, and say plainly which rows were not run.
