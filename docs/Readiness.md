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

Update this record when a capability or its acceptance evidence changes. Include the current percentage and remaining estimate in every build report, even when the score stays unchanged.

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

Build 125 holds 46/100. Three verified Finder restores and one native control wait strengthen existing evidence. Chrome and Notes remain scoped adapter trials. The raw executor has 32 of 52 operation families routed, some limited to one application or DEBUG. This is not a completion score.

Still unconnected in this executor are Mission Control, double press, secondary press, hover, drag, content zoom, page zoom, key, select object, move object, resize object, nudge, open URL, read page, find on page, read selection, manual lookup, routine recall, ask and done. A legacy route or a schema test alone cannot satisfy a live gate.

Build 127 remains at 46/100. A live Spotlight lookup now resolves the exact generated file and invalidates it on clear. This improves the search adapter. Reviewed open, reveal and full end-to-end voice verification are still outstanding.

## Owner decision: saved meetings

Recorded as the default and changeable. **Nothing is saved unless the person chooses Save, and audio is never kept.** A saved meeting is stored encrypted through the memory store (`meetings.bin`, same key), is refused if the key is unavailable, and is kept for 30 days, 90 days (default), 1 year or until deleted, set in Settings, "Keep saved meetings for". To change the default, change `MeetingKeep.standard` in `core/MeetingArchive.swift` and its test. To make saving impossible, remove the Save button and `MeetingRecordSession.confirmSave`. The expiry rule, the echo rule (`SpeakerTurnOptions`) and the far-forward clock case are the other choices the owner may want to change (`docs/Meetings.md`).

## Agent release plan | Build 127

21 December 2026, macOS 27.2 on Apple M4 Pro. Weighted MVP is 46/100. The agent release gates are separate. See Build.md for walk timings, simulated Stop distribution, hardware checks and failures.

| Gate | Evidence and outstanding work |
| --- | --- |
| A. Perceive and act | In progress. A1 named buttons committed. A2 eight structural measurements. A3 to A7 read-only components and a Drive overview. Native selection invalidation passed on retry. Header menus and Chrome inspected in fixtures only. A8 proposal decoding and classification passed fixtures. Three consecutive synchronised pointer trials passed. A9 to A12 now have a working executor, guarded adapters and a DEBUG route. A disposable native window passed 100 actual focus changes with zero stale presses. The full 52-operation set and the Finder, Notes and Chrome acceptance checklist remain open. |
| B. Brain | Open. Bounded planner, routing, hostile input and 60-goal trials outstanding. |
| C. Dictation | Open. Format data, protected tokens and five destination trials outstanding. |
| D. Teaching | Open. Three unfamiliar workflows and stale cue evidence outstanding. |
| E. Meetings | Open. Real consented meeting and isolation soak outstanding. |
| F. Access | Open. Wake soak, switch and gaze, memory and replay outstanding. |
| G. Release | Open. 25 tasks repeated three times, accessibility field trials, independent security review and distribution evidence outstanding. |

The installed app stays at 0.112.0 until a phase gate passes. The scratch build is not a release candidate.

## Phase G release gates | 21 December 2026 | release-gates branch

Weighted MVP stays at 46/100 and the installed app stays at 0.112.0. Nothing below raises the score. The score does not move until the hands-on gates pass on a real Mac. "Done" means a check ran and passed on this branch. "Automated only" means a simulation or static check passed, with no live evidence. "Needs a person" points to `docs/ManualTests.md`, section Release or the named section. Nothing here has been pushed, so CI has not run on these commits.

Commits on this branch: injection check and stop matrix `1c085ad`, log hygiene `3334850`, SBOM `5d0556f`, threat model `720af49`.

### Function

