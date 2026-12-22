# App knowledge packs

What Proxa knows about an app (its menu paths, shortcuts, hints, canvas settings, recipes and fixed lessons) is data in small JSON files, one per app. A new app should need a file, not code. Everything below is checked in Swift when the file is read (`core/PackFile.swift`, `core/PackTypes.swift`, `core/PackRegistry.swift`), and nothing in a file can change how risky a step is: that is decided in Swift, at run time, by the same code as before.

## Where the files are

| Folder | What | Read |
| --- | --- | --- |
| `packs/apps/*.json` in the repository, `Contents/Resources/packs/apps/` in the app | The bundled packs. `build.sh` copies them. | At launch, and on a reload. |
| `~/Library/Application Support/co.nunik.proxa.local/packs-user/*.json` | Your own packs. | At launch, on "Proxa, reload packs", and on the Reload button in Settings, "App knowledge". |
| `packs-user/templates/` | Where "Export template" writes a copy of a bundled pack. Never read as a pack. Move a file up one folder to use it. | Never. |

The file name is the pack's id (`canva.json` is `canva`). It must be a plain lowercase name: letters, digits and single hyphens, ending in `.json`. A file may state `"id"`, but it must match.

If a bundled file is missing or fails the checks, the compiled-in table in `core/AppPackBuiltIn.swift` is used for that app only, and Settings lists the app as "Built in (the bundled file was not usable)". If the whole folder is missing the whole compiled-in table is used. A test (`tests/DataPackTests.swift`) proves the loaded JSON for the nine original packs equals the old Swift values.

## The schema (version 1)

Unknown fields are refused, at every level. A file is at most 64 KB.

```json
{
  "version": 1,
  "name": "Keynote",
  "bundles": ["com.apple.iWork.Keynote"],
  "hosts": [],
  "menus": { "zoom in": ["View", "Zoom In"] },
  "shortcuts": { "undo": "cmd+z" },
  "hints": ["Select an object before moving or resizing it"],
  "canvas": {
    "arrowNudge": true,
    "nudgeStep": 1,
    "moveStep": 10,
    "inspector": { "x": "X", "y": "Y", "width": "Width", "height": "Height" }
  },
  "traps": ["Arrow keys inside a text box move the text cursor, not the object"],
  "typedRecipes": [
    {
      "id": "next-frame",
      "goal": "next frame in premiere",
      "aliases": [],
      "steps": [ { "op": "press", "role": "button", "label": "Next Frame" } ]
    }
  ],
  "lessons": []
}
```

| Field | Meaning | Limits |
| --- | --- | --- |
| `version` | Always 1. | Required. |
| `name` | Shown to the person and the planner. | Plain text, not an instruction. |
| `bundles`, `hosts` | The app's bundle ids and the web hosts it covers (a subdomain counts). | At most 20 each. A protected app (System Settings, Keychain Access and the other apps the agent already refuses) is refused. |
| `menus` | Intent name to a menu path of 2 to 6 titles. | At most 100. Titles must not be risky wording or name a security area. |
| `shortcuts` | Intent name to a shortcut such as `cmd+z`. | At most 100. Only shortcuts Swift's allow-list accepts (never quit, close, delete, force quit and so on). |
| `hints`, `traps` | Plain lines the planner is shown as labelled data. | 40 hints, 20 traps. A line that looks like an instruction, an approval or a prompt section refuses the whole file. |
| `canvas` | `arrowNudge` lets the arrow keys move a selected object. `inspector` names the app's own position and size fields. | Bundled packs only. Steps 1 to 10 (nudge) and 1 to 200 (move). Swift still checks the object is selected and the focus is on the canvas, never a text box. |
| `scan` | How a switch scan walks the app's numbered controls: `groups` (a name and 1 to 10 control names each, in the order to scan them) and `skip` (control names a scan visits last, never removes). | Bundled packs only. At most 6 groups and 20 skipped names. A control is in one group. Names are plain, with no digits or slashes, and a group's controls are not risky wording. A skipped name may be risky, because skipping presses nothing. |
| `typedRecipes` | A named list of typed steps, 1 to 12 of them. | At most 40 per pack, unique ids. |
| `lessons` | Fixed practice lessons: `guide`, `section`, up to six `steps`, and `targets` (step number to the control names that step may point at). | Which lesson fits a question is still decided in Swift. |
| `recipes` | The older plain-text recipes (a goal, a few step lines). | Kept as they were. |

### Recipe steps

A step is one of these and nothing else. There is no field for risk, review, safety or a command.

