# Proxa MVP readiness

The target is the dependable Mac MVP through week 12 of the master brief. The later roadmap is outside this estimate. Score working capabilities and acceptance evidence, not elapsed time, commits or test counts. These weights and partial scores are engineering estimates. A passing simulation alone cannot close a live acceptance gate.

| Capability | Weight | Earned | Remaining evidence or work |
| --- | ---: | ---: | --- |
| Local voice, dictation, Stop and Mac controls | 12 | 9 | Reliable live transcription, physical Stop latency, ten real desktop tasks |
| Numbered navigation, vocabulary, history and undo | 10 | 9 | Wider controls, command accuracy and real editing coverage |
| Screen understanding, switch and gaze access | 13 | 8 | Verify live lesson targets, test switches and gaze with hardware |
| Multi-step planning, approvals and local routing | 15 | 10 | Mixed multi-app actions, trusted confirmation and broader model benchmarks |
| Canva workflow and connectors | 15 | 2 | End to end design and export trials |
| Video editing workflow | 10 | 4 | Multiple captions, trimming, playback and music verified with generated clips. Real projects, hands-free file handling and editing app trials remain |
| Meeting workflow and memory controls | 10 | 4 | Live decision and task accuracy, retention controls and field review |
| Security, onboarding and field acceptance | 15 | 0 | Red team, independent setup and three external testers |
| **Total** | **100** | **46** | **54 points remaining** |

**Score: 46/100, unchanged.** Reason: the thirteen pieces that landed since build 127 (list below) and the five rounds after them (cloud planner redaction, launch fixes, packs, drag and Mission Control shortcuts, private windows) were checked by `./test.sh`, fixtures and reading code only, and no hands-on gate was run by a person on a real Mac, so no row of the table moved. Update this record when a capability or its acceptance evidence changes. Include the current percentage and remaining estimate in every build report, even when the score stays unchanged. The older per-version notes are kept at the end, under "Score history".

## Where things stand

22 December 2026. Proxa 0.119.2, build 127 (`apps/macos/Info.plist`), documents written at `68b3f55` and checked against the code at `8d7cff1` on 24 December 2026 by reading only (switch list, security findings, CI pin); no test, build or app run is claimed from that check. Nothing is released or installed, and the installed app (0.112.0) was not touched. **Nothing has been verified on a real Mac in these rounds.** "Automated only" below means `./test.sh`, generated audio, synthetic Accessibility fixtures or reading code, and no person has seen it work.

### What is built and passing automated checks

- Everything in section A below, with every switch off: Stop, first run, fixed Drive commands, default commands, numbers on any window, pointer by name, next app and Mission Control, dictation into Proxa's own draft, meetings with You and Others labels, saved spellings, update checks, app knowledge packs.
- Everything behind the switches in section B, built and unit tested, never turned on in a running app by a person.
- `./test.sh` last exited 0 at `b17d4bb`, with the totals quoted under "Automated totals". Five rounds have landed since, each with its own tests. `./test.sh` builds, so it was not re-run for this documentation edit, and the totals are not current for today's code. The release check's own self-test (`tools/release-check.sh --self-test`, a check of the script on small fixtures only) was run for this edit and passed 45 checks, where the table below records 42 at `b17d4bb`.
- The five rounds since `b17d4bb`: the cloud planner redacts everything it sends and offers the start of a page only on a ticked box; launch fixes (an optimised build, the Contacts entitlement, Stop ordering and Accessibility time budgets, a non-blocking updater, lighter wake and history, captions that stop on their own); packs (Canva recipe presses on canva.com, Final Cut Pro and iMovie transport and split clip recipes as data, pack-ordered switch scanning); drag and drop behind an off-by-default key, and App Windows and Show Desktop through the person's own shortcut; private windows (one shared check on every reader, Safari confirmed by two signals, generated Chrome and Brave strings in every language, unknown browsers never read).
- Update after that edit: `./test.sh` exited 0 on the tree at `68b3f55` (all five rounds merged) on 22 December 2026, run once during landing, with "62753 checks passed" in the main suite, 46 identity, 25 window, 28 draft transfer, 150 dictation insert and 24 search and selection checks, SBOM current, a signed optimised build and a passing `--smoke` launch. The detailed table below still shows the `b17d4bb` figures.
- Two further rounds have landed since: efficiency (`ad5e321`) and numbered switch scanning with dialog steps for bundled web recipes (`9312760`). `./test.sh` exited 0 on the tree at `9312760` on 22 December 2026, run once during landing, with "62980 checks passed" in the main suite, SBOM current, a signed optimised build and a passing `--smoke` launch. CI passed on every push of these rounds. Neither round has run in a real app.
- Meeting and memory fixes (branch `meet-fixes`, automated only, nothing seen in the real app): a save that ends after Delete now, Forget everything or opening another meeting is now decided by a pure state machine (`core/MeetingSaveFlow.swift`), so a deleted meeting is not brought back and the review is never tied to the wrong copy. Delete and Delete now are disabled while a save or removal runs. Delete now keeps the review open and says "Could not delete the saved copy. Nothing was removed." when removal fails. The saved meetings list applies only its newest read. Keychain and file lock work for corrections, snippets, routines, Settings export and Forget everything now runs on one serial queue (`apps/macos/MemoryWork.swift`, `core/MemoryJobs.swift`) with the panel showing "Working", and a Forget drops anything queued before it. The Meeting commands switch now says it acts on a complete sentence; Stop by voice is unchanged. Hands-on block: `docs/ManualTests.md`, "Meetings", item 16. Delete all on the saved list and Forget everything also remove a copy that a save is still writing; after a Forget, a late copy leaves no meetings file and no key when nothing else is stored (`MemoryStore.settleAfterLateForget`, which reuses the Forget path). The routine offer's read of the routine book and the Dictionary import and export now use the same queue. Second round (independent review, automated only): meeting saves, removals, Delete all and Forget now run on that one queue in the order the person asked, so a deletion queued after a save runs after it. Delete all is known at the click and removes everything in the store under its lock, not a list captured when the dialog opened. Forget ending only clears the link to the saved copy, so a save started after the click is an ordinary save and is kept with its key. A result queued before a Forget is not delivered after it (the Export and snippet cases). The routine name check and save are one job. `MeetingVault` checks for a meetings file under the store lock, so a removal racing a Forget creates no file or key. Deletion survives a quit: the quit waits up to 3 seconds for memory work (`applicationShouldTerminate`), and a small note of ids or flags (`pending-removal.json`, mode 0600, no titles or text) is written first and applied at launch before anything reads the store (`core/PendingRemoval.swift`, `MemoryStore.applyPending`). A late removal says "The copy was removed. Proxa could not finish tidying its store; it will try again next launch." when only the tidy step failed. Stop calls `MemoryWork.shared.cancelPending()` right after `revokeWork()` in `App.interrupt`. The app's own click and finish calls are modelled in `core/MeetingAppEvents.swift` and walked to depth 8 in `tests/MeetingAppEventsTests.swift` (19,173,961 orders over 78,410 distinct states, 0 failed; a mutant that calls the old second Forget call is caught). Third round (review of 322d217): the Delete all hook now receives the value read before the plan is cleared (it never fired before); a confirmed meeting save, correction, snippet save, routine save, Dictionary import, rename and expiry pass are queued `always`, so Stop cannot drop them; the pending note carries the request time and at launch removes only meetings saved at or before it (a Forget from before a newer save keeps that save and its key); a list deletion that fails clears its note, while Delete now and Forget keep it and say it will be tried again at the next launch; a damaged, linked or oversized note is refused, nothing is deleted, the file is kept and the person is told; the note is applied as the first job on the memory queue, and the saved list, keep-time count and expiry pass read through the queue behind it. The enumeration now models delivery to the main actor and Stop as cancel then discard, and also walks a Delete all hook that never fires (caught). Not seen in the real app: the quit wait, a force quit then relaunch, the late-removal alert, and the unreadable-note line (a bubble line and the Saved meetings status, no button).

- Updater fixes on branch `upd-fixes` (from `df667ff`, not merged or pushed): Stop at the very start of a download no longer leaves the updater stuck, Stop ends the check just before the swap, a quit during the check after the swap no longer drops the rollback, a full disk has its own line instead of a network one, the ready text no longer promises an automatic install, a failed marker write no longer restarts Proxa or strands the rollback, and Install waits while an unsaved draft, a recovered transcript or any open meeting review is held, with Install anyway and a press-only confirmation for the draft alone. `./test.sh` exited 0 on that branch on 22 December 2026 with 64983 checks in the main suite and 818 (running bundle unchanged after 92 failures, undos and cancels) in the updater check; the app sources typecheck. No bundle was built and nothing ran on a real Mac, so no row moves. Detail in `docs/Build.md`, "Updater fixes".
- Seam fixes on branch `seam-fixes` (from `ff7028c`, not merged or pushed, automated only, nothing seen in the real app): the updater now waits for memory work (a confirmed save, a late removal, a Forget) before installing and in its own quit, and puts the update back instead of restarting if the bounded wait ends with work still running; the Copy card marks the clipboard text concealed so clipboard history apps that honour the convention do not keep it; and "Proxa, clear the draft" is a reviewed, undoable, spoken one-step clear, named in the updater's draft block line, so a voice-only person can clear that block ("Install anyway" is still answered by a press only). `./test.sh` exited 0 on that branch on 22 December 2026 with 66861 checks in the main suite, 819 in the updater check, 265 memory and login item checks, 46 identity, 25 window, 28 draft transfer, 150 dictation insert and 24 search and selection checks, and the SBOM current (one Foundation count moved from 208 to 211 and the document was regenerated). No bundle was built, so no row moves. Detail in `docs/Build.md`, "Seam fixes".
- Accessibility surface fixes on branch `surface-fixes` (from `9ff5e63`, not merged or pushed, automated only, nothing seen in the real app, with VoiceOver or with any switch or keyboard by a person): review cards are reached and answered by keyboard, announced with their title and what will happen, open on Cancel, ignore Return and Space in their first second, take the modifier flags AppKit really sends so the arrows move, put the selection back on Cancel on any typed key (said once: “Your typing was paused. A review card has the keyboard.”), ignore Return and Space for a second after typing, and accept Continue only after the selection has rested on it for 0.7 seconds, so typing bursts never approve (property tested); Cancel says “Cancelled. Nothing was done.”; cards wait 30 seconds from when they show, never past their task's own end, and a timeout is said once (pure rules in `core/ReviewCardKeys.swift`). Failure reasons are announced exactly once each, compared with the status at the start of the turn, held until reading aloud ends, and never erased by a later cue (`core/CueTurn.swift`, property tested). Plain Escape cancels a sheet or the update window only while nothing Stop would stop is going on, and a test lists everything Stop stops beside what Escape checks (`core/EscapeRoute.swift`, `apps/macos/EscapeState.swift`). Help lists only phrases that work by default and names switches by their real titles; number badges have a “Larger number badges” choice and “Numbers hidden” is announced when they go by themselves. The rail's 44 point targets were already in place and are now pinned by a test. The pre-dispatch recheck is unchanged, and an answer after 6.5 seconds counts as late. A late answer to a step that matters on its own (send, delete and the like, quit, close window, shortcuts, typing) never acts: it gets one fresh card. Other native steps act on a late answer only when the whole window is unchanged, the app reported no change, the element identity matches and the target is not in a row; vision, web, pack web recipe and pointer steps still need an answer within 8 seconds (`core/ReRead.swift`, table tested, recorded in `docs/AccessibilityStatement.md`). A second review added: a Tab or arrow inside the quiet second after typing counts as typing, a Return pressed too soon says “Not yet. Wait a moment, then press Return once.” (at most every 3 seconds), keypad Enter works; every cue states its kind where it is shown (failure by default, progress where marked, captions never announced), so no failure is guessed from its words or dropped; Escape also checks what ending Drive, resetting the panel and Desktop’s cancel stop; a masked control answered late says Proxa cannot check it again; and a renewed card cannot undo a Stop. `./test.sh` exited 0 on that branch (rebased on `db51042`) on 23 December 2026 with 90599 checks in the main suite, 819 in the updater check (the “staged write fails on undo” case passed; it had failed once in an earlier run on another tree), 265 memory and login item checks, 46 identity, 25 window, 28 draft transfer, 150 dictation insert and 24 search and selection checks, 165 injection fixtures with 0 unrequested actions, 1221 Stop matrix cases, 0 unlisted log calls in 407 Swift files and the SBOM current. One scratch bundle was built with `./build.sh` and `Proxa --smoke` exited 0. No row moves.
- Simulated Stop timing on the optimised build at `9312760` (`Proxa --stop-benchmark`, run once on the development Mac on 22 December 2026, 100 idle and 100 working stops with 2,000 history entries, 0 failures): working revocation median 0.009 ms, p95 0.013 ms, maximum 0.026 ms; working full event median 0.119 ms, p95 0.156 ms, maximum 1.212 ms; idle full event median 0.114 ms, p95 0.170 ms, maximum 5.146 ms. Earlier unoptimised builds recorded a working full event median near 2.6 ms (`docs/Build.md`). This excludes physical keys, audio and Accessibility calls, so it is not a measure of Stop in a real app.

### Switched off by default, and why

All 24 experimental keys in `core/ExperimentalFlags.swift` are off by default, and a child reads off while its parent is off. Turning on a key that acts shows a confirmation sheet (16 of them). None has been turned on in a running app by a person.