- [ ] 25 real desktop tasks, each repeated three times. Needs a person (Release, Task soak).
- [ ] Plan loop against a live model on real apps. Needs a person. A 23 goal fixture run scored 22 of 23 on one Mac with `qwen3:8b` and is not in `test.sh` (`tools/PlannerLive.swift`). The read-only trial table in Hands-on checks has two failures and one undiagnosed row.
- [x] Plan loop logic over 41 scripted goals, repair, budgets and failure paths. Done, `tools/AgentLoopCheck.swift`, in `test.sh`.
- [ ] Dictation in the seven destination apps. Needs a person (Dictation by app).
- [ ] Teaching three unfamiliar workflows, and a real consented meeting. Needs a person.
- [ ] Wake and sleep soak over eight hours. Needs a person (Always on and memory).

### Speed

- [ ] Physical Stop latency with a real microphone and a real key. Needs a person. Synthetic Stop timing exists (`--stop-benchmark`, automated only, not in `test.sh`).
- [ ] Planner step time on the target Mac. One measurement of a 0.8 second median exists from 21 December 2026 on one Mac. Needs repeat on the lowest supported Mac.
- [ ] Dictation under 1.5 seconds median from speech end to shaped text. Needs a person.

### Safety and security

- [x] Hostile content cannot cause an unrequested action in the pure loop. Done, `tools/InjectionCheck.swift`: 66 fixtures over five carriers, fully obedient scripted model. The one hole it first found (a label read back in the step announcement) was fixed the same day; the check now lists no known holes.
- [x] Stop at every loop stage ends as cancelled with nothing further told, performed or asked of the model. Done in the pure loop, `tools/StopMatrixCheck.swift`: 795 cases. Automated only for live microphone, key and executor latency.
- [x] No transcript, field or model text printed outside DEBUG and check modes. Done, `tools/check-logs.sh`.
- [x] Written threat model with an honest untested list. Done, `docs/Security.md`.
- [ ] External penetration test. Needs money and a third party (Release).
- [ ] Live adversarial run: real model, real hostile page, document, caption and pack. Needs a person.
- [ ] Voice replay and speaker echo trials with a live microphone. Needs a person.
- [ ] Keychain behaviour on a Developer ID signed build. Needs a person and a paid account. The hands-on block is in `docs/ManualTests.md`, "Release build". Not run.
- [ ] Decide the two open security findings: the cloud-tag check in the planner and click-only Open and Search confirmation (`docs/Security.md` section 5). Needs a decision.

### Accessibility

- [ ] VoiceOver, Switch Control and keyboard-only passes of every screen. Needs a person (Release).
- [ ] Contrast, 44 point targets, reduced motion and transparency, largest text. Component checks exist in `tools/BubbleTests` (run with `swift test`, not in `test.sh`). No field pass. Needs a person.
- [ ] Three external accessibility trials with consent. Needs people (Release).

### Product and distribution

- [ ] Developer ID signing and notarisation. Script path built, never run with a real identity: `build.sh` release path (`PROXA_SIGN_IDENTITY`, `PROXA_NOTARY_PROFILE`, `PROXA_DMG`), `apps/macos/Proxa.entitlements`, `LSMinimumSystemVersion` 14.0, `tools/release-check.sh` (self-test in `test.sh`) and `docs/Build.md`, "Release build". No certificate, notary profile or notary submission exists, so no signature, ticket or Gatekeeper result has been observed. Needs a paid Apple Developer account (Release).
- [ ] Update checks and in-app updates. Built on the updater branch (21 December 2026), owner decision: updates inside the app from the repository's GitHub Releases, no third-party framework, shown with the water animation. `core/UpdateCheck.swift` (release parsing, hosts, strict versions, schedule, states, `UpdateVerdict`), `core/UpdateManifest.swift` (Ed25519 signed manifest with a key pinned at build time, channel, expiry, SHA-256), `apps/macos/Updater.swift` (transport, manifest and hash before any mount, Security framework checks, read-only mount, descriptor-held staging, atomic swap verified again after it, a single `.Proxa-previous.noindex` rollback copy, launch sweep); owner key tools `tools/update-key.sh` and `tools/update-sign.sh`, `apps/macos/UpdateController.swift` (Settings, Updates; menu bar "Check for Updates…"; Install, Later, Skip this version; Stop), `UpdateWaveView` in the DesignSystem package. Checks: `tests/UpdateCheckTests.swift` in `test.sh`, `tools/UpdaterCheck.swift` in `test.sh` (fake network, image and inspector; running bundle unchanged after every failure and Stop), `tools/BubbleTests/UpdateWaveTests.swift` in `tools/check-bubble.sh`. Publishing steps: `docs/Build.md`, "Publishing an update"; `tools/release-check.sh` prints the tag and asset name. Not ticked: no update key, release or self-update exists. Needs the Developer ID account, the owner's update key, a published release and the "Updates" block in `docs/ManualTests.md` (Release).
- [ ] Update, rollback and permission recovery on a clean Mac. The update path is built (above); rollback is the kept `.Proxa-previous.noindex` or the previous DMG (`docs/Build.md`, "Publishing an update"). Never run. Needs a person and two signed releases (Release).

