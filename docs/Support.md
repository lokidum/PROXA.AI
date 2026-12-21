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
| Ask Claude (cloud) (needs Agent) | `proxa.planner.cloud` |
| Guide me through | `proxa.guide.loop` |
| Email by voice | `proxa.dictation.email` |
| Dwell to click | `proxa.pointer.dwell` |

| Press web page numbers | `proxa.numbers.web` |

Other switches (Carry on after a switch, Routines, Hint after a pause, Tidy dictated drafts, Meeting commands, Show state in words, Sleep and wake by voice, Always listen for Proxa, Learn my corrections) are listed in `docs/Drive.md`. "Wider actions" is read by the executor (`AgentWideMac.enabled` in `apps/macos/AgentWideNative.swift`, through `ExperimentalFlags.effective`), so it is off whenever Agent is off. "Ask Claude (cloud)" is read by the planner router (`core/CloudGate.swift`, `apps/macos/ClaudePlanner.swift`). Neither has been turned on in a running app. Every row below that says Experimental is automated only unless a note says otherwise.

## Matrix

Columns: **Fixed** is fixed voice commands, **Agent** is the agent loop (Agent switch), **Wider** is Wider actions, **Guide** is Guide me through, **Shaping** is dictation shaping into Proxa's draft, **Insert** is putting dictation into the app's own field, **Meetings** is meeting captions.

| App | Fixed | Agent | Wider | Guide | Shaping | Insert | Meetings |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Finder | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Notes | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Experimental (Insert switch) | Automated |
| TextEdit | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Automated | Automated |
| Safari | Automated | Not supported | Not supported | Not supported | Automated | Not supported | Automated |
| Chrome | Verified | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Not supported | Automated |
| Mail | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Experimental (Insert switch) | Automated |
| Messages | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Experimental (Insert switch) | Automated |
| Calendar | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Experimental (Insert switch) | Automated |
| Reminders | Automated | Experimental (Agent) | Experimental (Wider actions) | Experimental (Guide me through) | Automated | Experimental (Insert switch) | Automated |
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

**Default commands (Fixed, Automated only).** With every experimental switch off, these exact phrases now work after “Proxa,” in Self Drive: scroll to top or bottom, scroll left or right, page up, page down, scroll up or down a lot, zoom in, zoom out, actual size, switch to an app, minimise window, full screen, exit full screen, close window (with its card) and help. The grammar and tests are in `core/DefaultCommand.swift` and `tests/DefaultCommandTests.swift`; the paths they use are described in `docs/Drive.md`, "Default commands". Everything here is Automated at most: the grammar, the near misses, the step each phrase becomes and the generated help list are tested in `./test.sh`, and the app builds and passes `--smoke`. No phrase has been spoken to a running Proxa, and no window, scroll bar or View menu has been driven.

| App | Scroll | Zoom | Switch to | Minimise, full screen, exit | Close window |
| --- | --- | --- | --- | --- | --- |
| Finder | Automated | Refused: no View zoom item and no pack shortcut | Automated | Automated | Automated, with card |
| Chrome | Wheel step for page up and down, left, right and a lot. Top and bottom refused | Automated through the View menu, not live (the shortcut route is refused on web pages) | Automated | Automated | Automated, with card |
| Preview | Automated | Automated through the View menu or pack shortcut | Automated | Automated | Automated, with card |
| Notes, Mail, Calendar | Wheel step, same as Chrome | Refused: no zoom item | Automated (window frame only) | Automated (window frame only) | Refused |
| Messages, Reminders | Automated | Refused: no zoom item | Automated | Automated | Automated, with card |
| Safari | Refused: "I cannot act in Safari yet. Chrome works." | Same | Same | Same | Same |
| Protected apps | Refused | Refused | Refused | Refused | Refused |

