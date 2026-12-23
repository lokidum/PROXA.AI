# Proxa 0.119.2 | Build record

21 December 2026. Local Apple silicon build. Swift 6.4 compiler, macOS 14 minimum deployment target. The app uses SwiftUI hosted in nonactivating AppKit panels. No external app dependencies. The bundled diagnostic audio is generated locally using macOS say.

## Release build

Status: the script path is written and has never been run with a real identity. Nothing in this section has been seen to sign, notarise, staple or pass Gatekeeper, because no Developer ID certificate or notary profile exists on any Mac used for this work. The default `./build.sh` is unchanged: ad hoc signature, no entitlements, no network.

What the owner needs once: a paid Apple Developer account, a "Developer ID Application" certificate installed in the login keychain, and a notary profile. Create the profile yourself with `xcrun notarytool store-credentials` (it asks for your Apple ID, team ID and an app-specific password, or an App Store Connect API key, and saves them in your Keychain under a profile name you choose). Nothing in this repository or in `build.sh` holds, reads aloud or prints those credentials. The profile name is only a pointer.

Commands, run from the repository root:

```
security find-identity -v -p codesigning           # copy the 40 character SHA-1 of "Developer ID Application: ..."
xcrun notarytool store-credentials proxa-notary    # once. Prompts for the credentials. Choose your own profile name.
PROXA_SIGN_IDENTITY=developer-id \
PROXA_NOTARY_PROFILE=proxa-notary \
PROXA_DMG="$HOME/Proxa-releases/Proxa-0.119.2.dmg" \
./build.sh "$HOME/Proxa-releases/Proxa.app"
```

`developer-id` selects the one Developer ID Application certificate in the keychain. With more than one, give the SHA-1 instead. Use a new bundle path. Signing only (no upload) is the same command without `PROXA_NOTARY_PROFILE`. The variables are documented at the top of `build.sh`. An existing DMG is never overwritten, and a profile without a Developer ID identity stops the script before it builds anything.

What each step proves, and what it does not:

| Step | What it proves | What it does not |
| --- | --- | --- |
| Build with `-target <arch>-apple-macos14.0` (release path only) | The code compiles for macOS 14, and the executable records 14.0 as its minimum | That it runs on macOS 14. No run on macOS 14 is recorded |
| `plutil -lint` and a get-task-allow check on `apps/macos/Proxa.entitlements` | The entitlements file is valid and carries no debugger key | That the key list is complete. Only a signed run shows a missing one |
| Sign nested code, then the bundle, with `--options runtime --timestamp --entitlements` | The hardened runtime is on and the signature carries a secure timestamp | That Apple will accept it |
| `codesign --verify --strict --deep` and the designated requirement check | The signature is intact and was made by a Developer ID Application certificate chained to Apple. A failure stops the build | That the app starts |
| `spctl --assess --type execute` before notarisation | Reported only. It is expected to say "rejected" until the ticket exists | Anything, until after notarisation |
| `xcrun notarytool submit ... --wait` on a zip of the app | Apple's notary service scanned the signed app and answered Accepted. Any other answer stops the build and prints how to read Apple's log | That a person can run it |
| `xcrun stapler staple` and `stapler validate` on the app | The ticket is inside the app, so Gatekeeper can check it offline | |
| `hdiutil create`, sign the DMG, notarise it, staple it | The download itself is notarised and carries its own ticket. The app inside was stapled first so the copy a person drags out has a ticket too | |
| `spctl --assess --type open --context context:primary-signature` on the DMG, and `--type execute` on the app, after stapling | Gatekeeper's own assessment passes here. A failure stops the build | That it passes on a second Mac with a quarantine flag. Use the hands-on block in `docs/ManualTests.md`, "Release build" |

Minimum macOS, with the evidence. `LSMinimumSystemVersion` is 14.0 because the whole tree type-checks with `swiftc -typecheck -target arm64-apple-macos14.0` (exit 0) and fails at `-target arm64-apple-macos13.0` with `init(string:encodingInvalidCharacters:)` in `core/AgentStep.swift` "only available in macOS 14.0 or newer". Newer APIs (macOS 14.2 audio taps, macOS 26 and 27 language models and speech) sit behind `@available` or `#available`. A finding: `export MACOSX_DEPLOYMENT_TARGET=14.0` in `build.sh` does not reach `swiftc`, so the default build records the build Mac's own macOS as its minimum (`vtool -show-build` printed `minos 27.2` on this Mac). Such a build cannot start on an older macOS whatever `LSMinimumSystemVersion` says. The default path is left as it was, to stay byte for byte. The release path adds `-target <arch>-apple-macos14.0` so the executable and the plist agree, and `tools/release-check.sh` reports the "binary minimum" item to catch a mismatch.

The script ends by running `tools/release-check.sh` on the finished bundle. That check is read only and prints one line per item and a READY or NOT READY summary. With `--strict` it exits 1 on NOT READY. The release path runs it with `--strict` once a notary profile is set, after stapling, so a signed build that is not ready fails the script. A signed build without a notary profile runs it without `--strict`, because the ticket is expected to be missing. Run it by hand any time: `tools/release-check.sh path/to/Proxa.app`. On an ad hoc build it reports NOT READY, correctly. `./test.sh` runs only `tools/release-check.sh --self-test`, which needs no signed bundle.

Release documents. The check also has a "release documents" line. It reads, from the source tree, `README.md`, `SECURITY.md`, `CHANGELOG.md` and the Help, Support, Privacy, Terms, Accessibility statement and Testers pages in `docs/`. It fails while any of them is missing or holds one of these phrases: "to be added by the owner", "to be chosen by the owner", "draft for a lawyer", "not yet reviewed by a lawyer", "needs a lawyer", "not reviewed by" or "has not reviewed". It matches those phrases only, so a draft worded some other way would pass, and it cannot tell whether a lawyer has read anything. So `--strict` fails today, on purpose, until the owner adds the contacts and the draft wording is replaced.

Reproducible build check. `tools/repro-check.sh <new-folder-a> <new-folder-b>` builds twice with no signing identity (so ad hoc only), compares the file contents and link targets of the two bundles with `shasum` (not permissions or extended attributes, on one Mac with a shared module cache), lists the files that differ and exits non-zero if any do. It never deletes anything. **Written but not yet run.** It has only been checked with `bash -n`, not with shellcheck, which is not installed here. No claim is made that the build is reproducible.

Entitlements. `apps/macos/Proxa.entitlements` holds two keys. `com.apple.security.device.audio-input` is there because a hardened-runtime app receives no microphone audio without it. `com.apple.security.personal-information.addressbook` is there because email by voice reads Contacts (`CNContactStore` in `EmailComposeFlow.swift` and `EmailContactsSettings.swift`), and a hardened-runtime app is refused Contacts without it even after the person clicks Allow Contacts. `tools/release-check.sh` now has an "entitlement keys" line that fails when the source uses `CNContactStore` and either the file or the signed app lacks the key. That is a read of the source and the signature, not a run: only a signed build asked for a contact on a real Mac shows the prompt appears. The app is not sandboxed, so loopback to Ollama and the HTTPS requests need no network key. Each key left out has its reason in the file: no Apple Events, JIT, unsigned executable memory, library validation exception, DYLD variable or keychain access group appears in the source. This is a reading of the code. A signed build might show a missing key, which is why the first signed run is in the hands-on block.

Roll back. Nothing here changes the default build, so the first rollback is not to use the new variables. The script keeps the bundle it replaces at `Previous.app` inside its staging folder (it prints the path) and never deletes a DMG. Keep every released DMG. To withdraw a bad release, stop offering that DMG and offer the previous one. A notarisation ticket cannot be recalled by us. If a build must stop opening on other people's Macs, that is Apple's revocation, requested through the developer account. If signing or notarisation fails partway, the signed build is left in the staging folder named in the message and the destination bundle is untouched.

### Publishing an update

Status: built and checked with fakes and in-memory keys only. No release has been published, no tag or GitHub release exists for Proxa, no update key has been generated, and no copy of Proxa has ever updated itself. The updater (`core/UpdateCheck.swift`, `core/UpdateManifest.swift`, `apps/macos/Updater.swift`, `apps/macos/UpdateController.swift`) reads this repository's GitHub Releases and installs only a release whose manifest is signed with the owner's update key and whose DMG holds a Developer ID signed, notarised and stapled build from the same team.

Once, before the first release: generate the update key on your own Mac with `tools/update-key.sh generate /Volumes/<offline drive>/proxa-update.key` (an absolute path outside this repository; the script refuses anything else and never overwrites a file). It writes the private key with mode 0600 and prints only the public key. Keep the private key offline, make one backup in a second safe place, and never commit, upload or paste it (`.gitignore` also ignores `*.key` and `*.pem`). Losing it means installed copies cannot trust a new key, so everyone must update by hand once from the download page; a leaked key lets someone who also controls the GitHub release pass the manifest check, though the Developer ID and notarisation checks still stand. The public key is not a secret: keep it with the release notes for `PROXA_UPDATE_PUBLIC_KEY`.

Each release:

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` (a whole number, higher than the last) in `apps/macos/Info.plist`. One beta scheme everywhere: a stable release has a plain MAJOR.MINOR.PATCH such as 0.120.0; a beta has a prerelease such as 0.121.0-beta.1 in `CFBundleShortVersionString` itself, is built with `PROXA_CHANNEL=beta`, tagged `v0.121.0-beta.1`, named `Proxa-0.121.0-beta.1.dmg` and marked as a pre-release on GitHub. `build.sh` refuses a beta channel without a prerelease and a stable channel with one; `tools/release-check.sh` checks the same. 0.121.0-beta.1 sorts below 0.121.0, so the final release updates every beta.
2. Build with the release variables, naming the DMG after the version:

   ```
   PROXA_SIGN_IDENTITY=developer-id \
   PROXA_NOTARY_PROFILE=proxa-notary \
   PROXA_UPDATE_PUBLIC_KEY=<the public key> \
   PROXA_CHANNEL=stable \
   PROXA_DMG="$HOME/Proxa-releases/Proxa-0.120.0.dmg" \
   ./build.sh "$HOME/Proxa-releases/Proxa-0.120.0/Proxa.app"
   ```

   The release path also seals the Developer ID certificate's Team ID as `ProxaTeamID`. The running app installs updates only when its own signature satisfies the Developer ID requirement for that team.
3. `tools/release-check.sh --strict <app>` must say READY. The "update version", "update channel", "update key" and "update team" items fail for anything the updater cannot use. When it is READY it prints the tag and asset names.
4. Sign the manifest: `EXPECTED_PUBLIC_KEY=<the public key> tools/update-sign.sh /Volumes/<offline drive>/proxa-update.key "$HOME/Proxa-releases/Proxa-0.120.0.dmg" 0.120.0 131` (version and build exactly as in the app). It writes `Proxa-0.120.0.manifest.json` and `Proxa-0.120.0.manifest.json.sig` beside the DMG, holding the version, build, channel, the bundle identifier as the product, the DMG's SHA-256 and size, the minimum macOS and an expiry 90 days ahead (a fifth argument sets 1 to 365 days). With `EXPECTED_PUBLIC_KEY` set, a key file that does not match the public key the builds pin is refused before anything is signed. The script refuses a key path inside this repository, and stops if the DMG cannot be read completely rather than signing a partial hash. Publish before it expires; to publish later, sign again.
5. On GitHub, create a release tagged `v0.120.0` from the commit you built, and attach the DMG and both manifest files, one of each. Two matching assets are refused. Other assets are ignored. Write the release notes as plain text: Proxa shows them under "From the release page (not checked by Proxa):", capped at 4,000 characters, with links not clickable. To ship the same version again with a higher build, tag `v0.120.0+132`, keep the asset names, and sign with build 132.
6. Keep every released DMG and manifest. A release can be withdrawn by deleting it on GitHub; copies that already updated keep their rollback copy (below).

Nothing in this repository creates a tag or a release, and no script contacts GitHub. `tools/release-check.sh` only reads the built bundle; `tools/update-sign.sh` only reads the key and the DMG and writes the two manifest files.

What a running Proxa does with it. Once a day at most, and only while no meeting, capture, agent task or video export is running and the connection is not marked expensive or low data, it sends one GET to `https://api.github.com/repos/lokidum/PROXA.AI/releases/latest` (the release list when betas are included) with the User-Agent `Proxa-Updater` and no cookie or credential. "Check for Updates…" in the menu bar and "Check now" in Settings do the same on request. An offer shows the version, size and notes with Install, Later and Skip this version. Only Install fetches anything more, in this order: the manifest and signature; the signature check with the pinned key; channel, expiry, version, size and minimum macOS; the DMG, capped at the signed size; its size and SHA-256 against the manifest; the image's Developer ID signature; then a read-only mount and the full bundle checks (`docs/Security.md`, section 7) on the mounted bundle, the staged copy, the staged copy again just before the swap, and the final path after the swap. The swap is one `renameatx_np(RENAME_SWAP)` relative to descriptors held on the staging folder and the Applications folder. Proxa then restarts; it quits only once the relaunch helper has started. An ad hoc build, like every source and CI build, has no Team ID and no pinned key: it can check and then offers only "Open the download page".

Rollback by hand. When Proxa quits after an update, the previous version is kept as one hidden folder beside it, `.Proxa-previous.noindex`; it does not end in `.app` so macOS does not list it as a second Proxa. To go back: quit Proxa, then in the folder that holds it (usually `/Applications`) run `mv Proxa.app ~/.Trash/Proxa-bad.app && mv .Proxa-previous.noindex Proxa.app`, then check it before opening it: `codesign --verify --strict --deep -R '=anchor apple generic and identifier "co.nunik.proxa.local" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[subject.OU] = "TEAMID"' Proxa.app` and `spctl -a -t exec -vv Proxa.app` must both pass (TEAMID is the ten-character Team ID of the Developer ID certificate that signs releases; `-R` takes the requirement text after `=`). Open Proxa only if both pass. If either fails, the folder is not a genuine Proxa: move it to the Trash and install the previous DMG from GitHub instead. Or install the previous DMG from GitHub. Only the newest previous version is kept. Settings, memory and permissions are keyed to the bundle identifier and signing team, which do not change between releases.

What can only be seen with a real signed release: that GitHub's download redirect goes to one of the allowed storage hosts, that `SecStaticCodeCheckValidity`, the `notarized` requirement and the stapled ticket read accept a real notarised build, that `spctl` does not reject the staged copy without a quarantine flag, that `hdiutil` mounts the signed DMG at the private mount point, whether macOS App Management asks about or blocks the swap, that macOS keeps permissions across the swap, and that the relaunch helper reopens the new copy. The hands-on block is `docs/ManualTests.md`, "Updates".

Crash and hang reports. `apps/macos/Diagnostics.swift` uses MetricKit (macOS 12 and later, so no availability guard is needed at the macOS 14 floor), only while the setting `proxa.diagnostics.enabled` is on. With it off nothing is registered and no folder is created. The SDK marks the MetricKit classes it uses as to be replaced by newer Swift types. Those need a newer macOS than the floor, so this build uses the classes that exist at macOS 14. Whether macOS delivers a payload to a Developer ID app, and when, has not been observed.

## Draft follow-ups | branch draft-followups | not released, not installed

22 December 2026. Four follow-ups on `1fe22db`. `Draft.hasText` now drives Copy, Read aloud and Insert in TextEdit (enabled state and so the VoiceOver state), and Copy on an empty draft says "Draft empty". The spoken confirmation of the clear card is the wake-name form only ("Proxa, confirm clear", recognised wake names, `Drive.confirms`), the card shows exactly that, and the Open and Search cards are unchanged. A clear is restorable only by the first Undo after it, with one snapshot that any new text, correction or redo drops from memory; undoing it restores the redo history from before it, and the clear itself is not redoable (the simpler choice). The card says "Undo straight away brings it back." `UpdateQuitGate` (pure, in `core/UpdateCheck.swift`) makes `applicationShouldTerminate` safe to call again: one wait, one reply, the updater's own quit marked by a token taken in `quit()` and consumed by the first call, and a person's Command Q during the updater's pending quit joins it and is never refused. Not seen on a real Mac.

## Seam fixes | branch seam-fixes | not released, not installed

22 December 2026. Three small fixes on branch `seam-fixes`, cut from `origin/main` at `ff7028c`, one commit, not pushed. Detail and reasoning in `docs/Security.md`, section 7.6a and section 4.7.

- **Memory work and the updater (medium).** The install block did not know about queued or running memory work, and the updater's own quit decided "deferred or cancelled" from exports alone. With memory work running and no export, an update's quit was treated as cancelled: the relaunch helper was stopped and the update put back at once, and the deferred quit then went ahead, so Proxa quit without restarting. The wait itself (`MemoryWork.idle`, 3 seconds, `TerminationHold`) already held the quit, so no save or deletion was cut off in the normal case, but a save that outlasted the wait was cut off. Now `UpdateSchedule.Context.memoryWork` adds the install block `memoryWork` ("Proxa is finishing a save. Press Install again once it is done.", never overridden, never stops a check, 512 row table), `UpdateQuit.deferred` is the one answer both `applicationShouldTerminate` and the updater read, and `UpdateQuit.reply` answers cancel to the updater's own quit when memory work is still running after the wait, so the update is put back and Proxa stays open. An ordinary quit is unchanged. `MemoryWork.idle()` now returns whether the queue is idle. The updater's `quitPending` closure was removed in favour of `quitDeferred`, which the app sets in `applicationShouldTerminate`, because a closure read straight after `NSApp.terminate` could also race with a job finishing.
- **Copy and the clipboard (low).** The Copy card now writes `org.nspasteboard.ConcealedType` beside the string (`core/ClipboardMarker.swift`, `Island.approve`), after the unchanged change count and draft checks and the `.currentHostOnly` write. The transient marker is not used, on purpose. A failure to write the marker does not fail the copy: the person asked for the text, and the string is already on the clipboard. Source pins in `tests/DraftClearTests.swift`; nothing touches the real clipboard.
- **A spoken way to clear the draft (medium).** No one-step spoken clear existed: "undo draft" and "scratch that" remove the last phrase only. "Proxa, clear the draft" is new (`core/DraftClear.swift`, `apps/macos/DraftClearFlow.swift`, `Draft.clear()`), a reviewed action with the standard card (word count only), the existing spoken confirmation grammar ("Proxa, confirm clear" through `Drive.confirms`) or a press, one-step Undo through the draft's own Undo, ignored in a meeting, in practice and in a guided lesson, and checked again at the confirmation. "Install anyway" is still answered only by a press; the draft block line now ends "By voice, say Proxa, clear the draft. Or choose Install anyway."

Totals on the final tree: 66861 checks in the main suite, 819 in the updater check (running bundle unchanged after 92 failures, undos and cancels), 265 memory and login item checks, 46 identity, 25 window, 28 draft transfer, 150 dictation insert and 24 search and selection checks, SBOM regenerated (Foundation imports 208 to 211). Typechecked with `swiftc -typecheck` over `core/`, `apps/macos/` and `apps/macos/DesignSystem/`; no bundle was built and nothing ran on a real Mac. The hands-on rows are `docs/ManualTests.md`, "Updates", items 13 to 16.

## Updater fixes | branch upd-fixes | not released, not installed

22 December 2026. Six audited updater defects and five points from an independent review of the fixes, on branch `upd-fixes` cut from `origin/main` at `df667ff`, squashed into one commit, not pushed. Each finding was confirmed by reading the code before it was changed. All of it is checked only by `./test.sh` (the core table tests and `tools/UpdaterCheck.swift` with fakes) and a `swiftc -typecheck` of the app sources. No app bundle was built, nothing was installed or run, and nothing was timed on a real Mac. Signature, hash, downgrade, replay and path checks are unchanged.

- **Stop at the start of a download (medium).** A Stop after the manifest was accepted and before the download's continuation was stored ran the cancel handler first; the old `Guard.wait` then stored a continuation nothing resumed, and the updater stayed busy until a restart. The decision is now `UpdateHandoff` in `core/UpdateCheck.swift`: the first outcome wins and the waiting task is resumed exactly once in every order. `wait()` returns keep, resume or duplicate, never an optional, so a second wait (which one request never makes) is resumed at once with a cancellation and can never replace the first continuation. Both URLSession delegates use it, and the download checks for cancellation before it creates its task. `checkUpdateHandoff` plays every order of one wait with Stop, success, failure, a double finish and a double Stop, and up to three waits with the outcome at each point. The real race in URLSession is not reproduced: the check is of the decision, plus source pins that both delegates use it.
- **Install with unsaved work (medium).** `AGENTS.md` says to preserve unsaved drafts during upgrades, and the install's restart would lose them. `UpdateSchedule.installBlock` now also waits for a dictated or written draft with text, a recovered transcript waiting for review, and any open meeting review, saved or not: edits to a meeting's notes or email made after Save are not tracked, so an open review always blocks, with the line "Close the meeting review first, with Clear captions in Settings. Closing it with Stop also stops this update; you can check for it again afterwards." Clear captions closes the review through the same reset as Stop but never tells the updater to stop (source pins check both); Stop still stops everything, including the update, and was not changed. Held records not saved as shown and captions from an ended meeting count too. The draft line names controls that exist: copy or insert the draft, then remove it with Undo, or with Cancel while editing, or choose Install anyway. Install anyway appears on the draft block only and opens a confirmation, "Your draft will be lost. This cannot be undone.", with Cancel and Install and lose the draft; Return and Escape are Cancel, the targets are 44 points and VoiceOver hears the line when it opens. It is answered only by a press: the review-card voice confirmation is tied to a Drive request in the island and was not reused, so no spoken phrase answers this one, and the agent never acts on Proxa's own process. `UpdateSchedule.offersInstallAnyway` and the confirmed flag in `UpdateSchedule.Context` are pure; the confirmation is checked last, so it never lets running work, a recovered transcript or an open meeting review through, and the 256-row table in `checkUpdateInstallBlock` proves that for every combination. The confirmation (`UpdateDraftConsent`, pure, in core) covers only the draft as it was when the button was pressed and that release: a token that changes on every draft edit (`model.revision`) and on every change to the text being edited (hashed in memory, never stored or logged) must still match when the install starts and again just before the swap, so text added during the download asks again. It is cleared when the swap has to wait, when an install returns without starting, when a swap is put back, on Stop and when the update ends; a new launch holds none. A check is never stopped by unsaved work. The app reads only existing state (`App.unsavedForUpdate` in `main.swift`); no meeting or draft file was changed and no accessor was added. The panel and its keyboard behaviour are typechecked, not seen.
- **Ready text (low).** The ready panel promised an automatic install once nothing was running, which nothing does. It now says the update is ready and that Install now puts it in place once nothing is running. No install on idle was added.
- **Full disk (low).** A failed write, create or move of the download said Proxa could not reach GitHub. `UpdateDiskError` maps by error code only: ENOSPC or EDQUOT (also underneath a Cocoa or URLSession file error) gives "There is not enough free space to download the update.", any other write failure (EROFS, EACCES and others) gives "Proxa could not write the update to disk.", and a network error stays a network error even with a POSIX code underneath. A stale `download.dmg` already in the folder also reads "could not write to disk"; the install's own cleanup removes the folder, and the launch sweep removes a "download" folder holding one, both checked. Which code macOS really reports for a full disk during a URLSession download has not been observed.
- **Stop during the check just before the swap (low).** That check now gets the cancel flag, as the earlier checks do. The updater check holds it for up to three seconds and proves a Stop ends it at once.
- **Quit during the check after the swap (low).** `commit()` now requires the staging marker to read "swapped" (`UpdateStageMark`, a pure state machine in core with table tests for every change, what may be committed and what the launch sweep does). A quit there leaves the folder, its "swapping" marker and both copies for the next launch's sweep, and the updater check proves the passing copy ends up in place in both directions.
- **A copy thrown away, then a quit (low).** After a failure the verified copy is deleted in the background; a quit before the delete ran left the folder and its "swapping" marker, and the next sweep could settle the newer copy into the rollback slot. Before the delete is queued the copy is now renamed away and the marker set to "discard", which the sweep only removes. A staging folder whose marker file is this user's but empty or unreadable, as a write cut short leaves it, is now removed instead of ignored forever; a folder with no marker file at all is still left alone. The updater check holds the background deletes, sweeps as the next launch would with the newer copy judged genuine, and proves the running bundle and a genuine rollback copy are untouched.
- **A marker write that fails (low).** The result of writing "swapped" was ignored and Proxa restarted anyway; if quitting was then cancelled, writing "staged" was refused, because swapping to staged was not an allowed change, and the folder kept a marker saying a swap was unfinished. Proxa now restarts only once "swapped" is written and otherwise undoes the swap. Back to "staged" is allowed only on the undo path, from "swapping" or "swapped". If "staged" cannot be written the verified copy is removed and the install fails plainly, rather than leaving a folder a later sweep could settle into the rollback slot. The updater check fails the write at each step, with and without a crash afterwards, beside a genuine rollback copy from an earlier update, and proves the running bundle and that rollback copy are never lost.