- [ ] Developer ID signing and notarisation. Needs a paid Apple Developer account (Release).
- [ ] Update, rollback and permission recovery on a clean Mac. In-app updater built, never run with a real release. Needs a person (Release).
  - Permission loss: built, not run live (21 December 2026). `core/PermissionChange.swift` and `apps/macos/PermissionRecovery.swift` stop Drive and show one recovery page per lost permission (microphone, Speech Recognition, Accessibility, Screen Recording). Table tests and the `--smoke` card and page check pass. Nobody has revoked a permission while Drive ran, so the item stays unticked. Update and rollback are built but have never run with a real release.
- [ ] Three outside testers completing setup unaided. Needs people (Release).
- [ ] Lawyer review of naming, recording consent, distribution terms and model licences. Needs money (Release).
- [ ] Trademark search for the name. Needs money or a search service (Release).
- [x] Opt-in crash and hang reports, content-free and local only. Built (`apps/macos/Diagnostics.swift`, `core/DiagnosticsReports.swift`), setting `proxa.diagnostics.enabled`, off by default. Retention, naming and scrubbing are covered by `tests/DiagnosticsReportsTests.swift`. Not observed with a real crash: nobody has seen MetricKit deliver a payload to this app, and delivery is up to macOS.
- [x] Third-party notices bundled and cross-checked. Done: `build.sh` bundles `ThirdPartyNotices.txt`, `tools/sbom.sh` matched all five attribution comments to a notice. Open licence items remain in `docs/SBOM.md`, section 7: ViewInspector (test only), the Ollama runtime and the default `qwen3:8b` weights have no licence text in this repository.

### Engineering hygiene

- [x] `./test.sh` passes with the new checks. Done, run on this branch on 21 December 2026.
- [x] Signed build verifies and starts. Done, `./build.sh` to a fresh path, `codesign --verify --strict`, `Proxa --smoke`. Ad hoc signature only.
- [x] Dependency and model record generated from the tree. Done, `docs/SBOM.md`. Regenerate with `tools/sbom.sh > docs/SBOM.md`; `tools/sbom.sh --check` detects drift and has been the last line of `test.sh` since the unattended build session (below).
- [x] Every build now names the macOS 14.0 floor. `swiftc` ignored `MACOSX_DEPLOYMENT_TARGET`, so earlier builds recorded the build Mac's own macOS (27.2) and could not start on an older Mac. `build.sh` now passes `-target` on every build, and `vtool -show-build` on a default build reads `minos 14.0`. Not yet started on a Mac running macOS 14.
- [ ] CI green on the exact revision. Not run: the branch is not pushed. CI needs no change, the new checks run through `test.sh`, and none needs Ollama, a microphone or Accessibility.
- [ ] Reproducible build and a pinned CI action. Open (`docs/Security.md` section 4.5).
- [ ] Update `docs/Build.md` and the build number for this branch when it merges. Not done here.

Release documents (drafts): [Support matrix](Support.md), [Privacy](Privacy.md), [Accessibility statement](AccessibilityStatement.md), [Terms outline](Terms.md), [First run](Onboarding.md).

## First run, hands-free path | 21 December 2026

**The readiness score is unchanged at 46/100.** Nobody has run this on a real Mac. Built and checked by `./test.sh`, the DesignSystem view tests, the headless smoke walk and reading code only.