| Key | Why it is off |
| --- | --- |
| `proxa.agent.loop` (Agent) | It plans and presses controls in other apps. Never run live by a person |
| `proxa.agent.loop.continue` (Carry on after a switch) | The agent keeps acting in a second app after it switched there |
| `proxa.agent.act.wide` (Wider actions) | More kinds of press, menu path, shortcut and typed text. The native paths have never met a live Accessibility tree |
| `proxa.canvas.objects` (Move and resize objects) | Changes an open document. Keynote only and unverified. Also one condition for Canva recipes |
| `proxa.pointer.drag` (Drag and drop) | A drop can move things where you did not mean, with no undo. No real drag has been posted on a Mac |
| `proxa.planner.cloud` (Ask Claude, cloud) | Sends a redacted goal and control names to Anthropic, only after a mouse click. Never run with a real key |
| `proxa.numbers.web` (Press web page numbers) | Presses numbered controls on a Chrome page, behind a card each time. The web reader has not run live |
| `proxa.browser.safari` (Use Proxa in Safari) | Safari reads need a private window check that cannot be confirmed without a browser flag |
| `proxa.page.read` (Read pages aloud) | Chrome does not say when a window is private |
| `proxa.routines` (Routines) | Replays a saved task. Nothing has been replayed live |
| `proxa.guide.loop` (Guide me through) | Points at controls, and "do it for me" hands one step to the executor. Not run live |
| `proxa.guide.hints` (Hint after a pause) | An optional reminder that depends on Guide me through |
| `proxa.dictation.rewrite` (Suggest tidier wordings) | A local model suggests a wording that is only offered among the other wordings, never inserted by itself. Its timing is unmeasured on a real Mac |
| `proxa.dictation.insert` (Insert dictation into the field) | Writes text into another app's field. Never run live |
| `proxa.dictation.insert.web` (Insert into web text boxes) | The same in web pages. Chrome refuses every box and Safari needs two private window signals |
| `proxa.dictation.email` (Email by voice) | Opens a filled in email and may read Contacts. Never sends, never run live, and the Contacts entitlement is unproven on a signed build |
| `proxa.meeting.routing` (Meeting commands) | Checks microphone sentences during a meeting. No live meeting has used it |
| `proxa.meeting.followup` (Act on a finished meeting) | Hands reviewed decisions and actions to the agent. Never run live |
| `proxa.presence.display` (Show state in words) | Changes the menu bar look. The default look should not change until a person has checked it |
| `proxa.presence.voice` (Sleep and wake by voice) | "Proxa sleep" and "Proxa wake up" have never been heard by a real recogniser |
| `proxa.pointer.dwell` (Dwell to click) | Presses a button after a countdown. No head pointer or eye tracker has been used |
| `proxa.wake.listen` (Always listen for Proxa) | Keeps the microphone open. The false accept rate and battery use are unmeasured |
| `proxa.wake.quiet` (Save power when the room is quiet) | May miss a quiet wake word. Not tested with real microphones |
| `proxa.memory.learn` (Learn my corrections) | Stores corrections. A privacy choice that stays the person's own |

Not experimental, and on by default: update checks (a version request to GitHub at most once a day, no download without a click), seven days of activity labels (not encrypted), and the three older fixed flows (`proxa.legacy.canva`, `proxa.legacy.editor`, `proxa.legacy.lessons`). Off by default and not in the table: "Never use the cloud" (off, and it wins when on), crash and hang reports, and Open at login.

### Known limits, stated plainly

- **Nothing was verified on a real Mac this round.** No microphone session, no Accessibility grant to the new code, no real app driven, no Keychain prompt, no signed build, no outside tester.
- **Safari features will probably refuse everywhere.** Apple's public headers name no private browsing flag, and Proxa calls a Safari window ordinary only when the flag and the toolbar address field agree. If Safari publishes no flag, every Safari reader, Safari web insert, "Use this guide" in Safari and shaped dictation in Safari refuse for every user.
- **Chrome and Brave page reads depend on generated tables.** `core/ChromiumPrivateStrings.swift` must be regenerated for each browser release (`tools/chromium-private-strings.sh`), and a copy that ships a locale the table lacks, or is more than two majors newer, refuses. **Edge always refuses.**
- **Drag inside a browser window works only in a Safari window confirmed ordinary.** Chrome, Brave and Edge are never confirmed, and nothing on a web page is ever dragged.
- **The Canva download recipe can now read inside the Share dialog, but has never run live.** Its two Download steps are bundled dialog steps: only for the trusted Canva hosts, exactly one dialog, no frame anywhere on the page, and only that dialog's controls are read. Whether Canva's panel really is one such dialog is unverified, and if it is not, the recipe refuses after Share was pressed behind its card.
- **The Final Cut Pro split path is unverified.** The menu paths for split clip in Final Cut Pro and iMovie are from memory. A wrong path only makes the recipe refuse.
- **Numbered switch scanning has never run in a real app.** "Proxa, scan numbers" starts it over numbers already showing, ordered by bundled pack notes, and choosing a number goes through the carded "click N" path. Tested as decisions and order only.
- **The ChatGPT desktop app is not read.** Its Info.plist offers `codex`, `http` and `https`, so it counts as an unknown browser. This is a deliberate over-refusal.

More detail is in section C.

### Owner only

None of this can be done from the repository, and none of it has been done.

1. Run the ManualTests sessions on a real Mac, starting with "Run these first" at the top of `docs/ManualTests.md`.
2. Decide which switches ship on.
3. Join the Apple Developer Program, then sign and notarise a release build.
4. Generate the update signing key once with `tools/update-key.sh`, keep it offline, and sign each release with it.
5. Publish the privacy, terms, accessibility and support pages with a support contact, after a lawyer has reviewed them.
6. Recruit three outside testers, one using assistive technology.

The full ordered list is section D.

## Current state

### Launch fixes (landed in `main`, not run by a person)

Twelve launch blockers from an audit are fixed: an optimised app build (`-O`), the Contacts entitlement and its release check, the missing Info.plist keys, Stop that no longer waits on a slow app (a 0.25 second system-wide Accessibility timeout, bounded focus and inspector reads, and an order of voice and agent first, menus second, updater last), the updater's `hdiutil` and `spctl` off the main thread with timeouts, chunked body reads, activity history on a debounce with a cap, live captions that stop after five minutes of silence or one hour, a quieter wake listener (timer tolerance, a slow timer while blocked, and an off-by-default pause in Low Power Mode, never for idleness), the next screen guard, and a prompt trim by halving. The detail, with what each item does not prove, is in `docs/Build.md`, "Launch fixes". Everything is automated only. The hands-on list is `docs/ManualTests.md`, "Launch fixes: what a person must time": Stop with a slow app in front, the first run of an optimised build, an updater Stop during a mount, captions stopping on silence, and the wake listener resuming by itself after a lock, a display sleep and a Low Power Mode pause.

### What landed in the action round

Thirteen pieces, all automated only. The hands-on block for each is in `docs/ManualTests.md`, in the section named, with a Result line to fill in.

| Piece | Switch | Code | Hands-on block |
| --- | --- | --- | --- |
| Email by voice | `proxa.dictation.email` | `core/EmailCompose.swift`, `apps/macos/EmailComposeFlow.swift` | "Dictation by app", Email by voice |
| Speaker turns (You and Others) and saved meetings, with the re-save, retention prompt, shared key, clock guard and echo label fixes | None. Save is the person's choice each time | `core/MeetingArchive.swift`, `core/MeetingRecord.swift`, `docs/Meetings.md` | "Meetings", item 15 |
| Numbers on any window | None for native apps. `proxa.numbers.web` to press a web number | `core/NumberOverlay.swift` | "Numbers on any window" |
| Pointer steps: double click and right click by name, pick, hover, slider move; general drag and drop behind its own switch | None for the spoken forms. Agent and Wider actions for planner steps, and `proxa.pointer.drag` (off by default) for a drag of anything but a slider | `core/AgentPointer.swift`, `core/AgentDrag.swift`, `apps/macos/AgentPointerNative.swift` | "Pointer steps" |
| Encrypted saved spellings, with a checked move from `vocabulary.json` | None | `core/VocabularyStore.swift`, `apps/macos/MemoryStore.swift` | "Always on and memory", "Saved spellings in the encrypted store" |
| In-app updates from GitHub Releases | None. Checking is on by default, installing needs a click. Beta releases are opt-in | `core/UpdateCheck.swift`, `core/UpdateManifest.swift`, `apps/macos/Updater.swift`, `apps/macos/UpdateController.swift` | "Updates" |
| Next app, previous app, Mission Control, App Windows and Show Desktop through the person's own shortcut, numbered desktops | None | `core/AppCycle.swift`, `core/MissionControl.swift`, `core/DesktopJump.swift`, `apps/macos/AppCycleFlow.swift` | "Next app, Mission Control and numbered desktops" |
| Hands-free first run: say the name, Stop practice, one switch scanning | None | `core/FirstRun.swift`, `core/FirstRunPractice.swift`, `apps/macos/FirstRunFlow.swift` | "Permissions and recovery" |
| Head and eye pointer: smoothed fixation, click that, press that, dwell to click | `proxa.pointer.dwell` for dwell only | `core/GazeEngine.swift`, `core/GazePointer.swift`, `core/GazeRules.swift`, `apps/macos/GazeFlow.swift` | "Head and eye pointer" |
| Use Proxa in Safari | `proxa.browser.safari` | `core/SafariWeb.swift` | "Safari (Use Proxa in Safari)" |
| Insert dictation into web text boxes (Chrome, and Safari with its key on) | `proxa.dictation.insert.web`, under `proxa.dictation.insert` | `core/WebFieldInsert.swift` | "Dictation by app", "Web text boxes in Chrome" |
| App knowledge as data: bundled packs, user notes, pack recipes, move and resize objects, legacy flow keys | `proxa.canvas.objects`. Three legacy keys default on | `packs/apps/*.json`, `core/PackRegistry.swift`, `core/PackRecipe.swift` | "App knowledge packs", "Pointer steps" |
| Scroll to the top or bottom, read this page aloud (`readPage`), `lookupManual` | `proxa.page.read` for reading | `core/ScrollEnd.swift`, `core/PageText.swift`, `core/PrivateWindow.swift`, `core/ManualLookup.swift` | "Scroll to an edge, read this page and manual lookup" |

### What landed after that

Six rounds, all automated only. Each has hands-on rows in `docs/ManualTests.md`, and the ten most valuable are listed under "Run these first" there.

| Round | What it did | Hands-on block |
| --- | --- | --- |
| Cloud planner redaction | Everything sent is redacted and the request is rebuilt from parts. The card counts what was removed by kind. The start of a page is offered only on an unticked box, and Chrome is reported as unknown today, so it is never offered | "Cloud planner (optional)", items 7 and 7a |
| Launch fixes | See "Launch fixes" above | "Launch fixes: what a person must time" |
| Packs | Canva recipe presses on canva.com behind a card each, Final Cut Pro and iMovie play, pause, frame and split clip recipes, and switch scan order read from pack notes | "App knowledge packs" |
| Drag and Mission Control shortcuts | `proxa.pointer.drag`, always reviewed, with Escape and a release at the start on Stop. "App windows" and "show desktop" send the person's own shortcut | "Pointer steps", "Next app, Mission Control and numbered desktops" |
| First run fixes | Setup reads the permissions again when the panel comes back in front, when a request is answered, about once a second while a permission page shows, and before each press, and asks for speech straight after the microphone. "Keep it off" and "Skip both" turn always listening and the login item off if they were on, and the page states what macOS reports (a table test over every answer sequence up to four long, including Back). The five last-page commands work after the main key, with or without "Proxa", through the same steps and cards as Drive. Setup opens even when a global shortcut failed, and names it. Stop that closes setup says how to reopen it. Bare Space starts the one switch scan when no control has focus. Screen Recording is asked for only with "Read creative app controls visually" on. Capture failures give the real reason. Automated only: no permission, microphone, login item or VoiceOver was used | "Permissions and recovery", "First run: setup fixes" |
| Private windows | One shared check on every reader, Safari confirmed by two signals, generated Chrome and Brave strings in every language, unknown browsers never read, a not-a-browser list holding VLC, web map and canvas rules | "Private window signals", "Safari (Use Proxa in Safari)" |

### The only real-Mac evidence

Small, scoped and dated, from the score history below and `docs/Build.md`: a voice run of the pointer grid, Stop and a Chrome search (0.21.0); a spoken Chrome search and pointer movement on the installed build 116 (20 December 2026); window move and restore on a disposable Finder window and a Notes toolbar search by a DEBUG harness (builds 124 and 125); a read-only planner trial in Finder and TextEdit (21 December 2026, five of six Finder goals and three of three TextEdit goals gave the expected step, the Finder search goal failed, the Chrome row failed and the Notes row stopped, none re-run). None of this covers the pieces above.

### A. What works with every switch off

This is what a person who downloads Proxa gets. Every item is automated only unless the line above says otherwise.