Said in a protected app, every fixed command answers “Proxa does not act in this app for that, to keep what is in it private.” and “switch to” a protected app adds “Use Command Tab to go there yourself.” Safari windows are never read by Proxa, so every command here is refused there with “I cannot act in Safari yet. Chrome works.” Firefox, Edge, Brave and Arc are refused the same way with the generic “I couldn’t verify this window”. The apps Proxa will not read (`core/ScreenPrivacy.swift`) still allow the view only commands and refuse close window. Nothing here has been run on a live Mac. “Refused” there means the phrase is heard and Proxa says it cannot act, or says the app has no zoom command it can find. Exit full screen waits about a second for the Space change and then trusts only the window’s own flag. “Next app”, “previous app”, “mission control”, “show all windows” and “desktop 3” are built, with the limits below. “App windows” and “show desktop” are refused, because the Mission Control launcher documents no argument for them.

**Next app, Mission Control and desktop 3.** Nothing here has been run on a live Mac. “Next app” and “previous app” use recent order only for apps Proxa has seen come to the front since it started, and say when they used the order the apps opened. A private app is skipped and named, never entered. Mission Control opens with no argument, and while it shows Proxa refuses everything but Stop and “close mission control” with “Mission Control is showing. Say Proxa, close mission control, or press Escape.” It cannot see the view, so it forgets the belief on a click, a Space or front-app change, Stop, or after 60 seconds. Stop never opens or closes anything, and “close mission control” says “Press Escape to close Mission Control.” because Proxa has no safe way to confirm the view is showing. “Desktop 3” steps with the guarded next and previous desktop route (up to 16 steps, stopping on Stop, a private app or a secure field), reads the Spaces list from the preferences to count them, and says it could not confirm when that list does not agree afterwards. Full-screen apps count as steps but not as numbers. With two displays, or an unreadable list, it uses your own Switch to Desktop shortcut if it is on, and otherwise shows “Turn on Switch to Desktop 3 in Keyboard settings, Shortcuts, Mission Control, or say next desktop.” with a button that opens Keyboard settings and changes nothing. On the Mac this was written on, the “Move left a space” and “Move right a space” entries hold only an enabled flag and no stored key, which the older “next desktop” route refuses with “Check Mission Control shortcuts”. The new steps read that as the default Control and arrow and rely on the Space change notice to catch any mistake.

**Agent, Experimental.** Needs the Agent switch, Drive in Self drive, and a planner: the Apple on-device model first, then Ollama on 127.0.0.1, and only if neither is ready (or you say "use Claude for this") the optional cloud planner described under Cloud below. A real-screen read-only trial on 21 December 2026 (`docs/ManualTests.md`, "Planner on real screens") proposed the expected step for five of six Finder goals and three of three TextEdit goals. It pressed nothing. The Chrome row failed (the reader returned no snapshot) and the Notes row stopped at the focus sample, both not re-run. No spoken run of the loop is recorded. In Mail and Messages a press on a Send control needs a review card because its label contains "send". Mail and Messages also get a review floor on every step that acts: `core/RiskTier.swift` names `com.apple.mail`, `com.apple.ichat`, `com.apple.messages` and `com.apple.mobilesms`, and it compares the lowercased bundle identifier, so Messages (`com.apple.MobileSMS`) now gets the forced review. This is read from the code and from the unit tests. It has not been seen on a real Messages window.

**Agent, Safari, Not supported.** The native snapshot reader refuses Safari and the other browsers (`SnapshotReader.privateBundles`), and the web reader is Chrome only (`SnapshotWeb`). Without a snapshot the loop and Guide have nothing to plan from. `docs/ManualTests.md` still lists Safari trials, which the code does not allow.

**Wider, Experimental.** `proxa.agent.act.wide` is read now. With it on (and Agent on), the plan loop may take more kinds of step in the one window it is bound to, and every one of them shows a click-only review card first (`core/AgentWide.swift`, `apps/macos/AgentWideNative.swift`; details in `docs/Drive.md`, "Wider actions"). With it off, the executor takes the paths it took before.

