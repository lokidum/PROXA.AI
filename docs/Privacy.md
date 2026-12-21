# Proxa privacy statement

**Draft, not yet reviewed by a lawyer.**

21 December 2026, Proxa 0.119.2 (build 127). Written from the code and `docs/Security.md`. Where a statement is a reading of the code and not something measured, it says so. Nobody has watched the app's network traffic.

## The short version

Proxa has no account, no server of its own, no analytics and no crash reporting in this build. A search of the Swift source and build scripts found no analytics, telemetry, crash-reporting or tracking code. Speech recognition is on the Mac. The only network calls the code makes are to a local Ollama model on your own Mac (127.0.0.1) and, when you ask for a manual lesson, a web request for a fixed public manual page.

macOS itself may send its own diagnostics and crash reports under your system settings. Proxa does not control that and nobody has reviewed it.

## What stays on your Mac

- **Speech recognition.** The code requires on-device recognition (`requiresOnDeviceRecognition`). Audio is not sent to a speech service by Proxa.
- **What you say.** Commands, dictated drafts and meeting speech are held in memory only. Quitting Proxa discards the draft. A short audio buffer may be held in memory, for example up to five seconds for a second reading of a command, and is never saved.
- **Screen information.** Control names and page labels read through Accessibility are held in memory for the current step. Field contents are never collected. Labels containing digits, addresses, paths or very long text are blanked before the planner sees them.
- **Meeting captions.** No audio file is saved. The transcript and summary exist only while the review is open. Stop discards the session. Nothing is saved to disk unless you choose Export Markdown, which writes a plain, unencrypted file where you choose. "Save" in the meeting record only holds a copy in memory.
- **The local model.** Planning uses the Apple on-device model first, then Ollama on 127.0.0.1:11434. The loopback client accepts only that address. Ollama models marked remote, and any model name containing "cloud", are refused for planning and for tidying dictation. Ollama itself is not part of Proxa. What it logs is up to your Ollama install. If you choose "Tidy dictated drafts", your dictated words go to that local model.

## What is stored, and where

| What | Where | Notes |
| --- | --- | --- |
| Encrypted memory | `~/Library/Application Support/co.nunik.proxa.local/memory/memory.bin` | Holds only what you put there: snippets, saved routines, per-app corrections (wrong spelling, right spelling, app identifier, never the sentence) and five preferences (speech pace, lesson voice, dock side, caption size, coaching hints). AES-GCM, key in the Keychain, folder mode 0700, file mode 0600. Caps: 200 corrections, 100 snippets. |
| Saved spellings (Dictionary) | `vocabulary.json` in the same folder | **Plain text, not encrypted.** The save screen says "Save as plain text on this Mac". Up to 100 entries. Spellings marked "This session" are not written. |
| Activity history | Proxa's preferences | On by default. Fixed action names and dates only (for example "Text added to draft"), up to 2,000 entries for seven days. Settings has a switch ("Keep seven days of activity"), individual removal and Clear history. |
| Preferences | Proxa's preferences | Settings, experimental switches, window position. |
| Exports | Where you save them | Plain text. Not encrypted. |

The draft, dictation, transcripts, screen text and audio have no field in the memory record.

The key location depends on how the build is signed. An ad hoc build uses the legacy login keychain and may show a Keychain prompt after each rebuild. If you deny it, saved memory cannot be read and Proxa leaves the file alone. Settings says which keychain holds the key. This has been observed only on the development Mac. See `docs/Security.md` section 4.7.

## See, export and delete

- **Memory.** Settings, Always on, "What Proxa remembers" shows counts. **Export…** writes readable JSON of the saved items, with no key or draft text. **Forget everything** deletes the memory file and its key after a confirmation, and cannot be undone. With "Learn my corrections" on you can also say "Proxa, forget everything", which opens a click-only card with Cancel as the default.
- **Spellings.** The Dictionary page lists them, removes one or clears all. Forget everything does not touch them.
- **Activity history.** The History page lists, removes one or clears all. Turning the switch off clears it.
- **Meetings.** The record view has Export Markdown and Delete (two clicks).
- **Everything.** Deleting the folder `co.nunik.proxa.local` in Application Support and Proxa's preferences removes what Proxa stores. A secure erase is not done, and Time Machine or Spotlight copies were not reviewed.