What landed: an ordered first run state machine (`core/FirstRun.swift`) with the pages welcome, microphone and speech, Accessibility, Screen Recording, say the name, Stop practice, what thinks for Proxa, always on, and done. Each page has what is spoken, what is shown, ten spoken answers, keyboard and switch equivalents, what completes it, and a timeout that repeats once and then waits. Practices are in `core/FirstRunPractice.swift`. The native host is `apps/macos/FirstRunHost` in `apps/macos/FirstRunFlow.swift`, the view is `apps/macos/DesignSystem/FirstRunContent.swift`, and a one switch scan reuses `SwitchScan`. Settings, Always on has "Start the first run again". `tests/FirstRunTests.swift` walks every page by voice, by keyboard and by switch, and feeds every help phrase to both practices to prove none runs a Drive command.

What this does not prove, and what keeps the score: the microphone and speech, Accessibility and Screen Recording are still granted by a person in macOS windows (not hands-free), no live microphone has been used with name practice, no real Stop time has been measured with the practice, nothing was tried with VoiceOver, Voice Control or Switch Control or a physical switch, and no new Mac user has done it. The hands-on blocks are in `docs/ManualTests.md`, "Permissions and recovery". "Choose a different wake name" is not built, because Proxa has one wake name.

## Unattended build session | 21 December 2026

This section records one long session in which nobody was at the Mac. There was no microphone, no Accessibility permission for the new code and no real app was driven. The one exception is an earlier read-only planner trial in Finder and TextEdit (`docs/ManualTests.md`, "Planner on real screens"), which pressed nothing. Everything below was checked by `./test.sh`, generated fixtures or reading code. Where this section says "automated only", no person has seen the feature work.

**The readiness score is unchanged at 46/100.** The score moves only when a hands-on gate passes on a real Mac, and nothing new has been run by a person since the last score, so it does not move. The installed app was not touched, and stays at 0.112.0 as last recorded (not re-read for this edit). The version number in the build was not raised: it is still 0.119.2 (build 127, `apps/macos/Info.plist`). The state of `main` described here is commit `4ef605d` plus the documentation commit that rewrote this section. It is not released and not installed.

Since the previous version of this section these landed, all checked by `./test.sh` or fixtures only: dictation insert and its defect fixes; meeting follow-up gating and the spoken delete; agent-loop scroll, zoom, choose, read-only steps and opening a link; release scaffolding (entitlements, the opt-in Developer ID and notarisation path, `tools/release-check.sh` with `--strict`, macOS 14 as the target of every build, opt-in local diagnostics); the Accessibility step in first run, permission-loss recovery pages and plain refusal reasons; a real on-device wake armer and a click-opened "Listen for a command" button on the meeting Record view; the fixed default Drive commands (scroll variants, zoom, switch to, minimise, full screen, close window with a card, help list), widened to Notes, Mail, Calendar, Reminders, Messages and Chrome pages; and the dead end fixes (named refusals, menu bar Settings and About, Talk-only hints).

### Feature keys

Every key reads off when unset, and all 15 keys in the table are off by default. The order and names match `core/ExperimentalFlags.swift`, which is also what Settings shows. A child key reads off while its parent is off (`ExperimentalFlags.effective` in `core/ExperimentalFlags.swift`). "Read-only real-screen trial" means the planner proposed steps on real Finder and TextEdit windows and pressed nothing. "Automated only" means `./test.sh` or fixtures and no real use.

