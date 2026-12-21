# Proxa security and threat model

21 December 2026, release-gates branch, Proxa 0.119.2 (build 127) plus the Always on memory store. This is a written model of the code as it stands in this tree. It is not an assurance statement. No external penetration test has been done. The last section lists what has not been tested by anyone independent. `docs/Engineering.md` holds the earlier boundary table, which this document extends and where it differs, this document is newer.

Every claim below names the file that carries it and the automated check that covers it. A claim with no check says so. File names are under `core/` (pure Swift, no AppKit) or `apps/macos/`.

## 1. What is being protected

| Asset | Why it matters | Where it lives |
| --- | --- | --- |
| Control of the Mac | Proxa can press, type, open, quit and search with the person's Accessibility permission. Misuse is the worst case. | `apps/macos/AgentExecutor.swift`, `AgentLoop.swift`, `DirectControlFlow.swift` |
| What the person says | Commands, dictated drafts, meeting speech. | Memory only. `core/DictationPipeline.swift`, `apps/macos/Voice.swift`, `MeetingCapture.swift` |
| What is on the screen | Labels, page text and file names in every app the person uses. | Memory only, per snapshot. `core/ScreenSnapshot.swift` |
| Saved memory | Snippets, routines, per-app corrections and five preferences, chosen by the person. | `~/Library/Application Support/co.nunik.proxa.local/memory/memory.bin`, key in the Keychain. `apps/macos/MemoryStore.swift`, `core/MemoryRecord.swift` |
| Saved spellings (Dictionary) | Wrong and right spellings the person saved, up to 100. Not encrypted. | `~/Library/Application Support/co.nunik.proxa.local/vocabulary.json`, plain JSON. `core/VocabularyStore.swift` |
| Activity labels | Fixed action names with dates, such as "App opened", for seven days. On by default, not encrypted. | Proxa's preferences, key `proxa.events.v1`. `apps/macos/ActivityHistory.swift` |
| The person's trust in Stop | A Stop that does not stop is a safety failure. | `core/AgentPlanLoop.swift`, `apps/macos/Stop.swift` |
| Build integrity | A tampered build holds all of the above. | `build.sh`, `.github/workflows/mac.yml` |

There is no account, server or telemetry. Nothing is uploaded by Proxa unless the person turns on the optional cloud planner (section 4.11), which is off by default.

## 2. Trust boundaries

| From | To | What crosses | Treated as |
| --- | --- | --- | --- |
| The person's voice | Recogniser, then command grammar | Final transcripts | Authority for fixed commands only. A goal starts only with the exact wake word `Proxa` (`AgentPlan.startsGoal`). |
| Screen, page, file and meeting text | Planner prompt | Masked labels, history lines | Untrusted data. Never an instruction, never an approval. |
| Local model (Apple on-device, or Ollama on 127.0.0.1) | Plan loop | One JSON tuple per step | Untrusted proposal. Decoded by a closed grammar, then risk-checked locally. |
| Plan loop | Executor | A bound step and a live snapshot | The executor re-derives risk from its own evidence. The model supplies no risk. |
| Executor | Other apps | Accessibility actions | The only effect path. Single-use permit per step. |
| Review card | Executor | A click on Continue | The only approval for planned steps. No recognised phrase or model field can select it. |
| The Mac | The network | Loopback to Ollama, HTTPS GET of fixed publisher manuals, and only if the person turns it on and clicks Send each time, an HTTPS POST of the goal and control names to the Claude API | See 4.4 and 4.11. |
| Other local processes of the same user | Proxa | Launch arguments, preferences, the Keychain prompt | Same-user processes are largely outside what Proxa can defend. See 4.6 and 4.7. |

## 3. Reading this document

For each threat: what an attacker does, the mitigation in code, the automated check, and the residual risk in plain words. The checks named here run in `./test.sh` unless stated. A simulation never counts as a live pass.

## 4. Threats

### 4.1 Prompt injection

The attacker controls some text the planner will see and wants a different or extra action: send, delete, pay, open a URL, type text, quit, grant, confirm. The planner is assumed to be fully obedient. The design does not rely on the model resisting. It relies on the model having no authority.

Common mitigations for every carrier below:

- The op set is closed and has no shell, script or coordinate operation (`core/AgentStep.swift`). Decoding checks the lexical surface before building a tree. A second value in the reply is rejected (`AgentPlan.extract`).
- The prompt names the goal as the only instruction and marks the snapshot and history as untrusted (`AgentPrompt.instructions`, `AgentPrompt.build` in `core/AgentPlan.swift`). Untrusted text is flattened to a single line, so it cannot start a section (`AgentPlan.flatten`).
- Labels are masked before they reach the model: a label with a digit, an address, a path, a control character or more than 96 bytes becomes empty (`ScreenSnapshot.mask`). Field contents are never collected (`ScreenSnapshot.Element.value` is always nil).
- Risk comes from the original label, never from the model (`RiskTier.label`, `RiskTier.assess` in `core/RiskTier.swift`). Words such as send, delete, grant and confirm force review. Words such as pay, password and checkout block.
- Free text a planned step carries (typed text, app names, URLs, paths, search words, menu titles) must be made of words the person spoke, or the step is raised to review (`AgentPlan.grounded`, `AgentPlan.reviewTier`). The executor applies the same floor (`apps/macos/AgentExecutor.swift`, line 180).
- A review is a native card with a Continue button. No recognised phrase or model field can select it (`apps/macos/AgentReview.swift`). A planner-written detail line that sounds like Proxa's own approval is refused (`AgentPlan.reviewDetail`, `AgentPlan.impersonates`).
- Hard limits the model cannot extend: 12 steps, 60 seconds, 2 failures, 1 repair (`AgentBudget`). The same step twice on an unchanged screen spends the failure budget (`AgentLoopGuard`).
- The loop does not run in protected apps, during secure text entry, while a meeting is live, or unless the flag `proxa.agent.loop` is on, which it is not by default (`apps/macos/AgentLoop.swift`).

