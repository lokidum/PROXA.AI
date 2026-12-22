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

**Score: 46/100, unchanged.** Reason: the thirteen pieces that landed since build 127 (list below) were checked by `./test.sh`, fixtures and reading code only, and no hands-on gate was run by a person on a real Mac, so no row of the table moved. Update this record when a capability or its acceptance evidence changes. Include the current percentage and remaining estimate in every build report, even when the score stays unchanged. The older per-version notes are kept at the end, under "Score history".

## Current state

22 December 2026. Proxa 0.119.2, build 127 (`apps/macos/Info.plist`), `main` at `b17d4bb`. The installed app was last recorded at 0.112.0 and was not touched. Nothing here is released or installed. **Nothing has been verified on a live Mac** apart from the few items under "The only real-Mac evidence" below: no new microphone session, no Accessibility grant to the new code, no real app driven by it, no Keychain prompt, no signed build, no outside tester. "Automated only" means `./test.sh`, generated audio, synthetic Accessibility fixtures or reading code, and no person has seen it work.

### Branch `launch-fixes` (not merged, not pushed)

Twelve launch blockers from an audit are fixed on the branch `launch-fixes`, cut from `main` at `20f0cf1`: an optimised app build (`-O`), the Contacts entitlement and its release check, the missing Info.plist keys, Stop that no longer waits on a slow app (a 0.25 second system-wide Accessibility timeout, bounded focus and inspector reads, and an order of voice and agent first, menus second, updater last), the updater's `hdiutil` and `spctl` off the main thread with timeouts, chunked body reads, activity history on a debounce with a cap, live captions that stop after five minutes of silence or one hour, a quieter wake listener (timer tolerance, a slow timer while blocked, and an off-by-default pause in Low Power Mode, never for idleness), the next screen guard, and a prompt trim by halving. The detail, with what each item does not prove, is in `docs/Build.md`, "Launch fixes". Everything is automated only and the branch has not been run with a microphone or on a signed build. The hands-on list is `docs/ManualTests.md`, "Launch fixes: what a person must time". What a person must time: Stop with a slow app in front, the first run of an optimised build, an updater Stop during a mount, captions stopping on silence, and the wake listener resuming by itself after a lock, a display sleep and a Low Power Mode pause.

### What landed in the last round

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

### The only real-Mac evidence

Small, scoped and dated, from the score history below and `docs/Build.md`: a voice run of the pointer grid, Stop and a Chrome search (0.21.0); a spoken Chrome search and pointer movement on the installed build 116 (20 December 2026); window move and restore on a disposable Finder window and a Notes toolbar search by a DEBUG harness (builds 124 and 125); a read-only planner trial in Finder and TextEdit (21 December 2026, five of six Finder goals and three of three TextEdit goals gave the expected step, the Finder search goal failed, the Chrome row failed and the Notes row stopped, none re-run). None of this covers the thirteen pieces above.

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

There are 22 keys in `core/ExperimentalFlags.swift`, which is also what Settings shows under "Experimental: off unless you turn it on". **Every one is off by default.** A child key reads off while a parent is off, and turning a parent off turns its children off. "Confirm" means turning it on shows a sheet that names what it lets Proxa do (15 keys); Cancel is the default and Stop always works. "Turn all experimental features off" clears all of them. Evidence for every row is automated only, with a fake transport or fixtures. Nothing has been turned on in a running app by a person apart from the read-only planner trial above.

