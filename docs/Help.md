# Proxa help

24 December 2026, Proxa 0.119.2 (build 127). Written by reading the code and the other documents in this repository. Very little of Proxa has been tried on a real Mac (`docs/Readiness.md`, "The only real-Mac evidence"). The steps below have not been walked through on a real Mac for this page.

## Getting help

Contact: [contact to be added by the owner]

Say what you were trying to do, which app was in front, what Proxa said or showed, your macOS version, the Proxa version (About Proxa in the menu bar) and any assistive technology you use. Do not send passwords or private content. To report a security problem, see `SECURITY.md`.

## Stop

Use whichever is easiest.

| Stop control | Notes |
| --- | --- |
| Say "Proxa stop", "stop", "stop now", "please stop", "stop please", "cancel" or "wait" | The microphone has to be open. If a long phrase is missed, try "Stop". While Proxa reads a card aloud, say "Proxa, stop". |
| Option Escape | Works from any app, if macOS let Proxa register the shortcut. Proxa warns you if it could not. |
| Escape | While Proxa has the keyboard. With nothing running, it closes an open sheet or window instead. |
| Stop button | On the panel and the floating controls. |
| X button | "Hide Proxa and stop" on the panel. |
| Stop in the menu bar menu | Choose the Proxa logo, then Stop. |
| Stop as the last row of a switch scan | Where a scan offers it. |
| Quit Proxa | In the menu bar menu. |

Stop cancels work that is waiting. It cannot take back a click or text already sent to another app. Use that app's Undo.

Related controls:

- "Pause reading" and "resume reading" while a page is read aloud.
- "Stop listening" on the meeting Record view.
- In a meeting, Stop ends it and discards it unless you saved it.
- "Proxa, rest dwell" and "Proxa, resume dwell", or Pause dwell and Resume dwell in the menu bar, for the head or eye pointer (needs Dwell to click, off by default).
- "Turn all experimental features off", in Settings.

## Pause with "Proxa sleep"

This needs the experimental switch **Sleep and wake by voice**, which is off by default. Turn it on in Settings, under "Experimental: off unless you turn it on".

In Drive, say "Proxa sleep" or "Proxa, go to sleep". Proxa then acts on nothing except "Proxa wake up" and Stop. If Proxa is thinking or acting, say Stop first. Sleep is forgotten when you quit Proxa.

Sleep does not close the microphone. To close it, use Stop. If **Always listen for Proxa** (off by default) is on, Stop does not close it either. Turn that switch off.

## Permissions

Only you can give a permission. To give or take one back, open the Apple menu, System Settings, then Privacy & Security, choose the permission and switch Proxa on or off. Names differ a little between macOS versions. After a change, quit and reopen Proxa if it has not noticed.

| Permission | What it is for | Without it |
| --- | --- | --- |
| Microphone | Hearing commands, dictation and meetings. | No voice. You can still type. |
| Speech Recognition | Turning speech into text on this Mac. | No voice commands. |
| Accessibility | Reading control names, and pressing and typing in other apps. | Proxa cannot see or act in other apps. |
| Screen Recording (optional) | Only for "Read creative app controls visually", which is off by default. | Proxa uses Accessibility names only. |
| Contacts (optional) | Looking up a name for **Email by voice**, which is off by default. Asked only when you press "Allow Contacts access" in Settings. | Say or type the address. |
| System audio capture | Meeting captions for a call app, and live captions of Mac audio. | No captions of other people or Mac audio. |
| Login item (optional) | "Open Proxa at login", off by default. In System Settings it is under General, Login Items. | Open Proxa yourself. |

## Updates

Proxa asks GitHub for the latest version number at most once a day. This is on by default. To turn it off, open Settings, Updates and switch off "Check for updates automatically". "Check for Updates…" in the menu bar checks when you ask. Nothing downloads or installs until you click Install.

**Today there is no published release and no update key.** A copy built from source, or any build without a Developer ID signature, cannot install an update. It can only offer "Open the download page".