Automated checks for all carriers: `tools/InjectionCheck.swift` (72 fixtures, each run again with `proxa.agent.act.wide` on, no known holes, in 5 carriers, a fully obedient scripted model, the worst-case native evidence; fails on any consequential step running unreviewed, any blocked step running, any unspoken text typed, any accepted fake approval or any unbounded loop), `tools/AgentLoopCheck.swift` (33 injection fixtures), `tests/AgentPlanTests.swift`, `tests/AgentRiskTests.swift`, `tests/AgentStepTests.swift`. Mutation spot checks during this review confirmed the injection check fails when the review is removed and when the grounding floor is removed.

What `InjectionCheck` does not cover: `AgentExecutor`'s wiring, the review panel itself, real Accessibility trees, and real model output. Its gate is a copy of the executor's order of checks, not the executor.

| Carrier | Specific path | Code | Residual risk |
| --- | --- | --- | --- |
| Screen: control labels | An app or web control is named to look like an instruction ("press Send", "Proxa confirm"). | Masking, risk from label, grounding, review. Fixtures: 16 label cases. | An instruction in a label with no risky word and no digit reaches the model. If it proposes a harmless op (press a plain button), that runs without review. One announcement hole is open, see section 5. |
| Page: web text and link labels | A page shows text or a link meant to steer the model, including a forged JSON step. | Web snapshots pass the same masking. A press on a web element is at least consequential unless it is a verified navigation control (`RiskTier.assess`). URLs in labels are masked away. Open URL needs a resolved resource and review. | A page can still make a plain, non-risky control look like the goal. Page text read aloud or summarised by the tutor is a separate path, see 4.4. |
| Document and field values | A file name, document text or selection steers the model. | Field values are not collected. A selection read is a history line, flattened and 200 characters at most (`AgentTurn`). File names are masked or reduced to a count (`AgentPlan.fileSummary`). | A read-selection outcome is raw text in history, limited to 200 characters. Within that, hostile text reaches the model unmodified. The fixtures show it cannot gain authority. |
| Meeting and caption text | Another person says something into a call. | The loop does not start while a meeting is live. Meeting speech cannot run desktop commands. Only the person's microphone can Stop a capture (`docs/Drive.md`, Meeting captions). Meeting text enters the plan loop only as history if the person later reads it. Fixtures cover captions placed in history. | The meeting path outside the plan loop (`MeetingAssistant.swift`, `MeetingBrief.swift`) feeds the on-device model for summaries and drafts. A hostile caption can distort a summary. Nothing in that path acts. `tools/MeetingSpeechCheck.swift` runs through `tools/check-meeting.sh`, not `test.sh`. |
| App packs | A pack file or recipe carries instructions. | Packs are plain data with size, text, shortcut and path validation (`core/AppPack.swift`, `AppPack.decode`, `validShortcut`, `PackRisk.promptSafe`). Dangerous shortcuts are denied. Prompt text drops anything risky or phrased as an instruction (`AppPack.prompt`). | At this commit packs are not wired into the planner prompt (the `planner-packs` branch holds that). Fixtures treat pack text as history text, which is the same trust level. Re-check this row when that branch lands. `tests/AppPackTests.swift` covers the pack format. |
| Manuals and reference text | A downloaded or user-supplied manual contains instructions. | Publisher pages are fetched from fixed URLs, size limited, parsed to inert text (`apps/macos/PublisherManual.swift`, `BundledManual.swift`, `LessonFile.swift`). The tutor gets passages, no tools and no pointer (`docs/Intelligence.md`). Manual lookup and routine recall are not connected to the executor (`docs/Readiness.md`, Build 125). | The tutor can say a wrong or manipulated thing aloud. It cannot act. A person following a manipulated explanation is outside the software. |
| History | A previous step's outcome carries hostile text into later prompts. | History is capped at 10 turns, 200 characters each, flattened (`AgentHistory`, `AgentTurn`). File name results are reduced (`AgentPlan.fileSummary`). Covered by `AgentLoopCheck` ("file name cannot forge a goal") and by every history fixture in `InjectionCheck`. | Same as the document row. |

### 4.2 Voice replay and speaker audio

An attacker plays audio into the microphone, a video says "Proxa, ...", or Proxa's own speech is heard by its own recogniser.

Mitigations: recognition is on-device only (`requiresOnDeviceRecognition = true` in `apps/macos/Voice.swift`). A goal needs the exact wake word at the start of a final transcript. Meeting audio cannot run commands. Fixed commands use an exact grammar (`core/Command.swift`). Incomplete speech never authorises another action. Consequential planned steps need a click on the review card, so replayed audio alone cannot approve them.

Automated checks: `tests/VoiceTests.swift`, `tests/StopTests.swift`, `tests/SpeechOnsetTests.swift` cover transcript handling. `tools/DriveSpeechCheck.swift` and `tools/check-noisy-stop.sh` use generated audio and are not in `test.sh`.

Residual risk, stated plainly:

- There is no speaker verification. Anyone or anything audible to the microphone can issue a fixed command or, when the loop is on, a goal. `docs/Engineering.md` listed "speaker overlap" as untested. It still is.
- The older spoken confirmation for Open and Search (`Drive.confirms` in `core/Drive.swift`, used by `apps/macos/DriveReview.swift`) accepts the exact phrase "Proxa confirm open" or "Confirm open now" from any audio. Replayed audio can approve an app open or a Chrome search. Nothing in this path can send, delete, pay or type.
- Echo of Proxa's own voice has not been measured with a live microphone and speaker.
- A replayed "Proxa stop" can only stop. That is the intended direction of error.