## Permissions and why

| Permission | Why | If you do not allow it |
| --- | --- | --- |
| Microphone | "Listen for a single command or keep listening in Drive until you stop." The microphone is never started at login. | No voice. Typing still works. |
| Speech Recognition | "Transcribe commands on this Mac. Proxa requires offline recognition." | No voice commands. |
| Accessibility | Read control names and act in other apps. It is the permission that lets Proxa press and type, so it is never silently granted. | Proxa cannot see or act in other apps. |
| Screen Recording (optional) | Only for "Read creative app controls visually": a bounded crop of one supported toolbar, read locally, no image kept. Off by default. | Proxa uses Accessibility names only. |
| System audio capture | The Info.plist text: "Transcribe the selected meeting app or, when you start live captions, all Mac audio including calls and notifications. Speech stays on this Mac." Used only when you start Meeting or Live captions. | No meeting or Mac-audio captions. |
| Login item (optional) | "Open Proxa at login", off by default. | Proxa opens only when you start it. |

## Network use in this build

1. Loopback to Ollama on 127.0.0.1, only after you press "Check for local Ollama" or ask for a task that uses a local model.
2. An HTTPS GET for a fixed public manual chapter (for example docs.blender.org, manual.audacityteam.org, help.libreoffice.org, code.visualstudio.com) when you ask Proxa to find a manual. It carries no cookie or text of yours, but the publisher can see the chapter requested and your IP address. The host list is in `docs/SBOM.md`.
3. Links Proxa opens in Chrome on your request (a Google search, a Canva page). Google and Canva then apply their own policies. Do not include private information in a search.
4. Links that open System Settings.

## The optional Claude feature (not in this build)

This tree has no cloud planner, no Claude code and no place to store a key. Everything below is conditional and describes the design on the separate `cloud-adapter` branch (`docs/Security.md` there, section 4.9). It must be checked again before it ships, and the first run with a real key has not been done.

**If the optional cloud planner is included in your build and you turn it on and add your own key:**

- It is off by default, needs the Agent switch, and asks for confirmation when turned on. The key is kept in the Keychain.
- Proxa asks Claude only when no local planner is ready, or when you say "use Claude for this". A separate "never" setting overrides everything. It is not used for dictation, meetings or Guide, and not in protected apps or during a meeting.
- **What is sent, to whom:** to Anthropic at `api.anthropic.com`, per request: your spoken goal; for each control on screen its number, kind, enabled and focused state and its label if it has one; up to ten earlier steps and their outcomes; short menu and shortcut notes for the app; and Proxa's fixed instructions. Not sent: screenshots, audio, what is typed in fields, file contents.
- **Preview:** every request first shows a card with the exact redacted text, with Send and Cancel (Cancel is the default). Send works only from a real mouse click. Speech, the keyboard and an Accessibility press do not send. Each step shows a new card.
- **What masking catches:** email addresses, phone numbers and digit runs of 8 or more, key and token shapes, URL query strings, fragments and passwords, and file paths reduced to the file name.
- **What masking does not catch:** it matches patterns, not meaning. A name, address, health detail, amount or any other free text in your goal or a label is sent as written. Short numbers, numbers written as words, and keys in unusual shapes can pass. A file name can itself be sensitive. Read the card.
- Anthropic then handles the request under its own terms and retention, which Proxa cannot change.

## Children, sharing and law

Proxa does not sell or share data, because it does not collect any. This draft has not been checked against the Australian Privacy Principles or any other law. Recording consent in meetings is your responsibility (see `docs/Terms.md`).

## Contact

[contact to be added by the owner]
