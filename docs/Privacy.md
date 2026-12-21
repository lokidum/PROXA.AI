# Proxa privacy statement

**Draft, not yet reviewed by a lawyer.**

21 December 2026, Proxa 0.119.2 (build 127). Written from the code and `docs/Security.md`. Where a statement is a reading of the code and not something measured, it says so. Nobody has watched the app's network traffic.

## The short version

Proxa has no account, no server of its own, no analytics and no crash reporting that sends anything. A search of the Swift source and build scripts found no analytics, telemetry, upload or tracking code. One optional switch, off by default, saves crash and hang reports on this Mac only (see "Crash and hang reports" below). Speech recognition is on the Mac. The network calls the code makes are to a local Ollama model on your own Mac (127.0.0.1), a web request for a fixed public manual page when you ask for a manual lesson, and, only if you turn on the optional Claude planner and add your own key, one request to Anthropic each time you click Send on a preview (see "The optional Claude feature" below). The Claude planner is off by default.

macOS itself may send its own diagnostics and crash reports under your system settings. Proxa does not control that and nobody has reviewed it.

## What stays on your Mac

- **Speech recognition.** The code requires on-device recognition (`requiresOnDeviceRecognition`). Audio is not sent to a speech service by Proxa.
- **What you say.** Commands, dictated drafts and meeting speech are held in memory only. Quitting Proxa discards the draft. A short audio buffer may be held in memory, for example up to five seconds for a second reading of a command, and is never saved.
- **Always listen for Proxa (experimental, off by default).** With the switch on, and only if you already allowed the microphone and speech recognition, Proxa keeps the microphone open while it is awake and idle and runs its own on-device recogniser to hear its name. The Mac's microphone indicator stays on while it waits. It refuses to run if on-device recognition is not available and never uses a server recogniser. What it hears goes only to the check for its name and is then dropped: no audio and no text is kept, logged, shown or passed on, and the recogniser's buffer is thrown away at every pause and at least every 12 seconds. Stop and "Proxa sleep" do not close the microphone: Stop ends what Proxa is doing and it goes on listening for its name, and asleep it still listens for "Proxa wake up", with the indicator on. Only turning the switch off closes it. It pauses while the screen is locked, the displays sleep, the Mac sleeps, a password field is active, a meeting is live or another capture runs; the lock is detected on a best effort basis and is checked live. Anyone's voice, or a recording, that says "Proxa" can start a command capture. See `docs/Security.md` section 4.9.
- **Meeting record listener.** On the meeting Record view, "Listen for a command" opens the microphone once, only when you click it, for one short command. It needs no experimental switch: it is in every build, because nothing listens until you click. It never asks for microphone or speech access; without them the click shows "Voice is not set up. Allow microphone and speech in Settings first." and opens nothing. The words go only to the meeting command check (delete this meeting, draft the follow-up email, add those actions to Reminders) and are then dropped. Anything else is reported as "Not a meeting command" and not kept.
- **Screen information.** Control names and page labels read through Accessibility are held in memory for the current step. Field contents are never collected. Labels containing digits, addresses, paths or very long text are blanked before the planner sees them.
- **Insert dictation into the field (experimental, off by default).** With “Insert dictation into the field” on, “Proxa, insert it” puts the shaped draft into the focused field of Notes, Mail, Messages, Reminders, Calendar or TextEdit after you click Insert on a review card. The text goes into that app by Accessibility, not through the clipboard, and Proxa never presses Return or Send. The held draft is cleared on Stop. Whatever the other app then does with the text is up to that app.
- **Email by voice (experimental, off by default).** With “Email by voice” on, “Proxa, email Sam that Thursday works” looks the name up in your Contacts on this Mac and opens a new email in your default mail app. Contacts is read on this Mac only and never sent anywhere by Proxa. Proxa does not ask for Contacts access by itself: it reads macOS's own status first, and the only request is the “Allow Contacts access” button in Settings that you click. Without access it asks you to say or type the address. The recipient, subject and body are not stored or logged by Proxa and are held only while the review card is up. When you click Open in Mail they go to the app that handles mailto: links on your Mac, and if that is a web mail page they go to that page, as any email you write there would. Proxa never presses Send.
- **Wider actions.** With "Wider actions" on, text Proxa types into a field, a menu path or a shortcut is shown on a review card and written straight into the other app. Proxa keeps none of it, and if the Claude planner is used, text Proxa typed earlier is replaced by its length in what is sent (`core/CloudRequest.swift`). Typed text containing an at sign, a link, six digits in a row or words such as pin, password, secret or token is refused (`core/AgentWide.swift`).
- **Meeting captions.** No audio file is saved, ever. By default the transcript and summary exist only while the review is open, and Stop discards the session. A meeting is kept only if you choose Save in the record and confirm, and then it is stored encrypted on this Mac (a second encrypted file beside the memory file, same key) for the time you chose in Settings, "Keep saved meetings for" (30 days, 90 days by default, 1 year or until you delete it). If the encryption key is not available Proxa refuses to save and writes nothing. You can rename, export, delete one or delete all from "Saved meetings". Export Markdown writes a plain, unencrypted file where you choose. Saved meetings are never sent anywhere. When the call audio is captured too, lines are labelled You and Others. Others is everyone on the call audio mixed. Proxa does not tell people apart.
- **The local model.** Planning uses the Apple on-device model first, then Ollama on 127.0.0.1:11434. The loopback client accepts only that address. Ollama models marked remote, and any model name containing "cloud", are refused for planning and for tidying dictation (`OllamaPlanner.validName`, `apps/macos/DictationFormatter.swift`). Ollama itself is not part of Proxa. What it logs is up to your Ollama install. If you choose "Tidy dictated drafts", your dictated words go to that local model.