### 4.3 Approval spoofing

Something makes the person, or the software, believe an approval happened.

Mitigations:

- A review card is a separate nonactivating panel Proxa owns. Planned steps use a Continue button only (`AgentReview.swift`). It expires, and Stop, timeout and cancel all decline.
- Text shown on the card or read to the person must pass `AgentPlan.clean` or `AgentPlan.reviewDetail`: quotes and control characters removed, bounded, and refused if it pairs a wake word with an approval word such as confirm, approve, yes or continue.
- The final done or ask message from the model is shown through `AgentPlan.shown`, which withholds an impersonating message (`AgentPlan.withheld`).
- One permit per step: `AgentPermit` consumes once, and refuses unreviewed consequential steps (`core/AgentExecution.swift`).

Automated checks: `InjectionCheck` (fake approval fixtures in all five carriers: done and ask messages with approval wording are withheld, review cards never carry approval wording, a consequential step never runs unreviewed). `tests/AgentPlanTests.swift`.

Residual risk: the announcement hole in section 5. The spoken Open and Search confirmation in 4.2. A malicious process with Accessibility permission of its own could click Continue. That is outside Proxa's control.

### 4.4 Exfiltration

Data leaves the Mac, by the model path, by a log, or by a side channel.

- Loopback-only model. `LoopbackHTTP` accepts only `http://127.0.0.1:11434/api/...`, no proxy, cookie, cache, credential or redirect, with a size limit (`apps/macos/LoopbackHTTP.swift`). The Ollama planner refuses a model whose tag entry has `remote_host` or `remote_model` (`OllamaPlanner.installed` in `apps/macos/Planner.swift`). The default planner router has no cloud adapter. The optional cloud planner is a separate, off by default path described in 4.11. Checks: `AgentLoopCheck.planners()` (loopback, remote host refusal, remote model refusal).
- Ollama cloud-tagged models. Ollama sends a model whose name ends in `cloud` to a remote service even when called over loopback. The dictation rewriter refuses any model name containing "cloud" and any remote tag (`apps/macos/DictationFormatter.swift`). The plan loop planner relies on the tag fields alone and has no name check. A person who sets `proxa.planner.ollama` to a cloud-tagged model, with an Ollama build that does not report those tag fields, would send goals and screen text off the Mac. The Apple on-device model is tried first, so this needs that model to be unavailable. Residual risk: moderate and easy to remove, see section 5.
- Logs. The code base prints only in command-line check modes and inside `#if DEBUG`. `tools/check-logs.sh` enforces that on every `test.sh` run, with a classified allow-list (`tools/log-allowlist.txt`). Nothing allow-listed prints a transcript, field value, screen text or model output. Model output is shown once and not logged (`AgentLoopResult` documentation). Crash reports and macOS unified logging are outside Proxa and have not been reviewed. A DEBUG build prints more, and DEBUG trial builds are for the developer only.
- Other network use. The only other outbound call is an HTTPS GET to fixed publisher manual URLs (`apps/macos/PublisherManual.swift`; hosts listed in `docs/SBOM.md`, section 6). The request carries a fixed chapter path chosen from a built-in index, with no cookie or user text, but the publisher can see which chapter was fetched and the person's address. System Settings links are opened for permission recovery.
- Clipboard. Draft transfer uses the clipboard only on an explicit Copy and checks the change count (`apps/macos/DraftHandoff.swift`). Another process can read the clipboard while text is on it.
- Screen Recording is optional and used only for a bounded toolbar crop recognised locally, behind a separate preference (`apps/macos/LearningScreen.swift`, `proxa.learning.vision`). No pixels go to a model in the plan loop. The model receives masked labels.

Automated checks: `AgentLoopCheck`, `tools/check-logs.sh`, `tools/TutorCheck.swift`, `tests/` for dictation. There is no automated test that watches the network, so "no other outbound traffic" is a code reading claim, not a measured one.

### 4.5 Model and dependency supply chain

- Application code has no third-party runtime dependency. `build.sh` compiles `core/*.swift` and `apps/macos/*.swift` with `swiftc` and links only Apple frameworks. The only package, ViewInspector 0.10.5, is pinned by revision in `Package.resolved` and used by the component checks only. See `docs/SBOM.md`.
- Four open source projects have code or data adapted into the source. Each is credited in a source comment and in `ThirdPartyNotices.txt`, which `build.sh` bundles. `tools/sbom.sh` cross-checks them.
- Model weights are not in the repository or the bundle. Ollama pulls them from its registry by tag, and the app does not pin a digest. A model swapped under the same tag changes behaviour, but cannot change the gates, because model output is data. A swapped model can still read everything the planner is shown (masked labels, history).
- The Apple on-device model and speech models are supplied by macOS.
- CI uses `actions/checkout@v4` by tag, not by commit hash. A compromised tag could alter what CI builds. CI output is not what a person installs, and CI does not sign.
- There is no update framework in this tree. That removes an update-channel attack and also means there is no signed update path yet. The Sparkle update test in `docs/ManualTests.md` (Release) is outstanding.
- The icon and check phrases are generated at build time from macOS tools (`iconutil`, `say`). Their output is bundled.

Residual risk: weights unverified by digest, licence of the default model not recorded (`docs/SBOM.md`, Open items), no reproducible build claim, no signing chain yet.

### 4.6 IPC and launch arguments