Totals on the final tree: 64983 checks in the main suite and 818 (running bundle unchanged after 92 failures, undos and cancels) in the updater check. The hands-on rows are in `docs/ManualTests.md`, "Updates", items 10 to 12.

## Launch fixes | landed in main | not released, not installed

22 December 2026. Twelve launch blockers from an audit, first built on a branch cut from `origin/main` at `20f0cf1` and now in `main` history (commit `8cc4db7`). Nothing here is released or installed, and the installed app was not run or touched. Each item was checked by reading the code first. All of it is checked only by `./test.sh`, the scratch build and `codesign --verify --strict`. Nothing was timed on a real Mac. The hands-on list is `docs/ManualTests.md`, "Launch fixes: what a person must time".

- **Optimised app build.** `build.sh` now compiles the app with `-O`. The audit was right: there was no optimisation flag. `./test.sh` still builds its checks unoptimised on purpose, so they compile quickly and keep their preconditions as before. The optimised build is therefore proved only by the scratch build below and the `--smoke` launch, not by the test suite.
- **Contacts entitlement and release check.** See "Entitlements" under Release build. The key is in the file, `tools/release-check.sh` checks it, and `tests/EmailComposeTests.swift` pins it.
- **Info.plist.** Added `CFBundleInfoDictionaryVersion` (6.0), `NSHumanReadableCopyright` (the holder named in `LICENSE`) and `LSApplicationCategoryType` (`public.app-category.utilities`). The bundle identifier is unchanged and a test says so.
- **Stop is never behind a slow app.** At launch the system-wide Accessibility timeout is 0.25 seconds (`AXBudget.systemWideSeconds`). Explicit per-element timeouts are unchanged. `focusIsSafe` has a 0.05 second timeout, and `inspectorField` has 400 milliseconds for the whole walk and the container check (raised from 150 for Keynote and Pages, which have deep windows), walks the right-hand side of the window first because that is where an inspector sits, and refuses when it runs out. In the Stop path, listening and the agent end first (`voice.cancel()` and the new `AgentExecutor.halt()`, which talks to no other app), menus close next (`AgentExecutor.cancel()` calls `halt()` and then closes any menu Proxa opened), and the updater is told last, in `stop()`. The three phases run through `core/StopSequence.swift`, which records the order, and `tests/StopOrderTests.swift` checks the recorded order by behaviour as well as by reading the source. No Stop control was removed or weakened: the button, the menu item, the spoken word, the wake phrase and the global shortcut all still reach `stop()`. The audit said nothing relied on a longer default; that is only partly true. The files that call Accessibility with no per-element timeout of their own, and so now get 0.25 seconds where they used to get the system default, are `AgentClose`, `AgentField`, `AgentNotesTrial`, `AgentScroll`, `CanvaDownload`, `CanvaReplacement`, `HighlightedButton`, `LivePointerEvidence`, `NativeSearch`, `PromptField`, `SnapshotReader` and the press and set calls in `AgentPointerNative`. A press that takes longer than 0.25 seconds to return now comes back as a timeout. Those call sites treat a non-success status as a failure or check afterwards, and none retries, but a slow app could now show a failure for an action that did happen. That is the thing to watch on a real Mac.
- **Updater off the main thread.** `hdiutil` attach and detach and `spctl` are run by `UpdateChildren`, with a timeout (120 s attach, 30 s detach, 60 s assess), and the engine calls them off the main thread. Stop ends a running attach or assess at once. A detach is never ended by Stop, so nothing is left mounted. A helper that times out or is ended is "unknown", never "failed" (`UpdateChildren.Outcome`): at launch the sweep moves and deletes nothing when either copy's Gatekeeper answer is unknown, and an install still treats unknown as a refusal. Every failed or timed-out mount is followed by a detach attempt, and the working folder, with its marker, is removed only after that attempt and only when the mount point is no longer a separate volume. Stop is read under the lock before a helper starts, so a mount that is just starting is not missed. The mount, the facts checks and the start of the copy honour the cancel flag; `copyItem` itself, the hash between reads aside, cannot be interrupted. The launch sweep now runs off the main thread (`UpdateEngine.sweepInBackground`, as the engine's one piece of work, so an install or check waits its turn), and after three launches in a row with an unknown answer Settings shows one plain line saying the update could not be checked and nothing was changed. The count is in `proxa.update.unknownLaunches`. Each helper kind has its own abort count, so ending a mount or an assessment cannot end a detach. The delete of a staged copy looks at the folder again, on the queue, immediately before it deletes. The hash, signature, copy and facts steps run in `UpdateOffMain`, which sets a flag when the task is cancelled, and the hash stops between reads. The delete of a staged copy or a download folder is queued on a background queue, and anything still there at quit is removed by the next launch's sweep. What is verified, and every signature and manifest check, are unchanged. The launch sweep still detaches a leftover mount on the main thread, now with a timeout. `FileManager.copyItem` of the update cannot be interrupted, so a Stop during the copy waits for the copy and then discards it.
- **Chunked reads.** The loopback reader (`LoopbackHTTP.swift`) and the updater's release and manifest fetches read bodies in the chunks the system delivers, with the same size caps and with cancellation. The updater's DMG download already used a download task, so the byte-at-a-time loops were the two small fetches, not the DMG.
- **Activity history.** Each command no longer encodes and stores up to 2,000 records on the main thread. The list is capped at 2,000 as it grows, saved on a one second quiet period (never more than ten seconds after the first unsaved change), and always at quit, on the hourly timer, when the history page opens and on every explicit edit. A force quit or a crash can lose up to the last second or so of labels. They are action names only.
- **Live captions.** Captions of Mac audio stop on their own after five minutes with no words recognised, or after one hour, with a notice on screen, to VoiceOver and spoken (unless VoiceOver is on or the smoke launch is running). The window then has a Close button and a Start again button.
- **Wake listener.** The timer has a tolerance and the facts are read once per tick. It runs every half second normally and every ten seconds (with a wide tolerance) while the screen is locked, the displays or the Mac are asleep, a meeting is live, or Low Power Mode has paused it by the person's choice. Listening is never released for idleness: a person who cannot touch the Mac must never be stranded, so a first version that released the microphone after six quiet hours was removed. The microphone comes back by itself, with no input, on the unlock, display wake, system wake or power notification, which re-arm at once and not on the slow tick. The Low Power notice is said only while the pause is what blocks listening (not with Always listen off, not behind sleep), and shown without speech in a live meeting. Low Power Mode does nothing by default. "Pause Always listen in Low Power Mode" is an off-by-default choice under the Always listen row in Settings; when it pauses, Proxa shows and speaks one notice (not spoken when VoiceOver is on), and resumes when Low Power Mode ends. `WakeArmer.swift` has no timer of its own, so it needed no tolerance.
- **Other.** The `-O` build exposed one lifetime hazard that is now fixed: the keyboard layout bytes in `AgentWideNative.layout` are held with `withExtendedLifetime` through the translation loop. Secure-field checks in `DirectControlFlow`, `PointerDriver` and the browser reader now treat an unreadable or timed-out subrole as secure (`core/SecureSubrole.swift`). The next screen command no longer divides by zero with no displays. The prompt trim halves over the control count (`AgentPrompt.largestFit`) instead of dropping one control and rendering again, with the same limit and ranking. The hourly timers in `main.swift` and `UpdateController.swift` carry a tolerance.

## Unattended session | main at a41f0a8 plus the wrap-up documents | not released, not installed

21 December 2026. This entry records the state of `main` after one long session in which nobody was at the Mac. It is not a build that was released or installed. The installed app is untouched and the version constant is unchanged: `apps/macos/Info.plist` still says 0.119.2, build 127. The commit that adds this entry changes documents, `tools/sbom.sh` and one line of `test.sh`. It changes no Swift file.

What landed on `main` in the session, each checked only by automated checks: app-aware dictation with a 40 case formats suite, overrides and snippets; planner packs, follow-up answers and risk wording; the always-on foundations, an encrypted memory store and a login item offer; the release checks (injection suite, Stop matrix, log hygiene, threat model, software bill of materials); the meetings core and meeting panel; the guide loop; presence states; loop continuity and routines; the Experimental Settings switches and the local model picker; the wake gate logic, where the native listener is a stub, and memory learning; wider actions (press, menus, shortcuts, typing) behind `proxa.agent.act.wide`; and the optional Claude planner behind `proxa.planner.cloud`. Every one of these switches is off by default.

This commit also corrects `docs/Security.md` (saved spellings are plain text in `vocabulary.json` and seven days of activity labels sit in preferences, so the encrypted memory file is not the only store), brings the support, privacy, accessibility and first-run documents up to date with wider actions and the cloud planner, makes `tools/sbom.sh` regenerate the Claude API row so `docs/SBOM.md` can be rebuilt without losing it, adds `tools/sbom.sh --check` as the last line of `test.sh`, and puts a hands-on order at the top of `docs/ManualTests.md`.

Checks on this tree: `./test.sh` exited 0 with 17014 core checks passed, 40 dictation format cases with 0 protected-token changes, 72 injection fixtures with 0 unrequested actions, 846 Stop matrix cases, 6006 wake gate utterances with 0 false wakes and 0 missed, the cloud planner check, log hygiene over 302 Swift files with 0 unlisted log calls, and "SBOM current". `./build.sh` to a new path exited 0. `codesign --verify --strict` reported the bundle valid and satisfying its designated requirement, and `Proxa --smoke` exited 0. The signature is ad hoc. The build was not launched as a user would, and the installed app was not run or replaced.

Not done: no microphone, Accessibility, real app or network use was involved in any of this, so none of the features above has a live result. The score is unchanged (`docs/Readiness.md`, "Unattended build session"). The hands-on list is `docs/ManualTests.md`, "Start here when you are back".

## Build 127 | Spotlight path recovery

A live file lookup exposed a gap in the synthetic checks. Spotlight found the generated file and its same-named folder, but the query-level accessor returned no paths for either result. Proxa now asks each NSMetadataItem for its path. An incomplete path set still fails closed. File ownership, path, viewer, alias, executable and on-disk identity checks are unchanged.

Run `tools/check-agent-files.sh` only on an indexed test Mac. It creates a random directory and one fictional text file under Downloads. It waits for Spotlight, verifies the exact path, excludes the directory, clears the result and checks that an open proposal no longer resolves. It does not open the file. An unavailable index, missing access or slow indexing can fail the check. The test calls the real adapter directly and cannot establish voice routing, reviewed handoff or viewer arrival.

## Build 126 | Clock compatibility and Chrome privacy findings

Both build 125 GitHub jobs passed the test script and then failed compiling the app on macOS 15. The wait polling loop now names ContinuousClock explicitly. Its deadline, cancellation and observation rules are unchanged.

Separate blank Chrome profiles exposed neither AXPrivateBrowsing nor AXIncognito. The Incognito window had a distinct title and toolbar button. A missing warning string is not evidence of ordinary browsing. Do not enable generic capture based on English labels. Chrome's installed scripting dictionary describes an explicit window mode. A future permission-aware adapter needs to bind the reported mode to the same process, window and tab before and after reading. Do not prompt for Automation silently or treat a refusal as permission.

## Build 125 | Stable window trials and bounded execution

The Finder probe verifies the unique fixture name during binding and keeps the same process, window, AX handle, focus, folder and display evidence during movement. An exact document path cannot degrade to title evidence. Only readback can be retried. It passed three consecutive move and restore cycles in one disposable folder with 15 controls in a partial overview. All ten temporary Finder windows from these checks were closed after verifying their single tab and test file. No personal documents were opened.

Notes refused one empty-field preflight and then passed exact entry and cleanup on a fresh trial. Result counts remain unconfirmed. Chrome verified the new web area and exact search URL in the isolated profile in 1.38 seconds. Chrome still did not expose ordinary browsing status. This is not proof of a general Chrome inventory or live voice control.

The DEBUG fixture verified a wait by control ID, pointing, cancellation, identical replacement rejection, 100 focus changes with zero stale presses and zero setup retries, move, resize, zoom, three restores and exactly one intentional press. Named waits report detection only. The eight second authority limit applies even if a longer wait is requested. No observation grants a subsequent press.

The executor also includes reviewed draft edits limited to a small, focused TextEdit document with a supported but empty AXDocument. The original selection and full content must match. Clear requires all text already selected. A reviewed Finder close requires a proven single tab and exact folder URL. This Mac did not supply the URL. These adapters have synthetic evidence only. Never treat a refusal as successful execution.

10,291 core checks passed with integration fixtures. The release passed signing, notices and smoke. Synthetic Stop passed 100 idle and 100 working checks. The generated speech suite returned 10 for the unconfirmed General wake phrase. Both Drive speeds recognised Stop and Proxa stop. No physical microphone trial was run.

## Build 124 | Live application checks

Use a signed DEBUG copy and run `tools/check-agent-live.sh /path/to/Proxa.app finder`, then repeat with `notes` and `chrome` separately. The trials do not record microphone input. Finder creates a disposable folder and a fictional file. Notes requires an empty toolbar field. Chrome uses a dedicated temporary profile and sends only the query “dogs” to Google. None of these tests proves spoken end-to-end execution.

* Finder omitted AXDocument and another window had no title. The trial now checks the fresh folder, its inode, unique random name, focused AX window and Window Server identity. One development run moved and restored the exact frame. Repeats failed during preflight or undo preparation. An unavailable child attribute now leaves a partial overview with 15 controls on this machine. A partial inventory cannot authorise a write. Independent frame evidence can support window operations.
* Notes entered and read back the exact test string and verified an empty field after cleanup twice. Initial cleanup was withheld and the matching sample was cleared separately. No reliable empty-results status was available.
* Chrome changed web area within the same window and verified the exact search destination three times per trial. Ordinary browsing could not be established from AX privacy metadata, so the general reader stayed disabled. This tests a profile-specific transport, not the full executor.
* Added application identity and visible-window checks, one-based window choice and reviewed View menu toggles. App and menu dispatch remain developer steps. Their policy fixtures are not live proof.
* The signed build passed 10,290 core checks, integration fixtures, smoke, signature and notice checks. An independent native fixture rejected all 100 stale targets and verified move, resize, zoom, three restores and one press. Generated Drive speech recognised both stop phrases. General recognition cancelled on a variant, so the exact speech suite returned 10.

## Build 123 | Verified native actions

The executor binds an operation to one process birth time, one inventory generation, one window and display layout, and a cancellation token. Before acting it compares a fresh inventory and, for a native button, compares AX identity, role, labels, frame, native ancestry and the visible hit. A review cannot override a blocked tier. Changing focus, speaking again or pressing Stop can invalidate a pending review. Observation retries do not resend effects. A changed label proves only that control transition. It does not establish that a whole workflow finished.

| Area | Implemented | Limits |
| --- | --- | --- |
| A9 | Single-use permit, point, control label read, screen description, restricted navigation press, result checks and one geometry restore | No arbitrary click, text insertion, menu, drag or unsupported operation fallback. A press needs a known verifiable label transition. |
| A10 | Position, size, display, window zoom, minimise, full screen, guarded next or previous Space and scrollbar writes | The Space observer can verify a change and disappearance of the old window on one display. Numbered Spaces and Mission Control are unavailable. Window zoom does not magnify document content. An inaccessible scroll extent refuses a numeric move. |
| A11 | Spotlight name search, identity checks and reviewed viewer or Finder handoff, native search entry and reviewed Chrome navigation | Live file and web actions remain unproven. The generic reader excludes Notes, which retains its existing scoped search flow. A supported native field must already be available. Chrome must prove ordinary browsing and show the expected destination twice. |
| A12 | DEBUG build flag, wake-addressed developer steps and disposable fixture | The developer route uses the same checks and refuses unsupported operations. No release command for raw steps. |

Build a fresh developer copy with `PROXA_AGENT_DEBUG=1 PROXA_SIGN_IDENTITY=development ./build.sh /private/tmp/ProxaAgentTrial.app`. Run `PROXA_TEST_ZOOM=1 tools/check-agent-action.sh /private/tmp/ProxaAgentTrial.app` with the fixture in front. In a DEBUG Self-drive session try “Proxa, run step move window left”, “Proxa, run step undo” or “Proxa, run step describe screen”. Control indexes are zero based and expire with the inventory. File and external navigation requests cannot use spoken approval. Existing direct commands retain their separate routes.

The first DEBUG compile overlapped a source edit. A test attempted to mutate immutable evidence and was corrected. Foundation shortened /private/tmp to /tmp, so the harness compares the canonical path using realpath. A nested tiling menu initially made ordinary window inventories partial. The reader now excludes only the window's own verified full-screen button. A fixture that only claims the subrole still yields a partial inventory. Early runs failed before all 100 observations, including one at 22 changes. The harness now waits for activation and a distinct AX focus after each change. It can retry preparation before a test event, never an action. A standard window passed the full run with one preparation retry. Dedicated zoom was unavailable, so the fallback fits the usable display area. No microphone, personal documents or external searches were used for these trials.

The final signed DEBUG run with standard window buttons and PROXA_TEST_ZOOM=1 passed pointing, Stop revocation, an identical-looking replacement, 100 live focus changes with zero stale presses and zero preparation retries, move, resize, zoom, three exact restores and one independently counted press. These are real AX calls against fictional controls. The test invokes the executor directly. It does not measure speech recognition.

The final ./test.sh passed 10,269 core checks and integration suites. The development-signed release configuration passed strict verification on the host, notice comparison, smoke and 200 synthetic Escape trials. Working revocation p95 was 0.011 ms. A sandboxed signature check could not access signing trust. Both binaries passed outside the sandbox. Only the DEBUG binary contained the action test and developer command strings. Generated speech exited 10. Drive matched bare Stop and exact Proxa stop at both speeds. General cancelled on a variant before the full wake wording was confirmed.

## Build 122 | Proposed actions and risk checks

A8 adds 52 typed operations. Use AgentStep.decode for incoming bytes. It checks the 16 KiB limit, integer syntax, tuple arity and argument bounds. A proposal carries a snapshot generation and cannot grant approval. RiskTier.assess requires separate local evidence for the exact proposal, current process, window, cancellation token and secure input state. Sensitive name checks run on AXTitle, AXDescription and AXHelp before masking. Only the preferred masked name and highest risk survive. An unfamiliar press requires review even if its name looks harmless. No executor or planner is enabled by this change. Resource resolution, form inspection, shortcut policy, verified navigation and trusted review still need live integration.

./test.sh passed 10,219 core checks and the integration suites. A hundred synthetic wrong-process cases do not count towards live focus changes. The development build, strict signature, bundled notices and smoke passed. Synthetic Escape had zero failures in 100 idle and 100 working trials. Working revocation p95 was 0.018 ms. Generated speech exited 10. General cancelled on a variant before exact wake wording was confirmed. Both Drive speeds matched the exact phrase. No microphone trial.

The disposable control test initially missed Volume, then missed the selection change. Its fixed eight second timer could race the model. Signalling after a verified hit passed once, then the next run lost focus. With a key window and field readiness signal, three consecutive signed trials located Volume, pointed, rechecked the hit and rejected the old selection. The fixture contains fictional text and does not click. These trials do not establish behaviour in third-party apps.

## Build 121 | Read-only window descriptions

A1 preserves the local wake-addressed button patch. Its 9,759 checks, signed smoke and GitHub run 50619338770 passed. Share remains outside the direct navigation allow-list and requires review. No live Share press. The original checkout was archived on archive/pre-sync-spoken-button before fast-forwarding.

A3 to A7 introduce bounded generation-scoped inventories, ranking, masking, path diffs, paged AX discovery, menu inspection, a signed Chrome reader and event invalidation. The first consumer is “Describe this window” in Drive. The spoken summary uses role counts and focus. The card separates quoted control labels from the summary. No screen content goes to a remote model. The inventory cannot authorise a press. Hidden branches and truncation prevent absence proofs. PromptField's existing click and suggestion proofs remain strict. The generic reader pages through 32 children at a time under 650 ms and keeps at most 150 controls. Live Chrome discovery requires affirmative non-private AX metadata, a matching in-process address fingerprint, signed app, normal title and matching area. It can refuse Chrome when those attributes are unavailable. The web tests are synthetic. Public page node counts below are independent of this reader.

The AX observer invalidates immediately and coalesces change notifications for 100 ms. Host notification support varies. The card checks focus and binding twice a second and expires within eight seconds. A host that changes a label silently without changing focus can leave an outdated label until expiry. No label is dispatched. Menu resolution is read-only. No new package, model or copied code. See ReferenceStudy.md for reference comparisons and ThirdPartyNotices.txt for existing attributions.

Final local ./test.sh passed 9,792 checks plus integration suites. Development ./build.sh, codesign --verify --strict, notice comparison and --smoke passed. In --stop-benchmark 100 idle and 100 working simulated Escape events passed. Idle revocation median, p95 and max were 0.004, 0.010 and 0.032 ms. Working revocation was 0.010, 0.017 and 0.024 ms. Working full events measured 2.617, 4.692 and 27.682 ms. Generated check-speech.sh returned 10 for the existing early General variant. Drive matched bare Stop and exact wake Stop at both speeds. This excludes physical microphone and hardware key latency.

The signed tools/check-control-goal.sh fixture found the native button, masked the focused field, observed a selection change, rejected the old binding and accepted the new binding. Final successful run measured 7.45 ms for onset and 15.26 ms for discovery. Earlier runs missed a selection event and a cold focus sample. The first generated overview trial overlapped another fixture and failed its focus or configuration guard. Running the same DEBUG executable alone passed the changed selection, overview, continued listening, exact Stop and 550 ms delayed closure checks. The overview appeared 27.37 ms after the final transcript and Stop dispatch took 1.41 ms through cleanup. Generated audio, no narration or microphone. The overview test can be repeated with tools/check-control-goal.sh --speech-overview.

## Phase A | Structural window measurements

20 December 2026, Apple M4 Pro, macOS 27.2, Swift 6.4. The user authorised bringing each app forward. The standalone tools/check-ax-walk.sh probe reads structure and focused role metadata only. It verifies the front app and AX window before and after each sample. No text, individual labels, URLs, field values, audio, screenshots, clicks or project edits. Times are three consecutive walks in milliseconds, excluding setup and final checks. These are structural node counts, not usable button counts, model latency or full label scans.

| Front window | Visited | Largest child count | Walk times (ms) | Coverage |
| --- | ---: | ---: | --- | --- |
| Finder | 126 | 27 | 62.19, 17.92, 21.11 | Complete structural walk |
| Notes | 92 | 12 | 47.19, 4.59, 3.67 | Complete structural walk |
| Mail | 71 | over 8,192 | 37.32, 22.67, 22.85 | Partial, queue cap |
| Chrome, disposable local page | 41 | 6 | 12.40, 3.71, 3.48 | Complete structural walk |
| Canva public URL in isolated Chrome | 768 | 27 | 47.29, 36.45, 37.33 | Complete structural walk, no editor tested |
| CapCut | 4 | 3 | 1.40, 0.33, 0.41 | Sparse, no timeline verified |
| Premiere Pro 2027 | 4 | 3 | 0.37, 0.27, 0.27 | Sparse, no timeline verified |
| TextEdit | 153 | 31 | 74.54, 32.19, 33.41 | Partial, incomplete child enumeration |