## What is stored, and where

| What | Where | Notes |
| --- | --- | --- |
| Encrypted memory | `~/Library/Application Support/co.nunik.proxa.local/memory/memory.bin` | Holds only what you put there: snippets, saved routines, per-app corrections (wrong spelling, right spelling, app identifier, never the sentence) and five preferences (speech pace, lesson voice, dock side, caption size, coaching hints). AES-GCM, key in the Keychain, folder mode 0700, file mode 0600. Caps: 200 corrections, 100 snippets. |
| Saved meetings | `~/Library/Application Support/co.nunik.proxa.local/memory/meetings.bin` | Only meetings you chose to save: title, start and end, speaker names, the transcript text, the summary (decisions, actions, owners, deadlines, open questions) and the notes and email texts you edited. Never audio. AES-GCM with the same Keychain key as the memory file, folder mode 0700, file mode 0600, up to 200 meetings. Kept for the time chosen in Settings (default 90 days). Delete one, delete all, or Forget everything. |
| Saved spellings (Dictionary) | `vocabulary.json` in the `co.nunik.proxa.local` folder, beside the `memory` folder | **Plain text, not encrypted.** The save screen says "Save as plain text on this Mac". Up to 100 entries. Spellings marked "This session" are not written. |
| Activity history | Proxa's preferences | On by default. Fixed action names and dates only (for example "Text added to draft"), up to 2,000 entries for seven days. Settings has a switch ("Keep seven days of activity"), individual removal and Clear history. |
| Preferences | Proxa's preferences | Settings, experimental switches, window position. |
| Crash and hang reports | `~/Library/Application Support/co.nunik.proxa.local/Diagnostics/` | **Only if you turn on "Save crash and hang reports"** in Settings, Diagnostics. Off by default. Up to ten JSON files, named by kind and time. Never uploaded. |
| Exports | Where you save them | Plain text. Not encrypted. |

The draft, dictation, transcripts, screen text and audio have no field in the memory record. A saved meeting lives in its own encrypted file, never in the memory record.

The key location depends on how the build is signed. An ad hoc build uses the legacy login keychain and may show a Keychain prompt after each rebuild. If you deny it, saved memory cannot be read and Proxa leaves the file alone. Settings says which keychain holds the key. This has been observed only on the development Mac. See `docs/Security.md` section 4.7.

## Crash and hang reports