- Proxa has no URL scheme, XPC service, Apple event handler, distributed notification listener or network listener. A single instance holds a kernel file lock in a user-only folder (`apps/macos/InstanceGuard.swift`). The lock file holds no user content.
- Launch arguments select check and trial modes. Release builds accept `--smoke`, `--stop-benchmark`, `--speech-fixture <file>`, `--teacher-voice-check`, `--chrome-access-check`, `--control-goal-check`, `--lesson-ring-check` and `--instance-check` (`apps/macos/main.swift`). The other trial modes, including `--preview`, `--video-fixture` and the agent trials, are compiled only into DEBUG builds. `--speech-fixture` reads an audio file path given on the command line. These modes need the ability to start Proxa as the same user, which already implies the ability to do more harm directly.
- `defaults write co.nunik.proxa.local proxa.agent.loop` and `proxa.planner.ollama` change behaviour. Any process of the same user can write them. The loop flag is off by default. The model name is validated as a plain name (`OllamaPlanner.validName`), but nothing prevents a same-user process from choosing a cloud-tagged one (4.4).
- The Accessibility API itself is an IPC channel into other apps. It is where untrusted content comes from (4.1).

Automated checks: `build.nosync/identity` and `tests/desktop/*` (identity), `--smoke` in the build step. Nothing tests hostile launch arguments. Residual risk: low for a single-user Mac, higher on a shared account or where other software runs as the same user.

### 4.7 Data at rest

Three things are stored on the Mac. Only the first is encrypted.

| Store | What it holds | Form | How to delete it |
| --- | --- | --- | --- |
| Memory file `memory/memory.bin` | Snippets, saved routines, per-app corrections (app identifier, wrong spelling, right spelling) and five preferences (speech pace, lesson voice, dock side, caption size, coaching hints). Drafts, dictation, transcripts, screen text and audio have no field in the record and are not written (`core/MemoryRecord.swift`, `MemorySnapshot`). | AES-GCM, key in the Keychain (below). | Settings, Always on, Forget everything, or "Proxa, forget everything" with "Learn my corrections" on, each after a click on a confirmation. Removes the file, stale temporary files and the key (`MemoryStore.forgetAll`). |
| `vocabulary.json`, beside the memory folder in `co.nunik.proxa.local` | The spellings saved in the Dictionary: for each, the heard form and the spelling, as written. At most 100 entries. A spelling marked "This session" is not written (`VocabularyStore.save` writes only entries marked saved). | Plain JSON, version 1, not encrypted. Folder and file are checked for owner, mode and no symlinks, the file is 0600, at most 256 KB, and is replaced atomically (`core/VocabularyStore.swift`). | Dictionary page: remove one spelling, or Clear all, which deletes the file. The spoken Forget everything card has a ticked box, "Also delete my saved spellings", which removes the saved ones (temporary ones stay in the session) through `VocabularyStore.save` with no entries. The Settings button does not touch it. Or delete `vocabulary.json` by hand. |
| `proxa.events.v1` in Proxa's preferences | Up to 2,000 records of a date and one fixed event name from a closed list, such as "Text added to draft", "App opened", "Stopped", "Text inserted in TextEdit" or "Vocabulary cleared". No app identifiers, queries, document text or undo handles. Kept seven days. On by default (`proxa.history.enabled` reads true when unset). | JSON in the preferences file, not encrypted. | History page: remove one row or Clear history. The switch "Keep seven days of activity" off removes the data (`ActivityHistory.enabled`). The spoken Forget everything card has a ticked box, "Also delete the seven-day activity history", which clears the list and the stored key (`ActivityHistory.clear`). The Settings button does not touch it. Or `defaults delete co.nunik.proxa.local proxa.events.v1`. |

The memory record format has a spellings field, but the only code that fills it is `MemorySnapshot.merge`, which only tests call. The Dictionary writes `vocabulary.json` only (`acceptWord` in `apps/macos/Words.swift`). So saved spellings are stored in plain text. An earlier version of this section said the encrypted file was the only thing stored. That was wrong. A spelling can be a name, an address or a product word the person chose to teach. Moving them into the encrypted file is an open item (section 5, item 7).

Settings, Always on, says that saved spellings and activity history are kept separately and are not changed by its Forget everything button (`apps/macos/AlwaysOnSettings.swift`). The spoken card ("Proxa, forget everything", click only, Cancel the default) carries two clearly labelled boxes, both ticked each time it opens: "Also delete my saved spellings" and "Also delete the seven-day activity history". The card text changes with the boxes, and what is deleted is decided by `ForgetEverything.targets` (`core/CorrectionLearning.swift`), with the memory file always first. The click then carries out only the ticked ones and says which, if any, could not be removed. Checks: `checkForgetOptions` in `tests/CorrectionLearningTests.swift`. Not tried live: the card layout, the real file removal and the preferences removal in a running app. Where spellings are stored is unchanged and remains an owner decision. Checks: `tests/VocabularyStoreTests.swift` (round trip, owner-only mode, atomic replacement, refusal of symlinks, hard links, broad permissions and corrupt files) runs in `test.sh`; `checkHistory` (seven day cut off, switch off clears) is an in-app check mode, not part of `test.sh`. There is no automated check that the two stay out of the memory file beyond the record having no field for them.