- Allows, each only after you click Continue: a press on a native button, radio button, checkbox, tab, pop-up button or disclosure triangle; a menu path of two to six titles in an Apple-signed app or an app with a built-in pack, where only the last item is pressed; a keyboard shortcut that the app's built-in pack lists and does not mark risky, sent to that app only while it is in front; and typed text, up to 1,000 characters, into the focused native text field or text area, without pressing Return. Back, Forward, Show Sidebar and Hide Sidebar keep their earlier behaviour with no card.
- Refuses: links, in this version; any web content; the Apple menu, Services, Share, Open With and recent items in a menu path; a menu item that opens a submenu; apps whose interface is not English (the app's localisation must be English and its menu bar must have File and Edit, otherwise Proxa says "I can only do that in English apps for now"); protected apps and apps that run code or change the system (Automator, Shortcuts, Script Editor, Xcode, Disk Utility, Activity Monitor, Console, Migration Assistant, Keychain Access, Passwords, System Settings and terminal apps); controls or text with payment, password, passkey, keychain, wallet, banking or checkout wording; typed text that holds an at sign, a link, six digits in a row or words such as pin, password, secret or token; and combo boxes.
- Pop-up lists: a press on a pop-up button that only opens its list is reported as "I opened the pop-up menu but cannot choose in it yet, so I closed it", and the list is closed.
- Shortcuts on other keyboard layouts: a shortcut is refused unless exactly one key delivers the character both with and without Command, so on a layout such as "Dvorak, QWERTY Command" nearly every letter shortcut is refused.
- A step with no visible effect is reported as unverified ("I pressed it but could not see a change"), counts as a failed step and is not repeated. Typed text cannot be undone automatically yet.
- Evidence: the pure decisions are checked in `./test.sh` (`tests/AgentWideTests.swift`, `tools/AgentLoopCheck.swift`, `tools/InjectionCheck.swift`, `tools/StopMatrixCheck.swift`). The native paths (finding the control again, walking menus, posting keys, reading the selection, reading text back) have been type-checked only. They have not run against a live Accessibility tree. The hands-on list is `docs/ManualTests.md`, Planner, item 10.
- Choosing in a pop-up list. Proxa can now choose one item by its exact title (`choose`), after a card that names the pop-up and the item. It opens the list, presses the one matching enabled item, reads the pop-up's value and closes the list on any other outcome. It needs an English app and has not been tried on a live pop-up.
- Zoom in the plan loop, with the app's own View menu item or the pack's shortcut, and opening an http or https link in the default browser, are also behind this switch and always show a card. The card for a link names the site and says whether you said the address. Proxa cannot check the page it opened.
- Scroll, describing the screen, reading a value or the selected text, and finding a name among the controls on screen need only the Agent switch and show no card. Reading never reaches a secure field, a web page or a protected app. Double click, right click, hover and slider moves now work in a narrow form: say “Proxa, double click <name>” or “right click <name>” (any switch state), or let the planner use them with the agent and wide switches both on. Double click always shows a card, a right click shows its menu and a pick shows a card, and a menu is closed if you stop or do anything else. Proxa never drags files, rows, tabs or buttons: it only moves a slider along its own track. It will not right click or select in Mail or Messages. Nudging and moving objects need an app pack that says arrow keys move the selected object, and no built-in pack does. See `docs/Drive.md` for each step. None of this has been run against a live Accessibility tree.

**Cloud, Experimental, optional.** The cloud planner is in this tree (`core/CloudGate.swift`, `core/CloudRequest.swift`, `apps/macos/ClaudePlanner.swift`, `apps/macos/CloudPreviewCard.swift`, `apps/macos/CloudSettings.swift`) and is off by default. It needs the Agent switch, "Ask Claude (cloud)" on after a confirmation sheet, and your own Anthropic API key in the Keychain. It is asked only when no local planner is ready, or when you say "Proxa, use Claude for this". "Never use the cloud" wins over everything. It is never used for dictation, live meetings or Guide, nor during a meeting, in a protected app or in a private browser window. A meeting follow-up ("draft the follow-up email", "add those actions to Reminders") puts a finished meeting's decisions and actions in the goal; if Claude plans it, email addresses and phone numbers are removed, but names, owners, deadlines and the decision and action text are sent once you approve the preview. Every request first shows a card with the exact redacted text, and only a real mouse click on Send sends it, which means keyboard, voice and switch users cannot approve it. The first run with a real key has not been done, so it is Automated only. Details: `docs/Privacy.md` and `docs/Security.md` section 4.11.

**Guide, Experimental.** It teaches and does not act, except "Proxa, do it for me" which hands one step to the executor and its review card. No live run is recorded. Every trial in the Guide section of `docs/ManualTests.md` says it has not been run.

**Shaping, Automated.** Shapes the draft Proxa holds, using the field label, role and site read when you start speaking. Formats exist for Mail (email), Messages (message), Notes and TextEdit (document), Calendar and Reminders (entry), Chrome and Safari by site (for example Gmail, ChatGPT, Canva) and code editors (literal). Finder, Preview, Premiere and CapCut fall to plain tidy-up. The 40-case formats suite runs in `./test.sh`. The "Dictation by app" table in `docs/ManualTests.md` has no recorded results. Password, card and similar fields, protected apps, secure input and private browser windows get no shaping.

**Insert.** "Insert draft" puts a reviewed draft into a focused TextEdit document only. Live TextEdit acceptance is open (`docs/Readiness.md`). The "insert into the field you were in" key `proxa.dictation.insert` ("Insert dictation into the field" in Settings, Experimental, off by default, acts so it needs a confirmation) is connected: with it on, "Proxa, insert it" offers the text dictated into that field since you began to speak, behind a review card, in Notes, Mail, Messages, Reminders, Calendar and TextEdit (native text fields only). Experimental means decided and unit tested, never run live. Web text boxes, including Chrome, Safari and Canva, are Not supported and are refused with a sentence saying nothing was inserted (`docs/Drive.md`).

**Meetings, Automated.** Captions use the microphone plus one call app you choose, need local English speech on macOS 26 or later, stop at 15 minutes or 7,500 units, and save no audio. With a call app chosen, captions and the review label lines You (microphone) and Others (call audio, everyone mixed, never told apart). A meeting is stored, encrypted, only if you choose Save, for the time set in Settings (default 90 days), and a call line labelled Others can never run or confirm a command. Without headphones the call audio comes out of the speakers and reaches the microphone, so a caller who says "stop" can stop the capture; headphones avoid it. Words heard on both inputs at nearly the same moment are labelled Unsure, never You. Not tested with a real call. No live meeting, call app or call audio has been tested (`docs/Meetings.md`, `docs/ManualTests.md` Meetings). The "Live captions" panel is separate and uses a private Core Audio tap of Mac audio excluding Proxa. The same applies to every row.

**Meeting record by voice, Experimental in part.** The Record view has a “Listen for a command” button in every build (no switch, nothing listens until you click it). “Proxa, delete this meeting” only shows Keep and Delete now, and a click deletes. “Proxa, draft the follow-up email” and “Proxa, add those actions to Reminders” need Act on a finished meeting (`proxa.meeting.followup`), which needs Agent and Meeting commands, and they also say so in words unless Carry on after a switch and Wider actions are on (`docs/Meetings.md`). Automated only. Never run with a microphone or a real meeting. The goal tells the agent not to send, and a press on a Send control needs a review card. Composing an email end to end is not proven.

**First run, Automated only.** The first run is eight numbered steps and a closing page (`docs/Onboarding.md`; `core/FirstRun.swift`). It works by voice, keyboard or one switch, each page repeats once after about 20 seconds and then waits in silence, and it resumes at the same page after a quit. Permissions are only ever the person's own choice in the macOS window: a spoken "allow" opens that window and nothing else, and nothing is granted by a word, a timeout or a button in Proxa. The microphone opens only from a visible control or Option Space, and never in a check or smoke launch. "Say the name" is judged by the same wake gate as the wake listener, and the Stop practice measures the real Stop path. Neither practice can run a Drive command. Permissions for the microphone, speech, Accessibility and Screen Recording still need a person or macOS Voice Control or Switch Control, so the first run is not hands-free from a clean start. Proxa has one wake name, so the first run does not offer another. The brain page only describes what runs where and changes no setting. No real microphone, VoiceOver, Voice Control or switch has been used with it. "Start the first run again" is in Settings, Always on.

## Numbers on any window

“Proxa, show numbers” and “Proxa, click 14” are fixed commands with no switch for native apps (`docs/Drive.md`, Numbers on any window). Automated only: the selection, order, badge placement, spoken number parsing, expiry, stale refusal and risk decisions are covered by `tests/NumberOverlayTests.swift`. Nothing has been run on a live Accessibility tree or with the badges on screen.

| App | Show numbers | Click a number |
| --- | --- | --- |
| Finder | Automated | Automated. Only the short allow-list in `docs/Drive.md` is pressed with no card. Everything else shows a card |
| Chrome | Automated | Needs `proxa.numbers.web`, always a card |
| Preview | Automated | Automated |
| TextEdit and other native apps | Automated | Automated |
| Notes, Mail, Messages, Calendar, Reminders | Refused (never read) | Refused |
| Safari | Refused | Refused |
| Xcode and protected apps | Refused | Refused |

## Updates

| Copy of Proxa | Check for updates | Install an update |
| --- | --- | --- |
| Developer ID signed and notarised, built with the update key, in a folder you can write to (for example `/Applications`) | Automated (once a day at most, or on request) | Automated only. Never run with a real release |
| Developer ID signed without the update key (`PROXA_UPDATE_PUBLIC_KEY` unset) | Automated | Not supported: "Open the download page" |
| Developer ID signed, but translocated, run from the DMG or in a folder you cannot write to | Automated | Not supported: "Open the download page" |
| Ad hoc build from `./build.sh`, CI or source | Automated | Not supported: nothing can be verified, so only "Open the download page" |
| Beta releases | Experimental ("Include beta releases" in Settings, Updates, off by default) | As above |

Updates come from the repository's GitHub Releases. Settings, Updates has "Check for updates automatically" (on by default, sends nothing but a version request to GitHub), "Include beta releases", Check now, the current version and the last check. The menu bar has "Check for Updates…". Stop cancels a check, download or verification, or discards a verified update that is waiting. Install waits while a meeting, capture, agent task or video export runs. To go back to the previous version after an update, quit Proxa and in `/Applications` run `mv Proxa.app ~/.Trash/Proxa-bad.app && mv .Proxa-previous.noindex Proxa.app`, then check it before opening it: `codesign --verify --strict --deep -R '=anchor apple generic and identifier "co.nunik.proxa.local" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[subject.OU] = "TEAMID"' Proxa.app` and `spctl -a -t exec -vv Proxa.app` must both pass (TEAMID is the Team ID of the Developer ID certificate that signs Proxa releases, as in `docs/Build.md`). Open Proxa only if both pass; otherwise move that folder to the Trash and install the previous version from the download page. If Proxa says it may be damaged after an update, reinstall it from the download page. See `docs/Build.md`, "Publishing an update", `docs/Privacy.md`, "Update checks" and `docs/Security.md` section 7.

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
- **Saving audio or identifying speakers.** No audio file is written. Lines are labelled You and Others only (microphone and call audio). Proxa does not tell apart the people inside Others, and has no diarisation.
- **Installing an update you did not choose, or one it cannot verify.** Nothing downloads or installs without a click on Install. An update that is not signed and notarised by the same developer team, or is not newer, is refused and deleted. Installer packages and scripts are never run, and administrator rights are never requested.
- **Doing more than Stop allows.** "Proxa stop", the X button and Option Escape always cancel pending work. A press already sent to another app cannot be recalled.

## Saved spellings

- **Where they are.** In Proxa's encrypted memory file on this Mac, not in a plain file. The Dictionary lists them with add, edit and remove, **Export my spellings** (a plain text file you choose the place for) and **Import**.
- **After an update.** The first launch moves your spellings from the old `vocabulary.json` into the encrypted file, checks them and removes the plain file. If the move cannot finish, Settings and the Dictionary say so once: your old file is left as it is and read only, and changes are refused until the move can finish. If the Keychain is locked or access is denied, saved spellings are unavailable for that session and temporary ones still work.
- **Going back.** An older Proxa that shares the data folder will see an empty dictionary after the move. Back up `~/Library/Application Support/co.nunik.proxa.local` before the first launch of a new build, or use **Export my spellings** first.

## Known gaps in this document's sources

- `docs/Security.md` section 4.7 now lists what is stored: the encrypted memory file (which now also holds saved spellings), the legacy plain `vocabulary.json` that the first launch of the new build moves and removes, and seven days of activity labels in preferences. Earlier wording said the encrypted file was the only thing stored. The Forget everything card removes saved spellings only when its box is ticked.
- `docs/ManualTests.md` still names Safari in several agent trials (Planner items 1, 3, 8, 9 and the Press line of item 10). The code refuses Safari for the agent (`SnapshotReader.privateBundles`), so use Finder or TextEdit for those.
- `proxa.dictation.insert` is connected (`apps/macos/DictationInsertFlow.swift`) and is Experimental. It has never been run live.
- `proxa.dictation.email` (“Email by voice”) is connected (`apps/macos/EmailComposeFlow.swift`) and is Experimental. “Proxa, email Sam that Thursday works” opens a filled in email in your default mail app (Mail, or Gmail in Chrome only if Chrome handles mailto: links) after you click Open in Mail on a review card, and never sends. Contacts is read only if you click Allow Contacts access in Settings. “Reply saying” is understood but not carried out. It has never been run live.
- `proxa.pointer.dwell` (“Dwell to click”) is connected (`apps/macos/GazeFlow.swift`) and is Experimental. It starts resting each launch: say “Proxa, resume dwell” or use Resume dwell in the menu bar. The pause key is Control Shift P and the confirm key Control Shift Return by default, both changeable in Settings and neither using Control with Option, which VoiceOver uses. A parked pointer presses once, and not again until it has left and a second has passed. It presses only a plain navigation button after a visible countdown, and everything else waits for “Proxa, confirm” or the confirm key. Settings has a Head and eye pointer page that opens the macOS pointer settings (it never changes them) and a corner check that only reports whether the pointer reaches each corner. Proxa uses no camera and reads no eye data. If it will not count down, the ring is absent or a press is refused, the first thing to check is the reason it gives, which is shown in the Settings page. It has never been run live, and never with a real eye tracker.
- "Always listen for Proxa" has a switch, tested decision logic and a native armer (`apps/macos/WakeArmer.swift`) that has only been checked with fakes. If Settings says "Not listening", the microphone or recogniser kept failing. It tries again by itself once after 5 minutes and again when the screen unlocks or a capture ends; turn the switch off and on to try at once. With the switch on, Stop and "Proxa sleep" leave the microphone indicator on: only the switch closes it.
- No test with a person using VoiceOver, Switch Control, a physical switch or an outside tester has been run.

**Numbered desktops and macOS updates.** “Desktop 3” counts Spaces by reading the Spaces preferences read-only. That is not a documented interface and may stop working after a macOS update. If that happens Proxa says it cannot confirm, and offers “next desktop” and “previous desktop”.