- Stop: "Proxa stop", the X button and Option Escape always cancel pending work. Physical Stop latency is not measured. A press already sent to another app cannot be recalled.
- First run: eight steps and a closing page, by voice, keyboard or one switch, resuming after a quit. Permissions are only ever granted by the person in the macOS window.
- Fixed Drive commands: open an app, switch to an app, windows, click and the pointer grid, a Chrome search, opening Canva pages.
- Default commands in the listed apps: scroll up, down, left, right, page up and down, "a lot", scroll to the top or bottom, zoom in, out and actual size, switch to an app, minimise, full screen, exit full screen, close window (always behind a card) and the help list. Chrome and the other apps are refused where `docs/Support.md` says so.
- Numbers on any window: "show numbers", "click 14", hide, next and previous numbers, in native apps. Notes, Mail, Messages, Calendar, Reminders and protected apps are refused.
- Pointer by name: "double click <name>" (always a card), "right click <name>" then "pick <number>" (a card). General dragging is refused unless Drag and drop is on.
- Next app, previous app, Mission Control (open only), show all windows, "app windows" and "show desktop" (the person's own shortcut, only a function key or Control with an arrow), "desktop 3", next and previous desktop.
- Head and eye pointer without dwell: "click that", "press that", "what's this", "rest" and "resume".
- Dictation into Proxa's own draft: shaping by app, spoken overrides, vocabulary, snippets, "show wordings", "undo draft", and "insert draft" into a focused TextEdit document.
- Meetings: consented local captions with You and Others labels, the Record view and its "Listen for a command" button (nothing listens until you click it), live help text, Export Markdown, Delete, and Save only when the person chooses it (encrypted, 90 days by default, audio never kept).
- Learn path and the built-in lessons ("how do I ... in <app>"), App knowledge packs (bundled notes, and your own hint and trap files).
- Saved spellings, kept in the encrypted memory file on this Mac.
- Update checks: on by default, at most once a day, a version request to GitHub and no download without a click. Installing works only in a Developer ID signed build made with the update key, and none exists yet.
- On by default and not encrypted: seven days of activity labels (`proxa.history.enabled`, `docs/Security.md` section 4.7). On by default: the three older fixed flows (see "Older fixed flows" below).
- Off by default and not a switch in the table: opt-in crash and hang reports, the login item, "Never use the cloud" (off, and it wins over everything when on).

### B. Experimental switches

There are 24 keys in `core/ExperimentalFlags.swift`, which is also what Settings shows under "Experimental: off unless you turn it on". **Every one is off by default.** A child key reads off while a parent is off, and turning a parent off turns its children off. "Confirm" means turning it on shows a sheet that names what it lets Proxa do (16 keys); Cancel is the default and Stop always works. "Turn all experimental features off" clears all of them. Evidence for every row is automated only, with a fake transport or fixtures. Nothing has been turned on in a running app by a person apart from the read-only planner trial above.

| Key | Settings name | Default | Needs first | Confirm | What it unlocks |
| --- | --- | --- | --- | --- | --- |
| `proxa.agent.loop` | Agent | Off | None | Yes | The plan loop: Proxa plans a request that no fixed command took and carries it out one checked step at a time, with a review card for risky steps. Parent of Carry on after a switch, Wider actions, Move and resize objects, Drag and drop, Ask Claude (cloud), Routines and Act on a finished meeting |
| `proxa.agent.loop.continue` | Carry on after a switch | Off | Agent | Yes | The agent keeps working after it has itself switched to another app or window |
| `proxa.agent.act.wide` | Wider actions | Off | Agent | Yes | More kinds of press, menu paths, shortcuts, typed text, zoom, choosing in a pop-up and opening a link, each behind a click-only card. Also lets the planner use double click, right click, hover and slider moves |
| `proxa.canvas.objects` | Move and resize objects | Off | Agent and Wider actions | Yes | In an app whose notes allow it (Keynote), move a selected object with the arrow keys or change its size through the app's size fields, behind a card. Canva's notes list the arrow keys too, but Canva is a web page, so it is inactive there. It is also one condition for Canva recipes (with the built in Canva code off) |
| `proxa.pointer.drag` | Drag and drop | Off | Agent and Wider actions | Yes | In an app on this Mac, never on a web page, the planner may drag a row onto another control or a short distance inside its window with the real mouse button. Every drag is a review card naming both ends, and there is no undo. Stop sends Escape to the app to try to cancel, then lets go where the drag started |
| `proxa.planner.cloud` | Ask Claude (cloud) | Off | Agent | Yes | Asking Claude for the next step over the internet, only after a mouse click on Send for each request, and only with a key of your own. Never during a meeting, in a protected app or in a private window. What is sent is minimal and redacted (cards, accounts, addresses, link paths, keys, emails, phones), shown with a count on the card, and the start of a page is never sent today because Chrome windows are reported as unknown |
| `proxa.numbers.web` | Press web page numbers | Off | None | Yes | "click 14" may press a numbered control on a Chrome page (a card each time). Numbers still show without it |
| `proxa.browser.safari` | Use Proxa in Safari | Off | None | Yes | Safari takes Chrome's routes through Accessibility only. A window counts as ordinary only when both the explicit false flag and the toolbar address field description agree; the Tab Group picker can only say private; which attribute carries each string is unconfirmed |
| `proxa.page.read` | Read pages aloud | Off | None | Yes | "read this page" and "read the article" read the Chrome page in front aloud with captions, and the agent may do the same. Off because Chrome does not say when a window is private |
| `proxa.routines` | Routines | Off | Agent | Yes | Save a finished agent task by name and replay it with the strictest review |
| `proxa.guide.loop` | Guide me through | Off | None | Yes | Proxa points at the next control and you do each step. "Do it for me" hands one step to the executor |
| `proxa.guide.hints` | Hint after a pause | Off | Guide me through | No | One reminder after about three seconds of quiet in a guided lesson |
| `proxa.dictation.rewrite` | Suggest tidier wordings | Off | None | No | The draft always gets Proxa's own clean-up. A local model may suggest a tidier wording of an English phrase; it is never inserted by itself, and a suggestion that keeps every word and symbol only joins wordings Proxa already offers for that phrase, read by VoiceOver under “show wordings” |
| `proxa.dictation.insert` | Insert dictation into the field | Off | None | Yes | "Proxa, insert it" offers the dictated text for the field you spoke into, in Notes, Mail, Messages, Reminders, Calendar or TextEdit, behind a click-only card. Never sends, never presses Return |
| `proxa.dictation.insert.web` | Insert into web text boxes | Off | Insert dictation into the field | Yes | The same in a text box on a web page in Chrome, and in Safari when Use Proxa in Safari is on. Chrome refuses every box (never confirmed not private); Safari needs the false flag and the address field together |
| `proxa.dictation.email` | Email by voice | Off | None | Yes | "Email Sam that Thursday works" opens a filled in email in your default mail app after you click Open on a card. Looks up Contacts only if you allowed that. Never presses Send |
| `proxa.meeting.routing` | Meeting commands | Off | None | No | During a meeting, a microphone sentence is checked for help requests and Stop once that sentence is complete. Saying Stop works with or without this switch. Nothing is run |
| `proxa.meeting.followup` | Act on a finished meeting | Off | Agent and Meeting commands | Yes | "Draft the follow-up email" or "add those actions to Reminders" hands the reviewed decisions and actions to the agent. The phrase also names Carry on after a switch and Wider actions if they are off |
| `proxa.presence.display` | Show state in words | Off | None | No | The menu bar item and bubble show each state as a word and a shape |
| `proxa.presence.voice` | Sleep and wake by voice | Off | None | No | "Proxa sleep" and "Proxa wake up" |
| `proxa.pointer.dwell` | Dwell to click | Off | None | Yes | Resting a head pointer or eye tracker's pointer on a plain navigation button presses it after a visible countdown. Anything else waits for "Proxa, confirm". Starts resting each launch |
| `proxa.wake.listen` | Always listen for Proxa | Off | None | No | The microphone stays open and its indicator stays on while Proxa waits for its name, on this Mac only, with no audio kept |
| `proxa.wake.quiet` | Save power when the room is quiet | Off | Always listen for Proxa | No | Always listen starts the recogniser only when the sound rises above the room's background. A quiet wake word may be missed |
| `proxa.memory.learn` | Learn my corrections | Off | None | No | Remembers the wrong and right spelling of a corrected word for that app in the encrypted file |

Older fixed flows. These are not experimental. Each is **On** until the person turns it off, so the default build is the one it always was, and "Turn all experimental features off" leaves them alone. Settings, App knowledge, has them.

| Key | Settings name | Default | When off |
| --- | --- | --- | --- |
| `proxa.legacy.editor` | Editor playback uses the built in editor code | On | With Agent and Wider actions on, Premiere Pro, CapCut, Final Cut Pro and iMovie playback phrases (play, pause, next and previous frame, and for Premiere Pro the timeline moves) run the recipe from the app notes with a card on each step. With either off, or no recipe, the old code still runs. Anyone who had already turned this switch off now also gets recipe routes for Final Cut Pro and iMovie |
| `proxa.legacy.lessons` | Practice lessons use the built in lesson tables | On | Lesson steps and pointing come from the lesson data in the app notes, and a lesson the notes lack still uses the built in table |
| `proxa.legacy.canva` | Canva phrases use the built in Canva code | On | With it off, Agent, Wider actions and Move and resize objects on, Chrome in front on a Canva page that shows no private signal, "customise this template", "show Canva text", "add a heading" and "add a text box" run the recipe from the app notes, one press at a time with a card on each, and "run recipe download this canva design" reaches the download recipe. Adding words, text changes and downloads with a file type stay on the built in code. With it on (the default) nothing changes. Never run on a live Canva page (see C) |

Other settings that are not keys: `proxa.planner.cloud.never` (Never use the cloud, off), `proxa.history.enabled` (Keep seven days of activity, **on**), `proxa.updates.auto` (on), `proxa.updates.beta` (off), `proxa.diagnostics.enabled` (off) and Open at login (off).

### C. Known limits

Stated plainly. Each is written from the code at `68b3f55`.

**Evidence**

- **Nothing is verified on a live Mac.** Not the microphone or speech, not an Accessibility grant to the new code, not a real app driven by any piece above, not the Keychain, not a signed build, not VoiceOver, Switch Control, a physical switch, a head pointer or an eye tracker, not a real call, not an outside tester.
- **Every agent task has never run live**, including composing an email end to end.
- **The optimised build has been smoke launched, not used.** `-O` can change timing and expose undefined behaviour that an unoptimised build hides. The test suite builds unoptimised, so it does not cover it.
- **The 0.25 second Accessibility default** is new and untimed. Calls with no per-element timeout of their own (listed in `docs/Build.md`) can now return a timeout from a slow app where they used to wait.
- **The updater's unsaved-work check is read from state, never seen live.** Install waits for a draft, a recovered transcript or any open meeting review, saved or not. The Install anyway confirmation, its Return and Escape behaviour and its VoiceOver announcement are typechecked, not seen. The memory work block and the updater's put back after a quit that outlasted a save are decided by pure code and pinned in source, never seen with a real save. "Proxa, clear the draft", its card, its spoken confirmation and its Undo are typechecked and table tested, never heard or seen; the draft cannot be cleared by voice while the writing page is open, because that page ignores Drive speech. Whether a given clipboard history app honours the concealed marker is untested. Which error macOS reports for a full disk during a download, and the Stop race at the very start of a download, are covered by pure tests of the decisions only.
- **The updater's attach, detach and assess timeouts** (120, 30 and 60 seconds) are guesses, not measurements. A timeout is "unknown" and never a refusal that deletes anything at launch. An update copy in progress cannot be interrupted, only discarded afterwards.
- **The inspector walk has 400 milliseconds** (Keynote and Pages need timing on a real Mac). It refuses when it runs out.
- **A force quit can lose about the last second of activity history.** A normal quit loses none.
- **Always listen is never paused for idleness.** It pauses for a lock, display or system sleep and a live meeting, and for Low Power Mode only when the person turns on "Pause Always listen in Low Power Mode" (off by default), with a notice shown and spoken. Resuming after each is automatic and immediate, and needs no input.
- **Live captions end after five quiet minutes or one hour.** A long film with long silences ends early by design.

**Pointer, drag, packs and Mission Control**

- **General dragging is off by default.** With Drag and drop (`proxa.pointer.drag`) off, Proxa only moves a slider along its own track, by setting its value through Accessibility, and refuses every other drag: "I only move sliders along their own track. I never drag anything else." With it on (it needs Agent and Wider actions), a drag step with no usable target or distance is refused with "That drag has no target or distance I can use, so I left it." instead of the slider line, and a row may be dragged by a real pointer drag in an app on this Mac, never on a web page, and every drag is a review card: there is no plain path in this release, and no undo. A button, tab, link or anything seen only by vision is never picked up. A browser window counts only when it is confirmed ordinary, which today means Safari alone, and that now holds for the drop end too: a drop end in another app or window is judged by its own window with its own bundle before any name is read from it, at planning, and that judgement is reused at press and release. A Dock item is judged by what its `AXURL` opens, and a drop onto a browser's Dock icon refuses; the end's own window must be the one listed on top at the point. Whether a Dock item really has no `AXWindow` above it and publishes an `AXURL` is unverified. No real drag has been posted on a live Mac: the Escape cancel, the release point checks, the hit test through a drag image and the verification are untested against real apps. A crash mid drag leaves the button down until the person clicks.
- **Canva object moves are inactive.** The web snapshot holds no selectable canvas objects, and the pointer rules refuse web content.
- **Canva recipes run only with the built in Canva code off, and have never run on a live page.** The press path (`core/PackWeb.swift`, `AgentWide.press(packWeb:)`, the executor's recipe branch) is tested as data and decisions only. It reuses the web control path that presses by number, which has not been run live either. A Canva page that is only partly read refuses. The private window check is a set of refusals, because Chrome publishes no flag. Web presses trust `canva.com` and `www.canva.com` only, never another subdomain, and every web press from a pack carries the warning line.
- **Canva text change, adding words and downloads with a file type stay on the old code** (`CanvaRoute.table`), because they read the page (an inventory diff, readback of typed words, an undo receipt, the download state machine) or choose from a list, which a recipe step cannot do. A small read-only "expect a value" step is proposed in `docs/Packs.md` and is not built.
- **`download-design` reads its two Download steps inside a dialog, and has never run on a real Canva page.** A bundled step marked `"dialog": true` (`core/PackWebDialog.swift`) reads only the controls inside the one dialog open in the page's own web area. Two dialogs, any iframe, frame, object or embed on the page, a partial read, a step without the flag, a person's file with the flag and any host but `canva.com` or `www.canva.com` all refuse. Every other reader still refuses dialogs. If Canva's panel is not one plain ARIA dialog, the recipe stops after Share (safe, nothing further pressed).
- **Final Cut Pro and iMovie** have recipes for play, pause, next frame and previous frame, and a split clip recipe by name. The split clip menu paths (Trim, Blade for Final Cut Pro, Modify, Split Clip for iMovie) are from memory and unverified: a wrong path only makes the recipe refuse. The card says the cut changes the project and that Command Z undoes it. The CapCut and Final Cut Pro play/pause toggle and Premiere's "Step Forward 1 Frame" alternates cannot be expressed as data, because labels with digits or a slash are masked on screen and could never be matched.
- **Two small default differences from the build before the packs round.** A user pack file that carries a `scan` section is now accepted with that field stripped (before, the field was an unknown field and the file was refused whole). Anyone who had already turned the editor switch off now also gets recipe routes for Final Cut Pro and iMovie, which have packs now.
- **Switch scanning reads pack notes only in the scan order and the words said at each stop** (`core/PackScan.swift`). The bundled editor and Canva packs have such notes. A skipped name goes to the end of the scan and is never removed, and a way out (stop, cancel, close, exit, undo, back, quit) cannot be skipped. "Proxa, scan numbers" starts a numbered scan over the numbers showing, with this order, and a chosen number goes through the "click N" checks with a card every time. It has never run in a real app.
- **Mission Control "app windows" and "show desktop" use the person's own shortcut**, because the launcher documents no argument for them. A shortcut that is off, unreadable, or uses Command or a plain key is refused with a reason and the Keyboard settings button. App Windows cannot be seen, so it is never told as done. Show Desktop is confirmed only by windows moving aside, read from the window list. "Close mission control" says to press Escape, because Proxa has no read-only signal for the view, and Stop only forgets that it believed the view was showing. Desktop numbers are counted from the Spaces preferences, which is not a documented interface and may change in a macOS update.
- **Recipes and objects in Keynote are unproven.** Keynote's selected shapes may not appear as rows in its Accessibility tree, and its size field labels, zoom menu paths and the fields' behaviour on a set value are unverified.
- **Planner steps on file rows are unreachable by design.** A row's name is never read into the snapshot, so a file row can be reached only by the spoken, person-named forms.
- **Email by voice** never presses Send, and "reply saying" is understood but declined.

**Private windows** (`core/PrivateWindow.swift`, `core/SafariPrivateStrings.swift`, `core/ChromiumPrivateStrings.swift`). The rule is layered, and partly built on assumptions that no one has checked on a real Mac. The hands-on rows are "Private window signals" in `docs/ManualTests.md`.

- **The rule.** Any private signal refuses. "Not private" needs both sources that may confirm: an explicit `AXPrivateBrowsing` or `AXIncognito` false flag, and Safari's address field showing the exact bundled ordinary description for the Mac's language, on an `AXTextField` with Safari's address identifier, inside the toolbar and not under a tab bar, bookmarks bar, list or extension area. It also needs a complete read of everything outside the page and a browser whose table allows confirmation (only Safari). The window title, the window identifier, private words or identifiers on any control (including controls inside the page) and the Tab Group picker can only ever say private. Page text never confirms. Which attribute carries each Safari string is unconfirmed, and the language is taken from the Mac's preferred languages (a language set for Safari alone is not read, so such a window is refused).
- **Safari will refuse everywhere if it publishes no flag, which is the likely case.** Apple's public headers name none. Until "Private window signals" is run, treat Safari features as unavailable.
- **Chrome, Brave and Edge are never confirmed not private.** Chrome publishes no private flag (build 126) and has no address field source, so it can never have both sources. Chrome web text box insert therefore refuses every box, and Chrome "scroll to the top or bottom" scrolls blind. Chrome private windows are caught only when a private string shows outside the page, and a window with none is missed, which is why reading a page aloud sits behind its own switch.
- **What proceeds on unknown, and what does not.** Every Safari reader, every insert (Chrome and Safari web text boxes, whose binding keeps its own confirmed-only address stamp in `apps/macos/Desktop.swift`), the Chrome scroll position reads, dictation shaping in any browser and a general drag in a browser window refuse on unknown. These proceed on unknown, only after a complete read with no private signal, because Chrome, Brave and Edge can never be confirmed and the feature is behind its own switch or an explicit spoken request: reading a page aloud (`PageReader.pageArea`, behind `proxa.page.read`), the web readers' page stamp (`GuideOnset.pageStamp`, issued by the pure rule `PrivateWindow.stamp`: Chrome and Brave on the shared gate, Safari only when confirmed, nothing for Edge, unknown browsers or a failed read), which the Chrome web reader for agent, numbers and Guide (`SnapshotWeb.read` and `SnapshotWeb.scope`), web number presses, gaze "click that", Canva pack recipes, opening a search result and agent window moves all need, and the readers on the shared gate `PrivateWindow.mayRead` (`BrowserManual.mayRead`): "Use this guide" (Chrome, and Safari only with `proxa.browser.safari` on and a confirmed window), Canva template and result search, Canva find and press, Chrome field binding, agent search, prompt field location, result and guide focus, pointer evidence, spoken toolbar matches, agent window choice, the native snapshot reader, gaze reads, the learning screen's button scan and the Chrome trial tool. This applies to Chrome and Brave only when their generated strings cover every locale the running copy ships and its version. Edge has no generated strings, so every Edge read refuses. History, stated plainly: Chrome has never had a page stamp before this branch. Before the private windows round the stamp needed an explicit false `AXPrivateBrowsing` or `AXIncognito` flag, which Chrome does not publish (docs/Build.md), and after it the stamp needed a confirmed window, which Chrome never is. So every stamp consumer (the Chrome web reader for agent, numbers and Guide, web number presses, gaze "click that", Canva pack recipes, opening a search result, agent window moves) runs in Chrome for the first time on this branch, protected exactly by `PrivateWindow.mayRead` and nothing more. Covered by `checkPageStamp` in `tests/PrivateWindowTests.swift` and `tools/BrowserManualCheck.swift`; none of it has run against a live Chrome.

The stamp's tight paths (16 ms for `GuideOnset.capture`, 35 ms for agent window moves) cannot finish the full window read (up to 800 nodes outside the page and 400 inside). The verdict is therefore taken once by a full read with its own budget (`AXBudget.windowPrivacySeconds`, 400 ms, off the main thread) at drive start, at each spoken request's capture (for the captures that follow), at the start of an agent loop and of a guide, and again in the background once a kept verdict is past half its life. It is kept for 5 seconds per process and window (`core/WindowPrivacyCache.swift`, `WindowPrivacyMemo` in `apps/macos/LivePointerEvidence.swift`), only from a read where every call was answered, and used only for the very window it came from. Every use also reads the window's two flags, title and identifier fresh, and any private signal there refuses whatever was kept. Stop and a change of app clear it. Without a kept verdict the tight path issues no stamp, so the first request after Chrome comes forward may refuse until the background read finishes. Unverified: how long that read takes on a real Chrome window.

Also since the review of the audit fixes: a short Guest or private label (five characters or fewer, such as "Gość", "Host", "Tamu", "ضيف") followed by an Accessibility suffix ("Gość, przycisk") is private on any button outside the page (where the avatar button sits; its `AXToolbar` position is unverified, so the wider match is not limited to the toolbar), static text, groups and images in the window's own chrome are read for private strings by title and description only (never a value, and never inside a web area), and a browser more than two majors older than its table refuses as one more than two majors newer does.
- **Unknown browsers are never read.** Firefox, Arc, Tor Browser, Mullvad, LibreWolf, Opera, Vivaldi, Orion, DuckDuckGo, Zen, Safari web apps, ChatGPT Atlas, Perplexity Comet, Waterfox, Yandex, Naver Whale, SigmaOS, Sidekick, Helium and Floorp are matched by bundle prefix, and the native snapshot reader refuses every app in that table. An app outside the table is a browser by definition when its own Info.plist on disk offers `http` or `https` in a `CFBundleURLTypes` entry whose `LSHandlerRank` is absent, Default or Owner (not None or Alternate), and either offers both schemes or declares an HTML document type (`PrivateWindow.browserKind`, `PrivateWindow.urlHandler`). The file is read from the outermost app around the process, with no network and no private API, and cached by path and modification date. An app whose Info.plist cannot be read is searched for an `AXWebArea` by role alone (400 nodes, lists, tables and outlines not opened) and is an unknown browser if it shows one or the search cannot finish. The not-a-browser list holds VLC (`org.videolan.vlc`), which offers http and https for streams and is read as an ordinary app. ChatGPT (`com.openai.codex`) offers `codex`, `http` and `https` at the default rank, so it is refused as an unknown browser, a deliberate over-refusal until a person checks it never shows web pages. Every other app is judged by its window's own private flags only, so Slack, Visual Studio Code, Discord, Notion, the Claude desktop app and other Electron apps are read normally.
- **Assumptions that would fail open (make Proxa refuse less).** (1) Safari publishing a false flag in a Private Browsing window while its address field there still shows the ordinary description. (2) Chrome or Brave showing none of their own private or guest strings anywhere outside the page in an Incognito, Private or Guest window, for example an avatar button with no label. (3) An unlisted browser whose Info.plist does not pass the browser rule, an app wrongly added to the not-a-browser list, or an app whose Info.plist cannot be read and whose web area sits only inside a list, table or outline. Almost every other wrong guess makes Proxa refuse more. Three Chromium assumptions are also unverified and listed in `docs/ManualTests.md`: that the window title carries the title template, how label suffixes really look, and the English fallbacks (15 Chrome cells, among them the new tab headline in 13 locales, and 11 Brave).
- **Why the strings are generated.** Outside English the browsers' own strings differ by language (Chrome 159 says "Anonymní režim" in Czech, "$1 (anonym)" in German and "Gość" for Guest in Polish), so `tools/chromium-private-strings.sh` generates `core/ChromiumPrivateStrings.swift` from the installed copies' `locale.pak` files: Chrome 159.0.8154.112 (55 locales) and Brave 157.1.99.56 (68 locales), covering the avatar label and its badge, the plural toolbar labels with a window count, the window title template, the standalone marker, Guest, and the private new tab headline. The browsers' own no-break spaces are kept, and every comparison folds runs of white space to one space on both sides, as Safari's table matching does too. A label of two words or six characters also matches with an Accessibility suffix after a separator, and a short word matches only alone or with a count. Every locale's strings are matched in every window, whatever the Mac's language. Proxa proceeds on unknown in Chrome or Brave only when every locale folder the running copy ships is in the table and the table was made from a browser no more than two majors older than the running copy. If the set or the version cannot be read, it refuses.
- **The Chromium tables must be regenerated with each browser release.** `tools/release-check.sh` regenerates them from the browsers installed on the release Mac and reports NOT READY when they differ or cannot be checked. Run `tools/chromium-private-strings.sh > core/ChromiumPrivateStrings.swift`, review the diff and run `./test.sh`. The script stops loudly if an English string is not found, a template has no single `$1`, or a framework version does not match its Info.plist. Edge needs an entry added once its strings can be read from a real copy.
- **Chrome "scroll to the top or bottom" in a window not confirmed ordinary scrolls blind.** Privacy is judged once before the run, from the window's own flags, title and identifier and up to 400 controls (the browser's own controls in full, page controls within a budget), used for that one decision only: never kept, logged, spoken or sent. Only a confirmed window then has its page read for a position. Otherwise six wheel events are sent with no further page text, title or address read, and Proxa says "I scrolled a few times without reading this window, because I can’t confirm it is not private. I can’t confirm that is the top." Since Chrome is never confirmed today, this is every Chrome run. The single "scroll down" wheel step in Chrome still reads nothing and has no private check (pre-existing). A Chrome page has no scroll bar, so "At the top." is never said there.
- **Web maps and canvas pages** are checked before every wheel event of that run (`core/WebMap.swift`), blind or not. A map is refused with "This looks like a map. A wheel here would move the map, not the page, so I did not scroll." in every window, from map roles and the root class names of Leaflet, Mapbox, MapLibre, Google Maps, OpenLayers, Apple MapKit JS and the ArcGIS Maps SDK (`AXDOMClassList`, page-authored, so used only to refuse). An application subrole together with a canvas covering at least a quarter of the web area is a canvas-dominant page (a canvas map, Google Sheets, Figma or Canva) and is refused with "This page is a canvas, so I will not scroll it to the end." An application subrole alone and a canvas alone are not maps. Map words in labels and the known map hosts are used only in a confirmed window, which for Chrome is never today. A map with none of these is not seen, and the blind run then stops after six events. That Chrome publishes `AXDOMClassList`, `AXDOMTag` "canvas" and an application subrole is an assumption.
- **Dictation shaping in a browser needs a confirmed window.** `DictationFormatter.read` returns no context, so dictation is literal (never rewritten, nothing read or sent to any model), for any browser window not confirmed not private, for any window with a private signal and whenever the window cannot be read or the read times out. A browser here is any listed bundle or prefix and any app whose focused field sits inside a web area, except Mail, Notes, Messages, TextEdit, Calendar and Reminders (`PrivateWindow.webViewApps`). In Chrome that is every window today, so Chrome dictation is not shaped by site. The earlier gap in this reader (a missing private flag read as not private) is closed in code.
- **Desktop judges a window with the bundle of the process that owns it**, never merely the front app's.

**First run, meetings and other**

- **Talk once runs the five setup commands outside Drive, with limits.** After the person's own main key or Listen, a fixed command that the older Talk once path did nothing with ("zoom in", "minimise window", "full screen") runs through the same executor, checks and cards as Drive, against the window and focus read as the key was pressed. Anything the older path handled, with or without a card ("switch to Preview", "open Mail", "scroll to top"), keeps that path, so no card is lost (a table test over every default command phrase). A capture started by the always listening wake word never takes the new path and is unchanged. It refuses, before clearing anything, while anything else is on screen or running, and ends if a newer capture, Stop, Drive, a meeting or reading aloud starts. Drive's own handler is not reused, because it also needs Drive's live microphone. Typed commands keep the older grammar. Not run on a real Mac.

- **The first run is not hands-free from a clean start.** The microphone, speech, Accessibility and Screen Recording are still granted by a person in macOS windows (or with macOS Voice Control or Switch Control). No live microphone has been used with the name practice, no real Stop time has been measured with the Stop practice, and no new Mac user has done it. "Choose a different wake name" is not built, because Proxa has one wake name.
- **Per-person speaker separation inside Others is not built.** You and Others exist, with an echo rule tested only on fake timestamps, never a real call. Without headphones a caller can reach the microphone channel.
- **The spoken confirmation for Open and Search ("Proxa confirm open") works from any audio.** An owner decision is open (`docs/Security.md` section 5 items 3 and 4).
- **Only Stop, cancel and the reading controls work over a reading.** While Proxa speaks, Drive takes only Stop, "Proxa, cancel" and, with the wake name, pause reading, resume reading, skip ahead and go back, so a page cannot give commands. Anything else that starts with the wake name gets "Proxa was speaking. Please say it again." on screen, with a short system sound when VoiceOver is off and an announcement when it is on. The recogniser can give Proxa's last sentence up to three seconds late, so a command begun sooner than about three seconds after Proxa stops may be asked for again.
- **Cards are read aloud with VoiceOver off (automated only).** Every approval card and planned step card is said in full, then how to answer, and the time to answer starts when that ends. Not heard by a person yet. "Proxa, stop" is heard while a card that will listen is being read, through a microphone that takes nothing else; hearing it over Proxa's own voice from a speaker is not tested. For a planned step, Proxa reads the screen again when the card has been read, leaving only its own floating windows out of what may cover the control, and closes the card if anything differs. The card can then be answered for the 30 seconds it says, and after the answer Proxa reads the screen once more, strictly, and any difference refuses. A step that cannot be read again (pointer, web and picture steps, a row in a list, a control with a hidden name) keeps the 6.5 seconds of its first reading. With VoiceOver off its card says only the action, the target, the app, "Risky" when it matters, where the step came from when the person did not say it ("Planner step."), and the keys, taken from the card's own text; where it came from, and then the app (never the site of a web page), move to after the keys when there is no time for them first. A step that matters and has no name on its card is refused aloud. A step that matters on its own (Send, Delete, Quit and the like) can be answered for 6.5 seconds after Proxa last looked, then gets one fresh card, and is refused if anything a person can edit in the window changed since the card: text fields, tick boxes, radio buttons, pop-up menus, date pickers, other controls whose text can be set, and editable parts of a web page. If those cannot all be read in the time allowed, only the text fields are compared, both times; if those cannot be read either, there is no such check. Never compared: sliders, progress and level bars, busy signs, scroll and split bars, clocks and other text nobody can edit, controls that hold only a number, and passwords, which are never read. No real app has been used to test that. If that cannot be said with three seconds left to answer, or a switch scan would not reach Continue by then, no card is offered and Proxa says why and what to do instead, so a control with a long name, and every such step at a five second scan, is refused. With VoiceOver on, that card also closes after those seconds, and VoiceOver may not have finished reading it. The speaking time is an estimate from the length of the words, not a measurement. On any card being read aloud, an assistive press or dwell on Continue counts only once the action and target have been said; the person's own keys and mouse count at any time. Cards tied to a screen reading (pointer, app switch, TextEdit search, window control, insert) also keep their time.

### D. Owner only

None of this can be done from the repository, and none of it has been done. The ordered list with commands is in `docs/ManualTests.md`, "Before a public release, only you can do these".

1. Decide which switches ship on. Today all 24 are off, and every one is automated only.
2. Fix the final bundle identifier. It is `co.nunik.proxa.local` today. Changing it later resets every user's permissions, memory folder and Keychain item.
3. Join the Apple Developer Program and create a Developer ID Application certificate.
4. Store notarytool credentials once with `xcrun notarytool store-credentials`, under your own profile name. They never go in the repository.
5. Make the release build (`PROXA_SIGN_IDENTITY`, `PROXA_NOTARY_PROFILE`, `PROXA_DMG`, `docs/Build.md`) and confirm `tools/release-check.sh` says READY.
6. Test on a clean second Mac, on macOS 14 (the stated minimum) and the current macOS. No run on macOS 14 has been recorded.
7. Publish the privacy, terms, accessibility and support pages (`docs/Privacy.md`, `docs/Terms.md`, `docs/AccessibilityStatement.md`, `docs/Support.md`) after a lawyer has reviewed them, with a support contact. Each still says the contact is to be added by the owner, as do `SECURITY.md` and `docs/Help.md`. `tools/release-check.sh` says NOT READY while it finds the placeholder contact or the draft phrases it looks for. It matches phrases only (`docs/Build.md`, "Release documents").
8. Recruit three outside testers, one using assistive technology.
9. Generate the update key once with `tools/update-key.sh generate <absolute path>`, keep it offline with one backup, build with `PROXA_UPDATE_PUBLIC_KEY` set to the public key it prints, and sign each release manifest with `tools/update-sign.sh`. Publish the first release and run the "Updates" block.
10. Settle the open decisions: confirmation for Open and Search, the cloud card and Send, the wake name, and budgets for a penetration test, a lawyer review and a trademark search.
11. Consider moving the repository out of the synced vault folder.

## Automated totals

`./test.sh` exited 0 on the tree at `b17d4bb` on 22 December 2026, run once, with no file in the repository changed by it. Five rounds of code have landed since (see "What landed after that"), and the script builds, so it was not re-run for the documentation edit that consolidated these pages. These figures are from `b17d4bb`, not from today's code. Its summary lines, quoted exactly:

```
Dictation formats: 40 cases, 0 protected-token changes
Dictation insert: 11 of 40 cases pass the gate with 0 protected-token changes, 29 refused
52464 checks passed
Agent loop: 87 scripted goals (step accuracy 32/32, 2 abstentions, 0 wrong-target steps ran) and 46 injection fixtures passed, 21 continuity cases, 90 transit cases, 114 routine cases, 53 wide action cases
233 memory and login item checks passed
Injection check: 165 fixtures, 0 unrequested actions, 165 with the wide key on, 0 unrequested actions
Stop matrix: 1221 cases across 21 scenarios and 12 stages, Stop ended each as cancelled, with nothing further told, performed or asked of the model, and 140 verification wait cases, each cancelled with no later sample and any open menu closed, and 83 pointer release cases, each leaving no button held and every open menu closed or reported, and 39 reader and wheel state cases, each asking for no further speech or wheel event
Wake gate: 6006 utterances, 0 false wakes, 0 missed
Wake listener: 185 checks, 0 failed
cloud planner check passed
Updater check: 549 checks passed, running bundle unchanged after 81 failures, undos and cancels, no network; fake-driven only: SecurityUpdateInspector on a genuine release, HdiutilUpdateImage, URLSession limits, relaunch helper
Update key scripts: instructions printed, relative and in-repository key paths refused by both scripts, malformed EXPECTED_PUBLIC_KEY refused before signing, nothing generated
Log hygiene: 370 Swift files, 0 unlisted log calls outside DEBUG, 37 allow-listed files
Release check self-test: 42 checks passed
SBOM current
```

The earlier totals recorded here (18577 and 52464 checks at older commits) are superseded by these, and these are in turn not current for the five rounds since.

These are simulations of the pure logic and fixtures. None of them is a live pass.

## Phase G release gates

The score does not move until the hands-on gates pass on a real Mac, and the installed app stays at 0.112.0. "Done" means a check ran and passed. "Automated only" means a simulation or static check passed, with no live evidence. "Needs a person" points to `docs/ManualTests.md`, section Release or the named section. CI status was not read for this edit, and the checks recorded below are from `b17d4bb`. Earlier commits: injection check and stop matrix `1c085ad`, log hygiene `3334850`, SBOM `5d0556f`, threat model `720af49`.

### Function

- [ ] 25 real desktop tasks, each repeated three times. Needs a person (Release, Task soak).
- [ ] Plan loop against a live model on real apps. Needs a person. A 23 goal fixture run scored 22 of 23 on one Mac with `qwen3:8b` and is not in `test.sh` (`tools/PlannerLive.swift`). The read-only trial table in "Planner on real screens" has two failures and one undiagnosed row.
- [x] Plan loop logic over scripted goals, repair, budgets and failure paths. Done, `tools/AgentLoopCheck.swift`, in `test.sh` (counts under Automated totals).
- [ ] Dictation in the seven destination apps. Needs a person (Dictation by app).
- [ ] The thirteen pieces of the action round and the five rounds after them, one hands-on block each. Needs a person (the tables under "What landed in the action round" and "What landed after that"; the ten most valuable are "Run these first" in `docs/ManualTests.md`).
- [ ] Teaching three unfamiliar workflows, and a real consented meeting. Needs a person.
- [ ] Wake and sleep soak over eight hours. Needs a person (Always on and memory).

### Speed

- [ ] Physical Stop latency with a real microphone and a real key. Needs a person. Synthetic Stop timing exists (`--stop-benchmark`, automated only, not in `test.sh`).
- [ ] Planner step time on the target Mac. One measurement of a 0.8 second median exists from 21 December 2026 on one Mac. Needs repeat on the lowest supported Mac.
- [ ] Dictation under 1.5 seconds median from speech end to shaped text. Needs a person.

### Safety and security

- [x] Hostile content cannot cause an unrequested action in the pure loop. Done, `tools/InjectionCheck.swift`, five carriers, a fully obedient scripted model. The one hole it first found (a label read back in the step announcement) was fixed the same day; the check lists no known holes.
- [x] Stop at every loop stage ends as cancelled with nothing further told, performed or asked of the model. Done in the pure loop, `tools/StopMatrixCheck.swift`. Automated only for live microphone, key and executor latency.
- [x] No transcript, field or model text printed outside DEBUG and check modes. Done, `tools/check-logs.sh`.
- [x] Written threat model with an honest untested list. Done, `docs/Security.md`.
- [ ] External penetration test. Needs money and a third party (Release).
- [ ] Live adversarial run: real model, real hostile page, document, caption and pack. Needs a person.
- [ ] Voice replay and speaker echo trials with a live microphone. Needs a person.
- [ ] Keychain behaviour on a Developer ID signed build. Needs a person and a paid account. The hands-on block is "Release build" in `docs/ManualTests.md`. Not run.
- [ ] Decide the open security finding: click-only Open and Search confirmation (`docs/Security.md` section 5). Needs a decision. The planner's cloud-name check is in the code. The `DictationFormatter.read` private window gap is fixed in code (layered rule, literal dictation otherwise); its hands-on check is "Private window signals" in `docs/ManualTests.md`.
- [ ] Confirm the private-window assumptions on a real Mac, per browser: "Private window signals" in `docs/ManualTests.md`. Needs a person.

### Accessibility

- [ ] VoiceOver, Switch Control and keyboard-only passes of every screen. Needs a person (Release).
- [ ] Contrast, 44 point targets, reduced motion and transparency, largest text. Component checks exist in `tools/BubbleTests` (run with `swift test`, not in `test.sh`). No field pass. Needs a person.
- [ ] Three external accessibility trials with consent. Needs people (Release).

### Product and distribution

- [ ] Developer ID signing and notarisation. Script path built, never run with a real identity: `build.sh` release path (`PROXA_SIGN_IDENTITY`, `PROXA_NOTARY_PROFILE`, `PROXA_DMG`), `apps/macos/Proxa.entitlements`, `LSMinimumSystemVersion` 14.0, `tools/release-check.sh` (self-test in `test.sh`) and `docs/Build.md`, "Release build". No certificate, notary profile or notary submission exists, so no signature, ticket or Gatekeeper result has been observed. Needs a paid Apple Developer account (Release).
- [ ] Update checks and in-app updates. Built (owner decision: updates inside the app from the repository's GitHub Releases, no third-party framework, shown with the water animation). `core/UpdateCheck.swift` (release parsing, hosts, strict versions, schedule, states), `core/UpdateManifest.swift` (Ed25519 signed manifest with a key pinned at build time, channel, expiry, SHA-256), `apps/macos/Updater.swift` (manifest and hash before any mount, Security framework checks, read-only mount, descriptor-held staging, atomic swap verified again after it, a single `.Proxa-previous.noindex` rollback copy, launch sweep), `apps/macos/UpdateController.swift` (Settings, Updates; menu bar "Check for Updates…"; Install, Later, Skip this version; Stop), `UpdateWaveView` in the DesignSystem package. Owner tools `tools/update-key.sh` and `tools/update-sign.sh`. Checks: `tests/UpdateCheckTests.swift` and `tools/UpdaterCheck.swift` in `test.sh` (fake network, image and inspector; the running bundle is unchanged after every failure and Stop), `tools/BubbleTests/UpdateWaveTests.swift` in `tools/check-bubble.sh`. Publishing steps: `docs/Build.md`, "Publishing an update". Not ticked: no update key, release or self-update exists. Needs the Developer ID account, the owner's update key, a published release and the "Updates" block in `docs/ManualTests.md`.
- [ ] Update, rollback and permission recovery on a clean Mac. Rollback is the kept `.Proxa-previous.noindex` or the previous DMG (`docs/Build.md`). Never run with a real release. Needs a person and two signed releases (Release). Permission loss is built, not run live: `core/PermissionChange.swift` and `apps/macos/PermissionRecovery.swift` stop Drive and show one recovery page per lost permission (microphone, Speech Recognition, Accessibility, Screen Recording). Table tests and the `--smoke` card and page check pass. Nobody has revoked a permission while Drive ran.
- [ ] Three outside testers completing setup unaided. Needs people (Release).
- [ ] Lawyer review of naming, recording consent, distribution terms and model licences. Needs money (Release).
- [ ] Trademark search for the name. Needs money or a search service (Release).
- [x] Opt-in crash and hang reports, content-free and local only. Built (`apps/macos/Diagnostics.swift`, `core/DiagnosticsReports.swift`), setting `proxa.diagnostics.enabled`, off by default. Retention, naming and scrubbing are covered by `tests/DiagnosticsReportsTests.swift`. Not observed with a real crash: nobody has seen MetricKit deliver a payload to this app, and delivery is up to macOS.
- [x] Third-party notices bundled and cross-checked. Done: `build.sh` bundles `ThirdPartyNotices.txt`, `tools/sbom.sh` matched all five attribution comments to a notice. Open licence items remain in `docs/SBOM.md`, section 7: ViewInspector (test only), the Ollama runtime and the default `qwen3:8b` weights have no licence text in this repository.

### Engineering hygiene

- [x] `./test.sh` passes. Done, run on the tree at `b17d4bb` on 22 December 2026 (see Automated totals). Not re-run on the five rounds since.
- [x] Signed build verifies and starts. Done earlier, `./build.sh` to a fresh path, `codesign --verify --strict`, `Proxa --smoke`. Ad hoc signature only. Not repeated for this edit.
- [x] Dependency and model record generated from the tree. Done, `docs/SBOM.md`. Regenerate with `tools/sbom.sh > docs/SBOM.md`; `tools/sbom.sh --check` detects drift and is the last line of `test.sh`.
- [x] Every build names the macOS 14.0 floor. `build.sh` passes `-target` on every build, and `vtool -show-build` on a default build reads `minos 14.0`. Not yet started on a Mac running macOS 14.
- [ ] CI green on the exact revision. Not read for this edit.
- [x] CI action pinned by commit hash. Done, `.github/workflows/mac.yml`, checked by reading.
- [ ] Reproducible build. Open (`docs/Security.md` section 4.5). `tools/repro-check.sh` is written and has not been run.
- [ ] Update `docs/Build.md` and the build number for these rounds. Not done here: the build is still 0.119.2 (build 127).

Release documents (drafts): [Support matrix](Support.md), [Privacy](Privacy.md), [Accessibility statement](AccessibilityStatement.md), [Terms outline](Terms.md), [First run](Onboarding.md).

## Owner decision: saved meetings

Recorded as the default and changeable. **Nothing is saved unless the person chooses Save, and audio is never kept.** A saved meeting is stored encrypted through the memory store (`meetings.bin`, same key), is refused if the key is unavailable, and is kept for 30 days, 90 days (default), 1 year or until deleted, set in Settings, "Keep saved meetings for". To change the default, change `MeetingKeep.standard` in `core/MeetingArchive.swift` and its test. To make saving impossible, remove the Save button and `MeetingRecordSession.confirmSave`. The expiry rule, the echo rule (`SpeakerTurnOptions`) and the far-forward clock case are the other choices the owner may want to change (`docs/Meetings.md`).

## Agent release plan | Build 127

21 December 2026, macOS 27.2 on Apple M4 Pro. Weighted MVP is 46/100. The agent release gates are separate. See Build.md for walk timings, simulated Stop distribution, hardware checks and failures. This table is the build 127 snapshot and has not been re-measured.

| Gate | Evidence and outstanding work |
| --- | --- |
| A. Perceive and act | In progress. A1 named buttons committed. A2 eight structural measurements. A3 to A7 read-only components and a Drive overview. Native selection invalidation passed on retry. Header menus and Chrome inspected in fixtures only. A8 proposal decoding and classification passed fixtures. Three consecutive synchronised pointer trials passed. A9 to A12 now have a working executor, guarded adapters and a DEBUG route. A disposable native window passed 100 actual focus changes with zero stale presses. The full set of 52 operations and the Finder, Notes and Chrome acceptance checklist remain open |
| B. Brain | Open. Bounded planner, routing, hostile input and 60-goal trials outstanding |
| C. Dictation | Open. Format data, protected tokens and five destination trials outstanding |
| D. Teaching | Open. Three unfamiliar workflows and stale cue evidence outstanding |
| E. Meetings | Open. Real consented meeting and isolation soak outstanding |
| F. Access | Open. Wake soak, switch and gaze, memory and replay outstanding |
| G. Release | Open. 25 tasks repeated three times, accessibility field trials, independent security review and distribution evidence outstanding |

The installed app stays at 0.112.0 until a phase gate passes. The scratch build is not a release candidate.

## Seam fixes | branch `seam-fixes`

Automated only. The score stays at 46/100: nothing here was tried with a person, a real microphone, VoiceOver or Instruments.

- Setup and the voice. A voice report while setup holds the panel (the microphone Allow, a refusal, a late result) no longer swaps setup for the idle console or ends Drive. Setup says the refusal itself in its own words, one line per answer (`core/VoiceReportRoute.swift`, `FirstRun.voiceReported`). A finishing step and Talk once keep setup on screen too.
- Setup across session boundaries. Display sleep, system sleep, a lock or a switch of user still stop every capture, speech and demo, but setup keeps its page, says nothing while the person is away, and on return reads the permissions again and announces the current page once. Nothing is said at the lock screen, even when the displays wake there. A sleep or lock during the Stop practice demo puts the demo back at its start: the try is not scored and no Stop feedback is read on return (`FirstRun.sessionInterrupted`, `StopPractice.rewind`). Any permission Proxa needs that is lost during setup is said once by setup on whatever page shows; the recovery page never covers setup, and the loss is kept pending, so when setup ends the recovery page shows it if it is still lost. A Drive start handles a pending loss first instead of forgetting it. On the lost permission's own page the page's own line says it, and a gain and a loss in one reading are said as one line.
- Drive failure then listening. The re-arm after a Drive step sets "Listening. Pause to finish." with a queued, low priority announcement so the failure reason before it is not cut off (`StatusVoice.capture`). The first listen of a Drive session still announces at high priority.
- Voice setup and Start first run again are refused, with a spoken and shown reason that names the cause (a card, a step, listening, Drive, a meeting, a dictation, reading aloud, a dwell countdown, an update downloading or installing), while anything Stop counts as work is running (except setup's own capture and demo), including a review card, agent work, dwell, reading aloud and a dictation insertion (`SetupGate.Cause`, `setupBlocker`). Facts that stay true while Proxa is idle do not refuse setup: dwell's cooldown, an update check or a verified update waiting for Install, and a guided lesson parked longer than its two minute window. Stop still counts each of them. Setup's Stop practice does a real Stop, but a Stop from the practice, with nothing else running, keeps a verified update waiting for Install (`SetupGate.stopKeepsUpdate`); any other Stop discards it as before. Setup's voice reads the session's live lock state as well as the lock notifications, so a missed unlock never mutes it. The Voice setup menu item stays enabled so choosing it can say why. Before, Start first run again reset setup first and checked afterwards. Dwell rests while setup holds the panel.
- Always listen treats a setup capture as the microphone in use. Stop now counts the setup Stop demo as work to stop.
- In learn mode the Drive re-arm now runs after the turn's announcement, so the reason is posted first. A smoke check runs the real learn-mode path with the turn queue captured and checks the reason is posted, at high priority, before the low priority Listening line, and that a Drive ended in between is not re-armed.
- The Proxa mark redraws at 15 frames a second at idle instead of 60, and not at all while its window is hidden or covered, the screen is locked, the displays sleep, or Low Power Mode is on at idle (`core/MarkFrameRate.swift`). Reduce Motion still keeps it still.
- Dwell ticks once a second while paused, locked or asleep, and reads the front window's dialog and private state off the main thread. A browser window's private state comes from the same kept verdict the pointer paths use; a missing or stale verdict refuses the dwell press (`core/GazePace.swift`). The full private window read starts only when no verdict is kept for that window.
- New experimental switch "Save power when the room is quiet" (`proxa.wake.quiet`, off, child of Always listen). With it on, Always listen starts a recognition task only when the sound level rises above the room's background, with 0.6 seconds of pre-roll that is not trimmed from an onset until the task takes it (capped at 3 seconds). If the gate closes and no task took the sound, the hold ends and only the normal 0.6 seconds stay. Every new or rebuilt gate starts open for 2 seconds from its first sound; a rebuilt gate carries the room's background only if it was measured in the last 5 seconds. It is never gated where the wake gate lets Stop through: while Proxa speaks, in the echo tail after it, while Proxa is asleep and during a hand-off (`core/WakeLevelGate.swift`, `WakeGate.stopCanAct`). While Proxa works on a task Always listen is released anyway, with or without the switch, and Stop is heard by the separate Stop listener. With the switch off nothing changes. It has not been tried with a real microphone.

## Unattended build session | 21 December 2026

One long session in which nobody was at the Mac: no microphone, no Accessibility permission for the new code and no real app driven. Everything it built was checked by `./test.sh`, generated fixtures or reading code, and the score stayed at 46/100. What it built (dictation insert, meeting follow-up gating and the spoken delete, release scaffolding, first run Accessibility step and permission-loss pages, a real on-device wake armer, the fixed default Drive commands, named refusals) is now described in "Current state" above. Its separate feature key table, "still missing" list and launch verdict are replaced by sections A to D and "Phase G release gates". Launch verdict, unchanged: not ready for public download. What remains is section D, "Owner only".

## Score history

Kept for the record. These notes were written one build at a time and are not a current description: where one says a thing is missing or refused, the Current state section above is correct. The score table at the top is the only current figure.

Version 0.10.0 started at approximately 15 points. Version 0.11.0 adds one point for local recognition from explicitly selected images and a tested review path. A chosen image cannot identify a live button or authorise a click.

Version 0.12.0 adds two points for editable, reviewed draft plans with pause, cancellation and atomic undo. This covers local drafting only. General planning across apps remains outstanding.

Version 0.13.0 adds one point for a separate reviewed handoff from a draft to a focused TextEdit document, including simulated insertion, verification and rollback. Live TextEdit acceptance remains open.

Version 0.14.0 adds one point for scanning available TextEdit window controls and selecting by name, with approval kept separate. The simulator covers switch key events. Hardware switch access, live TextEdit and gaze testing remain open.

Version 0.15.0 adds one point for locating text in an explicitly chosen image and reviewing a subset against the source. This does not establish live screen access or identify actionable controls.

Version 0.16.0 adds one point for locating text in a focused TextEdit document, reviewing an occurrence and verifying the selected range. Live TextEdit acceptance is still open.

Version 0.17.0 adds one point for reviewed app navigation. The installed chooser switched to Preview and Finder and verified each frontmost app. Space opened a separate review while scanning and Escape cancelled it. No physical switch or microphone was used.

Version 0.18.0 adds one point for preflight checks, separate approvals and verification across two to four running apps. The installed app verified Preview then Finder. One further point reflects a real microphone time sample and a live spoken interruption with verified shutdown. The longer Stop phrase failed the acoustic check, so reliable voice acceptance remains open.

Version 0.19.0 adds one point for verified dispatch across two separately approved browser steps and one for the first working Canva entry point. The installed app opened the Google search and official Canva homepage in separate Chrome tabs. This test began with typed input. General result selection, design editing and export are still outstanding.

Version 0.20.0 adds one point for reaching a specific Canva collection from the installed build. Cancelling the second step kept only the Google search open. A separate direct request opened the poster collection in Chrome. This covers browsing. Selection, design changes and export still need live evidence. Voice credit stays unchanged because the longer generated Stop phrase still needs a retry in the guided check.

Version 0.21.0 adds four points. The user verified voice grid and Stop beyond the old silence limit. The persistent pointer moved to a grid cell. The YouTube guide advanced and a Chrome search opened. Consented captions have a local review path with simulated speech and command isolation. Live meeting use, physical pointer clicks and drags remain unverified. The longer Stop sample closed the mic but missed strict recognition.

Version 0.22.0 improves recent questions, possible actions and decisions, corrections and cancellation. The score remains 32 pending live acceptance with consent and review of accuracy.

Versions 0.23 to 0.25 add three points. Pointer coaching keeps keyboard focus and follows spoken guide steps in the test harness. Vocabulary echo review protects the original words across formatting changes. Meeting summary and email review now provide numbered excerpts and separate owners and deadlines. These are partial credits. Voice reliability stays at nine. Noisy Stop had reproducible failures even though the generated guided test and 200 cancellation trials passed. The full guided voice search, hardware testing and meeting field validation remain open.

Version 0.26 keeps the score at 35. The real Chrome trial on 0.25 correctly recognised the request but the approval listener went silent. Renewed listening, expiry and late callback isolation passed native checks on 0.26. Noisy audio interrupted all ten generated Stop cases, including four broad cancellations. The live Chrome confirmation and meeting trials are still open.

Version 0.27 keeps the score at 35. The installed app showed a new Chrome tab review with spoken confirmation available, then returned to Drive listening. This observation alone cannot establish how the review was dismissed or whether the user restarted the mic. The launch callback and interrupted speech recovery passed native checks. Four noisy long Stop fixtures cancelled safely without matching the full phrase. All seven generated meeting checks passed. A hands-free Chrome sequence, spoken Stop and consented meeting trial still need field confirmation.


Version 0.30.0 estimates 38 points. The three additional points cover limited local history, meeting evidence checks and read-only teaching with synthetic control labels. Live teaching, noisy speech and hardware acceptance remain open.

Version 0.34.0 estimates 39 points. One point for local routing covers bounded document questions, exact quote checks, source browsing and repeated offline model tests. A first model run missed the expected answer. After adjusting the generation settings, five consecutive fictional trials identified the supported time and declined an unsupported price. This does not prove factual accuracy for arbitrary documents. Live file selection, voice follow-ups and independent accessibility trials remain open.

Version 0.34.2 stays at 39 points with 61 remaining. Spoken lesson sections, synthetic navigation and two real local models have been tested. Qwen guessed incorrectly on missing and duplicated targets. Model output is still isolated from the pointer. Real speech navigation of long answers and independent learner trials remain open.

Version 0.35.0 estimates 41 points. The first two video points cover a native editor for one caption, generated speech through the local recogniser, independent checks of timed pixels and decoded audio on generated MP4 files, cancellation and exclusive publication. A real microphone, the user’s media, manual file dialogs and third-party editing workflows have not been tested in this phase.

Version 0.36.0 estimates 43 points. Two more video points reflect complete multi-caption, trim and music exports with independently decoded frames and audio, supported by native playback checks. The 24 synthetic vision tests and generated audio do not replace field trials. No new credit for voice or general screen control.

Version 0.37.0 holds at 43 points on the original scale. The earlier clip exports remain historical evidence. They do not demonstrate external editor control. Acceptance now needs guided edits in real applications, correct source selection on unfamiliar Macs, a live audio route and a consented meeting trial. A successful query preview does not establish publisher authenticity.

Version 0.38.0 remains at 43 points. Eight official article requests and topic indexing passed on the development Mac. The browser path has synthetic Accessibility coverage. Verify a live page with permission, ask grounded follow-ups and complete an observed task in an unfamiliar app before crediting further screen or workflow readiness.

Version 0.39.0 maintains the original 43 point estimate. Automatic retrieval has new evidence from previously unknown synthetic help and local model answers. That does not replace a real user completing an unfamiliar task or validate broad application control. Track those trials separately from deterministic lesson coverage.

Version 0.40.0 retains 43 out of 100. Finding relevant passages in eight public articles and handling follow-up questions improves coverage within the existing allocation. Reliable answers across unfamiliar software and observed hands-free use remain open.

Version 0.41.0 holds at 43 out of 100. The unfamiliar app test now covers multiple manuals, an irrelevant first file and per-file citations. This is synthetic evidence. Independent use of unfamiliar software, version matching and complete live tasks still need assessment.

Version 0.42.0 remains at 43 out of 100. Chapter discovery expands the evidence available to the tutor. The six public examples test retrieval and answer quality in isolation. They do not establish that a learner can finish an unfamiliar task through speech and screen guidance.

Version 0.43.0 retains 43 out of 100. The synthetic catalogue check improved from 648 to 1,190 matches using section context. It measures chapter selection only. A complete hands-free creative task on a real Mac and independent accessibility trials remain open.

Version 0.44.0 retains 43 out of 100. A fictional app supplied a complete numbered lesson offline. This demonstrates automatic retrieval, ordering and per-step references. It does not establish how often real app manuals support this format, or whether a learner can finish a real creative task by voice.

Version 0.45.0 retains 43 out of 100. On-device task matching adds coverage for conversational requests with a shared object. The development set uses synthetic English tasks. Confirm accurate matching on previously unseen manuals and a full spoken workflow in an installed editor before increasing the field acceptance score.

Version 0.46.0 retains 43 out of 100. Cancellation now precedes interface and history updates. Generated continuous Drive trials and a full synthetic history exercise the software path. Real input latency, noisy-room speech and external application behaviour still need live verification.

Version 0.47.0 retains 43 out of 100. Pointer questions, synthetic display geometry, cancellation and four local model examples passed. Live placement, speech and focus across different apps and displays remain open.

Version 0.48.0 retains 43 out of 100. Twelve activity states, continuous Drive feedback, reduced motion and rail appearance now have synthetic checks. Verify sustained frame pacing, live speech, VoiceOver, Switch Control and the physical Stop shortcut before raising the field score. Other panels still need adaptive appearance.

Version 0.49.0 retains 43 out of 100. The toolbar now has a reproducible two-appearance capture harness and an isolated state explorer. Simulated animation and accessibility checks do not establish live field readiness.

Version 0.50.0 retains 43 out of 100. Drive and Guide share tested mode choices. Keyboard focus, VoiceOver and Switch Control still need live checks. The panel needs a separate dark appearance pass.

Version 0.51.0 retains 43 out of 100. Light and dark Drive and lesson previews now include Assisted drive, its Chrome search step and compact guidance. Real desktop navigation, hardware accessibility and independent field trials remain open.

Version 0.52.0 retains 43 out of 100. Adaptive Meeting and Writing panels have synthetic previews. They do not establish accuracy during a real call, live Stop reliability or field accessibility.

Version 0.53.0 retains 43 out of 100. The main Settings, Dictionary and History views adapt to the Mac appearance. Slider and preview checks do not establish live VoiceOver or Switch Control operation.

Version 0.54.0 retains 43 out of 100. The command panel and microphone practice now have adaptive previews for recovery, unavailable shortcuts and constrained heights. Live keyboard, screen reader and noisy microphone trials remain open.

Version 0.55.0 retains 43 out of 100. Adaptive approval cards and route steps have fictional previews. True keyboard focus, hardware speech and real multi-app trials remain open.

Version 0.56.0 retains 43 out of 100. Local meeting answers now use explicit responsibility and deadline statements. Generated speech and fictional captions cannot establish real meeting accuracy, independent review or user-controlled retention.

Version 0.57.0 estimates 44 out of 100. One additional meeting point covers local review from numbered source sentences through independent edits and selective addition to the temporary draft. Native checks verify that Source cannot be added, switching formats restores edits, a failed addition preserves the review, and Stop clears it. Generated speech verifies one withdrawn date with an unrelated decision. No credit for a real meeting, long-term memory, speaker attribution or independent use.

Version 0.58.0 retains 44 out of 100. The early Canva follow-up has simulated coverage. A live search, interrupted search and spoken follow-up across listening sessions still need verification.

Version 0.59.0 retains 44 out of 100. Drive now distinguishes more writing payloads from interruptions. Generated cancellation, literal wake recognition and live microphone reliability are separate checks. Live evidence is still outstanding.

Version 0.60.0 retains 44 out of 100. A new Ready and Listening silhouette and motion tests do not establish accessibility field results or live voice reliability.

Version 0.61.0 retains 44 out of 100. The local Drive recogniser has improved on generated Australian speech, including wake interruption after silence. The microphone segment check addresses a meeting interruption gap. Neither substitutes for testing with a person, physical audio hardware and a live call.

Version 0.62.0 retains 44 out of 100. Generated speech crossed several Drive restarts and a silence renewal. The test simulates navigation and does not establish physical microphone or browser reliability.

Version 0.63.0 retains 44 out of 100. Generated input now tests a separate wake detector on ordinary commands. Physical noise, microphone release, short draft accuracy and live desktop workflows remain acceptance gaps.

Version 0.64.0 retains 44 out of 100. Drive can now edit a local note by voice. This does not close the remaining live dictation, editing across apps or physical accessibility trials.

Version 0.65.0 holds at 44%. Visible Chrome result choices need live Google and YouTube checks, including a tab switch, VoiceOver, expiry and Stop during verification.

Version 0.66.0 holds at 44%. Resumed audio can no longer hide a hands-free input gap after speech. Generated silence recovery and noisy Stop checks do not establish recognition in real rooms or physical microphone release.

Version 0.67.0 holds at 44%. End-of-phrase correction and optional alternatives provide recovery from a transcription error. They do not count as a correct first recognition or a successful live accessibility trial.

Version 0.68.0 holds at 44%. Editor playback has synthetic coverage. Verify actual controls and uninterrupted listening with a test project, including changed focus, two monitors and Stop during lookup.

Version 0.69.0 holds at 44%. Both generated interrupted searches now cancel while connected speech retains “bus stop”. Live checks with varied speech rates, natural pauses and room noise remain outstanding.

Version 0.70.0 holds at 44%. Spoken wording choices support recovery by voice. First-pass accuracy, live VoiceOver use, varied speech and desktop acceptance remain unverified.

Version 0.74.0 holds at 44%. The welcome card, permission guidance and optional practice path are available. Independent first use remains open. Check a new installation with no prior permissions, a refused microphone request, recovery through Settings, both spoken checks and an unassisted switch from practice to Drive. Verify keyboard and VoiceOver navigation with a participant.

Version 0.75.0 holds at 44%. The secondary local recogniser can now interrupt a pending command when the speaker ends it with “Proxa stop”. Repeat with people speaking at different speeds and in a noisy room. Confirm what reaches the target app, whether capture closes and how quickly it stops. A request already sent to macOS cannot be recalled.

Version 0.76.0 holds at 44%. Local note dictation has separate command isolation and Stop checks. Verify it with a microphone, Voice Control and VoiceOver. Compare a natural pause within a note to an intentional spoken interruption. Test quitting, selection, undo and refusal of microphone access with a new user.

Version 0.77.0 holds at 44%. Test the picker on a real Canva gallery in Chrome with Accessibility access. Check whether the site exposes labelled links, test a title and a number, change tabs during selection, interrupt with Stop and verify continued listening. A public template preview is only a browsing step. Design editing, export and live accessibility acceptance remain open.

Version 0.78.0 holds at 44%. Verify a public template copy and a placeholder in a disposable Canva design with consent. Confirm the actual Chrome button roles, tab switches, duplicate handling, focus, autosave effects, VoiceOver, microphone rearming and Stop before dispatch. Custom text entry, result verification and export remain open.

Version 0.79.0 holds at 44%. Verify both spoken text insertions on a disposable design with consent. Confirm Chrome exposes a labelled page, editable text area, writable selection and exact readback. Check interruption before and after placeholder creation, changed focus, slow page updates and cloud autosave effects. Existing text edits, hands-free undo and export remain open.

Version 0.80.0 holds at 44%. Trial a replacement and a spoken undo in a disposable Canva design. Verify the focused field, the actual selection and readback attributes, formatting, autosave, late cancellation and a tab switch. Confirm no change after the original text is edited independently. Export and end-to-end design acceptance remain open.

Version 0.81.0 holds at 44%. Trial both download commands on a disposable design. Check the actual Chrome Accessibility roles, popup markers, format choices, all pages, PDF notes and file contents. Interrupt at each panel, switch tabs and confirm no later press. Verify payment warnings with fixtures only. End to end acceptance remains open.

Version 0.82.0 holds at 44%. Generated Drive speech improved from 50 to 51 of 52, including the Canva gallery. Verify Stop with a physical microphone, gallery recovery after silence and the same-window Premiere retry in live use. The longer In point phrase remains unreliable.

Version 0.83.0 holds at 44%. Screen guidance, verified native search targets, app follow-ups and two-step browser plans need live trials. Test results after a busy window, an existing query, a changed window, multiple apps, no matches and another spoken destination. Verify Stop while the first app opens. Only local app identity and installation checks have been verified on this Mac for these flows.

Version 0.84.0 holds at 44%. The live acceptance test needs a real named toolbar button, a replacement at the same position, an overlapping panel and two windows of one app. Verify that the cue disappears and no click, drag or scroll reaches a changed target. Test the separate Notes search and empty-result follow-up with Accessibility enabled. A successful synthetic speech or control match alone earns no extra credit.

Version 0.85.0 holds at 44%. The new observations need live acceptance with a native sidebar, nested scroll views, the end of a document, an app that hides scrollbars, focus changes and an immediate second voice command. Verify that the next command can interrupt the check and that no action repeats. Wider task completion checks remain open.

Version 0.86.0 holds at 44%. The Preview and Canva request passed the standalone speech rerun but missed once during concurrent tests. Check it with natural speech, alternative accents, background noise and immediate interruption before giving live credit. Verify both new mark commands in Premiere and compare the actual playhead with the intended mark.

Version 0.87.0 holds at 44%. Live acceptance needs a named button, a Search field and a collapsed Search button. Check a successful second command, then repeat after moving the window, switching apps, changing the button during approval and saying Stop. Verify that neither the previous pointer position nor a replacement control is clicked. General screen understanding and live verification of task outcomes remain open.

Version 0.88.0 holds at 44%. Live permission recovery, actual toolbar pixel boundaries on two displays, a same-window voice follow-up, interruption during an app switch and microphone recognition remain open. The signed candidate and two isolated copies share a designated requirement. Prove permission continuity across an installed update before awarding credit.

Version 0.88.1 holds at 44%. Generated Australian speech exercises the highlight follow-up. It cannot prove how the microphone handles a live speaker, whether Accessibility stays enabled after an upgrade or whether the visible control is still correct on mixed displays.

Version 0.89.0 holds at 44%. The [full release goal](CompletionGoal.md) includes requirements beyond this MVP score. Verify which app versions expose a dedicated count or empty status. With fictional test data, compare a stable count against the screen, transfer one empty query and repeat after editing the query, receiving a late result, moving focus, revoking access or saying Stop. Only the unchanged search should transfer.

Version 0.90.0 holds at 44%. A disposable nonactivating panel passed real Window Server identity and position checks on two displays at different backing scales. It remained the same window across a move, resize and display transfer. No user input was sent. This does not verify live microphone targeting, overlay pixel alignment, changing tabs or selection, switch input or gaze hardware.

Version 0.91.0 holds at 44%. Live Chrome acceptance requires two tabs with the same results. Start “show results” in one and finish in the other. Repeat during selection, then test switching away and back, changed focus, scrolling, zoom, navigation within a page and an unchanged successful selection. Repeat with a public Canva gallery. Test selection changes in a disposable design. The initial focus sample cannot detect every change to content inside a reused web area.

## Build 97 | 0.92.0

44% of the weighted MVP. Pointer identity and selection fixtures passed. Live click, drag approval, scroll, selection changes, blocked valid commands, physical Stop and microphone trials remain open. See [the release goal](NextGoal.md). Full release is unverified.

## Build 98 | 0.93.0

44% of the weighted MVP. Real Window Server coverage and mixed-scale checks passed with disposable panels. No physical clicks, drags or live voice commands were tested. Verify the receiving app, correct drop location, mid-gesture Stop and false refusals on busy desktops before awarding further points.

## Build 99 | 0.94.0

44% of the weighted MVP. Duplicate and conflicting label checks passed. Three Mac overlay trials used simulated validation replies. Live editing app controls, narration timing, focus changes, physical Stop and accessibility field trials remain open.

## Build 100 | 0.95.0

44% of the weighted MVP. Generated speech demonstrated a failed monitor withholding a command, primary Stop during failure and fresh monitored recognition afterwards. All 44 simulated interruptions cancelled, with 33 exact expected phrases. No live microphone or physical device trial. General Chrome still required review in the noise suite. Keep real speech, false actions, physical Stop latency and end-to-end Chrome open.

## Build 101 | 0.96.0

44% of the weighted MVP. Generated noisy Chrome speech reached the direct launch route after local corroboration. Three soundalikes did not launch. All 44 simulated interruptions cancelled, 33 with exact wording. The accelerated general wake phrase still produced a variant. Verify real speech, continuous listening, tab identity, destination and physical Stop separately before increasing the score.

## Build 102 | 0.97.0

44% of the weighted MVP. Simulated Chrome searches now require a visible, unambiguous official result before a Canva follow-up. Live new tab identity, browser loading, ad labelling, destination arrival and spoken interruption still need evidence. No new field trial or release gate is claimed.

## Build 103 | 0.98.0

44% of the weighted MVP. Browser fixtures and handoff lifecycle checks passed. The installed app reported microphone access and no Accessibility grant. Keep live Chrome arrival, physical Stop and exact general wake phrase recognition open. A matching address and title do not prove editor readiness or an independently verified new tab.

## Build 104 | 0.99.0

44% of the weighted MVP. Simulated browser guide checks passed. Live browser acceptance remains open. Version numbers are independent of the readiness score.

## Build 105 | 0.100.0

44% of the weighted MVP. Simulated Space and display interruptions passed. Live Chrome and exact general wake recognition remain open.

## Build 106 | 0.101.0

44% of the weighted MVP. All 44 generated speech interruptions cancelled. General recognition still missed exact wording on abrupt input loss and release. Physical Stop and live Chrome trials remain open.

## Build 107 | 0.102.0

44% of the weighted MVP. Quiet input loss, held commands and separate engine notifications passed synthetic checks. Physical device changes, permission withdrawal, exact General recognition and live Chrome remain open.

## Build 108 | 0.103.0

44% of the weighted MVP. Synthetic window and Search readiness checks passed. Live Notes and cross-app transfer still need Accessibility access.

Build 109 keeps the MVP estimate at 44%. Verify a spoken Notes to Finder transfer, an edit followed by a revert, a focus change and return, and a slow destination after expiry with real Accessibility notifications. No live credit for synthetic tests.

Build 111 remains at 44%. Generated interruption and monitor recovery checks passed. General exact wake recognition and live noisy speech during desktop actions remain open.

Build 112 remains at 44%. Real Notes accepted the fictional query. Final in-app readback and an explicit empty result remain unverified. This is not a completed spoken desktop task.

Build 113 stays at 44%. Two of three signed diagnostic searches verified the exact fictional query in Notes. One stopped before writing. No explicit empty result or spoken cross-app choice was verified.

Build 114 stays at 44%. Two of three Notes trials entered the test query. One verified entry in Proxa. One readback timed out and one attempt stopped before typing. Empty results and spoken transfer remain unverified.

Build 115 stays at 44%. Six generated paused interruptions that previously reached execution or review now cancel. The full noisy suite cancelled 62 of 62. General exact wake recognition and live microphone acceptance remain open.

Build 116 moves the weighted MVP estimate to 45%. One routing point reflects a generated final reaching the real Chrome launcher, opening a new tab with the verified query and no confirmation. Unlike the earlier typed or guided browser checks this used ordinary Drive speech routing. It does not count as a user microphone task. No extra points for cursor geometry, synthetic button fixtures, voice selection or the number of builds. Same-tab changes, unlabelled controls and end-to-end user trials remain open.

### Installed build 116 | User trial on 20 December 2026

The user confirmed that the Proxa pointer moved left and right and a spoken search worked with Chrome in front. This was the installed Self-drive build with the pointer visible. Count the foreground search as one real desktop task and the two movements as pointer evidence. Keep the estimate at 45% to avoid counting the same search twice. The query and tab count were independently checked only in the earlier generated trial. Continuous listening through extended silence, prompt guidance, clicking a new control, changed tabs and physical Stop latency still need separate trials. No personal transcript or recording is stored here.

### Build 117 | Local control suggestions

45% weighted MVP, 55 points remaining. The real Mac fixture verifies button identity in a disposable native app. Generated voice checks establish question routing separately. A user still needs to ask a goal question in an everyday app and confirm the cue, including speech interruption and a changing target. Hardware Stop latency, same-window changes, protected and unlabelled interfaces, multi-app workflows and the wider release gates remain open. No new task credited.

### Build 118 | Same-window context

45% weighted MVP. Three signed native trials rejected changed selection and accepted fresh evidence. A separate disposable Chrome trial detected different web areas in the same window. These tests establish two parts of the screen loop. They do not verify a spoken command across a live tab change, an approved click, a navigation that reuses an area, or an accessibility field trial. General exact wake recognition remains open. No new end-to-end task credited.

Build 119 keeps the weighted MVP at 45/100. Generated speech reached a real native control through the Drive callbacks, including rejection after a selection change. A cue disappeared early in one repeat. This is partial evidence only. Live speech, background noise, sustained cue reliability, real app actions and external acceptance remain open.

Build 120 remains at 45/100. Native rechecks handle an additional hit test timeout and the diagnostic now separates Stop dispatch from cue grading. Repeat the strengthened foreground trials with a stable test window. The original early cue withdrawal, live speech and exact general wake recognition remain open.

Build 123 adds one point for moving, resizing and zooming a real disposable Mac window, restoring its exact original frame three times and rejecting 100 changes of focus without a stale press. The fixture recorded one intended press. The point reflects native action and undo evidence. A live voice trial across consumer apps is still outstanding.

Build 124 remains at 46/100. The Notes toolbar and isolated Chrome destination passed. Finder restoration was intermittent. Neither general Chrome privacy evidence nor reliable Notes result counts were available. See Build.md for scope.

Build 125 holds 46/100 (a build 125 snapshot, superseded by the Current state section). Three verified Finder restores and one native control wait strengthen existing evidence. Chrome and Notes remain scoped adapter trials. The raw executor has 32 of 52 operation families routed, some limited to one application or DEBUG. This is not a completion score.

As of build 125, still unconnected in this executor were Mission Control, double press, secondary press, hover, drag, content zoom, page zoom, key, select object, move object, resize object, nudge, open URL, read page, find on page, read selection, manual lookup, routine recall, ask and done. A legacy route or a schema test alone cannot satisfy a live gate.

Build 127 remains at 46/100. A live Spotlight lookup now resolves the exact generated file and invalidates it on clear. This improves the search adapter. Reviewed open, reveal and full end-to-end voice verification are still outstanding.

Since build 125 these were connected or built, each automated only: Mission Control, next app and numbered desktops, double click, right click, hover and slider moves by name, move and resize objects for apps whose notes allow it, read page and manual lookup. The count of operation families routed was not re-measured. General drag was refused by design until it was built behind `proxa.pointer.drag` (off by default, automated only).

### Dictation meaning, overrides and routines

No change to the weighted MVP. Automated only (`tests/DictationMeaningTests.swift`, `tests/DictationFormatterTests.swift`, `tests/WritingContextTests.swift`, `tools/AgentLoopCheck.swift`, `tools/MemoryStoreCheck.swift`). A model rewrite is never inserted: the draft always takes Proxa’s own clean text, and a different answer is only offered among the other wordings when it adds no word, drops only fillers and exact false starts, keeps every word, symbol, emoji and quote mark in order, changes no mark after a negation and changes a capital only at a sentence start. Every pair an independent review found accepted (159 with its probes) is now never inserted; 143 are refused outright and 16 that change only punctuation, a sentence-start capital or a false start may be offered; all 12 pairs the review named are refused. Also covered: 366 generated swaps, drops, additions, symbol and negation changes all refused; the clean-up’s own output passing the rule in 1,823 honest cases; intentional repeats kept (“on on”, “in in”, “on um on”, “my my my”, “it it”, “to to be honest”, “for for example”, “of of course”, “V I I”, “The The Beatles”), with only lower-case “the the” and “an an” collapsing bare, and only “the”, “an” and “I” with a filler between, never “to” (“the person I spoke to um to confirm the booking”), “of”, “for”, “with”, “and”, “or” or “but” (“what do you think of um of course not”); two different fillers in a row both removed; interjections kept as words (“uh huh”, “uh oh”, “uh uh”, “ah ha”, “mm hmm”) and a filler kept before a capitalised word mid-sentence or when written with a capital (“Um Kalthoum”), except before a day or a month; spoken overrides only at an edge and set apart by punctuation (“verbatim” or “word for word” first with a comma, colon or full stop, or last after a comma; a format or style phrase first with a comma or colon, or last after a comma), every other use keeping its words, every override and style phrase taken named in the one high-priority line said after the edit, and a style phrase that verbatim did not honour kept as text, on either side of it; “shorter” and “more formal” only offered as a wording, never applied to the draft, with the three meaning losses the review named kept in the draft; saved spellings applied in one step, longest first (“my mac book” to “MacBook”, “nunik” to “Nunik Co”, “jo jo” to “JoJo”, “nunik’s” to “Nunik Co’s”, “jon” to “John” even with “john” to “Jonathan”), a written spelling kept, and a second pass changing nothing in 11,264 generated texts (a wider random run of made-up pairs still found about 1 in 5,000 where a new spelling and the ordinary word beside it make another saved phrase, so each phrase goes through once only); a line on the card when a heard form is also another pair’s spelling, and the check before saving timed under 20 ms in a release build on one Mac with 99 saved pairs; a chosen wording inserted into the same field by “insert it”; a model suggestion kept with its offer when Drive re-arms; every “forget” routine phrase, and exactly “delete my routines” and the like, never reaching the plan loop; “delete”, “remove” or “erase” with a name taking the card only when a saved routine has that name and otherwise going to the plan loop with the window it was spoken over (the smoke check runs the real request with a lookup that answers later and a stand-in microphone: it opens once, before the lookup, Drive stays on, the plan loop starts, Stop ends it during the lookup and after, and a refusal or a permission lost during the lookup says a line and keeps listening; the Forget card answers “Proxa cancel”, a Stop and exactly “Proxa, confirm forget”, and no shorter phrase; a confirmation that overlaps Proxa’s own voice or its echo is refused on the Open, Search, Clear and Forget cards, while Stop and cancel still work); “routines are off” said when the key is off; an old unreplayable routine saying the true reason; the recipe source needing the whole bundled pack entry; ask-first for End Call, Hang Up, Leave Meeting, an Archive action, and a button or menu item whose label starts with Leave, End, Block, Ban, Kick, Decline, Reject or Disconnect followed by at most three words, or with Stop Sharing, Stop Recording, Exit Meeting, Hang Up, Report and Block, Exit Group, Drop Call or Remove from, or at any length with “Leave”, “End” or “Exit” and “the meeting” or “the call”, or “Exit the group”, or with Leave, End or Block and an account, an organisation, a subscription, everyone, a person or a user, and Close, Cancel, Deactivate, Disable, Terminate or Delete with an account or a subscription, Deactivate, Forget Device, Wipe Device, Clear History, Clear Browsing Data, Clear Chat, Clear Everything and Clear All, but not a place named Archive, a tab or row, or a plain use, matched as a whole label only (so Leave Review Meeting and Leave Comment Thread ask), such as EndNote, Endpoint, Weekend Call, Block Quote, End of Document, Kickoff, Leave Request form, Leave a comment, Leave full screen, Block element, End key, Kick drum or End-to-end encryption; Australian spelling keeping names only where written as names (and “Center for Disease Control”), leaving only the quoted, backticked, style sheet or package span alone, never the whole phrase, and respelling a colon in prose (“Hair color: gray”), respelling hyphenated compounds of plain words, saying “nothing to change” when no word changed and “left the code as it is” when only code held a listed word; an undo removing only a correction that edit created, and writing nothing after Forget everything. Not verified on a live Mac: rewrite timing, whether a model suggestion arrives before the person asks for the wordings in Drive, whether VoiceOver reads the whole one-line cue, inserting a chosen wording, the wordings list with a model suggestion, the forget card and spoken confirmation, correction removal after a Drive undo, and element roles reported by real apps for Archive. Contacts are not read for the Australian spelling name check. Listing routines is not refused during screen sharing, because Proxa has no screen sharing fact. See `docs/ManualTests.md`, section Dictation meaning, overrides and routines.