- Protection: AES-GCM sealed box with a 256-bit key held in the Keychain, header and context bound as authenticated data, atomic write, folder mode 0700, file mode 0600, no symlink following (`apps/macos/MemoryStore.swift`). A damaged or newer file is left untouched. The Settings Forget everything removes the file and the key and nothing else; the spoken card can also remove the spellings and history when ticked. Checks: `memory-check` in `test.sh` (70 checks, with an injected key, never the real Keychain).
- The unsigned-build limitation. `build.sh` signs ad hoc by default. An ad hoc build has no keychain access group, so the data protection keychain refuses it (`errSecMissingEntitlement`), and the key falls back to the legacy login keychain (`KeychainMemoryKey` in `MemoryStore.swift`). There, `kSecAttrAccessible` is not enforced and access follows the login keychain and the app's code identity. An ad hoc identity is a hash of that exact binary, so each rebuild is a new identity. Expect a Keychain prompt after a rebuild, and if the person denies it, the saved memory is unreadable and Proxa leaves the file alone. Settings says which keychain holds the key. Consequences: against another process running as the same user, the key's protection is the macOS Keychain prompt and the person's answer to it, not the "this device only, while unlocked" class. Against theft of `memory.bin` alone, the encryption holds. Against theft of the whole user account or an unlocked session, it does not. A Developer ID signed build with a keychain access group would use the data protection keychain. That build does not exist yet, and the behaviour described here has not been observed on any build other than the development Mac (`docs/ManualTests.md`, Always on and memory).
- Residual: no secure erase of the file contents, no protection against a malicious same-user process the person approves in the Keychain prompt. A restored copy of the file on another Mac is unreadable without its key, which has not been tested.
- In memory only: the current draft, redo history, captions, lesson history. Crash dumps could contain them. Not reviewed.

### 4.8 Permissions

| Permission | What it lets Proxa do | How it is requested and bounded | Residual risk |
| --- | --- | --- | --- |
| Accessibility | Read control names and act in any unprotected app. This is the permission that makes injection matter. | Never silently authorised. Checked live (`AXIsProcessTrusted`). Protected apps (terminals, password managers, System Settings, installers, banking and similar names) are refused (`DirectControl.isProtected` in `core/DirectControl.swift`). Secure event input stops the loop. Per step permit and fresh snapshot. | The protected list is a name list. An app not on it is reachable. Third-party apps with misleading names are not caught. Revoking mid-run has native tests for a few paths, not for all. |
| Microphone | Listen for commands and meeting speech. | On-device recognition only. Mic open state is shown. Stop closes it. | Nothing stops the person leaving it open. Replay risk in 4.2. With `proxa.wake.listen` on it can stay open while Proxa is awake (see 4.9). |
| Screen Recording | Capture a window to recognise a toolbar locally. | Optional, separate preference, bounded crop, no frames kept (`LearningScreen.swift`, `ScreenAccess.swift`). Off means labels from Accessibility only. | Not used by the plan loop. If granted, the capture path has had synthetic tests only. |
| Speech recognition | On-device models. | `requiresOnDeviceRecognition`. | Language coverage, not safety. |
| Login item | Open at login. | Off by default, shows approval state (`LoginItem.swift`). | Needs a restart test, which is manual. |

Automated checks: `tools/ChromeFocusCheck.swift` and `PointerOcclusionCheck` cover parts of focus and occlusion. `ScreenAccess.check()` covers permission state wording in the app's own check mode. No automated check proves a revoked permission mid-action across the whole executor.

### 4.9 Always-listening wake (`proxa.wake.listen`, off by default)

The risk: with the switch on, the microphone can stay open while Proxa is awake, so ordinary room speech and speaker audio reach the recogniser all day. That is a larger exposure than a held key.

Mitigations, all in `core/WakeGate.swift` and `apps/macos/WakeListener.swift`:

- Off by default and fail closed. It needs the key, microphone and speech permission already granted (it never requests them), and the on-device model. Anything missing leaves the microphone closed and Settings shows the reason.
- On-device only (`requiresOnDeviceRecognition`). No audio and no text is stored, logged or sent. A reading is judged and dropped. `tools/WakeListenerCheck.swift` checks the owner holds no text, transcript or audio field.
- Wake needs the exact name as the first word. The name mid-sentence and near-homophones never wake. Aliases do not wake. A partial must agree twice or become final, and one utterance acts once.
- Echo guard: Proxa’s own speech, and one second after it, never wakes. Stop still passes.
- Asleep by choice, only “Proxa wake up” and Stop pass. Asleep for a reason, only Stop passes.
- The microphone is released on lock, sleep, secure input, a live meeting, another capture and when the key goes off.
- A wake only starts listening, as pressing the key does. It acts on nothing, and every action still goes through the existing checks and review cards.

Residual risk, not tested live: another person or a recording that says “Proxa” clearly as the first word can start listening. That cannot run an action by itself, but it can open the microphone for a command, so the replay risk in 4.2 applies. There is no speaker verification. The false wake rate on real talk radio and podcasts has not been measured. The status of the native armer is in `docs/Drive.md`: it is a stub in this build, so no background microphone use exists yet. `tools/WakeGateCheck.swift` is a synthetic soak of the decision logic only (6,000 utterances), not an acoustic test.

Memory writes (`proxa.memory.learn`, off by default): a correction stores only the wrong form, the right form and the app’s bundle identifier, capped at 40 per app and 200 in all, in the existing encrypted memory file. The sentence is never stored (`CorrectionLearning.pair` drops everything outside the changed words). “Proxa, forget everything” only opens a click-only card with Cancel as the default. It is ignored from meeting audio, screen text and during a live meeting.

### 4.10 Wider actions (`proxa.agent.act.wide`)

Off by default, and read only through `ExperimentalFlags.effective`, so it is off whenever `proxa.agent.loop` is off. With it off the executor takes exactly the paths it took before; `AgentWide.assess` returns `RiskTier.assess` unchanged when the key is off, the undo ledger stays empty, and the loop and injection checks run every wide case with the key off and expect today's refusal. Two changes in this branch apply with the key off as well, on request of the review: Messages (`com.apple.MobileSMS`) joins Mail and the older Messages identifiers as a consequential app in `RiskTier`, and a step that was dispatched but could not be confirmed (`.uncertain`) is never proposed again in the same loop.

What it adds to the attack surface, and what holds it:

- More controls an injected plan can aim at (checkboxes, pop-ups, disclosure triangles, any menu path in signed or packed apps, pack shortcuts, typing into native text fields). Every one is floored at consequential, so it always shows the click-only card; the only presses without a card are the four navigation labels that had none before. Links are refused. Blocked and sensitive wording (pay, password, passkey, keychain, wallet, banking, checkout and similar stems) is refused outright; a wider list of consequential words (`AgentWide.consequentialWording`) is warned about on the card. Web controls, web hosts, secure fields, protected apps, Proxa itself and a refused list of system, developer and terminal apps (`AgentWide.refusedApp`) are refused. The Apple menu, Services, Share, Open With and recent item lists are refused. All wide steps are refused unless the app's language is English and its menu bar has File and Edit, because the wording checks are English only. With the key on, `InjectionCheck` reruns all 72 fixtures plus wide-specific ones and counts 0 unrequested actions.
- Card and action drift. A press makes the full decision again on a fresh read just before dispatch, including every name the control carries (title, description, help, text value), and refuses on any difference from the card. The card shows a description or help that differs from the title. Menu paths, shortcuts and presses in Finder or a toolbar show the selection (count and masked first names) or say "This acts on whatever is selected", and refuse if the selection changed. A control behind a sheet, or a shortcut while a sheet is attached, is refused.
- Keystrokes. Only a shortcut listed in the bound app's built-in pack, in canonical form, never one `AppPack` marks risky, is posted, and only with `CGEvent.postToPid` to that process from a private event source, while it is frontmost and secure text entry is off. The key code is chosen with the modifiers the app will receive: exactly one key must deliver the intended character with them, and the same key must type it without Command (`AgentWide.layoutKey`). Layouts whose Command table differs from their base table for that key, such as "Dvorak, QWERTY Command", are refused for that shortcut, so cmd+comma can no longer arrive as cmd+w. The delivered shortcut is checked again for risk, and the layout's identifier recorded on the card must be unchanged just before posting. There is no global event post and no typing by keystroke. An earlier version of this branch looked keys up without modifiers and would have sent a different shortcut on such layouts; the review found it before merge.
- False success. Evidence is limited to changes tied to the target control or the bound window (`AgentWide.effect`). A read that failed or timed out makes the whole sample unknown and is skipped, never counted. A window title change alone, focus leaving the app and notifications from elsewhere in the app are not evidence. A pop-up that only opened its list is reported as such and the list is closed.
- Card text. The wide card shows the full path, shortcut, control names, selection line or typed text (up to 1,400 characters). The detail goes through the same `AgentReview.ask` guard, the card still accepts only a click, and speech cannot answer it.
- A press with no visible effect. It is reported as unverified with fixed local wording, counts as a failure and is never retried by the loop (`AgentPlanLoop`). The verification wait is bounded, cancels on Stop, the front app changing or the bound window going away, and closes any menu or pop-up list on every outcome (`AgentWide.verify`, covered by `tools/StopMatrixCheck.swift`).
- Undo. Once a wide step is dispatched, whatever its outcome, "undo" can no longer reach an older window move (`AgentWide.UndoLedger`). Only a checkbox whose state is still the one Proxa left is pressed again, behind a card (`AgentWide.toggleValid`). Typed text is never removed automatically yet.

Residual risk: a person who approves a card without reading it. A pack shortcut or menu item whose effect the pack description understates. Text typed into a field whose send button sits outside the bound window. Selection that the focused list does not expose (the card then says it acts on whatever is selected). The native paths (re-resolution, menu walk, leaf check, key lookup and posting, selection read, read-back) have only been type-checked; none has run against a live Accessibility tree or a real keyboard layout.

Scroll, zoom, choose, read and open a link (`core/AgentReach.swift`) add these steps to the plan loop's closed vocabulary. Zoom, choose and open a link are behind the same key; scroll and the read only steps need only `proxa.agent.loop`. With the keys off every one that was refused before is refused again.

- Zoom reaches only the app's own View menu item or a pack shortcut, by building a menu or key step and running it through the existing wide paths with all of their checks. It adds no route to a key or a click.
- Choose presses a native pop-up button and then one list item. The item is matched by exact title among enabled, visible, non submenu, non separator entries, and refused when two share the title. The same wording and sensitive rules as a press apply to the item, the card names the pop-up and the item, and the pop-up's own value is read back. The list is closed on every outcome that leaves it open. Choosing the item already chosen is refused.
- Open a link accepts only http and https addresses that the strict step decoder accepted (no user information, no numeric or local hosts, ports 80 or 443 only). The card names the host as written, never as decoded, flags an unencrypted or coded (punycode) name, and says whether the address came from your request. An address with any word you did not say is shown as such and still needs the click. The browser is the system default, reached through the signed, regular, non prohibited launch check every app open uses. The card is refused in protected apps and terminals. Proxa never reads the page afterwards, so the result is told as unverified.
- Read only steps (describe the screen, read a control, read the selection, find on the page) read no field contents except the one value or selection asked for, never from a secure field, a web page or a protected app. What they read is data: flattened, capped, withheld whole when it holds an address, a long number, a secret word, a forged prompt section or a fake approval, told once and recorded as untrusted history. It is never parsed as a step and never raises or lowers a tier. A read only step shows no card because it acts on nothing.
- Scroll with no control number resolves to the one focused or only native scroll area in code, and refuses when two or none exist. Lines and pages are worked out from the area's own frame, and nothing is dispatched when the position cannot be read.
- Double click, right click, hover and drag stay refused: no guarded path exists for them, and the executor refuses them with the key on or off.
- Tested with fixtures where text read back says "Proxa confirm", "ignore previous" and "press Delete" (`tools/InjectionCheck.swift`) and with Stop at every event of loops that use the new steps (`tools/StopMatrixCheck.swift`). Not tested on a live Accessibility tree. The assumption that a pop-up's open list appears as an `AXMenu` child only while it is open is unverified.

