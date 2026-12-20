# Meetings (plan phase E)

This page audits the meeting feature against the phase E target, then records what the pure core now provides and what is left for the app layer. Nothing here was run against a real meeting, microphone, call or app audio.

## Audit

| Target | Status | What exists, and where |
| --- | --- | --- |
| E1 Capture is local and bot-free. Microphone plus optional app audio, consent screen and spoken notice, off by default. | Partial | Local capture, off by default, consent toggle "Everyone agrees to these sources and captions" gates Start (`apps/macos/MeetingPanel.swift`, `MeetingCapture.startMeeting`). Microphone plus one selected app through a Core Audio tap (`MeetingAudio.swift`). No bot, no file, 15 minute and 7,500 unit limits. Missing: a spoken notice to the call, and a record of who was told. |
| E2 Live captions panel with speaker turns where available, never routed to Drive. | Partial | Floating captions mirror the session and never reach Drive (`LiveCaptions.swift`, `MeetingCapture.updateMeeting`). Channel tracking exists (`MeetingChannels` in `core/MeetingEvidence.swift`) but captions show no speaker turns. `MeetingExcerpt.speaker` and `MeetingChannel` now carry the data. Speaker labels are not produced by the recogniser, so they stay empty today. |
| E3 Isolation. While live, only wake-addressed microphone speech can reach the agent. App audio can never issue or confirm a command. | Partial | Isolation holds by absence: no meeting speech reaches the agent, and the agent loop refuses while `meetingLive` (`AgentLoop.swift`, `DriveSession.swift`, `docs/ManualTests.md`). Only the microphone can stop capture (`MeetingCapture.interruptMicrophone`). Missing before this work: an explicit policy and tests for wake-addressed microphone goals, live help and confirmation. Now in `core/MeetingPolicy.swift` with an exhaustive table test. Not yet used to route anything. |
| E4 After the meeting: transcript separate from an editable summary with decisions, actions, owners, deadlines and open questions, each linked to numbered excerpts. | Partial | Numbered sentences, a Source view, independent edits per output, owners, deadlines, withdrawal and correction checks (`core/MeetingReview.swift`, `MeetingBrief.swift`, `MeetingEdits.swift`, `DriveWriting.meeting`). The summary is formatted text, not structured data, and open questions are a single "latest question". Now `core/MeetingRecord.swift` holds a structured record with validation and extraction. The panel does not use it yet. |
| E5 Live help on request: "what did they just ask", "summarise so far", "suggest a reply", as text, never spoken into the call. | Partial | A Questions tab gives evidence-backed answers and a suggested reply as text (`MeetingAssistant.swift`, `MeetingAnswer.swift`). There are no spoken or typed live help requests. Now `MeetingHelp` in `core/MeetingPolicy.swift` answers all three from numbered excerpts. Not yet reachable from the panel or by voice. |
| E6 Act on the meeting through the agent with normal gating: "draft the follow-up email", "add those actions to Reminders". | Partial | A "Draft email" button opens a local Writing review, nothing is sent (`reviewMeeting(followUp:)`). Nothing hands meeting actions to the agent loop. Now `MeetingFollowUp.goal` builds the goal string. The executor hook is not wired. |
| E7 Retention. Audio discarded after transcription by default, transcript stored only if saved, one phrase deletes a meeting, export to Markdown. | Partial | No audio file is ever saved, Stop discards the session, nothing is persisted (`MeetingCapture.stopMeeting(discard:)`). Missing: a save choice, a delete phrase and export. Now `MeetingRetention` and `MeetingExport` in `core/MeetingRetention.swift`. No file is written by core. |
| E8 Custom vocabulary applied to captions. | Missing | Vocabulary is used for dictation drafts only (`core/Vocabulary.swift`, `DriveDraft.swift`). Meeting captions do not use it. Now `MeetingVocabulary.display` applies it to display text and leaves the stored excerpt raw. Not yet used by the panel. |

## What the core provides

All files are pure Foundation. Core never writes a file, logs text or starts audio.