Settings has a Diagnostics switch, "Save crash and hang reports", with the text "Saves crash and hang reports on this Mac only. Nothing is sent." The setting is `proxa.diagnostics.enabled`. It is a plain setting, not an experimental flag, and it is off by default.

- **Off.** Proxa registers nothing with the system for this and creates no folder.
- **On.** Proxa asks macOS (MetricKit) for crash and hang diagnostics and writes each one as a JSON file in the folder above. Metric payloads (battery, launch time and the like) are not requested and nothing else is kept. Only the call stack and the device and app details macOS attaches are kept (OS version, app version, device type, signal). Any exception reason text is removed, because it can quote what was on screen. Typed, spoken or screen text is not part of this and the code never adds any.
- **Limits.** At most ten files. The oldest is deleted first. A report over 2 MB is dropped.
- **Never sent.** There is no upload code. The files are for you to read, or to attach to a message if you choose.
- **See and delete.** "Show in Finder" opens the folder. "Delete reports" removes only the files Proxa wrote, after a confirmation, and the folder if it is then empty. Turning the switch off stops new reports and leaves the saved ones until you delete them.
- **Not verified.** Nobody has seen macOS deliver a real report to this app. macOS decides whether and when, usually the next day after a crash. The scrubbing and retention rules are tested on fixtures only.

## See, export and delete

- **Memory.** Settings, Always on, "What Proxa remembers" shows counts. **Export…** writes readable JSON of the saved items, with no key or draft text. **Forget everything** is a Settings button that needs no switch. It deletes the memory file, every saved meeting and the key after a confirmation, and cannot be undone. Only when the experimental switch "Learn my corrections" (`proxa.memory.learn`) is on can you also say "Proxa, forget everything" to Drive, which opens a click-only card with Cancel as the default. That card has two ticked boxes, "Also delete my saved spellings" and "Also delete the seven-day activity history"; untick either to keep it. A meeting, or text on screen, cannot ask for it.
- **Spellings.** The Dictionary page lists them, removes one or clears all. The Settings button does not touch them, and the spoken Forget everything card deletes them unless you untick its box. They are plain text, and moving them into the encrypted file is an open item (`docs/Security.md`, section 5).
- **Activity history.** The History page lists, removes one or clears all. Turning the switch off clears it.
- **Meetings.** The record view has Save (after a confirmation), Export Markdown and Delete (two clicks, which also removes the saved copy). "Saved meetings" lists, searches, opens, renames, exports and deletes saved meetings, and Delete all removes them all. Settings, "Keep saved meetings for" sets how long.
- **Everything.** Deleting the folder `co.nunik.proxa.local` in Application Support and Proxa's preferences removes what Proxa stores. A secure erase is not done, and Time Machine or Spotlight copies were not reviewed.

## Permissions and why

| Permission | Why | If you do not allow it |
| --- | --- | --- |
| Microphone | "Listen for a single command or keep listening in Drive until you stop." The microphone is never started at login unless you turned on the experimental "Always listen for Proxa", which opens it only after access was already given. | No voice. Typing still works. |
| Speech Recognition | "Transcribe commands on this Mac. Proxa requires offline recognition." | No voice commands. |
| Accessibility | Read control names and act in other apps. It is the permission that lets Proxa press and type, so it is never silently granted. | Proxa cannot see or act in other apps. |
| Screen Recording (optional) | Only for "Read creative app controls visually": a bounded crop of one supported toolbar, read locally, no image kept. Off by default. | Proxa uses Accessibility names only. |
| Contacts (optional) | The Info.plist text: “Look up the name of a person you ask Proxa to email, in your Contacts on this Mac. Proxa asks only when you click Allow Contacts in Settings. Names and addresses stay on this Mac and are not stored.” Used only by “Email by voice”, and only after you click the button. | Proxa asks you to say or type the address. |
| System audio capture | The Info.plist text: "Transcribe the selected meeting app or, when you start live captions, all Mac audio including calls and notifications. Speech stays on this Mac." Used only when you start Meeting or Live captions. | No meeting or Mac-audio captions. |
| Login item (optional) | "Open Proxa at login", off by default. It is offered once on the Welcome card in first-run setup, with a Skip, and it has a switch in Settings, Always on. Neither needs an experimental switch. Nothing is registered until you press the button or the switch. | Proxa opens only when you start it. |