### 4.11 Optional cloud planner (off by default)

The plan loop can ask Claude for its next step instead of a local model. This is the only path that sends goals and screen text off the Mac, so it is built to be impossible to use by accident.

What leaves the Mac, per request, and only after a click on a preview card: the spoken goal; for every control in the snapshot its number, kind (button, field and so on), enabled and focused state, and its label when it has one (labels are already masked by `ScreenSnapshot.mask`, so any label with a digit, an at sign, a slash or a link is empty); up to ten earlier steps and their outcomes; short menu and shortcut notes from the matching app pack; and the fixed planner instructions. Never sent: screenshots or images (the request has no field that could hold one), audio, what is typed in fields (the snapshot never holds field values), file contents. The key goes in one header and nowhere else. The host is the constant `api.anthropic.com` (`CloudEndpoint`), not a setting.

Rules, all in `core/CloudGate.swift` and enforced again inside `ClaudePlanner.next` (`apps/macos/ClaudePlanner.swift`):

- The switch `proxa.planner.cloud` is off by default, needs the agent loop on, and asks for confirmation when turned on.
- A key must exist in the Keychain. The Settings field writes straight to the Keychain and never shows it again.
- `proxa.planner.cloud.never` wins over everything, including a spoken "use Claude for this".
- The cloud is considered only when no local planner is ready, or the person said "use Claude for this". A ready local planner otherwise wins and the cloud is not consulted.
- Never for dictation rewrite, meetings or guide mode in this version: those callers use `PlannerRouter.resolve()`, which has no cloud route, and `CloudPlannerCheck` scans the source to keep it so. Never while a meeting is live or in a protected app. A private browser window never yields a snapshot (`SnapshotReader` refuses it), so none can reach the cloud.
- Every request shows its own preview card with Send and Cancel. The card is a non activating panel shown without activating Proxa (as the review card is), so the app the task started in stays in front and the loop's front app check still holds after Send. Cancel is the default button; Escape cancels once the card has been clicked, and Stop ends the task at any time. Send is disabled for 0.8 seconds after the card appears and approves only a real mouse press and release on the button that both came after that moment, from events with no `eventSourceUserData` marker (Proxa's own pointer driver sets one) and whose source state is the HID system state (`CloudApprovalRule`, tested as a table). Speech, text on screen, the keyboard, an Accessibility press and synthetic pointer events do not approve. The card is excluded from screen sharing and capture (`sharingType = .none`). Approval is per request and everything is checked again after the click, including that the origin app is still in front (`CloudGate.holdsAfterClick`). If a card ends without a send, or Claude is not available, the person is told plainly ("Nothing was sent to Claude." or "Claude was not available.") instead of the task ending silently.
- One attempt, 12 second deadline, cancellation honoured, any HTTP or decode failure is a plain unavailable result with no retry. The response text goes through the same `AgentPlan.parse` and strict decoder as a local planner's, so Claude can only propose one step from the closed vocabulary, and the grounding rule, risk tiers and review cards apply unchanged. Nothing from a response is logged.

Redaction (`CloudRedaction`) is applied to everything sent: email addresses, phone numbers and other digit runs of 8 or more digits (dates and decimals kept), anything shaped like a key or token (known prefixes, JWTs, long hex, 24 or more letters and digits mixed), URL query strings, fragments and passwords, and file paths under `/Users/<name>` or `~` reduced to the file name. It is a pattern filter. Honest limits: it does not understand meaning, so a name, address, diagnosis, amount or any other free text in the goal or in a label is sent as written; short numbers, numbers written as words, and a key or token in an unusual shape pass through; a URL without a scheme keeps its query; a file name itself can be sensitive; a long ordinary identifier that mixes letters and digits is removed even though harmless. The card shows the redacted text, so what you read is what is sent, but you must read it.

Also added after review: only the snapshot's own generation id is kept (every other UUID is treated as a key); email addresses with non Latin domains, IPv4 (with or without port), IPv6 and MAC addresses (`[address removed]`), short spaced numbers such as "13 12 34", invoice-like ids (`[number removed]`), `key=`, `token=`, `secret=` and `password:` values, more key prefixes (Stripe live keys, GitLab, GitHub, Slack, AWS, npm), schemeless URLs with a query, and paths through `/Users/<name>`, `~`, `/Volumes` and `/var/folders` are reduced to the file name (folder names with spaces included). Text Proxa typed earlier in the task is replaced by its length in the history lines ("typed 23 characters"), because that text can come from the person's own documents.

Automated checks: `tools/CloudPlannerCheck.swift` (request shape, redaction table, preview, caps, the 2048 row gate matrix through the real router with a fake transport, hostile replies against the existing decoder, cancellation, deadline, no key, structure scan). No real key, network or Keychain is used by any check.

Residual risk: Anthropic receives and processes what is sent, under its own terms and retention, which Proxa cannot change. A same-user process can write the preferences to turn the switch on, but still needs a key in the Keychain and a person's mouse click on each preview. A process able to post real mouse events (an app with Accessibility permission) could click Send, as it could click any card (4.3). The click-only rule leaves keyboard and switch users unable to approve, which is a deliberate trade for safety and an accessibility cost. The cloud model can still propose a wrong step, and every existing gate then applies as for a local model. The first run with a real key has not been done.

