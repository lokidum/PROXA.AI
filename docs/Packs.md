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
| `typedRecipes` | A named list of typed steps, 1 to 12 of them. | At most 40 per pack, unique ids. |
| `lessons` | Fixed practice lessons: `guide`, `section`, up to six `steps`, and `targets` (step number to the control names that step may point at). | Which lesson fits a question is still decided in Swift. |
| `recipes` | The older plain-text recipes (a goal, a few step lines). | Kept as they were. |

### Recipe steps

A step is one of these and nothing else. There is no field for risk, review, safety or a command.

| `op` | Fields | Notes |
| --- | --- | --- |
| `press`, `doublePress` | `role` (button, menuButton, checkbox, radio, tab or popup), `label`, optional `alternates` (up to 3) | Found by role and exact label (any case). Exactly one enabled native control must match, or the run stops. |
| `menu` | `path` | The same path rules as `menus`. |
| `key` | `keys` | An allowed shortcut. |
| `type` | `role` `field`, `label`, `slot` | `slot` is `text`, `from` or `to`: words the person said. A pack never holds text to type. |
| `wait` | `label`, `seconds` 1 to 10 | |
| `openURL` | `url` | https only, on a host that the pack names and that is on Swift's list (canva.com, docs.google.com, support.apple.com). |

Labels are plain, at most 96 bytes, with no digits, slashes or addresses (the same masking the screen reader applies, so a label that could never be seen is refused rather than silently never matching).

## How a recipe runs

1. The person says an old phrase (for example "Proxa, next frame" in Premiere Pro) with the legacy key for that flow turned off, the Agent on and Wider actions on. Or they say "Proxa, run recipe <exact goal>".
2. Each step is bound to one control on a fresh snapshot. If zero or two controls match, the run stops and says so.
3. The step goes through the same executor as every planned step, as a never-grounded step: it always gets a review card, marked "From the app's notes", and it is verified like any other. Stop works at every point and ends the run.
4. The first step that is not found, not allowed or not verified ends the run.

For Premiere Pro and CapCut the editor install and signature checks the old code made also run first (`EditorControls.installIsGenuine`).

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

- Canva: the pack lists `canvas.arrowNudge`, but Canva runs as web page content, which the pointer rules refuse, so object moves are inactive there. The pack names no size fields.
- Keynote zoom: `keynote.json` lists View > Zoom In, Zoom Out and Actual Size as the zoom paths. These are unverified: Keynote may keep its zoom items under View > Zoom. A path that does not exist on the live menu is never used, so a wrong entry only makes the phrase refuse. The old "zoom to fit" entry was removed because the zoom rules never use a path that does not end in the standard Zoom to Fit title.
- Zoom shortcuts: Command and equals matches a live menu key shown as Command and plus, because they are one key. The live menu title must still be exactly Zoom In, Zoom Out or Actual Size.
- Reading the menu bar for the owner of a key has a budget (1,200 items, depth 6, about 100 ms, bounded 0.05 second reads). If the budget runs out or a read fails, the shortcut is refused.
- A person's own lines are labelled "From your notes" in the Guide and "user notes" in the planner prompt, never as the app's notes.