| Key | Settings name | Default | Needs first | Confirm | What it unlocks |
| --- | --- | --- | --- | --- | --- |
| `proxa.agent.loop` | Agent | Off | None | Yes | The plan loop: Proxa plans a request that no fixed command took and carries it out one checked step at a time, with a review card for risky steps. Parent of Carry on after a switch, Wider actions, Move and resize objects, Ask Claude (cloud), Routines and Act on a finished meeting |
| `proxa.agent.loop.continue` | Carry on after a switch | Off | Agent | Yes | The agent keeps working after it has itself switched to another app or window |
| `proxa.agent.act.wide` | Wider actions | Off | Agent | Yes | More kinds of press, menu paths, shortcuts, typed text, zoom, choosing in a pop-up and opening a link, each behind a click-only card. Also lets the planner use double click, right click, hover and slider moves |
| `proxa.canvas.objects` | Move and resize objects | Off | Agent and Wider actions | Yes | In an app whose notes allow it (Keynote), move a selected object with the arrow keys or change its size through the app's size fields, behind a card. Canva's notes list the arrow keys too, but Canva is a web page, so it is inactive there |
| `proxa.planner.cloud` | Ask Claude (cloud) | Off | Agent | Yes | Asking Claude for the next step over the internet, only after a mouse click on Send for each request, and only with a key of your own. Never during a meeting, in a protected app or in a private window. What is sent is minimal and redacted (cards, accounts, addresses, link paths, keys, emails, phones), shown with a count on the card, and the start of a page is never sent today because Chrome windows are reported as unknown |
| `proxa.numbers.web` | Press web page numbers | Off | None | Yes | "click 14" may press a numbered control on a Chrome page (a card each time). Numbers still show without it |
| `proxa.browser.safari` | Use Proxa in Safari | Off | None | Yes | Safari takes Chrome's routes through Accessibility only. A window counts as ordinary only when both the explicit false flag and the toolbar address field description agree; the Tab Group picker can only say private; which attribute carries each string is unconfirmed |
| `proxa.page.read` | Read pages aloud | Off | None | Yes | "read this page" and "read the article" read the Chrome page in front aloud with captions, and the agent may do the same. Off because Chrome does not say when a window is private |
| `proxa.routines` | Routines | Off | Agent | Yes | Save a finished agent task by name and replay it with the strictest review |
| `proxa.guide.loop` | Guide me through | Off | None | Yes | Proxa points at the next control and you do each step. "Do it for me" hands one step to the executor |
| `proxa.guide.hints` | Hint after a pause | Off | Guide me through | No | One reminder after about three seconds of quiet in a guided lesson |
| `proxa.dictation.rewrite` | Tidy dictated drafts | Off | None | No | A local model tidies the prose of a dictated draft and is ignored if it changes a fact |
| `proxa.dictation.insert` | Insert dictation into the field | Off | None | Yes | "Proxa, insert it" offers the dictated text for the field you spoke into, in Notes, Mail, Messages, Reminders, Calendar or TextEdit, behind a click-only card. Never sends, never presses Return |
| `proxa.dictation.insert.web` | Insert into web text boxes | Off | Insert dictation into the field | Yes | The same in a text box on a web page in Chrome, and in Safari when Use Proxa in Safari is on. Chrome refuses every box (never confirmed not private); Safari needs the false flag and the address field together |
| `proxa.dictation.email` | Email by voice | Off | None | Yes | "Email Sam that Thursday works" opens a filled in email in your default mail app after you click Open on a card. Looks up Contacts only if you allowed that. Never presses Send |
| `proxa.meeting.routing` | Meeting commands | Off | None | No | During a meeting, microphone sentences are checked for help requests and Stop. Nothing is run |
| `proxa.meeting.followup` | Act on a finished meeting | Off | Agent and Meeting commands | Yes | "Draft the follow-up email" or "add those actions to Reminders" hands the reviewed decisions and actions to the agent. The phrase also names Carry on after a switch and Wider actions if they are off |
| `proxa.presence.display` | Show state in words | Off | None | No | The menu bar item and bubble show each state as a word and a shape |
| `proxa.presence.voice` | Sleep and wake by voice | Off | None | No | "Proxa sleep" and "Proxa wake up" |
| `proxa.pointer.dwell` | Dwell to click | Off | None | Yes | Resting a head pointer or eye tracker's pointer on a plain navigation button presses it after a visible countdown. Anything else waits for "Proxa, confirm". Starts resting each launch |
| `proxa.wake.listen` | Always listen for Proxa | Off | None | No | The microphone stays open and its indicator stays on while Proxa waits for its name, on this Mac only, with no audio kept |
| `proxa.memory.learn` | Learn my corrections | Off | None | No | Remembers the wrong and right spelling of a corrected word for that app in the encrypted file |

Older fixed flows. These are not experimental. Each is **On** until the person turns it off, so the default build is the one it always was, and "Turn all experimental features off" leaves them alone. Settings, App knowledge, has them.

| Key | Settings name | Default | When off |
| --- | --- | --- | --- |
| `proxa.legacy.editor` | Editor playback uses the built in editor code | On | With Agent and Wider actions on, Premiere Pro, CapCut, Final Cut Pro and iMovie playback phrases (play, pause, next and previous frame, and for Premiere Pro the timeline moves) run the recipe from the app notes with a card on each step. With either off, or no recipe, the old code still runs |
| `proxa.legacy.lessons` | Practice lessons use the built in lesson tables | On | Lesson steps and pointing come from the lesson data in the app notes, and a lesson the notes lack still uses the built in table |
| `proxa.legacy.canva` | Canva phrases use the built in Canva code | On | With it off, Agent, Wider actions and Move and resize objects on, Chrome in front on a Canva page that shows no private signal, "customise this template", "show Canva text", "add a heading" and "add a text box" run the recipe from the app notes, one press at a time with a card on each, and "run recipe download this canva design" reaches the download recipe. Adding words, text changes and downloads with a file type stay on the built in code. With it on (the default) nothing changes. Never run on a live Canva page (see C) |