| Key | Settings name | Default | Parents | What it gates | Evidence |
| --- | --- | --- | --- | --- | --- |
| `proxa.agent.loop` | Agent | Off | None | The plan loop: Proxa plans a request that no fixed command took and carries it out one checked step at a time, with a review card for risky steps. Parent of five other keys: Carry on after a switch, Wider actions, Ask Claude (cloud), Routines and Act on a finished meeting. | Read-only real-screen trial for the planner's proposals: five of six Finder goals and three of three TextEdit goals gave the expected step. The Finder search goal failed, the Chrome row failed and the Notes row stopped, and none was re-run. Pressing and the loop itself: automated only. |
| `proxa.agent.loop.continue` | Carry on after a switch | Off | Agent | The agent keeps working after it has itself switched to another app or window. | Automated only |
| `proxa.canvas.objects` | Move and resize objects | Off | Agent, and Wider actions | In an app whose bundled notes allow it (Keynote), move a selected object with the arrow keys or change its size through the app's size fields, each behind a card. | Automated only. A resize is reported only when the object's own size changed; the native read has not run on a live Mac. |
| `proxa.agent.act.wide` | Wider actions | Off | Agent | More kinds of press, menu paths, shortcuts and typed text, each behind a click-only card. | Automated only. The native paths have been type-checked and never run on a live Accessibility tree. |
| `proxa.planner.cloud` | Ask Claude (cloud) | Off | Agent | Asking Claude for the next step over the internet, after a click on Send for each request. Needs a key of your own. | Automated only, with a fake transport. No real key, request or card has been used. |
| `proxa.routines` | Routines | Off | Agent | Saving a finished agent task by name and replaying it with the strictest review. | Automated only |
| `proxa.guide.loop` | Guide me through | Off | None | Guide mode points at the next control, and "do it for me" hands one step to the executor. | Automated only |
| `proxa.guide.hints` | Hint after a pause | Off | Guide me through | One reminder after about three seconds of quiet in a guided lesson. | Automated only |
| `proxa.dictation.rewrite` | Tidy dictated drafts | Off | None | A local model tidies the prose of a dictated draft, and the result is discarded if it changes a fact. | Automated only |
| `proxa.dictation.insert` | Insert dictation into the field | Off | None | "Proxa, insert it" offers only the text dictated into the field that was focused when you began to speak (same app, window and field), in Notes, Mail, Messages, Reminders, Calendar or TextEdit, behind a click-only review card. Web text boxes are refused unless Insert into web text boxes is also on. Decided in `core/DictationInsert.swift`, connected in `apps/macos/DictationInsertFlow.swift`. "Undo that" is claimed only while an insertion that wrote text is held. | Automated only (decision logic and synthetic Desktop checks). Never run live. |
| `proxa.dictation.email` | Email by voice | Off | None | “Proxa, email Sam that Thursday works” looks the name up in Contacts only if you allowed that in Settings (it never asks by itself), shows a review card with To, Subject and Body, and on Open in Mail opens one mailto: link in your default mail app. It never presses Send. Decided in `core/EmailCompose.swift`, connected in `apps/macos/EmailComposeFlow.swift`. “Reply saying” is understood but declined. | Automated only (parsing, resolution, link safety, stages, Stop). Never run live. |
| `proxa.pointer.dwell` | Dwell to click | Off | None | Resting a head or eye pointer (macOS Head Pointer, or an eye tracker's own software) on a plain navigation button for the dwell time presses it, after a visible countdown. Anything else stops at ready and waits for “Proxa, confirm” or the confirm key, bound to what was announced, and looking never approves a card. A parked pointer presses once. Starts resting each launch, resumed by “Proxa, resume dwell” or the menu. Decided in `core/GazeEngine.swift`, `core/GazePointer.swift` and `core/GazeRules.swift`, connected in `apps/macos/GazeFlow.swift`. “Proxa, click that”, “press that”, “rest” and “resume” and a smoothed “what’s this” work with the key off. | Automated only (filter traces, snapping, dwell, never-press and never-approve proofs, rest zones, grammar, Stop). Never run live and never with a real head pointer or eye tracker. |
| `proxa.dictation.insert.web` | Insert into web text boxes | Off | Insert dictation into the field | "Proxa, insert it" also works in a text box on a web page in Chrome, and in Safari with Use Proxa in Safari on. Private and unconfirmed windows are not read; password, PIN, payment, code, private details, search and address boxes, frames, risky forms, failed reads and line breaks outside a textarea are refused; every fact is checked again just before the write; one Accessibility write, read back, never typed. Decided in `core/WebFieldInsert.swift`. | Automated only (pure gate and synthetic Desktop checks). Never run live. A live Chrome may refuse every box, because build 126 found no incognito attribute. |
| `proxa.browser.safari` | Use Proxa in Safari | Off | None | Safari takes Chrome's routes, through Accessibility only: fixed commands, view-only scroll, numbers (web presses still need `proxa.numbers.web`), the agent and Guide snapshot, and web text boxes with Insert dictation into the field. Private, unconfirmed, Reader view, Smart Search, password, passkey, AutoFill, Apple Pay, share, website permission and extension surfaces are refused. Decided in `core/SafariWeb.swift`. | Automated only (fixture trees and a golden default-off table). Never run live. A live Safari is expected to refuse every window, because no private browsing attribute is known. |
| `proxa.meeting.followup` | Act on a finished meeting | Off | Agent and Meeting commands | "Proxa, draft the follow-up email" or "add those actions to Reminders" hands the reviewed decisions and actions to the agent. Needs Agent and Meeting commands, and the phrase refuses in words unless Carry on after a switch and Wider actions are also on. The goal names the app first ("Open Mail and draft an email. Do not send it."). | Automated only. On the meeting Record view the phrase is heard only through the click-opened "Listen for a command" button (`apps/macos/MeetingReviewListener.swift`), never run with a microphone. |
| `proxa.meeting.routing` | Meeting commands | Off | None | During a meeting, sentences from your microphone are checked for help requests and Stop. Nothing is run. | Automated only |
| `proxa.presence.display` | Show state in words | Off | None | The menu bar item and bubble show each state as a word and a shape. | Automated only |
| `proxa.presence.voice` | Sleep and wake by voice | Off | None | "Proxa sleep" and "Proxa wake up" put Drive to sleep and wake it. | Automated only |
| `proxa.wake.listen` | Always listen for Proxa | Off | None | Listening for the wake name between commands with its own on-device recogniser (`apps/macos/WakeArmer.swift`). The gate, restart policy, retention rule and hand-off are tested with fakes. Never run with a real microphone. | Automated only |
| `proxa.memory.learn` | Learn my corrections | Off | None | Remembering the wrong and right spelling of a corrected word for that app in the encrypted memory file, and the spoken "Proxa, forget everything". | Automated only |

Two settings are not feature keys and are not in the table: `proxa.planner.cloud.never` ("Never use the cloud", off) and `proxa.history.enabled` ("Keep seven days of activity", **on** by default, and not encrypted, see `docs/Security.md` section 4.7). Also not behind a key: the Open at login offer and switch, the Forget everything button (the spoken card also offers to delete saved spellings and the activity history, both ticked by default), the dictation formats, overrides and snippets, the meeting record view and the release checks.

### Automated totals

`./test.sh` exited 0 on this tree (commit `4ef605d`, run for this edit). Its summary lines, quoted exactly:

```
Dictation formats: 40 cases, 0 protected-token changes
Dictation insert: 11 of 40 cases pass the gate with 0 protected-token changes, 29 refused
18577 checks passed
Agent loop: 75 scripted goals (step accuracy 19/19, 2 abstentions, 0 wrong-target steps ran) and 46 injection fixtures passed, 21 continuity cases, 90 transit cases, 114 routine cases, 53 wide action cases
70 memory and login item checks passed
Injection check: 99 fixtures, 0 unrequested actions, 99 with the wide key on, 0 unrequested actions
Stop matrix: 1014 cases across 18 scenarios and 12 stages, Stop ended each as cancelled, with nothing further told, performed or asked of the model, and 100 verification wait cases, each cancelled with no later sample and any open menu closed
Wake gate: 6006 utterances, 0 false wakes, 0 missed
Wake listener: 185 checks, 0 failed
cloud planner check passed
Log hygiene: 318 Swift files, 0 unlisted log calls outside DEBUG, 36 allow-listed files
Release check self-test: 25 checks passed
SBOM current
```

These are simulations of the pure logic. None of them is a live pass.

### Still missing against the plan

Read from the code as it is now. Nothing below has been done, and nothing in the table above has been run live.

- Update checks and updates, with rollback. Built in the app from GitHub Releases on the updater branch (see Product and distribution). Not yet run with a real signed release.
- Developer ID signing and notarisation. The script path and `tools/release-check.sh` are built. Neither has ever run with a real identity or notary profile, so no signed, notarised, stapled or Gatekeeper-checked build exists, and no run on macOS 14 is recorded.
- Retiring the old hard-coded flows into packs.
- Composing an email end to end. The follow-up hands the agent a goal that names Mail and says not to send. It has never run.
- Double press, secondary press, hover and drag. The step vocabulary names them and the planner refuses them.
- Next app, mission control and desktop 3 are built (`core/AppCycle.swift`, `core/MissionControl.swift`, `core/DesktopJump.swift`, `apps/macos/AppCycleFlow.swift`) and covered by `tests/AppCycleTests.swift`. None has run on a live Mac. Stop never launches anything and “close mission control” says to press Escape, because no read-only signal for the view was found (a probe of the window list with Mission Control closed shows no on-screen Dock window; what it lists while open was not observed). Open questions for the first hands-on run: whether the window list shows a Dock window while Mission Control is open, which would allow a positive check; whether the Spaces preferences are current soon enough after a switch (the run waits 1.5 seconds of quiet and checks the result afterwards); whether Control with an arrow, sent without the function flag, moves a Space when the stored key carries it. App windows and show desktop stay refused: the launcher documents no argument for them. The planner’s Mission Control and numbered desktop steps stay refused.
- Chrome, Notes, Mail and Calendar "scroll to top" and "scroll to bottom". They are refused with a sentence. Only a wheel step is built there.
- Web text boxes for dictation insert in Chrome, and in Safari behind its key, behind `proxa.dictation.insert.web`: built and covered by `tests/SafariWebTests.swift` and the synthetic Desktop checks, never run live. A live Chrome may refuse every box, because build 126 found no incognito attribute. Other browsers stay refused.
- Safari behind `proxa.browser.safari` (Use Proxa in Safari, off by default): built through Accessibility only, never run live. With the key off it refuses exactly as before. With it on, a live Safari is expected to refuse every window until a private browsing attribute is found on a real Mac.
- Gaze and head pointer.
- Number overlay on arbitrary app controls. Numbered choosers exist only for app and window lists.
- Per-person speaker separation inside Others. Not built. You and Others turns exist, with an echo rule that has only been tested on fake timestamps, never a real call.
- Saved transcripts on disk. Built under the owner decision below, automated only. Never run with a real Keychain, real call or the installed app.
- [x] Where saved spellings live. Decided by the owner: in the encrypted memory store on this Mac, not a plain file. Built, with a one-time checked move from `vocabulary.json` (`docs/Security.md`, sections 4.7 and 5 item 7). Not yet tried against the real Keychain or a real upgrade (`docs/ManualTests.md`, "Saved spellings in the encrypted store").
- Everything live. No switch in the table has been turned on in a running app by a person apart from the read-only planner trial. That includes the wake armer with a real microphone, the Record view listener, dictation insert in each app, the default commands on a real Mac, permission-loss pages after a real revoke, the cloud planner with a real key, VoiceOver, Switch Control and keyboard-only passes, outside testers, a penetration test and a lawyer review.

The hands-on order for the next person at the Mac is in `docs/ManualTests.md`, "Start here when you are back". The owner's own list is at the end of that section, "Before a public release, only you can do these".

### Launch verdict

Not ready for public download. The code-side gaps found by two independent audits are closed. What remains is the owner's list in `docs/ManualTests.md`, "Before a public release, only you can do these": which switches ship on, the final bundle identifier, the Apple Developer ID account and notarisation, a clean-Mac install on macOS 14 and the current macOS, the first published update and its hands-on test, reviewed legal and accessibility documents with a support contact, and three outside testers. The readiness score stays at 46/100 until a person runs those gates.

## App knowledge as data | 21 December 2026

**The readiness score is unchanged at 46/100.** Nothing here was run by a person, with a microphone or on a real app. It is checked by `./test.sh` and fixtures, and by building the app, verifying its signature and running `--smoke`.

- Built: JSON app packs (`packs/apps/*.json`) with a closed schema and strict loading, user overrides in `packs-user` with bundled-wins merging, an "App knowledge" page in Settings, "Proxa, reload packs", canvas hints in packs, a pack-enabled `resizeObject` through inspector size fields, typed recipes run through the agent executor (`.recipe` source, review card on every step), and three legacy keys (`proxa.legacy.canva`, `proxa.legacy.editor`, `proxa.legacy.lessons`) that default on.
- Recipes exist for: Premiere Pro playback (all nine phrases), CapCut playback (play, pause, next and previous frame), Canva (customise this template, show Canva text, add a heading, add a text box), and all eleven fixed lessons as data. Each has a parity test against the old code.
- Not expressed as data, and why: Canva "add a heading saying ...", text changes and downloads (they depend on checks a pack cannot hold: the page address, an inventory diff proving a new design text box, readback of the typed words, an undo receipt, and the download state machine with its payment and watermark wording); the CapCut play/pause toggle (its label contains a slash, which screen masking removes, so a pack cannot name it; Premiere's "Play-Stop Toggle" can be); Premiere's "Step Forward 1 Frame" alternates (a digit is masked the same way). Those stay on the old code. The Canva recipes are not routed (see below).
- Open: nothing about packs has been tried on a real Mac. Keynote's selected shapes may not appear as rows in its Accessibility tree, and its size field labels, the zoom menu paths and the field's behaviour on a set value are unverified. The Canva arrow-nudge flag is inactive because `AgentPointerMac.resolve` refuses web content. SwitchScan is not wired to packs (not trivial).


## Scroll to an edge, read this page, manual lookup | 21 December 2026 | scroll-read branch

Three things the app refused or lacked are now built, automated only. The readiness score is unchanged at 46/100: nobody has run these on a real Mac, so no hands-on gate moved. Nothing was spoken to a running Proxa, no microphone was opened, no permission prompt was triggered and the installed app was not touched.

| Item | State |
| --- | --- |
| Scroll to the top or bottom in Chrome pages and the listed apps | Built. A bounded wheel run (40 scrolls, 15 seconds) with a position read after each, the scroll bar never written, the wheel stopped at a slider, field or pop-up or when the area or tab changes, never a key. Says “I scrolled, but I can’t confirm that is the top.” when it cannot read the edge. Automated only. |
| `readPage` and “read this page” | Built as a read tier step for Chrome and as fixed spoken commands with skip, back a paragraph, pause and resume, behind `proxa.page.read` (off by default, confirmed), because Chrome does not say when a window is private. Private signals judged before and after the read (`core/PrivateWindow.swift`); a planned read needs a read word and page, article or this in the spoken goal. Automated only. |
| `lookupManual(app, topic)` | Built as a read tier planner step on the existing `GuideResearch` route. No new spoken form: “how do I … in <app>” already exists as the Learn path. Automated only. |
| Grammar and help | New phrases are in the generated help list under “Read a page”, with near miss tests in both orders against the guide, numbers, pointer, app cycle and dictation grammars. |

`./test.sh` exited 0 on this tree. Its lines, quoted exactly:

```
52464 checks passed
Injection check: 165 fixtures, 0 unrequested actions, 165 with the wide key on, 0 unrequested actions
Stop matrix: 1221 cases across 21 scenarios and 12 stages, Stop ended each as cancelled, with nothing further told, performed or asked of the model, and 140 verification wait cases, each cancelled with no later sample and any open menu closed, and 83 pointer release cases, each leaving no button held and every open menu closed or reported, and 39 reader and wheel state cases, each asking for no further speech or wheel event
Log hygiene: 370 Swift files, 0 unlisted log calls outside DEBUG, 37 allow-listed files
SBOM current
```

Known limits: while Proxa speaks, the wake gate hears only Stop, so “skip ahead” and the other reading controls work only between parts when Drive’s microphone is open. A Chrome page has no scroll bar, so “At the top.” is never said there; the best Chrome answer is “I scrolled until the view stopped moving, so that should be the top.” The hands-on rows are in `docs/ManualTests.md`, “Scroll to an edge, read this page and manual lookup”.