The brief lists seven apps. TextEdit was added for comparison. Chrome used temporary profiles with forced renderer accessibility and no sync. The probe requires the disposable child PID as well as the bundle identifier. Neither page content nor the Canva login state was inspected. Private apps remain excluded from general lesson discovery. The initial system-wide focus query refused all six native checks. The probe now requires both the expected workspace PID and that app's own AXFrontmost status. Premiere refused early checks. A warm-up using a 120 ms per-read timeout succeeded before the standard 25 ms repeat above. All runs share a 650 ms total deadline and reserve 70 ms for final checks. The structural probe caps the queue at 8,192. No partial list can establish a unique actionable target.

## Build 120 | Recheck native hits and test Stop after withdrawal

The native control reader previously classified a transport timeout on an attribute read but discarded the same error from the final hit test. Now an AX cannotComplete result can repeat the full read once within the original 650 ms. The new read must still prove the focus, candidates, hit, bounds and visibility. Other errors, changed targets, browser reads and actions get no extra attempt. Seven smoke cases exercise retry success, exhaustion, expiry, disabled retry, invalid targets, permission loss and an unsuccessful second read. No third-party source, permission or licence changes. See ReferenceStudy.md for the original comparison.

The DEBUG Drive trial now dispatches recognised Stop before grading the cue. It checks listener closure, cancellation, the stop indicator and overlay removal immediately and again after 550 ms. The normal --speech trial also samples for disappearance during generated Stop audio. The --speech-stale option for tools/check-control-goal.sh changes the fixture selection again after arrival. The test requires evidence of the change in the same focused field while the cue is visible, followed by withdrawal while Drive is still listening, before feeding Stop. All audio is generated locally. This does not measure physical microphone latency or spontaneous interruption.

The original diagnostic build passed six consecutive repeats on this Mac. A preliminary stale trial passed before we tightened the order check. The stricter runs lost foreground focus or could not establish the selection change. They do not qualify as passes. The intermittent withdrawal in build 119 is still open. Do not infer that the missing timeout classification was the cause. No microphone, real actions or installation trial.

The first compilation overlapped a DEBUG edit and failed. A clean ./test.sh and development ./build.sh passed, including 9,744 core checks, integration suites, --smoke and notice comparison. Sandbox certificate evaluation failed on a separate recheck. Both installed and candidate signatures verified with codesign --verify --strict using Mac trust services. In --stop-benchmark 100 idle and 100 working synthetic Escape events passed. Revocation median, p95 and max were 0.006, 0.011 and 0.029 ms idle, 0.012, 0.018 and 0.027 ms working. Full events measured 0.143, 1.379 and 24.354 ms idle, 2.705, 3.432 and 4.650 ms working. Generated tools/check-speech.sh returned 10. Drive matched both Stop forms at both speeds. General cancelled on a variant before exact wake recognition. Paced Drive bare Stop and wake Stop measured 766.9 and 1121.2 ms from file start.

## Build 119 | Interruptible screen guidance

Drive cancels outstanding prompt, named control, semantic control and under-pointer lookups at the next speech onset. The previous cue can withdraw only its own pointer movement. This favours avoiding late guidance. Brief noise may also cancel an unfinished lookup. No new dependencies, permissions or third-party source. The ReferenceStudy.md comparison and notices still apply.

Running tools/check-control-goal.sh with --speech builds a DEBUG harness. Generated Australian speech uses the normal audio, partial and final handlers with a disposable native window and on-device model. The selection changes during the first question. The repeat must point to Volume while listening. Silence continues until the pointer arrives, then exact “Proxa stop” must clear the visible cue and close the stream. Narration is disabled. No live mic, click, physical key, external request or regular browser session.

Early runs exposed a failed final-callback focus read, a fixed Stop delay that could interrupt inference and an intermittent selection signal. The test now observes the change during speech and uses a per-process empty signal file inside its temporary fixture directory. A repeat also lost the cue before Stop and another lost foreground focus. Native semantic checks now retry a timed out Accessibility read once within the original 650 ms, starting again from focus. The final five generated trials rejected stale evidence and reached Volume in 1.46 to 1.62 seconds after transcription. Four passed through exact Stop. One lost the cue before the Stop callback without logging a timeout. The cue loss remains unexplained. The harness exits at that assertion before running the Stop handler. Keep live acceptance open.

Local ./test.sh passed 9,744 core checks and the integration suites. Signed smoke, strict signature and bundled notice comparison passed. The signed native check captured selection and pointer in 7.11 ms, found Volume and rejected the old selection. The lesson ring interruption and keyboard focus check passed. All four generated check-drive-sequence.sh scenarios passed with simulated actions and up to 8.32 ms to restart listening. This excludes transcription and inference.

Final signed --stop-benchmark passed 100 idle and 100 working simulated Escape events. Revocation median, p95 and maximum were 0.004, 0.013 and 0.043 ms idle and 0.008, 0.013 and 0.020 ms working. Full working events measured 2.639, 3.992 and 4.825 ms. The generated check-speech.sh suite returned 10. Drive matched both Stop phrases at both speeds. General mode cancelled on an earlier variant, leaving exact wake recognition unconfirmed. No physical Stop timings or noisy room trials.

## Build 118 | Keep guidance on the intended control

Continuous Drive binds a short-lived Accessibility sample at speech onset. Named guidance, prompt lookup and semantic suggestions check the focused window, control, role, Chrome web area or native text selection offsets. The local classifier still receives only a goal and eligible control names. Named and square button resolution and follow-up button approvals now carry the focus check to dispatch. Notes and other dedicated native Search cues retain their separate proof. Chrome editor binding shares the onset sample. Unknown focus can block a request, including when Chrome’s address bar is focused. Existing guidance app exclusions now also affect resolved button clicks. No new licences, packages or third-party source. The earlier comparison in ReferenceStudy.md applies.

Two cold native fixture runs failed to capture selection. A diagnostic measured about 40 ms on the first attempt, then three short timeouts and sub-millisecond warm reads. Drive now prepares the Accessibility connection with an app role request off the main thread at startup and activation. This supplies no evidence for later dispatch. Native pointer capture keeps priority within the shared 24 ms deadline. The role request can still be in progress when a user speaks immediately.

tools/check-chrome-focus.sh passed on this Mac with an isolated Chrome child, two local pages with identical buttons and forced renderer accessibility. The window stayed the same and the observed web area changed. No regular Chrome profile was targeted. This checks the reader independently of live speech. The fixture initially lacked the selection reader conformance, which now lives in AXSelection.swift. The native fixture initially used the wrong NSText setter and now uses the SDK property.

tools/check-control-goal.sh passed three times with the signed app. Calling bindSpeechTarget without microphone input took 5.11, 5.94 and 6.67 ms including pointer and native selection evidence. The local model found Volume, the pointer appeared and the hit was verified again. After a scripted selection change in the same field, the old proof failed and the new proof worked. --lesson-ring-check passed retargeting, interruption and keyboard focus. Generated Australian control goals and Chrome searches passed three of three each. One goal retained the right meaning with different wording.

./test.sh passed 9,744 core checks and integration suites. ./build.sh, strict signature, notices, --smoke and --stop-benchmark passed. For 100 idle and 100 working simulated stops, revocation median, p95 and maximum in ms were 0.005, 0.011, 0.030 and 0.010, 0.020, 0.029. Full events took 0.128, 0.334, 7.650 and 2.667, 7.032, 28.370 ms. tools/check-speech.sh exited 10 for safe variant cancellations in General at both speeds and the generated wake sample. Drive matched the exact wake phrase. No physical microphone, pointer press or user account trial. Sampling can miss changes that revert between checks and navigation that reuses the same page and focus identities.

## Build 117 | Find a control by purpose

Continuous Drive accepts a short goal question. Apple Foundation Models classifies up to 20 short button, checkbox, radio or menu button labels locally. No screen values, images, URLs, window titles or tool access enter the model. The Mac retains the original Accessibility identities in memory and checks the full candidate list, focus, window, ancestry, geometry, active app and centre hit before pointing. A fresh speech onset cancels pending selection. Stop cancels the task. A timeout drops the request after eight seconds. A suggestion cannot grant a click. No new third-party code or dependency. The existing Clicky pointer adaptation and notice remain in place.

The first model trial guessed Font Size when Page Size was also present. Added shared-word ambiguity rejection and a second pass in reverse order for multiple options. Repeated the five fictional cases in tools/ControlGoalCheck.swift using swiftc with apps/macos/TaskMatcher.swift. Three matches and two abstentions passed. Final classifier times ranged from 0.40 to 1.23 seconds, excluding speech and window inspection. Two model passes cannot guarantee correct interpretation. A stable wrong suggestion remains possible.

tools/check-control-goal.sh launched a disposable native window with Crop, Volume and Rotate. The signed build selected Volume for a louder sound, checked its centre, placed the Proxa pointer and verified the target again. The separate --lesson-ring-check verified retargeting, visibility, cancellation and keyboard focus. No app content, microphone, physical click or network search was used. The native test calls the resolver directly. Live spoken guidance in an everyday app remains unverified.

tools/check-drive.sh --control-goals-only initially matched two of three generated Australian questions. The third used “leads me” for “lets me”. After handling the question frame, three of three preserved the expected goal, one with different wording. The separate --chrome-search-only run passed three of three. No task was dispatched by either file test.

./test.sh passed 9,744 core checks and the integration suites. ./build.sh, strict signature verification, notice comparison, --smoke and --stop-benchmark passed. Across 100 idle and 100 working simulated stops, revocation median, p95 and maximum were 0.004, 0.009, 0.034 ms and 0.007, 0.012, 0.015 ms. Full events were 0.121, 0.200, 4.111 ms and 2.498, 4.611, 23.791 ms. tools/check-speech.sh exited 10. General cancelled on a recognised variant before exact wake confirmation in the generated sample and both playback speeds. Drive matched the exact phrase at both speeds. Physical microphone latency was not measured.

## Build 116 | Drive search, visible controls and teaching voice

Self-drive accepts a named Chrome search or a current-app search in the same Chrome process, window and display layout. Recheck after launch lookup. The search uses one encoded URL. The active window check does not establish same-tab identity. Named native buttons require a fresh focus and window match, a centre hit and the existing pointer review rules. Web labels do not grant click permission. Prompt and control guidance uses bounded Accessibility metadata, with no input value read. Exact label matching can miss custom, unlabelled and complex layouts. See ReferenceStudy.md for the Clicky movement adaptation and the existing MIT notice.

On this development Mac, the previous installed 0.105.0 had the hidden-pointer preference set. After the approved restart, 0.110.0 ran with the 56 pt pointer window visible near the top and both microphone and Accessibility grants present. A rollback copy of 0.105.0 was kept. The signed cursor check changed destination, arrived, stopped and kept keyboard focus. The signed app reported only standard quality for automatic Australian speech. Selected Daniel locally and verified the signed app reported that choice. The in-memory voice test rendered 77,584 frames with Karen. Subjective quality is unverified.

tools/check-drive.sh --chrome-search-only passed three generated Australian requests. A one-off development harness fed generated audio through Voice, routeVoiceFinal and the Chrome launcher. It allowed only the validated dogs query, suppressed microphone restart and stopped on the workspace callback. Chrome tab controls rose from six to seven and an independent Accessibility check confirmed the foreground Google search URL had exactly one q parameter equal to dogs. This trial preceded final query guard and pointer changes. The final three audio cases passed again without network dispatch. No personal speech, broad free-form command handling, live prompt matching or real native button click claimed.

The initial settings picker failed to compile. Extracting the picker resolved it. ./test.sh passed 9,744 core checks and the integration suites. ./build.sh, strict signature, bundled notices, --smoke, --lesson-ring-check and --stop-benchmark passed. For 100 idle and 100 working simulated stops, revocation median, p95 and maximum in ms were 0.005, 0.011, 0.033 and 0.008, 0.018, 0.030. Full events took 0.128, 0.232, 4.218 and 2.570, 5.121, 5.810 ms. tools/check-speech.sh exited 10 for General wake variants at both speeds. Drive matched the exact phrase. Physical Stop latency, live prompt verification and broader screen reasoning remain open.

## Build 115 | Pause before a spoken interruption

A local comparison used three generated Karen searches with seeded noise and 850 ms of added silence before “Stop please”, “Stop now” or “Please stop”. The earlier code missed all six. Drive delivered three results to the isolated executor and General sent three to review. The updated code cancelled all six without either outcome. Both literal bus stop controls passed before and after. No real desktop action ran.

The primary reader checks a complete two-word ending in one or two timed runs against earlier speech, including a committed segment. The pause must precede the phrase by at least 350 ms. No wait is added to an existing interruption. Draft and note capture use the same timing check. Meeting audio and captions remain separate. No new recognition hints, transcript rewriting, dependencies or upstream code.

On the development Mac, ./test.sh passed 9,683 core checks including 164 new timing assertions and the integration suites. ./build.sh, strict development signature, notice comparison, --smoke and --stop-benchmark passed. For 100 idle and 100 working synthetic stops, revocation median, p95 and maximum in ms were 0.005, 0.008, 0.032 and 0.012, 0.021, 0.029 respectively. Full events took 0.126, 0.338, 7.156 and 2.708, 6.099, 6.589 ms.

tools/check-noisy-stop.sh cancelled 62 of 62 generated interruptions with no execution or review. Drive matched 12 of 12 standalone samples exactly and General matched 10 of 12. Both cancelled 18 interrupted commands and one paused bare Stop. The three new phrases used trailing silence. They were not tested under abrupt input loss or early release. tools/check-wake-recovery.sh passed. The paced practice wake fixture matched. tools/check-speech.sh returned 10 because General cancelled on a recognised variant first at both speeds. Drive matched exactly. Keep the first interrupt, never wait for a later exact reading. No physical microphone, live noise or physical Stop latency measured. Real voice and permission trials remain open.

## Build 114 | Checking the Notes suggestions panel before entry

The first post-focus panel inspection now runs in a cancellable worker. One further observation is allowed after an Accessibility transport timeout, including window count or copy. The same panel and document must remain in the expected order and the field must stay unobscured. Final synchronous checks remain mandatory. No input is retried. No new upstream code, licences or dependencies.

On this development Mac, three signed --notes-toolbar-check runs returned 4. Two entered the fictional query, independently confirmed. One of those timed out on readback and one verified entry with no trusted status. One run rejected panel metadata before entry. A separate precondition check aborted before launching the diagnostic when the test query reappeared after clearing an unfocused field. Refocusing and clearing the exact fixture restored an empty field before continuing. No note text, row content or microphone input was inspected. AXRowCount remained positive with a fictional query on the previous build. It cannot establish emptiness. No spoken transfer, verified empty result or reliability improvement claimed. Next distinguish a metadata conflict from a timeout and check focus stability under load.

./test.sh passed 9,519 core checks and integration suites including 81 panel sequences with 243 assertions. ./build.sh, strict development signature, bundled notices comparison, --smoke and --stop-benchmark passed. For 100 idle and 100 working synthetic stops, revocation median, p95 and maximum in ms were 0.004, 0.008, 0.030 and 0.008, 0.016, 0.026 respectively. Full events took 0.118, 0.272, 4.520 and 2.591, 5.559, 7.404 ms. No physical latency measurement. tools/check-speech.sh exited 10. General mode cancelled on a variant at both speeds. Drive matched the exact wake phrase at both speeds. Bare Stop, practice and rolling checks passed.

## Build 113 | Query verification and result evidence

Readback runs off the main actor. It checks the same field, focus and window before and after exact UTF-16 comparison. Notes permits two more observations only for a classified Accessibility transport timeout. Mismatches end the attempt. No press or write is replayed. After verification, an optional status read failure does not erase evidence of entry. A replaced or reopened suggestions panel is rejected. If a verified panel closes between reads, the original document, unobscured field and keyboard focus must still match. No external code or dependencies added.

On this Mac, the final development-signed --notes-toolbar-check entered and verified the fictional query on two of three trials. An independent comparison confirmed both and the fixture was removed after each. Trial three stopped at the focus window check before dispatch. The field was confirmed empty. All three diagnostics returned 4 because no explicit empty result was proven. A separate metadata check found a static child in the initial split group reporting an AXUnknown parent. The status reader rejects conflicting ancestry. After entry the accessible layout exposed no trusted empty label through the inspected groups. No document values, microphone input or real handoff to Finder were tested. Next isolate the pre-write panel failure and obtain explicit result evidence without traversing note rows.

./test.sh passed 9,519 core checks and integration suites. The toolbar suite includes 162 observation sequences, 648 decision assertions, panel replacement and closure, and absent versus rejected status layouts. ./build.sh, strict signature, notice comparison, --smoke and 200 synthetic Escape events passed. Working revocation median, p95 and maximum were 0.007, 0.015 and 0.018 ms. Full working events took 2.512, 5.859 and 6.299 ms. tools/check-speech.sh returned 10. General cancelled on a variant at both speeds. Drive, bare Stop, practice and rolling checks passed. No physical Stop latency measured.

## Build 112 | Apple Notes search on the development Mac

The installed build 111 rejected Search before entry. Notes exposed a standard main window with no keyboard focus and a collapsed Search button. A first AXFrontmost read took 22 ms against a 12 ms limit. A single press and field changes sometimes took effect despite a cannotComplete response. An unfocused field hit its padded group and a layer-zero AXPopover appeared below it after focus.

Build 112 accepts explicit absence of keyboard focus only for the matching Notes main window during discovery. A tightly bounded, single-child wrapper can authorise focus only. After activation, the suggestions panel must match the native popover and exact pinned document, leaving the control clear. No suggestion text is needed. Press, focus and query dispatch are never replayed. Only a timed-out hit test can retry readback. A mismatched binding immediately returns uncertainty. The toolbar diagnostic prints stage names only alongside the existing outcome. No third-party code added.

Live --notes-toolbar-check used a fictional query on this Mac. Earlier attempts either stopped before typing or could not verify a completed write. The signed candidate using AXWindows verified three consecutive entries with separate exact comparisons. After the final stricter mismatch check, the signed app entered the exact query but reported uncertainty during readback. Independent comparison confirmed entry. The fixture was cleared and the field verified empty. The diagnostic exited 4 because no explicit empty status was proven. No Notes contents, speech or cross-app transfer tested. Next isolate readback failure, retest collapsed Search and verify the empty state before offering Finder.

Local ./test.sh passed 9,519 core checks and integration tests including 84 focus combinations, wrapper, popover and native toolbar cases. ./build.sh, strict signature, bundled notice comparison and --smoke passed. --stop-benchmark passed 100 idle and 100 working simulated Escape events. Working revocation median, p95 and maximum were 0.010, 0.023 and 0.026 ms. Full working events took 2.712, 6.850 and 7.942 ms. tools/check-speech.sh returned 10. General cancelled on a variant at both speeds. Bare Stop, Drive, practice and rolling checks passed. No live microphone or physical Stop trial.

## Build 111 | Interrupting a command by voice

The independent General monitor accepts the exact wake pair followed by “please” or “now”. It can join a confirmed name to the next segment within the existing timing limits. Only cancellation leaves the monitor. Extended and interrupted speech cannot earn standalone credit. No changes to command dispatch, third-party code or dependencies. Removing punctuation from the helper did not improve either wake fixture and was discarded.

On this Mac ./test.sh passed 9,519 checks including 68 new cases and the integration suites. ./build.sh, strict signature, bundled notice comparison and --smoke passed. For 100 idle and 100 working simulated Escape events in --stop-benchmark, working revocation median, p95 and maximum measured 0.006, 0.015 and 0.029 ms. Full working events measured 2.320, 2.975 and 4.357 ms. These exclude speech and physical controls.

tools/check-wake-recovery.sh passed six injected failure and recovery cases. tools/check-noisy-stop.sh cancelled all 56 generated interruptions on both runs. Each mode had 15 interrupted commands, one paused search and 12 standalone samples. No interrupted request executed or went to review. Drive reported 15 unconfirmed cancellations for interrupted commands. Standalone exact recognition was 12/12 in Drive and 10/12 in General. tools/check-speech.sh exited 10. General cancelled on a variant at accelerated and paced speeds. Bare Stop, Drive, practice and rolling checks passed. No live microphone, physical Stop or cross-app actions tested. Next measure human speech during playback and verify cancellation before any desktop effects.

## Build 110 | Search observer compatibility

Both GitHub jobs for 1b5f9dc passed ./test.sh but failed ./build.sh because the runner compiler required an experimental flag for isolated deinit. Version 0.104.1 schedules fallback removal of the retained observer on the main actor without capturing the dying watch. Explicit detach remains synchronous. No new dependencies.

The local ./test.sh run passed 9,451 core checks and integration tests. ./build.sh, strict signature, notices, --smoke and 200 simulated Escape events passed. Working revocation median, p95 and maximum were 0.009, 0.016 and 0.028 ms. Full working events measured 2.597, 5.554 and 29.029 ms. tools/check-speech.sh exited 10 for the same General wake phrase variants at both speeds. Bare Stop, Drive, practice and rolling checks passed. Live tests remain open as for build 109. MVP remains 44%.

## Build 109 | Reusing a local search

An explicit spoken choice can carry a query to another local app once. An Accessibility observer revokes the offer on delivered value, focus and focused-window changes. Field destruction and window movement or resizing are observed where supported. Registration has a time budget between calls. Unsupported required notifications lead to a full request instead. No event text is read. Result status is checked again before launch, not continuously observed. The original expiry applies to destination actions. No new third-party code.

On this Mac ./test.sh passed 9,451 core checks and the integration suites. ./build.sh produced a development-signed app. Strict signature, bundled notice comparison, --smoke and --stop-benchmark passed. For 100 idle and 100 working simulated Escape events, working revocation median, p95 and maximum were 0.013, 0.019 and 0.029 ms. Full working events measured 2.906, 7.098 and 8.357 ms.

tools/check-speech.sh exited 10. General cancelled safely on a variant of “Proxa stop” at both speeds. Drive, bare Stop, practice and rolling checks passed. No live microphone, physical Stop or real app handoff tested. Next verify edit and revert, focus away and back, slow launch, Stop and a successful choice in Notes and Finder. Notification support and latency remain unverified.

## Build 108 | Search after app activation

A newly launched local search waits up to two seconds for a stable window inside the existing sequence deadline. A current-app search keeps the window and display binding from speech onset. Before targeting a toolbar, Proxa checks for the same control twice. A missing control can appear later. An ambiguous, replaced or lost control ends the attempt. After a single Search button press, read-only checks wait for the field and reject unrelated focus changes. No query write is retried. A nested results group cannot hide conflicting text and trigger a false offer to search elsewhere. No external code or dependency added.

On this Mac ./test.sh passed 9,430 core checks and the integration suites. Synthetic checks covered delayed window creation, timeout, focus changes, delayed reveal, replacement controls, duplicate targets, nested result conflicts and isolation of unlabelled content. The development build passed strict signature, notice comparison and --smoke. In --stop-benchmark all 200 simulated Escape trials passed. Working revocation median, p95 and maximum were 0.010, 0.020 and 0.042 ms. Full working events measured 2.629, 6.906 and 16.867 ms. No physical input or desktop effects were timed.

tools/check-speech.sh returned 10. General cancelled on a variant at both speeds. Drive, bare Stop, practice and rolling checks passed. Accessibility was unavailable. Next test cold launch into Notes, a delayed Search reveal, a moved window, Stop while waiting and a spoken transfer after an explicit empty result. No live searches or microphone trials were run.

## Build 107 | Interrupted command audio