Other settings that are not keys: `proxa.planner.cloud.never` (Never use the cloud, off), `proxa.history.enabled` (Keep seven days of activity, **on**), `proxa.updates.auto` (on), `proxa.updates.beta` (off), `proxa.diagnostics.enabled` (off) and Open at login (off).

### C. Known limits

Stated plainly. Each is true of the code at `b17d4bb`.

- **Nothing is verified on a live Mac.** Not the microphone or speech, not an Accessibility grant to the new code, not a real app driven by any of the thirteen pieces, not the Keychain, not a signed build, not VoiceOver, Switch Control, a physical switch, a head pointer or an eye tracker, not a real call, not an outside tester.
- **General dragging is refused.** Proxa only moves a slider along its own track, by setting its value through Accessibility. Files, tabs, rows, buttons and drop targets are refused: "I only move sliders along their own track. I never drag anything else."
- **Canva object moves are inactive.** The web snapshot holds no selectable canvas objects, and the pointer rules refuse web content.
- **Canva recipes run only with the built in Canva code off, and have never run on a live page.** The press path (`core/PackWeb.swift`, `AgentWide.press(packWeb:)`, the executor's recipe branch) is tested as data and decisions only. It reuses the web control path that presses by number, which has not been run live either. A Canva page that is only partly read refuses. The private window check is a set of refusals, because Chrome publishes no flag.
- **Canva text change, adding words and downloads with a file type stay on the old code** (`CanvaRoute.table`), because they read the page (an inventory diff, readback of typed words, an undo receipt, the download state machine) or choose from a list, which a recipe step cannot do. A small read-only "expect a value" step is proposed in `docs/Packs.md` and is not built.
- **Final Cut Pro and iMovie** have recipes for play, pause, next frame and previous frame, and a split clip recipe by name. The split clip menu paths (Trim, Blade for Final Cut Pro, Modify, Split Clip for iMovie) are from memory and unverified: a wrong path only makes the recipe refuse. The card says the cut changes the project and that Command Z undoes it. The CapCut and Final Cut Pro play/pause toggle and Premiere's "Step Forward 1 Frame" alternates cannot be expressed as data, because labels with digits or a slash are masked on screen and could never be matched.
- **`download-design` will probably refuse at its second step on a real Canva page.** Canva's Share panel is likely a dialog, and the page reader returns no snapshot when it meets any dialog, so the recipe stops there. That is safe (nothing further is pressed) and unverified. Share would already have been pressed by then, with its card.
- **Two small default differences from the build before this work.** A user pack file that carries a `scan` section is now accepted with that field stripped (before, the field was an unknown field and the file was refused whole). Anyone who had already turned the editor switch off now also gets recipe routes for Final Cut Pro and iMovie, which have packs now.
- **Web presses now trust `canva.com` and `www.canva.com` only**, never another subdomain, and every web press from a pack carries the warning line.
- **Switch scanning reads pack notes only in the scan order and the words said at each stop** (`core/PackScan.swift`). The bundled editor and Canva packs have such notes. A skipped name goes to the end of the scan and is never removed, and a way out (stop, cancel, close, exit, undo, back, quit) cannot be skipped. `SwitchScan(numbers:pack:)` is not yet called by the app, and I did not wire it, because nothing starts a numbered scan today. It is tested as data only.
- **Mission Control "app windows" and "show desktop" are refused**, because the launcher documents no argument for them. "Close mission control" says to press Escape, because Proxa has no read-only signal for the view. Desktop numbers are counted from the Spaces preferences, which is not a documented interface and may change in a macOS update.

- **General dragging is off by default.** With Drag and drop (`proxa.pointer.drag`) off, Proxa only moves a slider along its own track, by setting its value through Accessibility, and refuses every other drag: "I only move sliders along their own track. I never drag anything else." With it on (it needs Agent and Wider actions), a row may be dragged by a real pointer drag in an app on this Mac, never on a web page, and every drag is a review card: there is no plain path in this release, and no undo. A button, tab, link or anything seen only by vision is never picked up. No real drag has been posted on a live Mac: the Escape cancel, the release point checks, the hit test through a drag image and the verification are untested against real apps. A crash mid drag leaves the button down until the person clicks.
- **Canva recipes and Canva object moves are inactive.** The agent pointer works on native controls only (`AgentPointerMac.resolve` refuses web content). The Canva notes and recipes exist and are tested as data, but nothing routes them, and `proxa.legacy.canva` changes nothing. Canva downloads and text changes stay on the built in code.
- **Canva heading, text change and download phrases stay on the old code**, because they depend on checks a pack cannot hold (page address, an inventory diff, readback of typed words, an undo receipt, the download state machine).
- **Final Cut Pro and iMovie transport phrases still use the old code.** Only Premiere Pro and CapCut playback have recipes. The CapCut play/pause toggle and Premiere's "Step Forward 1 Frame" alternates cannot be expressed as data.
- **Switch scanning is not wired to packs.** `SwitchScan` does not read app notes.
- **Mission Control "app windows" and "show desktop" use the person's own shortcut**, because the launcher documents no argument for them. A shortcut that is off, unreadable, or uses Command or a plain key is refused with a reason and the Keyboard settings button. App Windows cannot be seen, so it is never told as done. Show Desktop is confirmed only by windows moving aside, read from the window list. "Close mission control" says to press Escape, because Proxa has no read-only signal for the view. Desktop numbers are counted from the Spaces preferences, which is not a documented interface and may change in a macOS update.
- **Safari and the web text box insert are expected to refuse every window** until a browser is shown to publish `AXPrivateBrowsing` or `AXIncognito` as false on a real Mac. Apple's public headers name none, and Chrome build 126 published none. With both keys off nothing changed.
- **Chrome private windows are not reliably detectable.** Chrome publishes no flag, so Proxa refuses a window whose title or toolbar looks private and misses one that does not. That is why reading a page aloud is behind its own switch with its own warning.
- **Chrome wheel scroll has no private-window check.** Pre-existing, and the Safari wheel scroll does have one. Scroll to the top or bottom in Chrome is the same kind of wheel run.
- **`DictationFormatter.read` has a pre-existing privacy gap** (`docs/Security.md` section 5 item 8). It treats a missing private flag as not private, so in a private window that publishes none it reads the field label, host and nearby button names to choose a writing format. Nothing is written by that read, and the web insert judges privacy again. Not changed in this round.
- **Web maps are not detected by the scroll to the top or bottom run.** Chrome gives an embedded map no role, so the run ends when the view stops moving or after about three events with no change, and a map that pans instead of scrolling can move a little.

- **Mission Control "app windows" and "show desktop" are refused**, because the launcher documents no argument for them. "Close mission control" says to press Escape, because Proxa has no read-only signal for the view. Desktop numbers are counted from the Spaces preferences, which is not a documented interface and may change in a macOS update.
- **Private windows: a layered rule, partly built on assumptions** (`core/PrivateWindow.swift`, `core/SafariPrivateStrings.swift`). Any private signal refuses. "Not private" needs BOTH sources that may confirm: an explicit `AXPrivateBrowsing` or `AXIncognito` false flag, and Safari's address field showing the exact bundled ordinary description for the Mac's language, on an `AXTextField` with Safari's address identifier, inside the toolbar and not under a tab bar, bookmarks bar, list or extension area. It also needs a complete read of everything outside the page and a browser whose table allows confirmation (only Safari). The window title, the window identifier, private words or identifiers on any control (including controls inside the page) and the Tab Group picker can only ever say private: the picker's label can be copied by a tab title, a bookmark or an extension button, and a private window in a named group shows an ordinary label, so it never confirms. Page text never confirms.
- **Which callers proceed on unknown, and why.** Unknown is not proof of an ordinary window. Every Safari reader, every insert (Chrome and Safari web text boxes), the Chrome scroll position reads, dictation shaping in any browser and the agent's pointer stamps refuse on unknown. These proceed on unknown, only after a complete read with no private signal, because Chrome, Brave and Edge can never be confirmed and the feature is behind its own switch or an explicit spoken request: reading a page aloud (`PageReader.pageArea`, behind `proxa.page.read`, whose confirmation says Chrome does not say when a window is private), the Chrome web reader for agent, numbers and Guide (`SnapshotWeb.scope`, `apps/macos/SnapshotWeb.swift`, which has always refused only on private signals), and the readers on the shared gate `BrowserManual.mayRead` (`PrivateWindow.mayRead`): "Use this guide" (`LearningCoach.openPage`, Chrome, and Safari only with `proxa.browser.safari` on and a confirmed window), Canva template and result search, Canva find and press, Chrome field binding, agent search, prompt field location, result and guide focus, pointer evidence, spoken toolbar matches, agent window choice, the native snapshot reader, gaze reads and the Chrome trial tool. Chrome cannot be confirmed; Proxa refuses when it sees any private signal and otherwise proceeds only for these listed features, and only when Chrome's or Brave's own generated strings cover every locale the running copy ships and its version (below). The learning screen's button scan (`LearningScreen.inspect`) now goes through the same gate before it reads any button or tab label, and `PageReader` and `SnapshotWeb` use the same helper with the owner's real bundle instead of a hard-coded Chrome bundle. Edge has no generated strings, so every Edge read refuses. Firefox, Arc, Tor Browser, Mullvad, LibreWolf, Opera, Vivaldi, Orion, DuckDuckGo, Zen, Safari web apps and the AI and other browsers ChatGPT Atlas (`com.openai.atlas`), Perplexity Comet (`ai.perplexity.comet`), Waterfox (`net.waterfox.`), Yandex (`ru.yandex.`), Naver Whale (`com.naver.whale`), SigmaOS (`com.sigmaos.`), Sidekick (`com.pushplaylabs.sidekick`), Helium (`net.imput.helium`) and Floorp (`app.floorp.`) are matched by bundle prefix and are never read by these features; the native snapshot reader refuses every app in that table. An app outside that table is a browser by definition (`PrivateWindow.browserKind`, `PrivateWindow.urlHandler`) when its own Info.plist on disk offers `http` or `https` in a `CFBundleURLTypes` entry whose `LSHandlerRank` is absent, Default or Owner (not None or Alternate), and either offers both schemes or declares an HTML document type (`public.html`, or the html or htm extension): it is an unknown browser and never read. The Info.plist is read from the outermost app around the process (a helper inside `.../Foo.app/Contents/...` is judged by Foo.app), with no network and no private API, and cached by path and the file's modification date, so an in-place update is read again; an unreadable file is never cached. A tiny not-a-browser list backs this up: VLC (`org.videolan.vlc`), which offers http and https for streams, is an ordinary app. ChatGPT (`com.openai.codex`) offers `codex`, `http` and `https` at the default rank, so it is an unknown browser and refused: a deliberate over-refusal until a person checks it never shows web pages. An app whose Info.plist cannot be read is searched for an `AXWebArea` by role alone, and is an unknown browser if it shows one or the search cannot finish (400 nodes; lists, tables and outlines are not opened). Every other app is judged exactly as before this change, by its window's own private flags only (no title or label of a native window is read), so Slack, Visual Studio Code, Discord, Notion, the Claude desktop app and other Electron apps, which declare only their own schemes, are read normally. A web area alone does not make an app a browser.
- **Which assumptions would fail open.** The Safari strings were extracted from Safari.framework's `Localizable.strings` in 44 language folders by `tools/safari-private-strings.sh`, without opening Safari. Which Accessibility attribute shows each string is unconfirmed. Almost every wrong guess makes Proxa refuse more. These would make it refuse less: (1) Safari publishing `AXPrivateBrowsing` or `AXIncognito` as false in a Private Browsing window while its address field there still shows the ordinary "smart search field" description: both confirming sources would then wrongly agree. (2) Chrome or Brave showing none of its own private or guest strings anywhere outside the page in an Incognito, Private or Guest window (for example an avatar button with no label, or the strings in an attribute Proxa does not read): the features listed above would read it. Outside English this is not a guess: the browsers' own strings differ by language (Chrome 159 says "Anonymní režim" in Czech, "$1 (anonym)" in German and "Gość" for Guest in Polish), which is why `tools/chromium-private-strings.sh` generates `core/ChromiumPrivateStrings.swift` from the installed copies' `locale.pak` files: Chrome 159.0.8154.112, 55 locales, and Brave 157.1.99.56, 68 locales, each with the avatar label and its badge, every branch of the plural toolbar labels with a window count ("Incognito (#)", "Gäste (#)", "# open Incognito windows", found by their English ICU message, never by ID), the window title template and the standalone "(Incognito)" or "(Private)" marker, Guest and its title template, and the private new tab headline (Chrome also its Guest headline, Brave its "Private Window" label). The browsers' own no-break spaces are kept, and every comparison folds runs of white space (U+00A0, U+202F, U+2009 included) to one space on both sides, as Safari's table matching now does too. A label of two words or six characters also matches with an Accessibility suffix after a separator ("Anonymní režim, tlačítko"); a short word ("Gość", "Host") matches only alone or with a count, and a space alone is never a separator. Resource IDs are found by matching the English strings, never hard-coded; where a locale lacks an ID the browser shows English, and the table keeps English for it (15 such cells for Chrome, 11 for Brave, listed in the file's header). Every locale's strings are matched in every window, whatever the Mac's language. Proxa proceeds on unknown in Chrome or Brave only when every locale folder the running copy ships (`*.lproj` holding a `locale.pak` in its framework resources, read from the bundle on disk and cached with its version; gender packs count as their base locale) is in the table, and the table was made from a browser no more than two majors older than the running copy; if the set or the version cannot be read, it refuses. The Mac's own language plays no part (it added no safety, since matching uses every locale, and it wrongly refused Irish and Welsh Macs): whatever language the browser falls back to, its strings are in the table. Edge refuses in every language. (3) An unlisted browser whose bundle matches no prefix and whose Info.plist does not pass the rule above (for example it offers only http, at no rank, and declares no HTML document type), or an app wrongly added to the not-a-browser list; or one whose Info.plist cannot be read and whose web area sits only inside a list, table or outline, which the search does not open. The language is taken from the Mac's preferred languages; a language set for Safari alone is not read, so such a window is refused. Until a person runs "Private window signals" in `docs/ManualTests.md`, treat Safari confirmation as unproven.
- **Plainly: Safari will refuse everywhere if it publishes no flag, which is the likely case, and Chrome and Brave page reads may be unavailable to many users.** Apple's public Accessibility headers name no private browsing attribute, and "not private" needs the flag and the address field together, so if Safari publishes no `AXPrivateBrowsing` or `AXIncognito` flag, every Safari window is unknown and every Safari feature refuses: the readers behind Use Proxa in Safari, Safari web insert, "Use this guide" in Safari and shaped dictation in Safari. Chrome and Brave reads refuse on any copy that ships a locale the table lacks or whose locale set cannot be read, on any browser more than two majors newer than the table, and whenever a private string sits in an attribute Proxa does not read. None of this has been checked on a real Mac. Until "Private window signals" in `docs/ManualTests.md` is run, treat Safari features as unavailable and Chrome page reads as available only on covered copies and versions. Three Chromium assumptions are unverified and listed in `docs/ManualTests.md`: that the window title carries the title template, how label suffixes really look, and the English fallbacks (15 Chrome cells, among them the new tab headline in 13 locales, and 11 Brave).
- **The Chromium tables must be regenerated with each browser release.** `tools/release-check.sh` regenerates them from the browsers installed on the release Mac and reports NOT READY when they differ or cannot be checked; run `tools/chromium-private-strings.sh > core/ChromiumPrivateStrings.swift`, review the diff and run `./test.sh`. The script stops loudly if an English string is not found, a template has no single `$1`, or a framework version does not match its Info.plist. Edge needs an entry added once its strings can be read from a real copy.
- **Chrome, Brave and Edge are never confirmed not private.** Chrome publishes no private flag (build 126) and has no address field source, so it can never have both sources. Chrome web text box insert therefore refuses every box, and Chrome "scroll to the top or bottom" scrolls blind.
- **Chrome "scroll to the top or bottom" in a window not confirmed ordinary scrolls blind.** Privacy is judged once before the run. That judgement reads the window's own flags, title and identifier, and the titles, descriptions and identifiers of up to 400 controls (the browser's own controls in full, and page controls within a budget) to look for private words. Those labels are used for that one decision only: never kept, logged, spoken or sent. Only a confirmed window then has its page read for a position; otherwise six wheel events are sent with no further page text, title or address read, and Proxa says "I scrolled a few times without reading this window, because I can’t confirm it is not private. I can’t confirm that is the top." Since Chrome is never confirmed today, this is every Chrome run. The single "scroll down" wheel step in Chrome still reads nothing and has no private check (pre-existing).
- **Web maps are checked before every wheel event of the scroll to the top or bottom run** (`core/WebMap.swift`), blind or not, and refused with "This looks like a map. A wheel here would move the map, not the page, so I did not scroll." In every window: map roles and the root class names of Leaflet, Mapbox, MapLibre, Google Maps, OpenLayers, Apple MapKit JS (`mk-map-view`) and the ArcGIS Maps SDK (`esri-view`) from `AXDOMClassList` (page-authored, so used only to refuse). An application subrole together with a canvas covering at least a quarter of the web area is a canvas-dominant page, a web map drawn on a canvas but also Google Sheets, Figma or Canva, where a wheel pans the canvas anyway: it is refused with its own sentence, "This page is a canvas, so I will not scroll it to the end.", which no longer calls it a map. Sheets, Figma and Canva are hands-on checks in `docs/ManualTests.md`. An application subrole alone (a rich editor) and a canvas alone (a hero animation, a document page, a chart) are not maps. Map words in role descriptions and labels, and the known map hosts, are used only in a window confirmed not private, which for Chrome is never today. A map with none of these is not seen; the blind run then stops after six events. That Chrome publishes `AXDOMClassList`, `AXDOMTag` "canvas" and an application subrole for maps is an assumption.
- **Dictation shaping in a browser needs a confirmed window.** `DictationFormatter.read` returns no context, so dictation is literal (never rewritten, nothing read or sent to any model), for any browser window not confirmed not private, for any window with a private signal and whenever the window cannot be read or the read times out. A browser is any listed bundle or bundle prefix (Chrome for Testing, Edge Canary, Opera GX, Tor Browser, Mullvad, LibreWolf, Safari web apps and the rest), and any app whose focused field sits inside a web area, except Mail, Notes, Messages, TextEdit, Calendar and Reminders (`PrivateWindow.webViewApps`, used by dictation only and unchanged from main). In Chrome that is every window today, so Chrome dictation is not shaped by site.
- **Desktop judges a window with the bundle of the process that owns it**, never merely the front app's.
- **A Chrome page has no scroll bar**, so "At the top." is never said there. The best answer is "I scrolled until the view stopped moving, so that should be the top."
- **Read aloud controls work only between parts.** While Proxa speaks, the wake gate hears only Stop, so "skip ahead", "go back a paragraph" and "pause reading" may not be heard mid sentence.
- **The first run is not hands-free from a clean start.** The microphone, speech, Accessibility and Screen Recording are still granted by a person in macOS windows (or with macOS Voice Control or Switch Control). No live microphone has been used with the name practice, no real Stop time has been measured with the Stop practice, and no new Mac user has done it. "Choose a different wake name" is not built, because Proxa has one wake name.
- **Per-person speaker separation inside Others is not built.** You and Others exist, with an echo rule tested only on fake timestamps, never a real call. Without headphones a caller can reach the microphone channel.
- **The spoken confirmation for Open and Search ("Proxa confirm open") works from any audio.** An owner decision is open (`docs/Security.md` section 5 items 3 and 4).
- **Recipes and objects in Keynote are unproven.** Keynote's selected shapes may not appear as rows in its Accessibility tree, and its size field labels, zoom menu paths and the fields' behaviour on a set value are unverified.
- **Planner steps on file rows are unreachable by design.** A row's name is never read into the snapshot, so a file row can be reached only by the spoken, person-named forms.
- **Email by voice** never presses Send, and "reply saying" is understood but declined.
- **Every agent task has never run live**, including composing an email end to end.
- **The optimised build has been smoke launched, not used.** `-O` can change timing and expose undefined behaviour that an unoptimised build hides. The test suite builds unoptimised, so it does not cover it.
- **The 0.25 second Accessibility default** is new and untimed. Calls with no per-element timeout of their own (listed in `docs/Build.md`) can now return a timeout from a slow app where they used to wait.
- **The updater's attach, detach and assess timeouts** (120, 30 and 60 seconds) are guesses, not measurements. A timeout is "unknown" and never a refusal that deletes anything at launch. An update copy in progress cannot be interrupted, only discarded afterwards.
- **The inspector walk has 400 milliseconds** (Keynote and Pages need timing on a real Mac). It refuses when it runs out.
- **A force quit can lose about the last second of activity history.** A normal quit loses none.
- **Always listen is never paused for idleness.** It pauses for a lock, display or system sleep and a live meeting, and for Low Power Mode only when the person turns on "Pause Always listen in Low Power Mode" (off by default), with a notice shown and spoken. Resuming after each is automatic and immediate, and needs no input.
- **Live captions end after five quiet minutes or one hour.** A long film with long silences ends early by design.