| `op` | Fields | Notes |
| --- | --- | --- |
| `press`, `doublePress` | `role` (button, menuButton, checkbox, radio, tab or popup), `label`, optional `alternates` (up to 3) | Found by role and exact label (any case). Exactly one enabled native control must match, or the run stops. |
| `press` with `dialog: true` | as `press` | Bundled packs that name a trusted site only (see "Dialog steps" below). The step's control is looked for inside the one dialog open on the page, and nowhere else. A person's file with a `dialog` field anywhere is refused whole. |
| `menu` | `path` | The same path rules as `menus`. |
| `key` | `keys` | An allowed shortcut. |
| `type` | `role` `field`, `label`, `slot` | `slot` is `text`, `from` or `to`: words the person said. A pack never holds text to type. |
| `wait` | `label`, `seconds` 1 to 10 | |
| `openURL` | `url` | https only, on a host that the pack names and that is on Swift's list (canva.com, docs.google.com, support.apple.com). |

Labels are plain, at most 96 bytes, with no digits, slashes or addresses (the same masking the screen reader applies, so a label that could never be seen is refused rather than silently never matching). A label that reads as risky is refused, with one closed exception: a bundled pack that names a trusted site (canva.com) may name the exact labels `Share` and `Download` (`PackWeb.vettedLabels`). The match is the whole label and nothing else: no extra word, punctuation or look-alike letter. A person's own file gains nothing from this, whatever site it names.

## How a recipe runs

1. The person says an old phrase (for example "Proxa, next frame" in Premiere Pro) with the legacy key for that flow turned off, the Agent on and Wider actions on. Or they say "Proxa, run recipe <exact goal>".
2. Each step is bound to one control on a fresh snapshot. If zero or two controls match, the run stops and says so.
3. The step goes through the same executor as every planned step, as a never-grounded step: it always gets a review card, marked "From the app's notes" only when the whole pack entry that supplied it (id, bundles, hosts and every recipe) is exactly the bundled one that ships with Proxa, and "From your notes file" when it came from or was changed by your own or a downloaded file, even one that reuses a bundled id, and it is verified like any other. Stop works at every point and ends the run.
4. The first step that is not found, not allowed or not verified ends the run.

