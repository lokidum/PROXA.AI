# Changelog

## 0.119.2 (build 127), not yet released

Changes from 21 to 24 December 2026, written from `git log`. Nearly all of it is checked by automated tests only. It has not been tried by a person on a real Mac (`docs/Readiness.md`). "Off by default" means you must turn on a switch under "Experimental" in Settings.

### Voice, Drive and commands

- Fixed commands with every switch off: scroll, page, scroll to the top or bottom, zoom, switch apps, minimise, full screen, close window (with a card) and a help list.
- Next and previous app, Mission Control, numbered desktops, app windows and show desktop.
- "Show numbers" and "click 14" on app windows.
- Double click and right click by name.
- "Proxa, clear the draft" with a card and Undo.
- Proxa ignores its own voice in Drive and asks you to say a command again if it came too soon.
- Always listen for Proxa, and saving power when the room is quiet (both off by default).
- "Proxa sleep" and "Proxa wake up", and showing state in words (off by default).

### Approval cards and safety

- Cards can be reached and answered by keyboard. Ordinary typing is designed not to approve them.
- With VoiceOver off, cards are read aloud, including the app, where the step came from and typed text. A microphone that hears only Stop is open while a card that takes a spoken answer is read.
- A late answer acts only if the window is unchanged. Steps that matter get one fresh card.
- One shared private window rule for the page readers. It can miss a private window in Chrome or Brave. Apps that declare themselves browsers Proxa does not know are not read.
- More labels ask first. Control names that imitate an approval are not read back.
- Stop is faster and no longer waits on a slow app.

### Agent (off by default)

- Plans a request one checked step at a time, with review cards.
- Wider actions, move and resize objects, drag and drop, and carrying on after a switch.
- Saved routines that can be run, listed and forgotten by voice.
- Guide me through, which points at the next control while you do the step.
- An optional cloud planner that uses your own key. It redacts what it sends and shows a card before each request.

### Dictation and writing

- Clean-up rules meant to keep names, numbers and meaning (automated tests only).
- Suggested tidier wordings, only ever offered (off by default).
- Insert dictation into some apps, and into web text boxes in Safari (off by default, never run live). Chrome web pages are refused today.
- Email by voice, which never presses Send (off by default).
- Snippets, and corrections (off by default).

### Meetings, captions and reading

- You and Others labels, a record view, export and delete.
- Meetings you choose to save are encrypted.
- A click-only "Listen for a command" button on the record.
- Draft a follow-up or add actions to Reminders (off by default).
- Captions stop after five quiet minutes or one hour.
- Read a Chrome page aloud (off by default) and look up an app's manual.

### Apps and browsers

- App notes as data files, with your own additions.
- Canva, Final Cut Pro and iMovie recipes. Canva recipes have never run on a live page.
- Use Proxa in Safari (off by default).

### Accessibility and first run

- A first run built for voice, keyboard or one switch, apart from the macOS permission windows and the optional name practice. Not tried by a person.
- Recovery pages when a permission is turned off.
- Numbered switch scanning with a card you can answer by switch.
- A head or eye pointer through macOS, with optional dwell to click (off by default).
- Larger number badges. Failure reasons are announced once.

### Memory and privacy

- Saved spellings moved into the encrypted memory file.
- "Forget everything" in Settings, and by voice when Learn my corrections is on.
- Seven days of activity labels, with a switch to turn them off.
- Crash and hang reports saved on this Mac only (off by default).
- Copied drafts are marked so clipboard history apps can skip them.
- "Open Proxa at login" (off by default).

### Updates, building and testing

- In-app update checks from GitHub Releases, on by default. Installing needs a click and a signed build. No release exists yet.
- An optional Developer ID signing and notarising path, and a release check.
- Optimised builds that run on macOS 14 or later.
- Injection, Stop, wake and log checks in `./test.sh`, and CI runs the app's own checks.
- Draft documents for help, privacy, terms, accessibility, security, testers and support.