### D. Owner only

None of this can be done from the repository, and none of it has been done. The ordered list with commands is in `docs/ManualTests.md`, "Before a public release, only you can do these".

1. Decide which switches ship on. Today all 22 are off, and every one is automated only.
2. Fix the final bundle identifier. It is `co.nunik.proxa.local` today. Changing it later resets every user's permissions, memory folder and Keychain item.
3. Join the Apple Developer Program and create a Developer ID Application certificate.
4. Store notarytool credentials once with `xcrun notarytool store-credentials`, under your own profile name. They never go in the repository.
5. Make the release build (`PROXA_SIGN_IDENTITY`, `PROXA_NOTARY_PROFILE`, `PROXA_DMG`, `docs/Build.md`) and confirm `tools/release-check.sh` says READY.
6. Test on a clean second Mac, on macOS 14 (the stated minimum) and the current macOS. No run on macOS 14 has been recorded.
7. Publish the privacy, terms, accessibility and support pages (`docs/Privacy.md`, `docs/Terms.md`, `docs/AccessibilityStatement.md`, `docs/Support.md`) after a lawyer has reviewed them, with a support contact. Each still says the contact is to be added by the owner.
8. Recruit three outside testers, one using assistive technology.
9. Generate the update key once with `tools/update-key.sh generate <absolute path>`, keep it offline with one backup, build with `PROXA_UPDATE_PUBLIC_KEY` set to the public key it prints, and sign each release manifest with `tools/update-sign.sh`. Publish the first release and run the "Updates" block.
10. Settle the open decisions: confirmation for Open and Search, the cloud card and Send, the wake name, the two open code fixes (`DictationFormatter.read` and the planner's missing cloud-name check), and budgets for a penetration test, a lawyer review and a trademark search.
11. Consider moving the repository out of the synced vault folder.

## Automated totals

`./test.sh` exited 0 on the tree at `b17d4bb` on 22 December 2026, run once for this edit, with no file in the repository changed by it. Its summary lines, quoted exactly:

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

The earlier totals recorded here (18577 and 52464 checks at older commits) are superseded by these.

These are simulations of the pure logic and fixtures. None of them is a live pass.

## Phase G release gates

The score does not move until the hands-on gates pass on a real Mac, and the installed app stays at 0.112.0. "Done" means a check ran and passed. "Automated only" means a simulation or static check passed, with no live evidence. "Needs a person" points to `docs/ManualTests.md`, section Release or the named section. CI status on the pushed revision `b17d4bb` was not read for this edit. Earlier commits: injection check and stop matrix `1c085ad`, log hygiene `3334850`, SBOM `5d0556f`, threat model `720af49`.

### Function

- [ ] 25 real desktop tasks, each repeated three times. Needs a person (Release, Task soak).
- [ ] Plan loop against a live model on real apps. Needs a person. A 23 goal fixture run scored 22 of 23 on one Mac with `qwen3:8b` and is not in `test.sh` (`tools/PlannerLive.swift`). The read-only trial table in "Planner on real screens" has two failures and one undiagnosed row.
- [x] Plan loop logic over scripted goals, repair, budgets and failure paths. Done, `tools/AgentLoopCheck.swift`, in `test.sh` (counts under Automated totals).
- [ ] Dictation in the seven destination apps. Needs a person (Dictation by app).
- [ ] The thirteen pieces of the last round, one hands-on block each. Needs a person (the table under "What landed in the last round").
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
- [ ] Decide the open security findings: the cloud-tag check in the planner and click-only Open and Search confirmation (`docs/Security.md` section 5). Needs a decision. The `DictationFormatter.read` private window gap is fixed in code (layered rule, literal dictation otherwise); its hands-on check is "Private window signals" in `docs/ManualTests.md`.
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

- [x] `./test.sh` passes. Done, run on the tree at `b17d4bb` on 22 December 2026 (see Automated totals).
- [x] Signed build verifies and starts. Done earlier, `./build.sh` to a fresh path, `codesign --verify --strict`, `Proxa --smoke`. Ad hoc signature only. Not repeated for this edit.
- [x] Dependency and model record generated from the tree. Done, `docs/SBOM.md`. Regenerate with `tools/sbom.sh > docs/SBOM.md`; `tools/sbom.sh --check` detects drift and is the last line of `test.sh`.
- [x] Every build names the macOS 14.0 floor. `build.sh` passes `-target` on every build, and `vtool -show-build` on a default build reads `minos 14.0`. Not yet started on a Mac running macOS 14.
- [ ] CI green on the exact revision. Not read for this edit.
- [ ] Reproducible build and a pinned CI action. Open (`docs/Security.md` section 4.5).
- [ ] Update `docs/Build.md` and the build number for the last round. Not done here: the build is still 0.119.2 (build 127).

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