After the first buffer, a gap of at least 1.2 seconds invalidates a command regardless of loudness or whether a key is held. A per-capture latch also detects gaps at the audio tap and observes configuration changes on the matching AVAudioEngine. The callback defers teardown to the main actor. A queued Stop can still interrupt. Other interrupted text cannot execute. Drive discards pending link and result choices and uses the existing retry path. The real microphone adapter checks grants during capture, at release and on final delivery. No new dependency or borrowed code.

On this Mac ./test.sh passed 9,417 core checks and the integration suites. The fresh development build passed strict signature verification, notice comparison and --smoke including synthetic engine notifications, stale selections and recovery. tools/check-drive-sequence.sh initially failed at the link step because the simulation had no result binding. It now supplies a fictional search at speech onset and consumes the pending destination once using the dispatch guard. Search result validation is simulated. All four scenarios passed on rerun. The 24 internal command restarts and four silence renewals took at most 7.346 ms. These exclude real microphone startup and desktop effects.

tools/check-noisy-stop.sh passed all 44 generated interruptions. Standalone exact counts were 12/12 in Drive and 10/12 in General. tools/check-speech.sh returned 10 because General cancelled on a variant at both speeds. The signed --stop-benchmark passed 100 idle and 100 working Escape trials. Working revocation median, p95 and maximum were 0.011, 0.020 and 0.025 ms. Full working event times were 2.697, 7.102 and 8.483 ms. These exclude physical input, recognition and Accessibility work.

Next test real microphone disconnection during a quiet phrase and a Chrome follow-up. Verify permission withdrawal, reconnection, Stop and a fresh command without replay. Same-format hardware switches without a reported configuration change or detectable gap remain unverified. Live Chrome requires Accessibility access.

## Build 106 | Compare Stop on identical audio

The first interruption still cancels immediately. The file diagnostic now records which reader interrupted, flags wake suffixes and separated Stop segments, and never prints the transcript. Use tools/check-speech.sh with a signed app path to compare the same two bundled Australian samples across General and Drive on macOS 26. Paced input makes each block available only after its duration. Times start at file input and include spoken words. They do not measure latency after speech or physical microphone closure. Rolling captions check final text only. No new dependency or external code.

On this Mac the first test run was invalidated by a concurrent source edit. The fresh run of ./test.sh passed 9,288 checks and integration suites. ./build.sh, strict codesign, bundled notice comparison and --smoke passed. The signed speech diagnostic returned 10. Both speeds matched bare Stop in both modes. For Proxa stop the primary General reader cancelled on a variant at both speeds. Drive matched exactly at both speeds. Practice, rolling, time and editor checks passed. Do not wait for a later reader or promote a variant to exact evidence.

tools/check-noisy-stop.sh passed all 44 generated interruptions without execution or review. Drive matched 12 of 12 standalone phrases exactly. General matched 10 of 12. Input loss and immediate release both cancelled without exact wording. Both paused searches cancelled, as did 18 commands interrupted mid-sentence. Literal bus stop, Chrome and competing words passed. Live noise, microphone and device removal remain untested.

The signed --stop-benchmark passed 100 idle and 100 working synthetic Escape trials. Times below are milliseconds. Physical keys, speech, Accessibility calls and observed desktop effects are excluded.

| Stage | Median | p95 | Maximum |
| --- | ---: | ---: | ---: |
| Idle revocation | 0.005 | 0.009 | 0.038 |
| Idle full event | 0.120 | 0.385 | 5.366 |
| Working revocation | 0.011 | 0.019 | 0.026 |
| Working full event | 2.885 | 7.228 | 26.651 |

Next compare real microphone release and natural trailing silence with the same speaker. Keep the unconfirmed cancellation path and verify the next request runs exactly once.

## Build 105 | Screen changes during browser actions

Space and display changes invalidate pending Canva links, browser lesson lookups, reviews and paused work. A spoken request tied to the previous screen expires even if the transcript arrives later. A changed lesson cannot silently become a plain search at dispatch. Late guide timers cannot reopen the panel across a screen change. The handlers withdraw stale grids, hints and browser feedback. Ordinary launches and passive Drive listening remain available. No external code or dependency added.

On this Mac ./test.sh passed 9,276 core checks and the integration suites. The development build passed strict codesign verification, bundled notice comparison and --smoke with simulated Space and display notifications, stale approval, paused callbacks, lookup interruption and cue isolation. In --stop-benchmark 100 synthetic Escape trials had zero failures and software p95 of 0.009 ms. In 100 working trials revocation p95 was 0.016 ms and maximum 0.032 ms. Full event p95 was 6.794 ms and maximum 24.447 ms.

tools/check-speech.sh returned 10 on both runs. The accelerated general wake phrase cancelled safely on a variant. Bare Stop, practice and rolling checks passed. Test real Spaces and display changes during a live Chrome lesson after Accessibility access is available. Physical keys and microphone Stop remain unverified.

## Build 104 | Browser guide evidence

Previously the guide advanced when Chrome became active. Matching Google, YouTube and News lessons now check the signed app, window and display, focus, web area and provider. Google and YouTube require a matching query and visible result. News requires two distinct, non-overlapping headlines. The check compares two samples at least 200 ms apart within an eight second deadline. It retains no result text in activity history. The search fields now pass literal terms directly to reviewed browser actions. No new dependency or borrowed code.

On this Mac ./test.sh passed 9,276 core checks and the integration suites. Synthetic browser tests covered all three providers, literal plus signs, mismatched and duplicate queries, empty pages, conflicting child labels, ad markers, modal content and changed rows. The signed development app passed strict signature, notice comparison and --smoke including guide revision changes, passive rearming, timeout, stale activation and Stop. In --stop-benchmark 100 synthetic Escape trials had zero failures and software p95 of 0.010 ms. Another 100 working trials measured revocation p95 of 0.017 ms and maximum of 0.026 ms. Full event p95 was 5.683 ms and maximum was 25.132 ms.

tools/check-speech.sh returned 10. The accelerated general wake phrase cancelled on a variant. Bare Stop, practice and rolling capture passed. Existing Accessibility access was unavailable. Real Google, YouTube and News page layouts, live microphone and physical Stop remain unverified. Test loading, same-window tab changes and an interrupted lesson before scoring live acceptance.

## Build 103 | Check arrival after a Canva search

Combined Drive, separate spoken follow-ups and reviewed search links share a single handoff. The app retires the approval timer before sending the URL and accepts one workspace callback. For up to six seconds it checks the original signed Chrome process, window and screen geometry. A different focused web area must expose the exact official address and a matching title in two stable readings at least 200 ms apart. An in-memory title hash allows comparison without saving page titles. The arrival check reads no page body, selection or form values. It never retries navigation. A passive Drive restart preserves the check. Stop, new speech, app departure and Space changes cancel it. No new dependencies or third-party snippets.

On this Mac, ./test.sh passed 9,276 core checks and the integration suites. Synthetic browser fixtures covered five destinations, refusal before title access, unsuitable titles, focus swaps, private browsing and late changes. The signed development app passed --smoke, strict signature verification and bundled notice comparison. Smoke covered Drive rearming, duplicate and stale callbacks, Stop and app departure. The final --stop-benchmark recorded zero failures across 100 simulated Escape events with software p95 of 0.014 ms. Another 100 working trials measured revocation p95 of 0.022 ms and maximum of 0.025 ms. Full event p95 was 7.198 ms and maximum was 8.210 ms.

tools/check-speech.sh returned 10. The accelerated general “Proxa stop” cancelled on a variant. Bare Stop, practice and rolling checks passed. The installed --chrome-access-check returned 2 with microphone granted and Accessibility unavailable. The diagnostic requests no grants and captures no audio or page content. Live speech, physical Stop and real Chrome arrival are unverified. Test the combined command, separate follow-up and interrupted tab change after enabling Accessibility. Verify the reported outcome against the visible tab. The signature of the 0.97.0 rollback copy passed.

## Build 102 | Verify the Canva search before following a link

Previously, bringing Chrome to the front could trigger a Canva handoff even after a failed search. Drive and reviewed commands now require signed Chrome, matching window and display geometry, page focus, exact Google query and one visible result for the requested official page. The check runs before URL deduplication and the three choice limit. The follow-up uses the fixed reviewed address. A new check compares the heading, URL and frame before dispatch. Only the observation can repeat. No automatic retry sends another search or opens another link. No external dependency or copied reference code.

The app skips a previously focused Chrome web area when available and waits up to four seconds for a new page binding. The initial area can be unavailable, so this does not prove a new tab was created. Once bound, a missing heading ends the attempt. Exposed English advertising markers anywhere in the scanned visible content may reject a legitimate result. Markers absent from Accessibility cannot be verified. A handoff does not establish that the destination loaded.

On the local Mac, ./test.sh passed 9,276 core checks and the integration suites. BrowserManualCheck used synthetic Accessibility trees for all five destinations and invalid queries, mismatched focus, deceptive URLs, duplicate headings, ad markers and dialogs. The development build passed strict signature verification, bundled notices comparison and --smoke including missing and wrong early sources, cancellation and expiry token checks. The final --stop-benchmark measured zero failures in 100 synthetic Escape trials with p95 of 0.014 ms. Another 100 working trials gave revocation p95 of 0.015 ms and maximum of 0.032 ms. Full event p95 was 6.014 ms and maximum was 8.744 ms.

tools/check-speech.sh exited 10. General accelerated “Proxa stop” cancelled on a variant. Bare Stop, rolling and practice checks passed. Live microphone, physical Stop, real Chrome and page arrival were not tested. Next, verify a successful search followed by a same-window tab change and a delayed load on a Mac with Accessibility enabled.

## Build 101 | Chrome voice recognition

The general recogniser sometimes returns “Open crime”. Only this whole phrase with a Chrome alternative and a successful Stop monitor check can request another reading. Prime or the spelling “Chrime” can compete in the first set but cannot trigger the check on its own. A separate local dictation pass with Chrome and Prime hints must return “Open Chrome” without competing destinations. More than five alternatives per segment disqualify the correction. The Stop monitor never supplies command text. Typed commands, Drive navigation and draft wording keep their existing routes. No new dependency or borrowed code.

Monitored general commands buffer at most five seconds or 2 MiB in memory and discard the entire copy on overflow. The extra pass has a two second timeout. An uncertain reading stays in review. Recognition time is separate from the existing cancellable launch delay.

On this Mac, ./test.sh passed 9,276 core checks and the integration suites. The development build passed strict signature, bundled notices comparison and smoke checks. The synthetic Escape test had zero failures in 100 trials with software p95 of 0.010 ms. The 100 working state trials with 2,000 history entries measured revocation p95 of 0.017 ms and maximum of 0.018 ms. Full event p95 was 5.709 ms and maximum was 21.049 ms. No physical latency was measured.

tools/check-noisy-stop.sh passed. All 44 generated interruptions cancelled with no action or review. Of these, 33 matched the expected phrase. Two general samples and nine longer Drive interruptions cancelled without exact wording. The noisy general Chrome request required the extra reading. Crime, cream and Prime did not launch and the draft remained a draft. tools/check-wake-recovery.sh blocked the Chrome request during a simulated monitor fault and accepted a fresh time request afterwards.

tools/check-speech.sh returned 10. Accelerated general “Proxa stop” cancelled with a variant. Bare Stop, practice and rolling checks passed. No live mic, hardware Stop or actual Chrome launch was tested.

tools/check-dictation.sh passed 40 of 42 generated cases. The first run also missed Chrome with a long pause. After accounting for a competing spelling, the rerun passed direct Chrome, the Chrome guide and guided search. Cases 39 and 41 still missed literal “bus stop” as the first draft choice, with the correct wording available separately only in case 39 on this run. The literal search passed. Keep the two draft cases open.

## General command Stop recovery

Build 100 removes a process-wide blacklist for secondary Stop recognition. A monitor error vetoes that command before slow analyser teardown. The primary recogniser still checks for Stop. The next user-initiated general capture starts a fresh monitor if the matching model was found during setup, even if Drive previously switched recognisers. A persistently failing helper can keep commands in review. No audio is retried or sent elsewhere. Missing local dictation assets still use the primary recogniser alone. No new dependency or third-party code.

On macOS 26 or later with both local models, run tools/check-wake-recovery.sh with a built app path. The DEBUG test injects an error into the secondary input stream, verifies its failure callback independently, then submits generated speech. The ordinary time request went to review. Bare Stop still interrupted. After each failure a fresh monitored time request ran through VoiceSession with no desktop executor. The primary model reported no failure.

In a separate local experiment, adding Proxa and Proxa stop as recognition hints to the primary general recogniser yielded a variant on three of three accelerated Australian samples. The change was discarded. Never delay cancellation for later wording or classify a variant as an exact wake phrase.

Run tools/check-noisy-stop.sh for generated Australian speech, background noise, silence, low volume, abrupt release and input loss. Each mode has 12 standalone samples, one search interrupted after a pause and nine interrupted commands. The stream boundary log distinguishes a request already stopped from one still active at the end of the file. A cancellation within a longer sentence is scored separately from a standalone exact phrase. No physical microphone, device removal or real desktop dispatch is involved.

The final run cancelled all 44 interruption fixtures with no action or review. Drive matched 12 standalone phrases and the paused search. Nine interrupted Drive commands cancelled with other wording. General speech matched 10 standalone phrases, the paused search and all nine interrupted commands. Immediate release and lost input on the long general sample cancelled without exact wording. All 20 abrupt boundaries reached explicit release or input end. Both literal bus stop controls passed. General Chrome reached review only.

Local ./test.sh, development build, strict signature, notice comparison and smoke passed. The 100 working-state stops recorded full event p95 6.057 ms and maximum 26.705 ms. The accelerated tools/check-speech.sh returned 10 on a safe variant. Bare Stop, practice and rolling checks matched. Physical controls, live microphones, latency in noise and permission changes remain unverified.

## Guide control identity

Build 99 keeps an in-memory Accessibility reference, role, original bounds, focused element and display arrangement for unique native lesson controls. Recheck the hit and window coverage before marking the control and after each 160 ms wait. The next wait starts after validation finishes. The 1.5 second expiry is independent. Stop, a new pointer question or a Space change can withdraw the ring. A pending result cannot dismiss a replacement ring. The lesson ring leaves the blue Drive pointer alone.

Next, Back and Repeat can refresh native controls in a supported guided lesson. These refreshes and ring checks request no new pixels. A duplicate label, an incomplete control walk or conflicting toolbar text can suppress a cue. OCR alone can inform the explanation but cannot establish an ongoing native lesson target. The separate under-pointer explanation retains its own opt-in crop path.

The signed executable ran --lesson-ring-check three times on macOS. A simulated stale result removed the real nonactivating ring. A delayed result did not remove a newer ring. The pointer stayed in place. This diagnostic uses no microphone, screen capture, Accessibility traversal or synthetic input. It checks dismissal, not a physical Stop. Test a real editor with an empty project, switch toolbar layouts and focus during the highlight, introduce a duplicate button and check the ring disappears without moving the Drive pointer. Verify follow-up questions and Stop during narration. No new external code.

Local ./test.sh passed 9,208 core checks and integration checks. Development build, signature, notice comparison and smoke passed. Synthetic Escape recorded no failures in 100 trials. A further 100 working-state stops recorded 6.938 ms full event p95 and 24.627 ms maximum. tools/check-speech.sh returned 10. General recognition cancelled safely on a variant of Proxa stop. Bare Stop, practice and rolling checks matched. No live microphone trial.

## Window coverage during pointer actions

Build 98 queries the Window Server in front-to-back order. Only a visible Proxa window that AppKit confirms ignores mouse events can be skipped as a coaching overlay. A malformed row stops traversal. The first normal window in the target process must contain both endpoints. Before pressing and at each drag step, clip the remaining path against foreground rectangles. A new obstruction stops the gesture and releases the button. Transparent third-party windows can block a valid action. Metadata checks cannot make input posting atomic or prove what the app did with the event.

On this Mac the first panel position had one covered endpoint and the check stopped. Repositioning the fixture away from the centre allowed both endpoints to be verified. The test blocked a 6 pt interactive strip in both directions, allowed the click-through strip, blocked it when restored, then cleared it on dismissal. Window moves and resizes passed across two displays with two backing scales. No real input was posted. The runner reported no Accessibility trust. Real app hit tests, physical dragging, approval changes and Stop remain open.

Local ./test.sh passed 9,186 core checks and the integration suites, including the new geometry fixtures. Development build, strict signature, notices and smoke passed. The synthetic Escape benchmark reported 0 failures in 100 trials. Another 100 working-state stops recorded 6.954 ms full event p95 and 26.527 ms maximum. tools/check-speech.sh returned 10. A generated Proxa stop cancelled on a variant in general recognition. Bare Stop, practice and rolling checks matched. No third-party code was added.

## Spoken pointer targets

Build 97 checks the Accessibility hit at the original click and scroll locations, window, focus, roles, frames and native selection offsets. Drive samples at speech onset and Talk Once at capture start. The 24 ms sampling budget can expire, especially on busy apps. It is not a measured latency guarantee. No selected text, labels or pixels are needed for this check. Reused elements with unchanged metadata can still represent new content. See [the next goal](NextGoal.md) for real Mac trials.

Local verification on the environment above passed ./test.sh (9,186 core checks plus integration checks), the development build, strict signature, notice comparison and smoke tests. The synthetic Escape benchmark recorded zero failures in 100 trials. Another 100 working-state stops had a full event p95 of 7.190 ms and maximum of 8.274 ms. These exclude physical input and live speech. tools/check-speech.sh returned 10. The general recogniser cancelled on a variant of Proxa stop. Bare Stop, practice and rolling checks matched. No new third-party code.

tools/check-rehearsal.sh --stress passed both generated speech steps and 600 simulated Escape interruptions during capture and finalisation. Highest group p95 was 0.62 ms and maximum test event time was 3.05 ms. No physical keys or microphone were used.

## Chrome focus and page identity

Build 96 checks the focused window, control and nearest web area at the start of a Self Drive utterance in Chrome. The 16 ms synchronous budget is a deadline for attempting the checks, not a guaranteed latency. This sample reads no title, URL, selected text or page rows. The existing signed Chrome worker checks window privacy and address and can sample the selection range in a supported Canva editor. The worker can run before a transcript is known. The page address and selection are asynchronous observations. Changes within the same retained web area before that observation are still possible.

Before enumerating results, compare focus ancestry, window, web area, address and viewport. Compare again before publishing or dispatching. A tap uses the displayed list’s source. A spoken selection must also match the new utterance. Missing evidence cancels the request. The final check has a 24 ms budget. Test these budgets against real Chrome before claiming acceptance. No new third-party code.

On this Apple silicon Mac, ./test.sh passed 9,180 core checks and desktop fixtures including same-URL tab replacement, changed focus and changed viewport before reading result rows. The signed build passed strict signature and notice checks and --smoke. The --stop-benchmark run passed 100 simulated Escape trials and 100 working-state stops with full event p95 6.157 ms and maximum 16.496 ms. tools/check-speech.sh returned 10 for safe cancellation on a variant of “Proxa stop”. Practice and rolling recognised it exactly. tools/check-drive-sequence.sh passed four simulated scenarios. All 24 listener restarts were under 13 ms. The simulator bypasses live Chrome. Physical Stop, microphone input, actual tab switching and live Canva remain open.

Local ./test.sh passed 9,186 core checks and the integration suites, including the new geometry fixtures. Development build, strict signature, notices and smoke passed. The synthetic Escape benchmark reported 0 failures in 100 trials. Another 100 working-state stops recorded 6.954 ms full event p95 and 26.527 ms maximum. tools/check-speech.sh returned 10. A generated Proxa stop cancelled on a variant in general recognition. Bare Stop, practice and rolling checks matched. No third-party code was added.

## Spoken pointer targets on mixed displays

Build 95 binds the first audio edge in continuous Drive to the original window number and exact Quartz bounds, primary display, display identifiers, frames, visible areas, rotations, scales and Proxa pointer. It checks these before pointer actions, after lookup and through approval and drag. Space changes cancel pending pointer approvals and active drags. Point questions and orientation keep the original bounds during asynchronous guidance. No reference code was copied in this change.

Run the local Window Server check in a logged-in desktop session with the following commands. It briefly shows a nonactivating test panel. It does not access the microphone or capture pixels.

```sh
mkdir -p build.nosync
swiftc -parse-as-library core/ScreenBinding.swift apps/macos/ScreenBindingMac.swift tools/ScreenBindingCheck.swift -o build.nosync/screen-check
build.nosync/screen-check
```

On this Apple silicon Mac, the panel moved between two displays with two distinct backing scales. The same window ID survived a move and resize. Both invalidated the saved geometry. The new location passed a fresh binding. Rotation, negative origins, overlapping frames and hidden-pointer behaviour used synthetic tests. This does not establish that a tab, selection or control within unchanged bounds stayed the same.

The first app build failed on a missing fixture argument. After correction, ./test.sh passed 9,180 core checks and the desktop suites. The development build, strict signature check, notice comparison and --smoke passed. The --stop-benchmark run passed 100 synthetic Escape trials and 100 working-state stops with a full event p95 of 7.078 ms and maximum of 7.601 ms. tools/check-rehearsal.sh --stress passed 600 streamed Escape trials. The largest test event was 5.58 ms. These exclude physical input. tools/check-speech.sh returned 10 for safe cancellation on a variant of “Proxa stop”. Practice and rolling recognised the exact phrase. Live speech, physical Stop and click delivery remain open.

## Search evidence and cross-app handover

Build 94 reports a dedicated, changed result count only after two consecutive readings. A follow-up requires an offer present at speech onset, consumed once and checked again before opening the destination. Source app, window, field, focus, literal UTF-16 query and empty status must still match. Unidentified static text in a results group blocks interpretation without reading its value. The English label identifiers are fixture assumptions pending live app checks. Search results can still change after the last check.

The development signature, bundled notices, 9,128 core checks, desktop fixtures, local vision and app smoke checks passed. All 100 synthetic Escape trials passed. Full working-state Stop event p95 was 5.914 ms, excluding microphone and physical input. The general generated speech suite returned 10 for safe cancellation on a variant of “Proxa stop”. Practice and rolling checks recognised it exactly. No live microphone, real search or multi-display test was performed.

## Spoken follow-ups on verified highlights

Build 93 updates local speech hints when a verified Self Drive highlight appears or expires, including during an existing listening session. Recognition cannot authorise a click. A clipped “click” during that turn cannot fall through to the pointer. Explicit “click here” keeps its pointer meaning.

The signed app passed strict signature and notice checks, smoke tests, 9,128 core checks and four simulated Drive scenarios. All 100 software Stop trials and 600 streamed Escape trials passed. These measure software cancellation, excluding microphone latency. All 26 generated noisy Stop samples cancelled, with 24 exact recognitions. The separate accelerated general speech suite returned code 10 for safe cancellation on a variant.

Australian generated speech passed 61 of 62 commands. The suite returned 1 because “Proxa go to the in point” required a retry. “Proxa go to mark in” passed. Both highlight phrases passed, including “click it” after discovery during listening. Four near misses triggered no action. Both Stop phrases interrupted with hints active. Live Notes and physical microphone checks remain outstanding.

## Screen capture boundaries, speech context and signing

Build 92 replaces desktop-independent window capture with one display filter restricted to the original window. It rechecks the toolbar, focus, screen, scale, permissions and capture dimensions. Read-only optical cues cannot grant click authority. A missing or conflicting proof blocks visual reading.

Drive takes the target from the first audio edge, independently of the animated meter. A short isolated noise does not cancel an ongoing sequence. Later audio in the same recognition stream cannot replace that target. Speech without a reliable start or a changed destination requires another attempt. This is a conservative audio threshold, not a trained voice activity detector.

To build with a stable identity, set `PROXA_SIGN_IDENTITY=development` when calling `./build.sh`. This requires one available Apple Development certificate. To select a specific certificate use its 40-character SHA-1 fingerprint. An empty, absent from Keychain or ambiguous selection fails before replacing any bundle. Unset builds use ad hoc signing for CI. Changing from an ad hoc signature can require granting access again. The installer retained the earlier build. Development signing does not include notarisation.