## Network use in this build

1. Loopback to Ollama on 127.0.0.1, only after you press "Check for local Ollama" or ask for a task that uses a local model.
2. An HTTPS GET for a fixed public manual chapter (for example docs.blender.org, manual.audacityteam.org, help.libreoffice.org, code.visualstudio.com) when you ask Proxa to find a manual. It carries no cookie or text of yours, but the publisher can see the chapter requested and your IP address. The host list is in `docs/SBOM.md`.
3. Links Proxa opens in Chrome on your request (a Google search, a Canva page). Google and Canva then apply their own policies. Do not include private information in a search.
4. Links that open System Settings.
5. Optional: an HTTPS POST to `api.anthropic.com` for the Claude planner, described below. Off by default.

## The optional Claude feature

The Claude planner is in this build (`core/CloudGate.swift`, `core/CloudRequest.swift`, `apps/macos/ClaudePlanner.swift`, `apps/macos/CloudPreviewCard.swift`). It is off by default and does nothing until you turn it on, add your own key, and click Send on a preview. The first run with a real key has not been done, and nobody has watched its network traffic.

- **How it is turned on.** The Agent switch must be on. Then turn on "Ask Claude (cloud)" in Settings under Experimental (`proxa.planner.cloud`), which shows a confirmation sheet, and paste your own Anthropic API key into the Cloud planner section. The key goes straight into the Keychain and is never shown again. "Never use the cloud" (`proxa.planner.cloud.never`) beats everything, including a spoken "use Claude for this".
- **When Proxa asks Claude.** Only for the agent's next step, and only when no local planner is ready or when you say "Proxa, use Claude for this". Not for dictation, meetings or Guide. Not during a meeting, not in a protected app, and a private browser window is never read, so none reaches it.
- **What is sent, to whom.** To Anthropic at `api.anthropic.com`, per request: your spoken goal; for each control on screen its number, kind, enabled and focused state and its label if it has one; up to ten earlier steps and their outcomes, with text Proxa typed earlier replaced by its length; short menu and shortcut notes for the app; and Proxa's fixed instructions. Not sent: screenshots, audio, what is typed in fields, file contents. The key is sent in one header only.
- **Preview.** Every request first shows a card, "Send to Claude?", with the exact redacted text and two buttons, Cancel (the default) and Send. The card is hidden from screen sharing. Send is disabled for the first 0.8 seconds and works only from a real mouse press and release on the button. Speech, the keyboard and an Accessibility press do not send. Each step shows a new card. This means a person who cannot use a mouse cannot use the Claude planner, which is a cost of the design and was not tested with real users.
- **What masking catches.** Email addresses, phone numbers and other digit runs of 8 or more, key and token shapes, IP and MAC addresses, URL query strings, fragments and passwords, and file paths under your home folder, which are reduced to the file name.
- **What masking does not catch.** It matches patterns, not meaning. A name, address, health detail, amount or any other free text in your goal or a label is sent as written, as are the names of the front app, window and files. Short numbers, numbers written as words, and keys in unusual shapes can pass. Read the card.
- **Network behaviour.** One attempt, a 12 second limit, no retry. The request ignores system proxies. The User-Agent is the fixed word "Proxa". Anthropic also sees your IP address, as any web request does. If the model you named cannot answer, the service may answer with a different Claude model, and the card says so.
- **After it leaves.** Anthropic then handles the request under its own terms and retention, which Proxa cannot change. Proxa logs nothing from the reply, and the reply can only propose one step from Proxa's fixed list, which still goes through the usual checks and review cards.

## Children, sharing and law

Proxa does not sell or share data, because it does not collect any. This draft has not been checked against the Australian Privacy Principles or any other law. Recording consent in meetings is your responsibility (see `docs/Terms.md`).

## Contact

[contact to be added by the owner]