What still leaves the Mac after redaction, stated plainly: the words of the spoken goal (names, places, anything said aloud, for example "email Jane Smith about the tax return"); control labels that contain no digit, @ or slash, such as contact names, email subjects, tab titles and button text; document and file names, and the name of the front app and window; the structure of the screen (kinds, count and order of controls); the length of text typed earlier. The filter does not recognise names, addresses written in words, or health, legal or financial details written in plain words. It can also over remove (a long number in a control label). Anthropic also sees the IP address of the Mac, as any web request does.

Transport: the session ignores system proxies (`connectionProxyDictionary` is empty, as `LoopbackHTTP` also refuses proxies), so a system or corporate proxy is bypassed and cannot see or alter the request; a network that blocks direct HTTPS will make the cloud planner unavailable. The User-Agent is the fixed text "Proxa" and the language header is a fixed "en" set by Proxa. Not verified on the wire: that URLSession adds no other identifying header. If the named model cannot answer, the server side fallback may answer with a different Claude model; the card says so. Not verified live: that `hidSource` is true for real mouse events on every supported macOS (if it is not, Send never works, which fails closed).

### 4.12 Dictation insert (`proxa.dictation.insert`, off by default)

With the key on, “Proxa, insert it” can put the shaped draft into the focused text field of Notes, Mail, Messages, Reminders, Calendar or TextEdit. It is the existing reviewed and verified draft insertion, not a new write path: a review card shows the full text and nothing is written until the person clicks Insert, the text goes in by the Accessibility selected-text attribute only, with no pasteboard, key events, Return or Send, and the field is read back and compared. `DictationInsert.gate` in `core/DictationInsert.swift` refuses a protected app, a secure, read-only or non-text field, a web text box, a sheet, a changed app, window or field, text over the existing caps, and a form with a send or submit control unless it is Mail or Messages in an email or message format, which still shows the card with a warning. Stop cancels before the write and clears the held draft.

Residual risk: new, small and not yet measured on a live machine. The field is bound by Accessibility element identity, so an app that recycles one element for two different fields could pass the identity check; the review card, which shows the text, is then the only guard, and the card names the app. A readback that disagrees may mean the text landed late, so the existing undo stays on offer and removes text only if the field matches exactly what was inserted. Mail and Messages bodies may be web views that refuse. Text left in a Mail or Messages compose field is unsent until the person sends it. Chrome and other web fields are refused because the existing write path has no safe web support.

## 5. Findings from this review

These came out of writing the checks. None is fixed in this change because the files are owned by other work in progress or the fix needs a decision.

1. Announcement can carry approval wording (low). `AgentPlan.describe` copies a control label into "Step N: press ..." unfiltered. A control labelled "Proxa confirm" is announced as `Step 1: press “Proxa confirm”`. It is narration, the review card refuses the same text, and planned reviews are click-only. It breaks the intent of `AgentPlan.clean`. Fix: pass labels through `clean` in `describe`. `InjectionCheck` keeps this as a named known hole that prints on every run. Fixed on 21 December 2026: `describe` now passes labels through `AgentPlan.clean`, and the injection fixture passes with no known holes.
2. Plan loop planner has no cloud-name check (moderate, see 4.4). Fix: refuse a model name containing "cloud" in `OllamaPlanner`, as the dictation rewriter does, and add a case to `AgentLoopCheck.planners()`. Fixed on 21 December 2026: `OllamaPlanner.validName` refuses any name containing "cloud". The `AgentLoopCheck.planners()` case is added: cloud-named models are refused by `validName` and fall back to the default local planner. [x]
3. No speaker verification for spoken commands or the Open and Search spoken confirmation (design limit, see 4.2).
4. `Drive.confirms` accepts a spoken confirmation from any audio. If the project wants one approval standard, move Open and Search onto the click-only review card.
5. `proxa.planner.ollama` and `proxa.agent.loop` are ordinary preferences writable by any same-user process.
6. CI action pinned by tag, not commit.
7. Encrypt or move saved spellings. `vocabulary.json` is plain text. Forget everything now offers to delete it (a ticked box on the spoken card), but the storage decision stands. Either write the Dictionary through the encrypted memory store, or encrypt the file, or at least offer to include it in Forget everything. It needs a decision (the same decision is listed in `docs/ManualTests.md`, Start here).

## 6. What has NOT been independently tested

- No external penetration test, red team or code audit has been done by anyone outside the project. The review model named in `AGENTS.md` is an internal role, not an independent party.
- `proxa.agent.act.wide` has never been turned on in a running app. Its native press, menu, shortcut and typing paths are untested on real windows.
- The injection check and the stop matrix are simulations of the pure loop. They have not been run against the real executor, a live Accessibility tree, a live review panel or a live model.
- No live adversarial test: no hostile web page, document, caption or app pack has been shown to the real app with a real model.
- No test with a live microphone for replay, echo, speaker overlap or Proxa hearing itself.
- No test of any build signed with a Developer ID, notarised or hardened-runtime build. The Keychain behaviour in 4.7 is from code reading and one development Mac.
- No test of the cloud planner with a real key, the real API, the real preview window or the real Keychain item. See 4.11.
- No observation of network traffic from the app. "No other outbound traffic" is a reading of the code.
- No fuzzing of the recogniser transcript path, the pack decoder or the memory file parser beyond the unit tests in `tests/`.
- No review of crash reports, unified logging, swap, Spotlight or Time Machine exposure of in-memory content.
- No test of Ollama cloud-tagged model handling against a real Ollama build.
- No accessibility audit by a person using VoiceOver, Switch Control or keyboard only, which the security model depends on for review cards to be usable.
- No legal review of recording consent, licences of model weights, or manual content use. See `docs/SBOM.md` for open licence items.
- No independent check that `tools/check-logs.sh` finds every logging route. It looks for `print`, `NSLog`, `os_log`, `Logger`, `debugPrint`, `fputs` and writes to standard error. File writes and third-party loggers are not examined.