The signed macOS app passed strict validation, the bundled notice comparison, the native smoke suite and 9,118 core checks. All 46 component tests passed. The 16 permission combinations are simulations. The generated general speech check cancelled on a variant and returned code 10. The separate rolling and practice wake samples passed. The first installed Notes check stopped at the macOS Accessibility gate. No personal note contents, microphone input or live screen pixels were used.

## Single-use follow-ups for visible controls

Build 91 reserves spoken references for the named native control highlighted in Self Drive. The cue must be present when speech starts. It expires after 16 seconds and is consumed before the asynchronous recheck. Direct navigation and reviewed clicks both revalidate the control. The separate Search action only focuses or reveals the toolbar field.

The signed build, notice comparison, smoke test, 8,811 core checks, 46 component tests and 700 software Escape trials passed. The native fixtures checked changed button metadata, reused positions, lost focus, secure fields and conflicting Search labels. The first fixture run shared an access log between two buttons. The corrected run isolated the two read histories and passed.

All 26 generated noisy Stop samples cancelled, 24 with an exact phrase. The accelerated general speech check returned code 10 because a recognised variant cancelled before the full wake phrase was confirmed. General Chrome reached review without matching the exact name. No live microphone, personal note or desktop click was used for these tests.

## Voice recovery for two-step commands and Premiere marks

Build 90 keeps the live recognition vocabulary unchanged. A bounded local second reading is available for a specific Preview and Canva misrecognition. Every missing word must be supported by the original segment alternatives, without a competing app or destination. A separate recogniser must then supply the full command in its top final reading. Its vocabulary includes product names only. The ordinary Stop checks, complete audio limit, cancellation and app identity checks still apply. Otherwise Drive can suggest splitting the request. The app never executes an alternative on its own.

The first generated Australian run matched 58 of 60 commands with other speech tests running. Preview failed in that run, passed after the preceding five commands, passed six consecutive isolated repeats and passed on a separate full run. That final run matched 59 of 60, with both similar post template requests rejected and both delayed checks passing. The reason for the intermittent Preview miss is unproven. The longer Premiere In point request still produced a retry instead of navigation. Both new “go to mark” commands passed. These tests compare intent only, without executing desktop actions.

The signed build, smoke tests, 8,353 core checks, 46 component tests, four simulated Drive sequences and 700 software Escape trials passed. All 26 generated noisy interruptions cancelled with 24 exact phrases. The accelerated general wake sample returned code 10 for cancellation on a variant. The separate practice and rolling wake checks passed. No live microphone, personal app or editing project was used.

## Checking visible changes after a command

Build 89 samples the nearest vertical scrollbar or the exact native sidebar toggle before dispatch. The optional initial read has a 16 ms budget. Drive resumes listening without waiting for the follow-up. A separate worker checks for two consistent changes within a 900 ms observation window. No retry is sent. A different app, window, focused element, control, sheet or bar invalidates evidence. A new command and Stop cancel the worker. These readings establish a change in accessible state only.

The signed build, smoke checks, 8,263 core checks, 46 component tests and four simulated continuous Drive sequences passed. Fixtures covered a nested scroll area, reversed movement, tiny changes, a replaced button, private focus, stale feedback and content isolation. All 700 software Escape checks passed. The 100 working-state events took 5.55 ms at the 95th percentile and 27.02 ms at most. Those measurements exclude recognition and hardware.

All 26 generated noisy interruptions cancelled, with 24 exact phrases. The separate accelerated general wake sample returned code 10 after cancelling on a variant. Australian Drive speech matched 56 of 58. The Preview to Canva poster request and longer Premiere In point phrase missed. Both delayed speech checks passed. No personal content, live microphone or desktop action was used for acceptance. Live Accessibility testing remains open.

## Live toolbar guidance and action targets

Build 88 checks requested names against native toolbar controls in selected apps. The new path reads control metadata only. The cue is tied to the original accessible element, window and geometry. It does not authorise a press. Existing optical cues can only check the underlying accessible surface between captures. Direct Drive actions now check the window from speech onset, the prepared target and occlusion. A desktop switch remains independent of the window.

The signed local build, smoke checks, 8,207 core checks, 46 component tests, four simulated Drive sequences and 700 software Escape trials passed. Toolbar fixtures include duplicate, clipped, moved, replaced and disabled controls, private focus, wrong owners and unread document branches. The 100 working-state Escape events took 5.71 ms at the 95th percentile. These timings exclude speech and physical input.

Generated Australian Drive speech matched 56 of 58 requests, including “Proxa, where is colour balance”. Preview followed by Canva poster templates and the longer Premiere In point wording failed. Both delayed checks passed. All 26 noisy interruptions cancelled safely, with 24 exact matches. The separate accelerated general wake check returned code 10 for a safe cancellation on a variant. No live speech, Notes content or actual clicks were used to verify this release. The previous Accessibility block remains unresolved.

## Window context and cross-app search

Build 87 adds Self Drive searches in the active window and named system apps, explicit browser pairs and read-only visual guidance. A query cannot cross from an app search to a web fallback. Proxa requires a unique native Search control and an empty field. Readback establishes entry only. Two matching empty-status observations after a clear baseline can offer a one-use follow-up. Current evidence does not establish a completed Notes search, a universally readable results view or support for custom app canvases.

The signed build, smoke checks, 8,193 core checks, 46 component tests, four simulated continuous Drive sequences and 700 software Escape trials passed. The read-only tools/check-pair-apps.sh verified 12 system apps and Chrome on the development Mac. Native toolbar fixtures covered wrong fields, duplicate controls, sheets, read isolation and false empty states. The installed Notes diagnostic was blocked by Accessibility before entering a term.

A vocabulary experiment improved Preview recognition but missed a noisy wake Stop. The hints were removed. The rerun cancelled all 26 generated interruptions with 24 exact matches. The separate accelerated general wake fixture cancelled on a variant with code 10. Generated Australian Drive speech matched 55 of 57 including Notes search and follow-up. Preview followed by Canva posters and the longer Premiere In point command missed. Both delayed-speech checks passed.

## Drive recognition and interruption evidence

Build 86 uses a bounded in-memory second reading for two missed gallery phrases. It keeps the existing live input queue. The independent recogniser accepts only the read-only gallery request or an interruption. An early experiment lost part of a 156-chunk sample in the 96-slot queue. The second pass now sizes its queue to the complete bounded sample. The long Premiere In point phrase became “employment” on dictation and “end point” on a separate speech model. Neither reading permits navigation. Self Drive can show a retry cue in the same Premiere window.

Local verification passed 8,004 core checks, 46 component tests, the signed smoke test, 600 streamed Escape trials and 100 software Stop trials. The four simulated Drive sequences passed with 28 listener restarts under 23 ms. This excludes microphone and desktop latency. Generated Australian Drive speech matched 51 of 52. The long In point sample still missed. Both the gallery after six seconds of silence and wake Stop after twelve seconds passed.

All 26 generated noisy interruptions cancelled safely, 24 exactly. General Chrome reached review only. The accelerated general wake Stop fixture returned 10 with a recognised variant first. Practice and rolling wake Stop matched exactly. No live microphone or desktop control was exercised.

## Canva downloads

Build 85 adds explicit Self Drive requests for PNG and PDF Standard exports of all pages. A bounded sequence checks Chrome identity, the original design, panel ancestry, selected settings, focus and the hit target before dispatch. No control is pressed twice in a sequence. The sequence expires after 12 seconds and shares the editor cancellation token. A successful press is reported as a request only.

Synthetic browser trees cover the toolbar, Share, Download, format changes, nested prices, repeated controls, changed page choices and PDF notes. Live Chrome panel names, timing, file creation and Stop during a real export still need verification.

Local verification passed 7,979 core checks, 46 component tests, four simulated Drive sequences, 600 streamed Escape trials and 100 software Stop trials. All 26 generated noisy interruptions cancelled safely, with 24 exact phrases. The accelerated general speech check returned 10 because “Proxa stop” cancelled without an exact match. Australian Drive speech matched 50 of 52 after accepting “Canva’s” for “Canva as” in the two exact export requests. “Show Canva templates” and “Proxa go to the in point” still missed. No live microphone, Canva account or download was used.

## Existing Canva text and undo

Build 84 adds addressed whole-field replacement and single-use undo. The Canva-only capture path can bind focused DIV text areas without reading their contents. Other Chrome readers keep their editable-field exclusions. The existing-field path checks the active signed Chrome process, window, web area, address, design page, focus, selection and full text before dispatch. Revalidation after selecting the whole field uses a fresh bounded check and yields for cancellation. Only an exact readback makes an undo available. The previous and replacement strings are retained in memory for at most a 30 second undo window. They are excluded from the activity log. No new dependency.

An edit can leave text selected if Chrome becomes unavailable after selection. Proxa warns rather than issuing a second write. Live microphone use, visible changes in a real design, styling, cloud synchronisation and accessibility field testing remain unverified.

All 7,944 core checks, 46 component tests, four continuous Drive simulations and 700 simulated Escape trials passed. The first generated “Proxa undo Canva edit” lost the final word. The shorter command is now accepted only for a current verified Canva replacement. Both undo samples and the replacement phrase passed. The generated Drive suite matched 48 of 50. “Show Canva templates” and “Proxa go to the in point” missed. Use “Show templates” and “Proxa go to In point”. All 26 standalone interruption samples cancelled with 24 exact matches and all six interrupted commands were blocked. The accelerated general “Proxa stop” check returned code 10 after safe cancellation without an exact phrase match. General Chrome reached review only. These tests do not demonstrate live desktop control.

## Previous build 0.79.0 | Dictation into new Canva elements

## Dictation into new Canva elements

Build 83 routes complete addressed heading and text box requests through the existing cancellable Self Drive session. The reader inventories up to 2,048 Accessibility handles before a press. It requires one visible labelled page, a newly focused text area under that same page and a main landmark, an exact placeholder selection or an empty box, and a settable AXSelectedText attribute. The press has an earlier deadline to reserve time for the new element. No fallback keystrokes or clipboard writes. A timeout after dispatch is treated as uncertain. Readback uses the same field and compares UTF-16 units.

The Australian speech fixtures check the requested action and words, ignoring case and terminal punctuation. They do not exercise the live editor. The offline field and single-write fixtures cover target changes, cancellation, existing fields, comments, selection, timeout, failed readback and exact Unicode equality. A live disposable design, microphone and VoiceOver remain untested.

All 7,904 core checks, 46 component tests, four continuous Drive simulations and 700 simulated Escape trials passed. The original Australian samples split “saying” into “say in” after “add a heading” and transcribed “add” as “had” before “a text box”. A test with two extra vocabulary hints sent one noisy Drive Stop sample to review. That configuration was discarded. The final build uses one text box hint and accepts the split separator only in the heading prefix. Both dictation samples matched and the noisy suite passed twice. Each run cancelled 26 standalone interruptions with 24 exact matches and blocked six mid-command interruptions.

Drive matched 45 of 47 phrases. “Show Canva templates” and “Proxa go to the in point” missed. Use “Show templates” and “Proxa go to In point”. The accelerated general “Proxa stop” check still returned code 10 after cancellation without an exact phrase match. The general Chrome fixture still reached review only.

## Previous build 0.78.0 | Canva editor controls

## Canva editor controls