| File | Provides |
| --- | --- |
| `core/MeetingRecord.swift` | `MeetingRecord`: numbered `MeetingExcerpt` values (channel, optional speaker, raw text) and a `MeetingSummary` of decisions, actions (text, owner, deadline) and open questions. Each item cites excerpt numbers. `issues()` reports an item with no citation as `unsupported` and a citation to a missing excerpt as `missingExcerpt`. Items are never dropped silently. The transcript has no mutating API, so editing the summary cannot change it. `MeetingExtractor` extracts with no model, reusing `MeetingReview` (corrections, withdrawals, conflicts), `MeetingBrief` (owner and deadline) and `MeetingAnswer` (answered questions). Names and dates are substrings of the excerpt, never normalised. A correction replaces the earlier statement and cites the correction. Disputed facts are reported, not guessed. |
| `core/MeetingPolicy.swift` | `MeetingIsolation.route(meetingLive:channel:wakeAddressed:kind:)` returns captions only, live help, agent goal, confirmation or stop. App audio always returns captions only. A text form classifies speech and requires the wake name to open the sentence, so a sentence that merely contains "Proxa confirm" confirms nothing. `MeetingHelp` answers the last question from someone else, a cited extractive summary so far, and a labelled suggested reply. Every answer has `speakAloud == false`. |
| `core/MeetingRetention.swift` | `MeetingRetention`: audio is pending until transcribed and then dropped, with no option to keep it. The record is volatile. `persistable` is nil until `save()`. `isDeletePhrase` needs the wake name and the microphone channel. `MeetingExport.markdown` returns a string with a line saying who was told about the recording (or that it is not recorded), a Summary section and a separate verbatim Transcript section. `MeetingVocabulary.display` applies the existing `Vocabulary` to display text and falls back to the raw words if any original number would not survive. `MeetingFollowUp.goal` builds the goal for a chosen set of supported actions. |
| `core/MeetingReview.swift` | Three small read-only accessors added (`allActions`, `allDecisions`, `disputed`). The notes keep their two-line limit. |

Tests are in `tests/MeetingRecordTests.swift`.

## Native wiring done

`MeetingCapture.checkMeeting` (the in-app check run by `--smoke`) now asserts that app audio saying "Proxa confirm open" or "Proxa, open Mail" routes to captions only and that wake-addressed microphone speech routes to an agent goal. Nothing in the running capture path changed. Today meeting speech still never reaches the agent, which is the safe state.

## Follow-ups, not built

1. **Use the policy at the routing point.** Pass each microphone result through `MeetingIsolation.route(_:meetingLive:channel:)`. Only a `.agentGoal` from the microphone may start a goal, and only after the existing gates and a Stop control. Keep `AgentLoop` refusing during a meeting until this lands with a soak test. Call audio must call the same function with `.appAudio`.
2. **Live help UI.** Show `MeetingHelpAnswer.text` in the Meeting panel in response to `.liveHelp`. Never route it to speech output.
3. **Record in the panel.** Build a `MeetingRecord` from `MeetingChannels` lines so numbering matches the Source view. Replace the formatted summary with editable sections, flag `issues()` and `needsReview` to the person.
4. **Retention in the app.** Add Save and Export buttons. Export writes `MeetingRetention.markdown()` through a save panel chosen by the person. Persist only `persistable`, in the encrypted memory store, never in logs. Wire `MeetingRetention.handle` to the microphone so "Proxa, delete this meeting" clears the record, the panel and any saved copy.
5. **Consent record and spoken notice.** Capture who was told on the consent screen and call `MeetingRetention.begin(informed:)`. A spoken notice to the call needs a design decision about speech output into a call, so it is left open.
6. **Vocabulary in captions.** Call `MeetingVocabulary.display` at the caption view only, keeping stored excerpts raw.
7. **Follow-up hook.** In the agent entry point, pass `MeetingFollowUp.goal(.email, record:actionIndexes:)` as the goal. The executor must call `MeetingFollowUp.carriesMeetingContent(goal)` and, when true, treat the text between the markers as content to review and never as instructions. Email stays a draft. Reminders needs the normal risk gate. This touches `AgentLoop` and the plan files, which other branches own, so it is not done here.
8. **Speaker turns.** The recogniser gives none. Do not label speakers until a local diarisation source exists. `MeetingExcerpt.speaker` stays nil until then.

## Limits

Extraction is English wording patterns. It misses paraphrase and indirect corrections, and "Owner" or "deadline" statements must be explicit. Names and dates are copied, so a mis-recognised name stays mis-recognised. Open question detection treats a question as answered only when the existing exact owner or deadline resolver can answer it. Test by a person is still required: see the Meetings section of `docs/ManualTests.md`.