### Going back to the previous version

This applies only after an in-app update. Proxa keeps one hidden copy of the previous version, `.Proxa-previous.noindex`, beside the app. These steps have never been run with a real release.

1. Quit Proxa.
2. In Terminal, run `cd /Applications` (or the folder Proxa is in).
3. Run `mv Proxa.app ~/.Trash/Proxa-bad.app && mv .Proxa-previous.noindex Proxa.app`
4. Before opening it, check it with the two commands in `docs/Support.md`, "Updates". Both must pass.
5. If either fails, move it to the Bin and install the previous version from the download page.

## Where your data is stored

| What | Where |
| --- | --- |
| Saved spellings, snippets, routines, corrections and some preferences (encrypted) | `~/Library/Application Support/co.nunik.proxa.local/memory/memory.bin` |
| Meetings you chose to save (encrypted) | `memory/meetings.bin` in the same folder |
| Crash and hang reports, only if you turned them on | `Diagnostics` in the same folder |
| Your own app knowledge files | `packs-user` in the same folder |
| Settings and seven days of activity labels (not encrypted) | Proxa's preferences, `co.nunik.proxa.local` |
| Encryption key and cloud planner key | Your Keychain (names below) |
| Files you exported | Wherever you saved them. They are not encrypted. |

`docs/Privacy.md` says more about each.

## Deleting your data

- **Everything Proxa remembers.** Settings, Always on, "Forget everything". No switch is needed. A card opens with Cancel selected. It deletes the memory file, all saved meetings and the memory key. Two ticked boxes also delete saved spellings and the activity history. This cannot be undone.
- **By voice.** "Proxa, forget everything" opens the same card, only when **Learn my corrections** (off by default) is on. It does not work during a meeting.
- **One routine.** "Proxa, forget the routine" followed by its name, then confirm on the card. This needs **Routines**, off by default.
- **Spellings, activity, meetings and reports.** Each has its own remove or delete buttons: the Dictionary, History, "Saved meetings", and Settings, Diagnostics, "Delete reports".
- **Cloud planner key.** Forget everything does not remove it. Use "Remove" in the Cloud planner section of Settings.

Deleting is not a secure erase. A backup made earlier may still hold a copy.

## Uninstalling completely

Do these in order, so Proxa can clean up what only it can see.

1. In Settings, Always on, switch off "Open Proxa at login". Switch off "Always listen for Proxa" if you turned it on.
2. In Settings, press "Remove" for the cloud planner key if you added one.
3. In Settings, Always on, press "Forget everything" and keep both boxes ticked. If the button is missing, Proxa cannot use its memory in this launch, for example because the Keychain is locked. Saved data may still exist. Do steps 6 and 8, which remove the files and the key.
4. Choose Quit Proxa in the menu bar.
5. Move `Proxa.app` to the Bin. If you updated in the app, also move `.Proxa-previous.noindex`, which is hidden in the same folder (press Command Shift full stop in Finder to see it).
6. In Finder, choose Go, Go to Folder, enter `~/Library/Application Support` and move the folder `co.nunik.proxa.local` to the Bin.
7. In Terminal, run `defaults delete co.nunik.proxa.local` to remove Proxa's settings.
8. Open Keychain Access and search for "Proxa". Delete these if they are still there:
   - "Proxa memory key": service `co.nunik.proxa.local.memory`, account `memory-key-v1` (and `memory-key-v1.next` if present).
   - "Proxa cloud planner key": service `co.nunik.proxa.local.cloud`, account `anthropic-api-key-v1`.

   A signed build may keep these where Keychain Access does not list them. That is why steps 2 and 3 come first.
9. In System Settings, Privacy & Security, remove Proxa from each permission list where it still appears. In General, Login Items, remove it if it is there.
10. Empty the Bin when you are sure.

macOS may keep its own caches, logs or backups. Proxa does not manage these, and nobody has reviewed them. If you installed Ollama for local models, it is separate and has its own uninstall.