For the editors (Premiere Pro, CapCut, Final Cut Pro and iMovie) the editor install and signature checks the old code made also run first (`EditorControls.installIsGenuine`). Premiere Pro and CapCut cover nine playback phrases. Final Cut Pro and iMovie have recipes for play, pause, next frame and previous frame (the toggle and the timeline moves stay on the old code), and a "split clip" recipe that is a menu step (Trim, Blade in Final Cut Pro, Modify, Split Clip in iMovie) reached only by "Proxa, run recipe split clip in final cut pro". Those two menu paths are written from memory and have not been checked against the live apps (Final Cut Pro's cut is thought to be Trim, Blade, and an earlier draft said Clip, Split Clip). A menu step takes one path, with no alternatives, so it is a single guess. A path that does not exist on the live menu is never used, so a wrong entry makes the recipe refuse and nothing else. The card for a cut says it changes the project and that Command Z undoes it (the executor keeps no undo of its own for a menu step).

## Web pages: Canva in Chrome

A recipe step may press a control inside a web page only for a bundled pack that names a trusted site. Today that is Canva. `core/PackWeb.swift` decides, as a value, and every rule must pass:

1. Chrome, a web page element, and a page host that a bundled pack names and that is on Swift's own list (`PackWeb.trustedHosts`, exactly `canva.com` and `www.canva.com`). It is an exact match, not a suffix match, because a subdomain such as `user.canva.com` can serve a person's own content. The host must also be plain ASCII with real parts, so `canva.com.evil.example`, `evilcanva.com`, `.canva.com`, `..canva.com`, `-.canva.com`, `xn--` forms and look-alike letters never match. A person's file is never consulted and cannot add a site.
2. Move and resize objects (`proxa.canvas.objects`) is on, which needs the Agent and Wider actions, and the built in Canva code (`proxa.legacy.canva`) is off. With the legacy key on (the default) nothing here runs and the old code handles every phrase exactly as before.
3. The window is an ordinary one. Chrome publishes no flag for a private window, so Proxa refuses when any private signal shows (the two Accessibility flags, the window title, the toolbar buttons) and when the window could not be fully read. This is "unknown means refuse": it is not proof that a window is ordinary.
4. The control is enabled, is a button, checkbox, radio, tab or pop-up, has a plain name, and is not sensitive (a payment or password word).
5. Every step has a review card, marked "From the app's notes", with the control's live name and the page's host ("on www.canva.com"), both read by Swift and never taken from the pack. Every web step carries the warning line, and a download or export also says it saves a file to your Mac. A person's file may not name any consequential word for a control (download, share, publish, delete, buy, pay, send, upload, export, invite, subscribe, upgrade, trial, pro, public, leave, copy link and the rest of `PackWeb.consequentialWords`), so only the notes that ship with Proxa can.

The same rules are read again on a fresh page after the card and just before the press, and the page, the control, the privacy of the window and both switches must all still hold. Stop ends the run at any point. A web step binds only a plain press: never a field, a double press or typing. The recipe stops if a page is only partly read, if two controls share the name, or if a step is not found.

### Dialog steps

Canva's Share panel is probably an ARIA dialog, and the web page reader refuses a whole page when it meets any dialog, iframe, frame, object or embed node. So a step after Share could never be found. A bundled step may now say `"dialog": true`, and only that step reads a dialog (`core/PackWebDialog.swift`, `SnapshotWeb.collect(... dialogs: true)`). Every one of these must hold, or the step stops with nothing pressed:

1. The step is a `press`, the value is `true`, and the pack is the bundled pack that `PackWeb` trusts for this exact page host (`canva.com` or `www.canva.com`, exact match, every look-alike refused). The step must be one of that pack's own recipe steps. A person's file with a `dialog` field anywhere, true or false, on any site, is refused whole with "a recipe step expects a dialog, which only the notes inside Proxa may do".
2. Chrome only (Safari refuses), and the read is the same scoped read of the page's own web area as any web step, with the same focus and page checks.
3. Exactly one dialog is open in that web area. A second dialog anywhere (beside it or inside it) refuses. An iframe, frame, object or embed anywhere in the page refuses, inside the dialog or not, as do secure fields, sheets, alert dialogs, `aria-modal` nodes that are not a plain dialog, and any node with no role. Hidden parts of the page are walked too, for their shape only: a dialog, iframe, frame, object or embed in a hidden part, or a child count that cannot be read, refuses, and nothing in a hidden part is ever kept. An ordinary hidden part does not refuse. A page read only in part refuses. To prove the page's shape this read may walk up to 4,096 nodes (`PackWebDialog.nodeBudget`, against 1,024 for the ordinary reader), counting the rest of the page and keeping only the dialog's controls, inside the reader's usual time budget. A page too large to walk in that time refuses.
4. The snapshot for the step holds only the controls inside that dialog, with no page control and no menu bar item, so a control with the same label outside the dialog never binds. Inside, every older rule stays: exact label, exactly one match, the review card naming the host on every press, the warning line on every web press, the private window check before and after the card, and the same element pinned after the card (the read after the card is again a dialog read).
5. The step before usually opens the dialog, so a dialog step waits up to 2 seconds for the page to settle (the same change watch the agent's waits use, with a bounded resample when the page sends no changes, and Stop ends it). Focus usually moves into the dialog when it opens: each try takes a fresh focus record, only if the app, the window, the web area and the page are all unchanged since the phrase was heard. Every step that is not a dialog step goes back to the run's own focus record.

Every other reader (read this page, the agent's general web snapshot, numbers, Guide) still refuses any dialog exactly as before. A step without the flag inside a dialog refuses as before. `canva.json` marks the two Download steps of `download-design`; Share stays an ordinary step. Never run on a live Canva page: Chrome's real roles for Canva's panel (`AXGroup` with subrole `AXApplicationDialog`, or `AXDOMTag` "dialog") are assumed, and the second Download may live in a different panel.

The press itself is `AgentWide.press(... packWeb: true)`, which allows a web control, in the plain press roles only (no links, no menu buttons), with a name, and always reviewed. Its risk is `RiskTier.assess`, as a press by number uses it, never `AgentWide.assess`, which blocks web content. A recipe step in a native app takes none of these paths.

### What runs from notes and what stays in Swift

`CanvaRoute.table` in `core/PackRecipe.swift` lists every Canva flow, the route and the reason:

| Flow | Route | Why |
| --- | --- | --- |
| customise this template, show Canva text, add a heading, add a text box | Recipe (`customise-template`, `show-text`, `add-heading`, `add-text-box`), with the legacy key off | One press of a named button |
| download this Canva design (`run recipe download this canva design`) | Recipe `download-design`, by name only | Share, then Download and Download as dialog steps (only inside the one dialog open), a card on each, with the warning. It does not choose a file type |
| add a heading or text box saying some words | Swift | The words are typed into the new box, and a recipe never holds or types words |
| change Canva text from one thing to another | Swift | It reads the text on the page to find the one place to change |
| download Canva as a PNG or a PDF | Swift | It chooses a file type from a list and reads the options that appear |
| move or resize an object in Canva | Inactive | The web snapshot has no selectable canvas objects |

"Run recipe" reaches the Canva pack only when the legacy key is off, the objects key is on, Chrome is in front and a Canva page was bound when the phrase was heard. Otherwise it behaves as it did.

### Proposal, not built: an "expect a value" step

Download with a file type and text change stay in Swift because a recipe step cannot read a value. A small read-only step might change that: `{ "op": "expect", "role": "...", "label": "...", "value": "..." }`, which reads one named control's value or text, compares it to a fixed word the pack holds (never to words from the person) and ends the run, with nothing pressed, if it differs. It would be pure core, matched on the same exact role and label, with the value masked and compared as data, capped at 40 bytes, with no digits or slashes for the same masking reason. It could let a download recipe confirm the file type that Canva shows before pressing Download. It would still not choose a type, type words or undo anything, so text change would stay in Swift. It is not built in this branch, and nothing in this document depends on it.

## Switch scanning

A bundled pack's `scan` notes order a numbered switch scan (`core/PackScan.swift`, `SwitchScan(numbers:pack:)`). The controls in the pack's groups come first, in the group order and the order the group lists them, then every other control as drawn, and any name in `skip` is moved to the end of the scan, never removed, so a switch user can always reach it. A file may not put a way out in `skip` (a name with stop, cancel, close, exit, undo, back or quit in it). A scan with nothing in front of the skipped names keeps today's order. A stop is announced as "Number 4, Play, Transport": only the number and the pack's own words, never text from the screen. The pack changes the order and the words. It never adds a control, and choosing a stop still asks for that one numbered control, with every check and card the press always had. With no pack, or a pack with no `scan` notes, the scan is exactly the numbers as drawn. A person's own file cannot carry `scan` notes. Final Cut Pro, iMovie, Premiere Pro and CapCut group Play, Pause, Previous Frame and Next Frame as Transport. Canva groups Text, Add a heading and Add a text box, and moves Share and Download to the end. "Proxa, scan numbers" starts such a scan, with numbers already showing on another app's window. It takes the pack for that window's app (and page host, for Canva) from the bundled table only, walks the numbers on the page showing, and ends at the scan's own Exit stop as every switch scan does. A stop only moves the highlight and says its words. Pressing Space on a number closes the scan and asks for that number the way "click N" does, through `NumberOverlay.decide` and the executor, never as a clean press, so a card always shows (and web numbers still need Web numbers in Settings). That card is scanned by the switch too (`core/CardSwitch.swift`): Cancel is highlighted first, then Continue, in turn at the scan speed. Only a fresh bare press (no Command, Option, Control, Shift or Fn) made after the highlight appeared answers it; a held key, a repeat, the press that chose the number and a press queued before the highlight moved answer nothing. From the choice until the press ends, Proxa keeps every edge of the switch key, so it never reaches the app behind. With no press the card expires as every card does, with nothing pressed. A choice and the press also need the same standing gates as a spoken number: Self drive, not recovered, not paused, no pointer step running, and no practice, guided lesson, speech check or live meeting. Any change to the numbers (they end, the page turns, the window or app changes, scrolling) ends the scan and presses nothing. Stop ends it at any point. No new setting: the risk is no greater than "click N", and every choice is carded. Nothing here has run in a real app.

## What a pack can never do

- Run a shell command, a script or an app, open a file, quit, close, delete, drag, or press a control it only names by index or coordinate. The step list above is closed.
- Mark anything safe or set a risk tier. A field called `safe`, `risk` or anything else unknown refuses the whole file.
- Add a shortcut Swift forbids, in any spelling, or name a menu path into System Settings, a security or privacy pane, the Apple menu's shut down, or a keychain.
- Describe a protected app, or take over a bundled app's bundle id or host.
- Open a web address that is not https, not on the pack's own host, or not on Swift's list.
- Turn on arrow key moves or resizing, or name inspector fields, from your own folder. Only a pack that ships in the app can.
- Replace anything a bundled pack already says. A person's file can only add.
- Be treated as an instruction. Pack text reaches the planner as labelled data after the same filters as before, and a line that could pass for an instruction refuses the file.

## Your own files

A file in `packs-user` is read with the same checks. A person's file is data that can only add hints. It never supplies a route that Swift trusts. For an app Proxa already has notes for (matched by a bundle id or host, or by file name and id), the file may add hints, traps and planner recipe lines, and nothing else: no menu path, no shortcut, no typed recipe, no lesson and no canvas setting. The bundled pack wins on everything. A file that describes an app Proxa has no notes for becomes a new pack, listed as "Yours", that can carry hints, traps, typed recipes (run only by name, with a review card on every step) and lessons. `menus` and `shortcuts` in a person's file are ignored and the Settings page says so, because a path or key written by a file would otherwise be a route the agent might treat as the app's own. `AppPack.vouches` (the app has notes that vouch for its menus) is therefore never changed by a person's file, and a user pack never vouches. Zoom routes, shortcut evidence, the recipes behind fixed phrases (editor transport, Canva buttons) and canvas settings are read only from the bundled table (`AppPacks.trusted`), and a zoom shortcut also needs the app's live menu item that owns the key to be titled exactly Zoom In, Zoom Out or Actual Size.

A file is refused if it names Proxa's own bundle id, a bundle id with a wildcard or any character outside letters, digits, dots, hyphens and underscores, or a protected app (settings, passwords and password managers, payment and wallet apps, terminals, installers, scripting, remote control). Text is checked after Unicode compatibility folding and a Cyrillic and Greek look-alike table, and a word that mixes Latin letters with Cyrillic or Greek ones is refused.

A file with a problem is skipped whole. Settings, "App knowledge", lists it by file name with the first problem in plain words, for example "my-app.json: unknown field “shell”". The message never repeats anything from inside the file, and nothing from a pack file is logged or sent anywhere.

## Object steps

With a pack that says `canvas.arrowNudge`, the planner's `nudge` and `moveObject` steps are allowed for a selected object, exactly under the old `AgentPointer` rules. A new `resizeObject` step changes the one inspector field the pack names for that direction (right and left use `width`, up and down use `height`): Proxa reads the object's own size (AXSize), sets the field, and checks that the object's size changed by about the amount asked for. It puts the old text back, and reads the field again after putting it back, if the object did not change, if Stop arrives, or if the object is no longer selected. If the object's size cannot be read it says "I set the size field but can’t confirm the object changed." and never reports "Size changed". Moving and resizing needs its own switch, Move and resize objects (`proxa.canvas.objects`, off by default), on top of the Agent and Wider actions. It never drags a handle. Fields that are not in points are refused. The refusal when no notes apply is "I can only resize objects in apps whose notes name the size fields."

## Adding an app

1. Settings, App knowledge, Export template on a pack close to what you want, or write a file by hand.
2. Put the file in `packs-user` (Open the folder). Say "Proxa, reload packs".
3. Read the Settings list for the first problem, if there is one.


## Known limits

- Canva object moves: the pack lists `canvas.arrowNudge`, but the web snapshot holds no selectable canvas objects and the pointer rules refuse web content, so object moves are inactive there. The pack names no size fields.
- Canva recipes (with the legacy key off): never run live. The Chrome tree for Canva has not been read on a real page by this code path, the labels are those the old code pressed, and a page that is only partly read refuses. Canva text change and downloads with a file type stay on Swift (see the table above).
- Labels with digits or slashes are masked on the screen, so a recipe can never match them. "Step Forward 1 Frame" in Premiere Pro and the Play/Pause toggle are therefore not in any pack, and the toggle stays on the old code.
- The private window check on the web page is a set of refusals, not proof (Chrome publishes no flag).
- Switch scanning of numbered controls is started only by "Proxa, scan numbers" with numbers showing, and has never run in a real app.
- Dialog steps (`"dialog": true`) have never run on a live Canva page. That Chrome shows Canva's Share panel as one ARIA dialog, inside the page's own web area and with no frame in it, is assumed. Chrome may also mark most real Canva reads partial, which refuses any recipe step.
- Keynote zoom: `keynote.json` lists View > Zoom In, Zoom Out and Actual Size as the zoom paths. These are unverified: Keynote may keep its zoom items under View > Zoom. A path that does not exist on the live menu is never used, so a wrong entry only makes the phrase refuse. The old "zoom to fit" entry was removed because the zoom rules never use a path that does not end in the standard Zoom to Fit title.
- Zoom shortcuts: Command and equals matches a live menu key shown as Command and plus, because they are one key. The live menu title must still be exactly Zoom In, Zoom Out or Actual Size.
- Reading the menu bar for the owner of a key has a budget (1,200 items, depth 6, about 100 ms, bounded 0.05 second reads). If the budget runs out or a read fails, the shortcut is refused.
- A person's own lines are labelled "From your notes" in the Guide and "user notes" in the planner prompt, never as the app's notes.