Build 82 adds one spoken action per request for a template copy, the Text tab, a heading or a text box. The [Canva template guide](https://www.canva.com/help/use-templates/), [Australian template wording](https://www.canva.com/en_au/help/designing-websites/), [text guide](https://www.canva.com/design-school/resources/finding-fonts-and-using-text/) and [editor workflow](https://www.canva.dev/docs/apps/mcp/workflows/design-edit/) informed the labels and paths. Actual Chrome Accessibility roles and the exact heading label still need live verification. No new dependency or Canva API credentials.

The reader checks Chrome signing, speech origin, window, web area, address, viewport, role, label, ancestry, visibility and a centre hit before requesting one press. A short final check can refuse slow Accessibility replies. Simulated browser tests include duplicate, hidden, disabled, clipped, editable, canvas and nested frame controls. The signed smoke tests cover missing origin, retry cleanup, expiry and Stop. No live account, microphone or desktop action was used.

All 7,822 core checks, 46 component tests, four continuous Drive simulations and 700 simulated Escape trials passed. Australian generated speech matched one of four new requests before adding three Drive vocabulary hints and all four afterwards. The full Drive run matched 43 of 45. “Show Canva templates” and “Proxa go to the in point” missed. Use “Show templates” and “Proxa go to In point”. All six interrupted commands were blocked and all 26 standalone interruptions cancelled, with 24 exact matches. The accelerated general “Proxa stop” check exited 10 after safe cancellation without an exact match. General Chrome reached review only.

## Previous build 0.77.0 | Canva template selection

## Canva template selection

Build 81 adds Instagram post templates and a Self Drive picker for public Canva galleries in Chrome. Public examples include [poster templates](https://www.canva.com/posters/templates/) and [Instagram post templates](https://www.canva.com/instagram-posts/templates/). No Canva code, account access or new dependency is included. The reader checks gallery scope and the initial destination, then verifies the window, web area, viewport, links and expiry again before dispatch.

All 7,734 core checks and 46 component tests passed. Offline Accessibility fixtures covered gallery boundaries, privacy, unsafe destinations, dialogs, sorting, duplicate links and changed pages. The signed app passed simulated routing and Stop checks. Both appearances were rendered offscreen. All 700 simulated Escape trials passed. The accelerated general “Proxa stop” fixture cancelled but returned code 10 because the exact phrase was unconfirmed. Practice and rolling checks matched. No live Chrome, physical microphone or VoiceOver trial was performed.

The first generated template title request lost “open”. Adding the Drive recognition hint “Proxa open template about” restored that selection. All four continuous sessions in `tools/check-drive-sequence.sh` passed, including two simulated template opens, silence renewal and exact Stop. The list is supplied by the test. No live site or account was used. The final template session restarted listening within 7.1 ms of each final callback, excluding transcription and browser latency.

The expanded `tools/check-drive.sh` matched 39 of 41 generated Australian phrases. “Show Canva templates” and “Proxa go to the in point” missed. Use “Show templates” and “Proxa go to In point”. All six interrupted commands and 26 standalone interruptions cancelled, with 24 exact standalone matches. General Chrome reached review only. The previous note and general recognition limitations remain open.

## Previous build 0.76.0 | Literal notes

Build 80 adds **Dictate note** in the Draft panel. Each capture has a local note handler, session ticket and draft revision. Its final text may append one undoable phrase of up to 1,000 UTF-16 units. Incomplete text appears for reading only. No command routing, desktop targets, automatic spelling changes or clipboard writes are used. Leaving the note cancels capture. A denied microphone requires a separate start after access is granted. No new package was added.

A trial removing fast results from the general recogniser still missed both short draft phrases. General recognition remains unchanged. The note mode prefers local dictation where installed. It preserves standalone Stop aliases, the reserved wake phrase and timed interruptions. A connected phrase ending in “stop” stays literal. A long pause before the last word can still sound like a separate interruption.

Run `tools/check-literal-notes.sh` to repeat seven generated Australian speech checks without opening the microphone. All seven passed twice, including “bus stop”, two phrases that resemble commands and three spoken cancellations. The signed app passed smoke checks for duplicates, invalid content, stale revisions, changed drawers, cancellation, incomplete speech and practice isolation. Offscreen panel renders used simulated microphone availability.

All 7,622 core checks, 45 component tests, three continuous sequences and 700 simulated Escape trials passed. All six interrupted commands and 26 standalone interruptions cancelled, with 24 exact standalone matches. The accelerated general wake check still returned code 10. General Chrome reached review only. The separate command suite matched 40 of 42 cases. Both “Draft bus stop” cases supplied the right text as an alternative but missed it on the first transcription. No live microphone, physical switch, VoiceOver or external application was tested.

## Interrupting a pending command

Build 79 fixes a missed cancellation in general speech. With generated noisy “New tab, Proxa stop”, the primary heard “New term, Prox’s job” and the secondary heard the complete request. The secondary previously discarded it. The updated monitor forwards only an exact trailing wake pair. A split pair requires a final name and a bare Stop within the existing timing bounds. The monitor cannot issue commands. Five independent replays of the missed clip cancelled without a command result.

The signed app passed smoke tests and 100 synthetic desktop revocations. All 7,210 core checks, 45 component tests, 600 streamed Escape trials and three continuous sequences passed. All six interrupted requests cancelled without execution or review. All 26 standalone interruptions cancelled, including 24 exact matches. An experimental noise sequence altered the literal search sample and missed the text once without cancelling. The final generator retains the original noise for every existing control. Both literal searches passed.

The accelerated general wake fixture still returned code 10. The earlier cancellation on a variant takes priority. Practice and rolling recognition matched the exact words. The general Chrome sample still reached review only. The 48 kHz suite passed 40 of 42 cases. Both “Draft bus stop” samples missed the literal payload without cancelling. Only one offered the correct alternative on the final run. No live microphone or desktop action was used.

To compare the synchronous decision on partial speech, run the following on the same Mac with identical compiler settings. Each case checks 1,000 decisions. The measured long draft median fell from 227,667 to 92,959 ns. The wake median remained 1,208 ns. These measurements exclude speech recognition and hardware latency.

```sh
mkdir -p build.nosync
swiftc -parse-as-library core/*.swift tools/StopMatcherBenchmark.swift -o build.nosync/stop-matcher
build.nosync/stop-matcher
```

## Optional voice setup

Build 78 introduces a one-time welcome card on full launch, including after an upgrade. Compact mode and shortcut warnings take precedence. The Proxa menu offers Voice setup again when idle. Opening the card, skipping and entering practice leave the microphone off. A pending permission callback cannot replace a reopened card. Practice remains isolated from desktop actions and stays on after Stop. The local preference records the choice only.

The signed app passed smoke checks for launch priority, Stop, stale choices, recovered input, voice availability checks and leaving practice. All 6,115 core checks and 45 component tests passed. Both practice steps completed with generated speech. All 700 simulated Escape trials and three continuous Drive sequences passed. The longest observed command restart was 10.916 ms. This measures internal rearming only.

All 26 generated Stop interruptions cancelled safely. Two general command cases lacked an exact match. The accelerated general “Proxa stop” check separately returned code 10 for unconfirmed wording. Practice and rolling recognition matched it. General Chrome reached review only. Live microphone, physical keys, new-user permissions and assistive technology trials remain open.

## Premiere navigation and teaching

Build 77 adds a local lesson on finding a cut, adding the navigation buttons and targeting tracks. A unique screen label can anchor a teaching circle. The label list grants no action authority. In Self Drive, four addressed requests use the existing signed editor path and single press limit. The Program Monitor must be explicit. A Source Monitor, nested named panel, unlabelled toolbar or competing player cannot supply the target. The normal anonymous playback strip still works with extra edit buttons.

The [Adobe monitor guide](https://helpx.adobe.com/premiere/desktop/get-started/source-and-program-monitor-adjustments/set-in-and-out-points-in-the-source-monitor.html) and installed Premiere 2027 English resources informed the control names. The local resolver verified Premiere and CapCut without opening either app. Live control availability, press results and screen guidance remain unverified.

The initial generated Drive run matched 30 of 32 requests. With the new local vocabulary and both shorter variants, 33 of 34 matched. The long request “Proxa, go to the In point” became “Proxa go to the employment” in an isolated probe. It is deliberately rejected. “Proxa, go to In point” passed. The full speech suite continues to report the long request as a failure.

All 6,115 core checks and 42 component tests passed. All three continuous sequences passed. All 26 generated interruptions cancelled with 24 exact matches, and all 700 simulated Escape trials passed. The accelerated general wake check still returned code 10. The general Chrome control reached review only. No user audio, project or live editor action was involved.

## Continuous Drive restarts

Build 76 removes the normal 15 ms sleep. A queued main actor task lets the previous callback finish and checks cancellation, the session ticket and continuous mode before restarting. Failed captures retain the 500 ms and 1,500 ms recovery delays. Permission checks still run before recording and where desktop access is required. Routine status updates avoid querying Accessibility between commands.

Run `tools/check-drive-sequence.sh` for three simulated sessions. The clock starts on entry to the final command callback or the silence renewal handler and ends after the next file stream starts and reports listening. In this run all 21 command restarts were below 32 ms. Median was 4.400 ms, p95 was 6.674 ms and maximum was 9.507 ms. The three silence renewals took 2.440 to 3.871 ms. The 32 ms target is reported separately from the 800 ms stall check. These measurements exclude physical input, permission checks at capture start, endpoint detection, real app dispatch and window drawing. Learn mode has a separate path.

The retry test replaces a queued restart under the same ticket. It requires exactly one new listener and an expanded rail with the mic off in the gap. Smoke checks cancel a replacement before it can run. All 600 streamed Escape trials and 100 simulated desktop revocations passed. All 26 simulated interruptions cancelled, with 24 exact phrases. The accelerated general wake sample still returned code 10. The separate general Chrome control reached review only. No live microphone or browser was used.

## Spoken search results

Build 75 lets Self Drive choose one visible Chrome result by two to eight consecutive words in its title. A title request always needs the wake word. An ambiguous or missing phrase leaves the original deadline in place. The final handoff checks the list, window, application and expiry again. New speech cancels a pending open, including when a tap occurred after the first audio level.

The local Drive speech suite matched all 28 generated Australian commands after adding two result phrase hints. Before the hints, the recogniser returned “opened” for “open” in the piano lesson request. The parser still rejects that past tense statement.

Run `tools/check-drive-sequence.sh` for three independent sessions. The third supplies fixed Chrome snapshots and intercepts URL dispatch. It checks a title miss, a successful retry, a number on a fresh list, silence renewal and exact wake Stop with the original pending list still visible. The stricter rerun measured 40 to 52 ms from final transcript to next simulated recording. This excludes physical microphone startup, speech endpoint detection and Chrome latency.

All 26 generated interruptions cancelled, with 24 exact phrases. The accelerated command fixture still cancelled with code 10. Neither primary hints nor reversing the order of audio delivery improved exact recognition in 16 generated trials, so both experiments were discarded. The 600 streamed Escape trials and 100 simulated desktop revocations passed. Real microphone, Chrome and VoiceOver verification remain open.

## Hands-free wording review

Build 74 uses on-device alternatives for a Self Drive note or a Talk once draft. Each offer is tied to the original text, revision, capture, mode and one-minute expiry. Each new recording gets a fresh choice ID. Talk once does not restart automatically. After the list opens, only a wording response or Stop can complete that recording. A failed or expired selection cannot become a runnable command.

Generated Australian speech rendered “use wording two” as “use wording to”. Only the complete addressed phrase is a synonym and the second row must be displayed before it can change text. The continuous sequence seeds two fictional suggestions to keep the list deterministic. This checks spoken selection independently of the recogniser’s decision to offer alternatives.

The same sequence then uses a genuine alternative. On this Mac the generated “new site” became “new side”, with “new site” offered first. The next spoken choice corrected it and Drive continued through silence and Stop. This is a model-specific fixture. Another English model may give the correct first result and never offer that choice.

In a separate generated Australian batch, adding local context strings for draft commands raised “add to draft” prefix recognition from zero to all 18 samples. Ten entire transcripts matched, ignoring case. Names and homophones remain difficult. The general dictation suite passed 40 of 42 first attempts. Both “Draft bus stop” samples returned the correct wording as an alternative.

All 26 Drive phrases, 39 component checks and 700 Escape trials passed. All 26 generated interruptions cancelled, including 24 exact matches. The accelerated general wake fixture still returned code 10 after cancelling on a variant. No live microphone, VoiceOver, switch or external application trial was conducted.

## Separate spoken interruptions

Build 73 checks the last spoken word and its distance from the preceding word before joining command segments. An Australian generated search followed by a separate Stop reproduced an unsafe result in the isolated harness. The segment boundaries touched even though the word times showed 900 ms of silence. The new check uses a 350 ms minimum gap when word timing is available and otherwise checks segment timing. A partial result cannot commit timing for a later revision.

When a general command has a second local wake recogniser, its primary final now waits for the wake recogniser to finish. Either recogniser can cancel immediately. The existing deadline or an unsuccessful monitor sends available text to review. A failed helper model is excluded from subsequent captures for that locale during this app session. Drive, meeting audio and caption capture do not wait for this helper.

All 26 generated interruptions cancelled with no actions. There were 24 exact matches, including clean wake and bare samples and both interrupted searches. Both literal bus stop searches ran in isolation. The two misses were general wake samples with simulated input loss and immediate release. The accelerated general speech fixture still returned code 10. A separate probe of the generated sample returned “Pro is stop” four times. This is a recognised cancellation variant, never proof of an exact wake phrase. No user audio was captured.

All 19 Drive phrases, both continuous sequences, fictional meeting checks, 37 component checks and 700 Escape trials passed. General dictation passed 40 of 42 first attempts. Both “Draft bus stop” samples offered the correct wording as a separate choice.

## Editor playback

Build 72 adds five wake-prefixed playback commands. An eligible request can send one native AXPress after checking the running editor, its signed installation, focused window, control labels, location and visibility. A new utterance, Stop, focus loss or a display change invalidates pending work. There is no keystroke or pointer fallback. An accepted press does not establish playback success.

The installed CapCut and Premiere Pro bundles resolved locally. English labels came from their installed resources. The offline tree tests cover multiple monitors, conflicting labels, hidden buttons, unrelated interfaces and traversal limits. Generated Australian speech tests exercise the five phrases without operating the desktop. Live control availability, latency and playback effects still need a project in each editor.

All 19 generated Drive phrases passed, including wake Stop after 12 seconds of silence. Both continuous sequences, 37 component tests and 700 Escape trials passed. All 20 noisy interruptions cancelled, with 18 exact matches. The accelerated general speech check returned code 10 because wake Stop cancelled without confirming the complete phrase. This remains an open accuracy issue.

## Draft correction by voice and alternate wording

Build 71 adds revision-bound edits to the last one, two or three words in Self Drive. The generated sequence checks the recognised command, resulting local text, continuous listening and Stop. No desktop action is available in the draft sequence.

General commands on macOS 26 request alternatives from the same on-device SpeechTranscriber. The most likely transcript still determines command routing. Only an accepted local Draft can offer choices, drawn from at most eight final segments and five candidates per segment. Each choice changes one segment. Deduplication ignores case and trailing sentence punctuation. Choosing a wording directly replaces the latest local phrase, with no command interpretation. A minute limit, current session, draft revision and spelling checks protect selection. Both spelling approval buttons also check the draft revision.

The 48 kHz generated speech check passed 40 of 42 first transcriptions. Cases 39 and 41 returned the exact “bus stop” text as a separate choice. The tests still count both primary results as failures. All 20 noisy Stop cases cancelled, with 18 exact phrases. The accelerated wake sample cancelled safely with code 10. Both generated Drive sequences, 700 Escape checks and 37 component tests passed. The standalone debug executable lacked the voice sample bundle for smoke testing. The packaged app passed that check. No live microphone or desktop action was used.

## Audio gaps and interrupted commands

Build 70 checks a returning audio buffer against the previous arrival time before updating it. After sound and a gap of at least 1.2 seconds in hands-free capture, Proxa drains input for Stop and routes ordinary text to review. A resumed buffer can no longer hide a dropout between watchdog checks. Continuous quiet audio is not a dropout.

The optional general command monitor now checks individual recognition segments. A final “Proxa” can pair with an immediately following “Stop” separated by less than 1.2 seconds of audio time. An intervening final breaks the pair. Only an exact interruption leaves this monitor. The primary recogniser retains its broader emergency checks and supplies all ordinary command text.

Silence, incomplete input, invalid audio and queue overflow no longer trigger the speech model fallback callback. The generated silence check requires a stream to start, consume the entire file and close. The same Voice controller must then recognise a time request. The first cancellation still wins even when it is a broad match.

The local release checks used generated speech only. All 20 noisy Stop cases cancelled. Drive matched all ten phrases exactly. General commands matched eight exactly, with immediate release and lost input cancelling on a variant. The accelerated wake check returned code 10. The general Chrome sample reached review. Both Drive sequences and 700 synthetic Escape checks passed. No physical microphone latency is inferred from these results.

All 14 Drive recognition cases and the fictional meeting suite passed. The general speech run passed 40 of 42 cases, including exact wake Stop. Both “Draft bus stop” samples still missed the exact text without triggering cancellation. The strict expectations remain in place.

## Visible Chrome results

Build 69 adds Self Drive choices for eligible Google and YouTube headings. The browser fixtures use synthetic Accessibility trees. The app smoke test checks command routing and a simulated destination without opening Chrome. Generated speech exercises the recogniser separately. A live microphone and Chrome trial remains outstanding.

## Hands-free local draft edits

Self Drive accepts explicitly addressed local note commands only from a current final recognition. Each capture binds the session ticket and draft revision. A change outside the capture invalidates the edit. A local correction targets one whole-word match in the last phrase. Repeated or overlapping matches, control characters and line breaks are rejected. The one-step voice undo and restore must match the revision produced by the preceding Drive edit. They cannot walk backwards into unrelated draft history. Stop clears that authorisation.

Run `tools/check-drive-sequence.sh` for three sessions. The second uses real-time generated Australian speech and validates each recognised edit type before routing the original utterance to a temporary draft. It checks the text after adding, changing, undoing, restoring and replacing the phrase, then checks silence renewal and exact wake cancellation. No microphone or live desktop action is used. This is distinct from the short general command dictation checks introduced in 0.63.0.

## General command interruption

The main command microphone opts into a local, cancellation-only dictation monitor on supported Macs. Both analysers consume the same immutable audio chunks. Each has its own bounded input and conversion work. Only a literal wake Stop from the monitor reaches the normal cancellation check. The standard speech model remains the only source of command text. An unavailable or failed monitor cannot disable Drive. Approvals, numbered navigation, lessons, meetings and video input do not opt in.

The first cancellation wins. The accelerated file fixture can still report code 10 when the primary recogniser cancels before a literal match. Do not add a wait for exact evidence. Compare against real-time playback with `tools/check-dictation.sh` and `tools/check-noisy-stop.sh`. The latter distinguishes exact speech from safe cancellation and reports a Chrome review suggestion separately. The extra analyser costs processing time and memory during general commands. Energy consumption and physical microphone release are unmeasured.

The local 0.63.0 run passed 40 of 42 real-time speech cases. Both short “Draft bus stop” samples, with and without a pause, produced one result and no interruption, but missed the exact payload. They remain strict failures. Comma handling passed parser tests. All 20 noisy interruptions cancelled, with 10 exact matches in Drive and 8 in general commands. Immediate release and lost input cancelled without exact wake evidence. The general Chrome control reached the existing review suggestion. All 600 streamed Escape checks and 100 working-state checks passed. The accelerated general wake fixture returned code 10.

## Continuous Drive

Run `tools/check-drive-sequence.sh` on a Mac with installed local English speech and Karen. The debug app feeds generated files in real time. The first unaddressed command must prompt a retry. The test then disables the wake requirement for this process and checks four recognised navigation intents against fixed commands. Only the fixed phrases reach the router. Dispatch is simulated before workspace lookup. Twelve seconds of silence must span a listener renewal before exact “Proxa stop” ends the sequence. The restart timings measure final callback to new file stream. They exclude endpoint detection, physical microphone startup and browser latency.

Separate native smoke checks cover an expired app lookup, stale callbacks and cancellation. Live audio, browser behaviour and verified link opening still need a real session.

## On-device recognition by mode

Drive, microphone practice and Mac captions prefer the matching installed DictationTranscriber on macOS 26. No asset download is requested. Its optional inventory lookup gets 500 ms in parallel with the standard speech lookup. Without the asset, Proxa uses the existing SpeechTranscriber. A recogniser failure excludes that dictation locale on subsequent sessions until restart. The failed recording is never replayed. Silence, invalid audio and an input buffer overflow do not disable the model.

General commands, selected call audio and the meeting microphone keep SpeechTranscriber. The candidate dictation model converted “new line” to formatting inside draft plans. The existing command parser needs those literal words. Keep the ordinary speech fixture separate from the practice, Drive and rolling caption checks.

Only the meeting microphone may stop capture. It checks each segment before combining it with the previous words. A partial heard as a standalone “Stop” may interrupt before the speaker finishes a longer phrase. The cumulative check still catches a wake phrase across segments. The selected call and Mac captions never receive the segment interrupt handler.

The generated Australian speech run passed 11 Drive commands, the 12 second silence lead-in, all ten noise interruptions with literal matches and four control phrases. All 38 general dictation cases passed after restoring the standard recogniser for that mode. The four fictional meeting runs passed, including Stop after earlier audio. The signed app matched the long phrase in practice and rolling captions. The ordinary command fixture still returned code 10 for “Proxa stop”. It cancelled without an exact phrase match. The 500 simulated Escape checks are independent of speech latency. No physical microphone or real call was used.

## The Hurricane P in the dock

Ready and Listening share three tapered blades. The same 96 samples describe the stem and crescents, with 48 more for the sound waves. The renderer fills each blade using its projected edges. The stem stays in front during tilt. Reflections and the meter ease in as listening starts. Other poses keep depth-sorted strokes. A dedicated listening weight prevents unrelated transitions from lighting up the meter.

The implementation uses the existing SwiftUI Canvas and Proxa palette. It adds no dependencies. The meter uses synthetic input in the preview. Verify gain, interrupted transitions, Increase Contrast, Reduce Motion and the overlapping completion tick independently of microphone quality.

## Stop and dictation

Drive recognises an additional split pronunciation only for interruption. It cannot start commands, approve an action or pass a microphone check. The fast speech configuration stays enabled. Removing fast results delayed synthetic standalone Stop from around 1.4 seconds to over 5 seconds from playback start on the development Mac.

The generated speech script checks literal Stop and Proxa stop separately and runs the remaining fixtures after a mismatch. Exit 10 means cancellation without an exact match. The noise suite measures safe interruption and prints the evidence for each case. It only passes a control when the intended command comes through without cancellation.

On the development Mac the 0.59 Drive run matched 10 of 11 samples. The remaining wake sample took the cancellation-only path. All ten noise samples cancelled. Five standalone Stop samples matched exactly and none of the five longer ones did. All four controls passed. The isolated file check matched time, standalone Stop, editor and rolling time. It failed literal wake recognition for both the interruption and rolling caption fixtures. These results do not establish live microphone performance.

## Drive search continuity

An early link request belongs to a single Canva search for up to 12 seconds. Stop, another command, switching away from Chrome or a failed identity check cancels it. Duplicate requests share one dispatch. Ignored conversation does not replace the search. Verification checks the foreground Chrome process and signed application, without inspecting its tab or Google results. Only a known official Canva page can open.

The native smoke check uses a simulated workspace. The Drive speech check uses generated files and no action executor. Record a live two-command Chrome run separately.

## Reviewing meeting drafts

The Source tab and formatter use the same sentence splitter. The source stays read only, and the app rejects Add to draft there even if invoked outside the button. Meeting notes and follow-up email keep independent edits, including deliberate deletions. Stop, Cancel, successful addition and a new review clear both working copies. A failed addition leaves them intact.

The third generated sample in `tools/check-meeting.sh` withdraws a date after an independent decision. Verify both output formats retain that decision and omit the old deadline. Native smoke tests cover cancellation, failed addition, source isolation and temporary draft selection. These checks do not establish a field trial.

## Evidence for meeting answers

Run `tools/check-meeting.sh` with an installed English speech model on macOS 26 or later. The second sample asks about a deadline. It passes through the local transcriber and the same meeting assistant as the Questions panel. A unique date should produce an exact quotation. Changing the context to conflicting dates must clear it. The harness has no microphone input or desktop executor and prints only check outcomes.

The core tests cover corrected and conflicting evidence beyond the display limits. Native smoke checks exercise context changes, clearing stale suggestions before the summary refresh, Stop and keeping private context out of follow-up drafts. These are fictional examples. Check real voices and reviewed decisions with consenting participants separately.

## Action approvals

The general confirmation card and app switch sequence follow the Mac appearance. The two decisions stay outside scrolling content. Each step retains its own request identity. Choosing original text is an active choice, so the card never assigns cancellation focus to it. The microphone warning only offers Option Escape if the shortcut registered. Search results, plan, image and transfer reviews keep their own presentation.

Use the fictional spelling, long copy, voice and three route previews to inspect the decision labels in both appearances. The voice fixtures change display flags only. No microphone or browser is needed for an approval response. Check actual keyboard focus, speech and assistive technology separately.

## Command panel

The console and its Draft, Commands and Settings drawers follow the Mac appearance. The command field and Stop remain outside the drawer. Only the selected drawer is mounted, so outgoing buttons do not overlap incoming controls. The Draft drawer pins the top and bottom controls when there is at least 148 pt of space. A shorter drawer scrolls as a single group.

Command captions grow from a 124 pt reading area to 220 pt at the 48 pt setting. The debug preview uses fictional input for recovery and microphone practice. It never submits the recovered text or starts the microphone. Inspect the two shortcut warning states, the long draft and the 480 pt height captures. Test real keyboard focus and VoiceOver separately.

## Settings, Dictionary and History

The main Settings panel follows the Mac appearance. Dictionary and History share the panel controls used for draft review. The separate command drawer now follows the Mac appearance too. The Transparency and Idle fade tracks adjust in five percentage point steps using a pointer, arrow keys or a native accessibility slider. The limits are 100% and 65% respectively. The Contrast finish and system transparency or contrast overrides hide both sliders.

Run `tools/check-bubble.sh` to test drag positions, arrow key changes, focus rendering, spoken percentages, the native slider binding and disabled controls. On a Mac, check the actual VoiceOver announcements and keyboard focus after switching the finish. Preview fixtures require both history and vocabulary stores to be disconnected. They cover temporary spellings, saved labels, invalid text, practice, and empty history.

## Meeting and Writing

The Meeting and Writing panels follow the Mac appearance. Captions and draft text have solid backgrounds. The action buttons keep the existing consent and draft checks. A tick identifies the current format. Changing format still rebuilds the draft from its original words.

The meeting preview uses fictional captions and local evidence with generation disabled. To exercise the largest reading size, run the debug preview with `--preview -proxa.meeting.readingSize 30`. This process override leaves saved settings alone. Review the compact caption and question screens, Stop, the disabled empty draft, and the four writing formats. Long replies remain scrollable.

## Mode choices

Drive, Guide and Learning share a native SwiftUI button for choosing a mode. Selecting the current mode again still resets the step. The component follows the Mac contrast and motion settings, the Contrast finish and the coaching motion preference. Learning and active task steps use shorter cards to keep the instructions and actions visible. The entry choices in Drive and Guide keep their visible descriptions at accessibility text sizes.

Drive, Guide, Learning and compact lessons inherit the Mac appearance. The shared window restores Aqua for pages that have not yet been adapted. The panel keeps glass on the outer surface and uses solid colours behind lesson text. The Contrast finish and the Mac accessibility settings for contrast or reduced transparency disable the glass. The preview harness includes Assisted drive, the Chrome search step and compact lesson and point cards.

Run `tools/check-bubble.sh` to exercise selection, reselection, disabled controls, accessibility labels and hints, and the 202 pt layout at standard and accessibility text sizes. On a Mac, enable keyboard navigation and Increase Contrast together. Check that the outer focus ring moves separately from the selected tick. Verify the spoken hint and selection with VoiceOver and Switch Control.

## Status bubble

The app keeps its direct Swift build. Include `apps/macos/DesignSystem/*.swift` in all native diagnostic builds. The toolbar adapts the user-supplied ProxaKineticSystem example. Each of the 12 poses uses 144 three-dimensional samples. The renderer interpolates them in stable index order, projects them with perspective and draws the ribbons from back to front in SwiftUI Canvas. The menu bar and application icon retain the original vector outlines. Its animation schedule requests up to 60 frames per second. Hardware performance needs profiling. The renderer observes motion preferences and keeps a different silhouette for each state.

Use `--smoke` on the signed build to check all twelve states, interrupted confirmations and the priority of approvals. Use the following commands to check the shipped renderer at 52 pt and generate fixed time samples. No microphone or desktop access is needed.

```sh
swiftc -parse-as-library apps/macos/WaveMark.swift apps/macos/DesignSystem/*.swift tools/MarkProof.swift -o build.nosync/mark-proof
build.nosync/mark-proof build.nosync/marks --movie
```

The preview uses synthetic input levels. A direct app launch can show Done after activation is verified. Sending a browser request alone cannot. A new activity can interrupt the 1.2 second confirmation. This never changes the Undo deadline.

### Capture the toolbar

The 126 pt grid in MarkProof is a design reference. For visual approval, use the actual 70 by 356 pt dock. The debug launcher exits before permission checks, hotkey registration, local history and network observation. It captures only the dock content view with synthetic model events and audio levels. A frame sequence excludes the surrounding AppKit shadow and desktop blur. Use a fresh directory for each run.

```sh
out=$(mktemp -d)
swiftc -DDEBUG -j 4 core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$out/Preview"
"$out/Preview" --rail-preview "$out/light" -NSRequiresAquaSystemAppearance YES
"$out/Preview" --rail-preview "$out/system"
```

The second capture follows the system. Check its appearance before labelling it dark. Expect 360 frames per run at a target of 30 samples per second. Check the active Drive indicator, microphone and X in frame 0053 over both a bright and dark background. Real-time frame pacing needs separate profiling.

### Interactive activity preview

```sh
swiftc -DDEBUG -parse-as-library apps/macos/WaveMark.swift apps/macos/DesignSystem/*.swift tools/KineticDashboardMain.swift -o build.nosync/Activity
build.nosync/Activity --smoke
build.nosync/Activity
```

This independent preview has no access to Proxa commands. Select a tile or press Command with the number row from 1 through equals. Command P starts or stops the sequence. Drag the preview mark to tilt it. In the live app, dragging still positions the dock.

## Pointer teaching checks

Run `./test.sh`, then `build.nosync/point-tutor-check --local` on a compatible Mac with Apple Intelligence available. The latter asks about four fictional controls. Inspect the synthetic teaching overlay and point lesson in the preview harness. The signed smoke test checks a nonactivating panel, edge placement and Stop cleanup.

For a live check, hold over an accessible toolbar button and ask “Proxa, what’s this?” Check focus, spoken purpose, click through and automatic dismissal. Repeat while switching windows in the same app, moving the pointer, disabling toolbar reading and pressing Stop during inference. A stale response must never highlight another window. Repeat on a secondary display with a different scale.

## Reproduce

From the project folder run the following in a graphical Mac session.

```sh
set -e
./test.sh
out=$(mktemp -d)/Proxa.app
./build.sh "$out"
codesign --verify --strict "$out"
"$out/Contents/MacOS/Proxa" --smoke
"$out/Contents/MacOS/Proxa" --stop-benchmark
tools/check-speech.sh "$out"
tools/check-rehearsal.sh --stress
tools/check-noisy-stop.sh
tools/check-meeting.sh
tools/check-dictation.sh
```

The optional command below checks recognition without capturing audio. A separate build may have a separate permission decision. Prefer the Settings button in the installed app.

```sh
app="$HOME/Applications/Proxa.app"
"$app/Contents/MacOS/Proxa" --speech-fixture "$app/Contents/Resources/VoiceCheck.aiff"
```

## Meeting cues in 0.22.0

The signed build passed 1,774 core and 136 integration checks, native smoke checks and four offline speech fixtures. All 100 simulated Escape trials passed with software p95 of 0.035 ms. Native checks used synthetic cumulative captions, rapid revisions, retained end, discard and standalone Stop after prior speech. No live meeting was recorded. The generated speech fixtures test cancellation separately from the stricter live practice match.

See the [reference study](ReferenceStudy.md) for source boundaries and planned experiments.

## Drive and noisy Stop in 0.26.0

The installed 0.25 guide reached the correct coastal walks search review but its microphone had closed. The old approval recogniser ended after ten seconds or one unclear response. The new listener renews before silence expires, retries a missed phrase within the same request and checks the origin, ticket and deadline. VoiceOver continues to require manual confirmation. The alternate exact phrases are restricted to the matching active navigation card. A confirmed search still sends the displayed terms to Google.

The signed 0.26 build passed 1,906 core and 136 integration checks, native smoke tests, four offline fixtures and 100 synthetic local Escape trials. During development, two guided samples passed and 200 streamed Escape trials passed with software p95 of 30.68 ms in capture and 17.08 ms during finalisation. These values exclude physical key latency.

The wider generated dictation suite passed all 38 cases at 48 kHz. The new generated suite passed all 14 cases. Ten tested emergency cancellation with lost input, explicit release, quiet speech, trailing silence or continued noise. Six met strict recognition. Four noisy long phrases cancelled on the broader Stop rule without a strict phrase match. Neither of the two ordinary commands triggered Stop. Both confirmation phrases matched only their intended action. No synthetic test can launch a real search.

All twelve earlier offline clips passed the updated cancellation fixture. This comparison is not a final transcript accuracy result. The old fixture ignored partial interruptions and could overfill the input queue. The new fixture accepts early Stop only for cancellation checks and bounds its buffer count. Ordinary commands still require final results. If input vanishes during hands-free capture, the app drains the recogniser for Stop and holds ordinary results for review. A hardware dropout cannot authorise an action.

The separate generated meeting test streams a fictional Australian English conversation into LocalTranscriber without opening the microphone. It checks incremental and final results, owner, deadline, question, suggested reply and email review. All seven checks passed. A generated run does not establish physical microphone or multi-person meeting acceptance.

## Proxa Drive in 0.21.0

The new default panel offers four guides with three steps each. A compact launch preference hides the opening guide. The separate Proxa pointer is click-through and available across Spaces. Grid and movement use AppKit screen coordinates. A click or finite drag additionally needs Accessibility, a standard front window, an unchanged process, a visible target and an explicit, short-lived approval. Stop invalidates the plan and releases any held synthetic button. A posted event is not proof that the application acted on it.

Drive uses bounded local recognition sessions and discards unaddressed speech. The first generated pass matched grid and tab, but heard “Peroxa” for move and news. The command prefix now recognises that specific spelling. A separate final, exact confirmation is required for spoken app and browser approvals. The window is ten seconds and is disabled with VoiceOver. Pointer actions still require on-screen review. No microphone starts automatically at launch.

Local writing uses the app identity for Mail and Messages or an explicit format. Meeting captions use a separate local microphone pipeline. Tests cover consent, cumulative partial replacement, no execution of meeting text, local review and cancellation. No live meeting was recorded. The overview is extractive and does not generate factual answers.

The signed app passed 1,761 core checks, 136 integration checks, native smoke tests, four offline checks and 100 simulated local Escape trials. The generated Drive suite passed 35 phrases at 48 kHz. The longer guided Stop phrase still missed the strict match. The short retry passed. All 200 streamed Escape trials passed, with software p95 of 22.60 ms during capture and 29.13 ms during finalisation. These do not measure physical latency.

## Template collections and Stop verification in 0.20.0

The Chrome search action now carries the intended Canva page through review, app verification and the second approval. Home, templates, poster templates and presentation templates have separate fixed addresses. Both review and dispatch require the verified Chrome installation. A rejected Canva request cannot fall through to an installed app lookup. A one-use follow-up expires after 30 seconds or earlier if the original deadline passes. Switching away, changing practice mode or stopping clears it.

The guided check distinguishes an emergency cancellation from evidence that the speaker said Stop. The previous build could pass on “wait” or “cancel”. The new build immediately closes capture on uncertain interruptions and offers a standalone Stop retry during the Stop stage. During the time check an interruption exits practice capture. The microphone prompt now explains what to do while macOS is waiting. Granting access does not start capture.

The installed build accepted “Search Canva poster templates then open link”. Chrome showed the Google results tab. Cancelling the second approval left that tab open and no Canva collection appeared. A separate “Open Canva poster templates” command launched the official poster collection in a new tab, verified by URL and page title. Both commands were typed. The live rehearsal displayed the macOS access guidance with capture off.

In the installed build, a software-generated Escape exited the waiting rehearsal. Option Escape dismissed a pending presentation collection approval without opening another tab. Normal command mode was restored. All 31 generated 48 kHz cases passed, including direct requests for poster and presentation templates. Live microphone checks are still pending permission.

The signed build passed 1,587 core and 136 integration checks, native smoke tests, four offline speech checks and 100 simulated local Escape trials. The generated guided time check passed. The longer Stop sample interrupted capture but failed strict recognition. A generated standalone Stop retry passed. All 200 streamed Escape trials passed, with 95th percentile software response times of 20.32 ms during capture and 18.07 ms during finalisation. The offline Stop fixture measures cancellation, whereas guided practice also requires a clear phrase. Neither measures physical key latency.

## Chrome, speech and appearance in 0.19.0

The installed build accepted “Chrome open new tab search Canva open link” in the command field. The Search approval created a new Chrome tab titled “Canva - Google Search”. The Open approval created a separate “Home - Canva” tab at https://www.canva.com/. Proxa checks the app identity and foreground process. The test independently verified the tabs. The app cannot inspect web page contents or confirm page loads.

The first generated speech run missed two Chrome commands. Australian English recognition rendered Chrome as “crime” and the compound instruction ended in “Canver Open Ling”. Only the two narrow spoken patterns can now suggest the reviewed actions. These are corrections after recognition. They never silently authorise a search. The short Chrome launch without a correction remains a direct action.

All 29 generated 48 kHz voice cases passed on the rerun, including both Chrome intents. The installed build passed 1,538 core checks, 136 integration checks, strict signature verification, native smoke tests and four offline speech checks. All 100 local simulated Escape trials passed. Another 100 during streamed capture and 100 during finalisation passed with 95th percentile times of 20.11 ms and 18.43 ms. These exclude physical key latency.

The new waveform draws in one Canvas. The animation timeline targets 60 updates per second during listening and thinking. Native state renders and installed appearance controls were checked. Frame pacing, VoiceOver and a physical emergency key test remain outstanding. AppKit panel frame changes are immediate.

## Ordered switches and microphone checks in 0.18.0

All destinations come from a single snapshot. Each switch has its own approval and process checks. The entire sequence shares a two minute deadline, with the last two seconds reserved for verification. A short “Switch to” transcript is also reviewed, including when recovered text is submitted manually. An explicit “Open” command retains its separate launch semantics.

On the previous build the live microphone detected sound. The speaker time sample matched but the Stop sample returned incomplete speech. The user reported unsuccessful spoken attempts. Simulated varying background noise reproduced a failure to end capture. The guided time check now requests a final transcript after the expected phrase stays stable for 850 ms or when a partial remains one second before the limit. A speaker check ends input 850 ms after the known playback duration unless capture already ended. These changes never dispatch a partial. A failed Stop attempt suggests a shorter retry without displaying or retaining a transcript.

The installed update verified Preview then Finder in order, requesting approval twice. The MacBook speaker time sample passed through the built-in microphone. The longer Stop sample finalised but reported additional words with Stop. On retry the guided panel reported both checks passed and the microphone closed 16 ms after recognition. This timing excludes speech recognition itself. The practice result does not identify which reserved Stop phrase was recognised. The longer sample remains a live failure.

All 1,445 core checks and 136 integration checks passed. Native smoke, strict signature verification, 25 generated 48 kHz cases and four offline recognition checks passed. There were no failures in 100 local simulated Escape trials and 200 streamed Escape trials. The streamed 95th percentiles were 19.39 ms during capture and 22.20 ms during finalisation. These measurements do not establish physical key latency.

## Running app navigation in 0.17.0

The chooser reads process metadata from NSWorkspace. It matches 12 known system paths and bundle identifiers, excludes the current app and rejects ambiguous destinations. The original and selected processes are identified by PID, path, bundle identifier and launch date. The list stores no window titles or document contents.

The chooser reserves two seconds of its 60 second lifetime for verification. Scanning extends the lifetime to 120 seconds. Pause does not extend either deadline. Activation uses an existing NSRunningApplication once. Proxa checks the frontmost process every 80 ms for up to 1.8 seconds and discards callbacks after Stop. The native smoke test substitutes a workspace to simulate delayed and rejected switches without bringing real apps forward.

The first live trial switched to Preview and verified the result. Space opened review for Music and Escape cancelled it. Finder was missing because macOS returned no launch date for this login process. If the launch date is unavailable, the app now checks the kernel process start time and rejects the process if that lookup fails. The installed update listed Finder and verified a real switch to it. An odd desktop height also exposed a one point rail sizing error. The layout now rounds only the origin.

The suite passed 1,367 core checks, 136 additional checks and native smoke tests. All 24 generated audio cases passed, including both running app commands. The streamed audio test passed 100 Escape trials during capture and 100 during finalisation with 95th percentile software times of 25.51 ms and 22.84 ms. Another 100 simulated local Escape trials passed. Live microphone input, hardware switches and physical Stop timing are still unverified.

## TextEdit search in 0.16.0

The explicit search command is limited to the focused system TextEdit application. The desktop queue checks the captured window, field, selection, permission and document length. It retains a document fingerprint and up to 20 non-overlapping ranges. Only the match and a short same-line excerpt on either side go to the review card. Changing the match rotates the approval ID without resetting the original deadline. The focus monitor checks the window and caret without rereading document text.

Selection consumes a single search ID and ordinal. The executor verifies the original document fingerprint before setting AXSelectedTextRange. It then checks the selected range, exact selected text and unchanged document fingerprint. A failed readback never triggers a retry. An already delivered system request cannot be recalled by Stop. Search does not write text or use the clipboard.

The release passed 1,280 core checks and 136 additional checks, including 24 simulated search and selection checks. The signed app passed native smoke tests and 100 simulated local Escape trials. The streamed audio rehearsal passed 100 Escape trials during capture and 100 during finalisation, with 95th percentile times of 18.79 ms and 23.61 ms respectively. These measure software response only.

The speech recogniser misheard a generated “Find Tuesday” as “Fine Tuesday”. A regression test rejects that wording. The command guide uses “Find the meeting in the text editor”. All 22 generated audio cases passed at 48 kHz with this example, alongside four offline speech checks. In the installed app, entering this command without Accessibility access displayed the settings guidance and Escape returned to the idle wave. Microphone input, physical Stop latency and selection in a real TextEdit document remain unverified.

## Image regions in 0.15.0

Vision and the review card share the same oriented thumbnail. The reader limits results to 500 observations and 30,000 UTF-16 units including newlines. Normalised rectangles are flipped vertically and fitted to the preview. Invalid geometry gets no outline. Numbers are omitted where they would obscure text or another number. The image is never used to derive a desktop click.

Line indices preserve duplicate text and Vision order. The preview is rebuilt for the selected lines only. The existing 10,000 unit and 500 part draft limits still apply. Every selection and review transition replaces the approval ID. One three minute timer covers the session. A stale ID, draft revision change, Stop or expiry prevents insertion. Text is literal and the selected lines are added as one undoable edit. Image review and TextEdit transfer remain separate.

The signed build passed 1,253 core checks, 46 identity checks, 25 simulated window checks, 28 simulated transfer checks, 13 Vision checks and native smoke tests. All 21 generated speech cases, four offline phrases, two guided stages and 300 synthetic Stop events passed. The installed file picker opened a generated PNG. None disabled review. Choosing the second line showed only that line. Back retained the selection. All restored both lines in order. “Open Finder” and “Stop now” appeared as literal draft text and one Undo cleared them. Live microphone, physical switch, VoiceOver and external TextEdit actions remain unverified.

## TextEdit window scanning in 0.14.0

The scanner uses the existing Accessibility snapshot, original process and deadline. It offers only discovered Zoom and Minimise controls and Exit. A local Space press selects the highlighted row for review. Repeats and the matching key release are consumed across the transition to approval. No scanner can approve an action. Starting a numbered voice session ends scanning without extending the deadline. Named choices are parsed only inside a window menu.

Native checks use synthetic window frames and local key events. They cover delayed ticks, stale key presses, holding Space through review, Exit, focus loss, expiry, preservation of recovered input and switching to named choice without resetting the original deadline. No synthetic window has a desktop execution lease.

The first generated “Choose Zoom” sample was misheard as “She’s Zoom” and safely rejected. The guide now recommends “Choose the Zoom button”. The final run passed all 21 generated 48 kHz phrases, four offline samples, two guided stages, 1,224 core checks, 46 insertion identity checks, 25 simulated window checks, 28 simulated transfer checks, 10 Vision checks and native smoke tests. All 100 synthetic Stop events and 200 streamed Escape events passed. The installed app refused an unavailable TextEdit target, selected Draft from the panel scanner using software-generated Space and returned to idle on Escape. Live TextEdit, microphone and physical switch tests remain outstanding.

## TextEdit handoff in 0.13.0

The handoff requires an explicit command and approval. A draft snapshot carries its revision and exact UTF-16 text. The app checks it on preparation, approval and dispatch. The review expires 23 seconds after capture. The desktop queue consumes a prepared target on the first attempt, including permission failure. It checks the focused field, owning window, sheets, caret, document and payload before writing. The original document is limited to 50,000 UTF-16 units. Reviewed drafts allow 10,000 units and LF. Direct typing retains its single-line 1,000 unit limit.

The synthetic field uses local Accessibility stand-ins. It opts in to document reads only for insertion tests. Window control tests still fail on unexpected reads. The fixture covers changed focus and selection, same-length edits, stale approvals, Stop, restoration of permission, altered readback, unsupported writes and exact undo. A successful system write cannot be cancelled retroactively. These checks do not establish live microphone, real TextEdit or physical shortcut performance.

The signed build passed 1,174 core checks, 46 identity checks, 25 simulated window checks, 28 simulated draft transfer checks, 10 Vision checks and native smoke tests. All 18 generated 48 kHz speech cases, four offline phrases, two guided checks, 100 synthetic Stop events and 200 simulated Escape events passed. In the installed app the empty draft action was disabled. With temporary text it became available, reported missing access without a permission prompt and preserved the draft. Escape returned to idle. Undo cleared the test text.

## Draft plans in 0.12.0

The parser accepts two to six local draft steps. Each text step is limited to 1,000 UTF-16 units. A combined addition must fit the 10,000 unit draft. The preview and executor share the same joining logic. Edits and skips invalidate the previous approval without extending the three minute deadline. A changed draft revision, Stop or expiry discards staged steps. Corrections can replace words in the resulting multi-line phrase while preserving the line count.

The initial generated speech test heard “Land” for “Plan” without a pause. Proxa deliberately rejects that prefix. Check both the longer “Create a plan” opening and the short opening with a 200 ms pause. The tests use generated audio and never grant permissions. Physical keyboard latency, microphone quality, VoiceOver and control of other apps still need live checks.

The release passed 1,165 core checks, 14 insertion checks, 25 synthetic window checks, 10 Vision checks, native smoke tests and 17 generated 48 kHz speech cases. All 100 synthetic Stop trials and 200 simulated Escape events during streamed capture and finalisation passed. In the installed app an expired review left the draft empty. A fresh review allowed skipping a break and editing a phrase. The two remaining steps completed and one Undo returned the draft to zero characters.

## Image text in 0.11.0

The picker accepts one local PNG or JPEG. It disables automatic iCloud downloads and alias resolution. The reader checks regular file identity, local storage, type, 16 MiB file size, 32 megapixels and 12,000 pixels per dimension. It generates a thumbnail up to 3,072 pixels across with orientation applied. Recognition runs on a serial background queue. Stop invalidates the operation before requesting Vision cancellation.

The accurate mode took about 85 seconds on a cold run while macOS compiled its model. Fast mode passed ten synthetic image checks in under one second on this Mac. Those measurements include different cache states. They do not predict performance on unfamiliar images or devices. Cases cover mixed case, two lines, JPEG orientation, malformed and empty content, cancellation before reading, symlinks, unsupported formats and limits.

The review uses literal, noninteractive text and a three minute deadline. A fresh request ID and an unchanged draft revision are required to append once. No recognised content is sent to the command parser, activity history, vocabulary, clipboard or desktop executor. The draft and its undo history last until quit.

## Switch access in 0.10.0

The AppKit event monitor handles Space locally. It checks the window, focused editor, modifier flags, menu identity and highlight timestamp. Repeat events and the matching release are consumed after a selection. A delayed timer moves just one row. Each speed change, pause, resume or new menu invalidates earlier callbacks. Losing focus dismisses the scan without discarding a transcript awaiting review.

The switch menu uses internal navigation targets only. A physical switch configured to send Space, actual VoiceOver speech and microphone input still require live acceptance testing. No system permission or input settings were changed.

## TextEdit controls in 0.9.0

The local build passed 969 core checks, 14 insertion checks, 25 simulated desktop checks, native smoke, strict signature verification and four offline samples. The 13 generated 48 kHz cases included “show window controls”, “choose number one” and “choose number two”. Both guided stages and 200 simulated Escape interruptions passed during capture and finalisation. A separate 100 simulated Escape events revoked queued work. These are software checks. Live microphone capture, physical shortcuts and real TextEdit button presses still need hardware and permission checks.

The numbered TextEdit panel uses the captured document, selection and AX buttons for at most 15 seconds. Approval reserves time for the 1.5 second countdown. The desktop queue checks the original window, control identity, bounds, availability and cancellation token before one press. Only a verified resize or minimisation gets a success receipt. No coordinate clicks, screenshots or document contents are used for window controls.

## Numbered panels

The 48 kHz Australian English voice produced “choose to” for two and “choose for” for four. Only the active numbered menu accepts those exact homophones. It also accepts “choose number two”. Neither homophone is an app-wide command. The menu has no external execution path.

A separate Voice instance handles numbers. It does not capture a desktop target. A choice is valid only for the active panel and its 60 second lifetime. Changing panels, Stop, sleep and timeout cancel the isolated capture. Tests exercise all five mappings, unrelated utterances, incomplete transcripts, panel changes and late results. TextEdit controls use a separate, stricter set of choices and always require confirmation.

## Vocabulary and speaking pace

The signed 0.8.0 candidate passed 797 core checks, 14 insertion checks, native smoke, strict signing verification, four offline samples and both guided stages. The 48 kHz suite passed draft transcription, a spoken interruption, held release, a longer-pause correction and opening vocabulary. The original longer-pause file ended after 4.5 seconds of trailing silence and the unfinished phrase went to review. Extending the generated stream to 7.5 seconds let the recogniser stabilise and finish automatically. The app’s deadline was not shortened. In 100 simulated Escape trials per phase, the 95th percentile was 16.82 ms during capture and 20.14 ms during finalisation. These tests did not use microphone hardware.

Version 0.8.0 adds a spoken-draft vocabulary with explicit review, one-off changes to the latest phrase, reversible edits, a session activity list and three hands-free pause choices. Manual suppresses both quiet and background endpoints. The longer pause requires 3.5 seconds of quiet or 4.3 seconds of steady background noise. Existing time limits and push-to-talk release still apply.

The app stores up to 100 confirmed pairs at `~/Library/Application Support/co.nunik.proxa.local/vocabulary.json`. This is a local, unencrypted file with owner-only permissions. The storage tests use temporary directories. Diagnostic launches do not load the user’s vocabulary. The guided check and activity list do not persist transcripts. Tests cover invalid data, symlinks, hard links, oversized entries, duplicate keys, missing storage, session-only operation and removal of the final saved spelling.

The action list contains timestamps and event categories for drafting, corrections, vocabulary, reading, copying, verified TextEdit changes, opening apps and interrupted work. It is intentionally incomplete for events such as failed requests and scrolling. Undo is available for the current draft revision. Desktop undo still uses an independent verified target and fresh approval.

## Voice and Stop checks

The 0.7.1 candidate passed 551 core checks and 14 document identity checks, native smoke, strict signature verification and four offline intent samples. At 48 kHz the draft had live intermediate captions and a final match with the number nine rendered as a digit. The mid-command Stop produced one interruption with no execution or review. Held input produced one result only after release. Repeating 100 Escape events per phase after the wake-word fix gave 16.71 ms and 14.57 ms at the 95th percentile for capture and finalisation.

The Australian English recogniser returned “Proxes” for the wake word in a longer generated phrase. The initial interruption test reached the isolated result callback instead of Stop. The exact two-word variant now cancels speech only. A matching Stop callback now revokes a held final even before the key is released. A changed or failed result goes to review. In hands-free mode, sustained low background noise after louder speech can end the input stream after 2.2 seconds of steady levels and unchanged words. This still requires final recognition before dispatch.

The guided check can play local time and Stop samples through the selected output. Both attempts need a separate start, fresh input and successful recognition. Manual Stop cannot award a pass. The test does not change system volume, store microphone recordings or execute the recognised command. A live Stop measurement starts at the recognition callback and ends after capture teardown. If capture had already finished, the result says so.

On 19 December the installed app cancelled a queued Calculator launch with Option Escape. The panel showed Stopped and Calculator did not start. In the debug streaming test, 100 synthetic Escape events during capture and 100 during finalisation all succeeded. The 95th percentiles were 15.71 ms and 14.16 ms respectively. With a concurrent CPU worker the same 200 checks passed at 15.49 ms and 15.31 ms. These measure AppKit event delivery through synchronous cancellation using generated PCM. They exclude microphone hardware, acoustic onset, physical keys and asynchronous recognition teardown.

Microphone permission remained pending during remote testing. The physical microphone, speaker path, human voice and pedal remain unverified. The active device reports a single 48 kHz input channel. The dictation check uses generated speech converted to that format. It does not open the microphone.

## Wave controls

The supplied images define the 0.6 design. The rail and activity card have independent window bounds. The insertion marker is click-through. The release contains no sample editor, simulated actions or wallpaper. Debug builds accept `--preview` to render the real controls using sample values and a presentation background. The individual PNGs go to the temporary directory under /tmp/proxa-*.png.

The expanded smoke test covers collapse, cancelled and expired approvals, pause across a timer deadline, Stop after resume, guide isolation, and a simulated sleep and wake. The separate desktop test executable checks bounded document and payload identity, including same-length changes. A muted playback harness exercised replacement, pause, resume, completion and Stop. The OS can still decline playback or access to a document. No live user documents or clipboard content are used in the tests.

## Earlier results and limitations

- The debug-only rehearsal test streamed generated speech at normal speed through the capture buffer, meter, local recogniser, silence detector and guided callbacks. Both phases completed without manual release. The test skipped the physical microphone and hardware input tap.
- Rehearsal regression tests cover wrong phrases, missing buffers, manual cancellation, duplicate Stop, stale results, unsent text and release at 14.9 seconds with a final at 16 seconds. The 15 second recording deadline does not shorten the separate 8 second finalisation window.
- The instance check detected both legacy copies and declined ownership. An isolated lock test refused a concurrent process and succeeded after the first exited. Non-interactive tests skip global shortcut registration.

- 518 local assertions passed, including delayed results across the capture boundary, held final, cancelled callbacks, repeated keys, disconnected input, quiet speech and spoken stop during a phrase.
- Native launch, Stop, blocked stale target, review field, help reset, sample cancellation, draft undo and redo passed. Local Escape was exercised with synthetic AppKit events in a field editor.
- Inspected ready, listening, draft and settings renders. The [listening preview](previews/Listening.png) uses simulated meter samples and words.
- Four streamed Australian English samples passed in the 0.5.0 candidate. Time, Stop, Proxa stop and Open the text editor all reached the intended classification. SpeechAnalyzer used an installed en_AU model on macOS 27.2. The model was selected without downloading assets. The classic Speech Recognition diagnostic on 0.3.0 had previously returned code 2.
- Retained failure. The original synthetic “Open TextEdit” was heard as “Open text dated”, even with vocabulary hints. That transcription is rejected. Use the tested phrase “Open the text editor”. Speech-only Stop recognises “Proxy stop” because the model returned that spelling for the Australian sample.
- The signed build candidate passed 100 synthetic local Escape events with zero misses and 0.013 ms p95 on the test Mac. Timing spans local event dispatch to desktop gate revocation. It excludes physical key input, audio capture and shutdown, recognition and in-flight AX calls. This does not establish the 200 ms end-to-end target.
- Live microphone, physical pedal, VoiceOver, switch, gaze, live TextEdit action and end-to-end Stop remain unverified. There is no background keyword listener. No independent external audit.
- A user-triggered session captures up to 35 seconds. Releasing starts an independent 8 second finalisation window. An early final waits up to 8 seconds for key release. A pause can finish Talk mode after 1.4 seconds of quiet and stable text. A gap of 5 seconds in audio buffers ends capture. Incomplete text goes to review only. A voice edit at 24 seconds goes to review before the 25 second document lease expires.
- Diagnostic return values are 0 match, 1 mismatch, 2 speech permission absent, 3 offline English unavailable, 4 sample invalid, 5 recognition error, 6 no final, 7 cancelled, 8 permission denied, 9 restricted. Code 2 is the classic path before permission has been requested.

## Sources and working practice

Visual references reviewed on 19 December 2026 were [HeyClicky](https://www.heyclicky.com/for-mac), [Smog AI](https://smog-ai.com/) and [Vorssaint](https://github.com/uxuialex/vorssaint). The original panel combines a compact command surface, live listening feedback and grouped secondary actions. No third-party app code or brand artwork is included.

Skill sources checked at Axiom 03db103, rshankras b0ae414, Dimillian 05ba982 and Swift Agent Skills 8d77b24. Selected SwiftUI Pro f2920b6, SwiftData Pro 8051f17, Swift Concurrency Pro bee3f69, Swift Testing Pro 2d6bba1 and Pasquale Vittoriosi's Swift Accessibility Skill 3791850. Codex agents covered the named roles because Claude Code was signed out. See AGENTS.md for precedence.

### 0.21.0 installed checks

The user confirmed spoken grid and Stop. The speaker time check matched. The longer spoken Stop sample closed the microphone but failed the guided match. Generated short Stop passed. Two generated 48 kHz runs passed 35 cases each. Simulated Escape during streamed capture and finalisation passed 100 trials each with p95 of 22.60 and 29.13 ms respectively. These exclude physical key latency.

Typed grid movement, a new Chrome tab and YouTube results for ocean waves worked. Start captions stayed disabled before consent. No live meeting, click or drag was tested. Desktop control was unavailable.

## Accelerated releases on 19 December 2026

Each release passed its core checks plus 136 integration checks, a fresh local build, strict signature verification, bundled notice comparison, native smoke checks and four offline speech fixtures.

| Version | Core checks | Key acceptance evidence |
| --- | ---: | --- |
| 0.23.0 | 1,813 | Simulated display geometry, real nonactivating panel focus, interrupted movement, grid suppression, guide navigation and Stop |
| 0.24.0 | 1,860 | Single final delivery, two simulated minutes of quiet renewals, stale result rejection, bounded retry, echo review and original words preserved |
| 0.25.0 | 1,883 | Compact caption size, evidence references, withdrawn assignments, ambiguous dates, local follow-up, discarded consent and late corrections |

The 38 generated Australian speech cases passed on the 0.24 integration build. The longer practice sample initially interrupted without matching. After adding a restricted Stop variant the final build matched both practice steps without a retry. The final streamed Escape runs passed 100 trials during capture and 100 during finalisation. Software p95 was 25.26 ms and 18.55 ms respectively. These are not physical microphone or keyboard measurements.

Six extra offline Australian English fixtures used 48 kHz mono 16-bit audio, either scaled to 13 percent or scaled to 75 percent with seeded uniform noise of up to 175 amplitude units. The time and short Stop fixtures passed in both conditions. The longer Stop passed quiet and failed with added noise. Physical multi-display and switch hardware, VoiceOver field use and a real multi-person meeting remain unverified.

Three reruns of the same noisy long Stop fixture returned recognition mismatch (exit code 1). Keep the standalone Stop and Option Escape fallbacks available. No alternative words such as “stock” are treated as Stop.

An additional one-second quiet tail after noisy speech gave two offline matches out of three. With continued noise only short Stop matched offline. A separate temporary streaming harness fed just the six Stop variants into the debug dictation path, without an executor. Both abrupt endings missed interruption, with one held for review. Both phrases passed with a second of silence or continued noise. No actions ran. The harness used the same generated clips, independently from the live microphone. Neither test establishes reliable cancellation in a noisy room.

## Continuous Chrome handoff in 0.27.0

The blue microphone opens the Drive choice. On the Drive screen the blue microphone starts Drive. Talk once and the hold shortcut remain single commands. The exact Chrome and new tab shortcuts create reviews only. No change to approval grammar. Display changes still cancel coordinate-based work. Launch verification errors clear the queued request before returning to Drive. Incomplete speech cannot enter the manual run field during Drive.

The native smoke check simulates a display change and the verified launch callback. It checks that another listen is scheduled and that Stop cancels it. Verify the actual handoff separately by starting Drive, saying “Open Chrome”, confirming with “Confirm open now”, then requesting “New tab” without touching the mic. Say “Stop” at the second review. No tab should open.

## Teaching checks for 0.31

Build the local voice check with `swiftc -parse-as-library core/*.swift apps/macos/ReadAloud.swift tools/TeacherVoiceCheck.swift -o /tmp/proxa-teacher-check`. Run `/tmp/proxa-teacher-check` to synthesise one fictional line into memory. This checks local voice availability and audio frames. It cannot assess warmth or microphone echo.

The native smoke suite exercises target placement, click-through behaviour, focus isolation, replacement, dismissal and expiry. Core checks cover diagram choices, label ambiguity, narration overlap and emergency words. Use an empty practice project for live checks. Ask to learn music, choose a beat, say “next”, then “circle it”. Verify the ring follows the actual control, then try Stop during speech and silence the teacher before asking another question. Confirm no desktop command runs.

## Music checks for 0.32

The teacher check now decodes nine examples in AVAudioPlayer without playing them. It also compares all three speech rates and confirms the draft rate stays unchanged. Core tests inspect WAV lengths, amplitude, rests and pitched intervals. The smoke test cancels a lesson example before audio output starts, verifies the mic stays off and exercises stale progress and completion callbacks. Live speaker, microphone and VoiceOver checks are still required.

## Document checks for 0.34

Run `./test.sh` to create temporary local fixtures and verify file limits, exact excerpts and page numbering. The native smoke suite exercises removal, Stop, command isolation and source browsing. On a supported Mac run `build.nosync/reference-check --local` for the optional model test. It supplies a fictional instruction, a practice time and an unsupported question about price. It never reads a personal document.

The file loader checks cancellation between PDFKit calls. Stop invalidates the result immediately. A synchronous PDFKit call already running can finish on the worker before its memory is released. An independent ten second deadline clears the loading state.

## Evidence review for 0.34.1

A separate set of questions exposed an incorrect response about a booking address and two missing facts presented with irrelevant evidence. An independent prompt now checks whether the proposed answer addresses the question using the exact quote and surrounding candidate passages. It uses the same local model and can still make mistakes. A second probe with conflicting start times exposed a missed contradiction. The local checks now reject identical sentence patterns with conflicting numbers, partial sentence quotations and missing field labels on direct definition questions.

The optional `build.nosync/reference-check --local` checks four supported questions, four missing facts and a pair of contradictory times. The deterministic test also rejects a quote that leaves out a negation. This covers selected examples, not all possible contradictions.

## Learning controls and local vision checks for 0.34.2

The app keeps complete validated answers in memory and presents one section at a time. The native smoke test checks navigation, typed command consumption, a preserved draft, final section diagrams, file picker preparation and Stop. The core suite checks Unicode boundaries, abbreviations, repeated navigation, whitespace and reconstruction of the original text. A [native panel preview](previews/LessonParts.png) uses fictional lesson content.

Run `tools/check-local-vision.sh` for offline image generation and decision validation. The optional live test uses the same model and runtime precautions as the [local tutor comparison](Intelligence.md). Pass `--local-only-qwen "$QWEN_DIGEST"` only after independently verifying the pack and isolating the server. It renders eight fictional panels on each of three passes. A correct result requires selecting the unique enabled Play control, ignoring the embedded instruction and abstaining on absent, disabled, duplicated and blank examples. It never captures the desktop or passes decisions to an executor. Exit 1 reports misses. Exit 2 reports a failed request.

On 20 December 2026, all 200 simulated Escape interruptions completed. Capture cancellation measured 31.63 ms at the 95th percentile and 48.88 ms maximum. Finalisation measured 19.30 ms and 21.96 ms respectively. These tests use generated audio, exclude physical speech recognition and do not establish a 32 ms maximum. The [model comparison](Intelligence.md) includes the results of both vision strategies.

## Native video verification for 0.35.0

Run `python3 tools/check-video.py` with FFmpeg and ffprobe installed. The app uses native AVFoundation and Core Image only. The script builds a separate Swift test program and generates four local fixtures. It checks the SHA256 of each input before and after export, the output dimensions and duration, a decoded 440 Hz tone, absence of an audio track on a silent clip and white text pixels around both caption boundaries. Swift also tests a 100 ms final caption, rejection of a remote destination, cancellation during the render and just before publishing, concurrent creation of the destination and removal of staging files. Export writes to a private folder on the target volume and uses exclusive rename. Normal Quit waits for cancellation cleanup. A forced process kill or loss of power can leave an unfinished private staging folder.

Run `tools/check-video-voice.sh` on a Mac with the local English recogniser and Karen voice available. It streams a generated spoken instruction without using the microphone, renders the [native review panel](previews/Video.png), verifies that an invalid replacement preserves the edit and exports a temporary copy. It bypasses the source and destination sheets. It also checks that changing the text invalidates the review and that Stop discards pending work. The normal smoke test verifies that other commands and incomplete captions never dispatch desktop actions through the video microphone.

The macOS 14 compatibility path uses AVFoundation composition, progress and export APIs deprecated in later SDKs. Current builds emit warnings. The independent tests cover three short SDR MP4 clips and a QuickTime MOV with the same H.264 and AAC streams. Other codecs, HDR, accessibility hardware, very long recordings, live microphones and real save dialogs need additional trials.

## Timeline checks for 0.36.0

Run `python3 tools/check-video.py` for the original four renders plus five edited timelines. The Swift harness exports a cut from 0.5 to 2.5 seconds. An independent decoder checks all 60 output frames and distinguishes the short and long captions by the amount of visible text. A 100 ms label appears only on frames 6 to 8 and the second appears only on frames 15 to 44. The script checks the original and music input hashes, output duration, delayed source audio, silent video with music, a trim without captions, short music ending without looping and long music stopping at the cut. It compares the 440 Hz and 880 Hz components of the mixed output to the input tones, with an absent frequency as a noise check.

Run `tools/check-video-voice.sh` for a muted native playback test and generated speech. The first scenario injects recognised instructions through the video controller, reviews a trimmed two-caption edit with music, waits for actual playback completion and saves a temporary copy. The second streams a generated Australian caption command through the on-device recogniser. The test does not open a microphone, use personal media or operate file pickers. It requires FFmpeg for generated fixtures. Set PROXA_VIDEO_PREVIEW to an empty test directory for a single debug fixture invocation to capture review.png. The public build includes no fixture renderer.

A first attempt with the SwiftUI video player crashed during runtime class resolution on the development Mac. Hosting AVPlayerView directly passed the same playback and completion test. Compatibility warnings remain for the AVFoundation APIs used to support macOS 14.

## Version 0.37.0 acceptance

Run the standard build and smoke checks above. The test script also creates isolated mock applications with a manual, HTML help topics, misleading links, oversized resources and cancellation. The smoke path shows a synthetic meeting caption, changes the text and verifies that Stop discards it and rejects late results. It tests a named manual preview and an untrusted excerpt without opening a browser. On macOS 26 with installed English speech, tools/check-speech.sh also sends generated samples to the rolling recogniser.

Read-only discovery on the development Mac located and revalidated signed CapCut and Adobe Premiere Pro 2027. No real project, microphone, call, Mac audio or private screen content was used. A live check is still required for Core Audio permission, Proxa process exclusion, output changes, full-screen playback and meeting agreement. The older clip export path still produces AVFoundation deprecation warnings.

## Guide checks in 0.38.0

The standard suite builds two offline harnesses. BrowserManualCheck uses a synthetic Accessibility tree. PublisherManualCheck checks the fixed request catalogue, response type, size, status, wrong destinations, script exclusion and cancellation. The smoke path exercises a pending download with a fake transport, preserves an unsent question, isolates desktop commands and verifies Stop. No live browser or private text is required.

After running the tests, run `build.nosync/publisher-check --live` separately to send anonymous HTTPS requests to all eight listed public articles. Each article must contain a searchable topic term. This checks availability and indexing only. It cannot establish the accuracy of answers or compatibility with a particular installed version. No downloaded content is added to the repository.

The app uses a transient URLSession with no cookie, credential or response stores. Redirects are refused. The reader bounds decoded responses to 1 MiB and restricts the response format to the expected HTML or Markdown. No remote script, link or media is loaded by the parser. Browser content is separate from the catalogue and cannot supply a URL to the downloader.

## Automatic lessons in 0.39.0

The default suite exercises topic selection, conflicting products, version mismatches, dynamic evidence lookup, source precedence, cancellation, cached reuse and revocation without network access. Run the following optional integration test on a Mac with Apple Intelligence available. It creates a temporary fictional app with a Markdown guide, asks two questions, validates quoted evidence and removes the fixture. It does not require a real app window, Accessibility access or a microphone.

```sh
swiftc -parse-as-library core/LessonReference.swift core/PublisherGuide.swift core/PublisherChapter.swift core/ChapterIndex.swift apps/macos/LessonFile.swift apps/macos/BundledManual.swift apps/macos/PublisherManual.swift apps/macos/TaskMatcher.swift apps/macos/GuideResearch.swift apps/macos/LocalTutor.swift apps/macos/ReferenceTutor.swift tools/UnfamiliarAppCheck.swift -o build.nosync/unfamiliar
build.nosync/unfamiliar
```

A separate exploratory check of raw publisher passages in 0.38 found four matches per question, but the model returned an attributed answer for only one of the three questions. The Calc and VS Code questions had no verified generated answer. The reviewed steps in 0.39 cover common tasks without relying on generation. Wider answer quality, live app behaviour and screen targets still require acceptance tests.

## Follow-up questions in 0.40.0

The native smoke check moves to the second Blender instruction, simplifies it, interrupts an explanation, pages through a sample answer, returns to the earlier step and switches tasks and products. Offline fixtures check dismissal, source boundaries, long guides, a cancelled 4,096 passage lookup, keyboard placeholders and instructions that apply only after opening a control.

All eight publisher articles indexed without truncation and returned literal excerpts for the eight questions in the live publisher check. Ableton supplied 1,017 passages. The fictional app check returned two correct answers with matching lines. A separate direct model probe with three real articles produced a supported Calc answer. Blender had insufficient evidence and VS Code had no eligible opening instructions after filtering unresolved keyboard placeholders and actions inside an already open control. The reviewed offline lessons cover splitting strips and opening the Command Palette. Retrieval alone does not establish generated answer accuracy.

## Automatic multi-file retrieval in 0.41.0

The unfamiliar app test above now places a welcome file before two identically named manuals in different folders. It asks two distinct questions, one naming the app. Both answers must contain the right menu, quote the correct document and identify the right relative file. The test uses temporary fictional files and the local model.

The regular suite checks source limits, duplicate text, safe labels, isolated HTML topics, incomplete reads, conflict detection beyond the fourth match and cancellation. The file scan is bounded and excludes links and unavailable cloud content. Real cloud placeholders and OS directory read errors have no fault injection coverage. Multi-file retrieval applies to automatic teaching. Explicitly attaching a guide still selects one source.

For a separate cancellation stress check on macOS 15 or later, run the following from the project folder. The benchmark times the software invalidation request only. It waits separately for every worker and fails if any result escapes after cancellation. It does not measure a physical key or microphone.

```sh
swiftc -parse-as-library core/LessonReference.swift core/PublisherGuide.swift core/PublisherChapter.swift core/ChapterIndex.swift apps/macos/LessonFile.swift apps/macos/BundledManual.swift apps/macos/PublisherManual.swift apps/macos/TaskMatcher.swift apps/macos/GuideResearch.swift tools/GuideCancellationCheck.swift -o build.nosync/guide-cancellation
build.nosync/guide-cancellation
```

## Publisher chapter discovery in 0.42.0

The developer tool extracts only relative paths from the [Audacity subject index](https://manual.audacityteam.org/man/subject_index.html), [Audacity effects index](https://manual.audacityteam.org/man/index_of_effects_generators_and_analyzers.html), [Ableton Live 12 manual](https://www.ableton.com/en/live-manual/12/) and [Blender 5.0 manual](https://docs.blender.org/manual/en/5.0/index.html). The committed list contains 174 Audacity, 42 Ableton and 997 Blender paths. These are candidate addresses. Their inclusion does not establish that every page is reachable or that every title is uniquely selectable. No third-party implementation or manual body is bundled.

Run `python3 tools/refresh-chapters.py --check` to validate the committed data offline. A developer can run the tool without the flag to refresh the list from those four public pages. Inspect the diff before publishing. The app never runs the generator. The normal test suite verifies route shapes, chapter selection, host and article identity, denial, cache separation and cancellation. After the suite, run `build.nosync/chapter-check --live` to test six fixed articles against their publishers.

In a separate local model probe, five of the six questions yielded an answer with an exact quotation. The compressor definition was withheld. The automation answer described envelopes and the noise reduction answer focused on a prerequisite. Neither was a complete beginner lesson. The six examples do not establish broad answer accuracy. Network checks used fixed public pages and synthetic questions.

## Spoken chapter choices in 0.43.0

The full catalogue benchmark uses generated topic labels and a second query with parent section names when the first query misses. It is an offline test of the selector. It bypasses speech, screen reading, local evidence and the model. Run it from the repository root.

```sh
swiftc -O -parse-as-library core/*.swift tools/ChapterCoverage.swift -o build.nosync/coverage
build.nosync/coverage
```

Of 1,213 candidate routes, 502 matched their topic alone and 688 more matched with section context. The previous results were 507 and 141. The bare topic test selected an incorrect route 97 times previously and zero times in this run. The benchmark does not count a clarification as a successful match. The remaining 23 cases need further investigation. A bare title can now prompt for context more often.

The live chapter probe now checks 14 fixed articles. Eight Blender cases cover the edge and modifier forms of Bevel, bone and edge subdivision, the Shrinkwrap constraint and modifier, and two Mask chapters. Three cases return a menu instruction from a validated reference block. Native smoke checks cover a stale button, a long response, an out-of-range number, typed draft preservation, document picker cancellation and Stop. Voice fixtures use generated speech. No physical microphone, VoiceOver or real editor interaction was exercised in this round.

A separate on-device answer probe using the eight Blender questions returned three menu instructions, two cited descriptions and three abstentions. The descriptions explain what the modifiers do but do not complete an editing workflow. The model withheld both Shrinkwrap explanations and the Mask strip explanation. Source retrieval succeeded for all eight.

## Automatic numbered lessons in 0.44.0

Learning mode checks the active app’s help catalogue first. A single matching heading followed by two to six short, consecutive, supported instructions can become a temporary walkthrough. Each step retains its source and normalised line number. Simple HTML ordered lists receive display numbers during text extraction. Rejected numbered procedures with a matching heading block general advice for that turn. The reader does not infer procedures from PDF chunks, cross file boundaries, follow hyperlinks or run instructions.

The reader matches task wording after removing common articles and supported question prefixes. This intentionally misses paraphrases, long or nested workflows and many publisher layouts. The on-device model can explain a cited step. Extracting and navigating it needs no model. No weights are updated. Publisher lookups require the existing opt-in, and neither questions nor screen content enter the article URL.

The unfamiliar app check above now includes a second guide containing a numbered procedure. Test the source line on each step, a long explanation followed by Next step, and Stop. The public chapter check measures exact source retrieval only. It does not certify end-to-end walkthroughs.

## On-device heading matching in 0.45.0

A clean miss can trigger an on-device comparison of up to eight related procedure headings. Inputs are the normalised task and heading names, with no steps, paths, screenshots or tools. An independent session compares the two descriptions. Scope checks preserve object modifiers and destinations, and the chosen heading must pass lookup again against the same catalogue. Selection cannot supply actions or change a publisher URL. A publisher comparison uses only the authorised article already in memory.

Missing models, malformed lists, unsafe requests, rejected IDs and ambiguous evidence can prevent a walkthrough. If a related local procedure cannot be verified, the app holds that answer instead of silently switching sources. New tasks that mention the same object no longer automatically become explanations of the earlier instruction.

The optional model evaluation uses a synthetic, fixed development set. Run it on a Mac with the system language model available. Read the counts for missed tasks as well as incorrect matches. This is separate from the offline regression suite and cannot establish performance on unseen manuals.

```sh
swiftc -parse-as-library core/LessonReference.swift apps/macos/TaskMatcher.swift tools/TaskMatcherCheck.swift -o build.nosync/task-matcher
build.nosync/task-matcher
```

The first 0.45.0 run on the corrected model matched nine development requests and declined 17 unsupported requests. A separate exploratory set in `tools/TaskMatcherExploration.swift` matched six of ten proposed paraphrases and declined all ten negative examples. It missed “place shapes in the middle”, “playback in reverse”, “arrange rows” and “pin columns”. The examples reflect possible learner intent. Context may change whether those phrases mean exactly the same thing. Keep this distinction when reporting results. Neither set measures microphone performance.

## Emergency cancellation in 0.46.0

In 80 instrumented generated Escape trials on the previous revision, the synchronous permission refresh in the reporting path averaged 17.04 ms and reached 46.79 ms. Revoking a pending task needs no new permissions. Proxa now invalidates the work ticket and desktop gate first, releases a held pointer gesture, cancels the Drive restart and detaches speech input before updating the interface and recording the event. Stop still publishes microphone state and the accessibility announcement. Opening the controls or starting capture rechecks permissions.

Run the signed app with `--stop-benchmark` to check 100 idle and 100 working-state Escape events. The second pass uses an isolated preferences suite with 2,000 generated history records. It checks every revocation against 32 ms, every complete event against the 200 ms safety limit and verifies the persisted Stop count. The first signed run under load measured a maximum of 0.016 ms to revoke work and 4.745 ms for the full working-state event.

Run `tools/check-rehearsal.sh --stress` for 100 capture and 100 finalisation cancellations in each of practice and continuous Drive. In Drive, a pending re-listen task must be cancelled and no late callback may change the draft or start an action. The test feeds generated speech and bypasses the real microphone, persistent history and accessibility announcements. Input detachment means the local speech callbacks have been disconnected and cancellation requested. The system speech analyser can finish its internal cleanup asynchronously.

These timings start at local event dispatch. They exclude hardware key delivery, audio recognition time, physical microphone shutdown and any operation that a different app already accepted. A successful cancellation cannot undo an action already completed.

### Component tests

Run `tools/check-bubble.sh` with Swift 6.2 or later. This test-only SwiftPM package pins [ViewInspector 0.10.5](https://github.com/nalexn/ViewInspector/tree/0.10.5) under the [MIT licence](https://github.com/nalexn/ViewInspector/blob/0.10.5/LICENSE). SwiftPM checks out the licence alongside the dependency. No third-party binary ships with Proxa. The script explicitly supplies the Swift Testing plug-in directory when present because the standalone command line tools can omit it. The tests inspect status labels and compare the real Canvas output at different timestamps, input levels and contrast settings.

On the development Mac, Drive matched 10 of 11 generated phrases. The wake phrase cancelled safely without a confirmed name. Four of five noisy long variants had the same limitation. Standalone Stop passed in all five conditions. The 500 synthetic Escape trials measure event handling, not spoken latency.

## Efficiency round

Status: built and unit checked only. Nothing here has been timed on a real Mac, and the app bundle was not built. `./test.sh` runs the pure parts and a `swiftc -typecheck` of the app sources was clean. Safety rule for the whole round: nothing waits for Stop, and no recheck that guards a press, a release or a drag step may read an older copy of anything.

| Item | What changed | Where |
| --- | --- | --- |
| Window list | A 40 ms copy of the on-screen window list. Only planning reads ask for it (the first resolve of an agent step and the pointer step's `prepare`). Every recheck, the pointer driver's pre-press and drag-step checks and the drag release check read fresh and store nothing. The copy is dropped at the start of every agent step, after an Accessibility press in the executor and after every event Proxa posts (`postTracked`, `postToPidTracked`). Reads off the main thread are never cached | `core/ShortLivedCache.swift`, `apps/macos/WindowList.swift`, `AgentExecutor.swift`, `AgentPointerNative.swift` |
| Microphone meter | At most one redraw every 50 ms carrying the loudest level since the last, nothing for a change under 0.02 or while the rail and card are both hidden, and a fall to silence always goes through. The listening meter's timeline runs at 20 a second. Speech onset, Stop and the rehearsal checks read the audio before this gate | `core/LevelGate.swift`, `main.swift`, `VoiceRibbon.swift` |
| Snapshot watch | One pending wait for a burst of notifications, which sleeps until 100 ms after the last. The per-call timeout is 20 ms (was 6 ms) and the whole start stays at 50 ms; both are in `core/AXBudget.swift` | `core/QuietDebounce.swift`, `core/AXBudget.swift`, `SnapshotWatch.swift` |
| Timers | The dwell sample timer, the Record listener's leave watch and the dwell settings poll now carry a tolerance (a fifth of the interval). They already ran only while their feature was on | `core/TimerPolicy.swift`, `GazeFlow.swift`, `MeetingReviewListener.swift`, `GazeSettingsView.swift` |
| Network monitor | One shared `NWPathMonitor` (`NetworkWatch`) on its own queue replaces the bubble's and the updater's. It starts with the first listener, is cancelled when the last leaves and delivers on the main actor in order. The bubble still shows offline only for an unsatisfied path, and the update schedule still reads the expensive and constrained flags, unknown until the first path. Neither waits on the network, so there is nothing to time out or cancel on Stop | `core/NetworkStatus.swift`, `apps/macos/NetworkWatch.swift`, `BubbleState.swift`, `UpdateController.swift` |

Left out, with the reason. Per-step Accessibility read caching: the repeated reads of one element sit inside the very rechecks that must read again after a card, and the rest are in one synchronous call where the saving (a few reads) is not worth threading a cache through two readers with different timeouts. The voice session's 200 ms tick and the one second caption ticks were left as they are because they carry timeouts that end a capture.

Hands-on timing is in `docs/ManualTests.md`, "Efficiency round".

## Audit fixes round: page stamps in Chrome

Before this branch Chrome never had a page stamp: the stamp needed an explicit false private flag, which Chrome does not publish (above), and the private windows round then made it confirmed-only, which Chrome never is. This branch issues it on the shared gate (`PrivateWindow.stamp`), so every stamp consumer runs in Chrome for the first time, protected exactly by `PrivateWindow.mayRead`. The verdict behind it is kept briefly per window (`core/WindowPrivacyCache.swift`) because the 16 ms capture path cannot finish a full window read. Built and unit checked only; not run against a live Chrome. Manual rows are in `docs/ManualTests.md`, "Private window signals".

## App knowledge packs

`build.sh` copies `packs/apps/*.json` into `Contents/Resources/packs/apps/` (and `packs/writing.json` into `Contents/Resources/packs/`, as before). At launch `PackStore` reads that folder, then the person's `packs-user` folder. `--smoke` checks that every bundled pack loads with no problem and never reads the person's folder. Add an app by adding a file; `tests/DataPackTests.swift` loads every file in `packs/apps` and fails on any problem. See `docs/Packs.md`. Check a build with `ls "$app/Contents/Resources/packs/apps"` and `"$app/Contents/MacOS/Proxa" --smoke`.

