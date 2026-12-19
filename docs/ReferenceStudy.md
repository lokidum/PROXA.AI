# Reference study for Proxa Drive

19 December 2026. Read the five supplied source archives without running their scripts or importing their code, assets or dependencies. Treat the supplied HeyClicky notes as design ideas. The five video links could not be independently viewed. Claims about providers, performance and implementation remain unverified.

## Changes in 0.22.0

* **Meetily** separates transcript and editable summary in `frontend/src/components/MeetingDetails/SummaryPanel.tsx`. Keep captions readable separately from extracted notes. Group possible actions and decisions for review. Never turn a meeting sentence into a desktop action.
* **Open-Cluely** selects recent context in `src/windows/assistant/renderer/features/ai-context/context-bundle.js`. Give the newest question priority, limit each group to two distinct recent excerpts and distinguish suggestions from speech. No background screen reading or remote model.
* **Glide** separates streaming updates from completion in `apps/macos/Glide/AppleSpeechTranscriptionProvider.swift`. Coalesce partial revisions, refresh once on a retained end and cancel pending work when discarding. Verify both rapid corrections and Stop.

## Next experiments

* **Clicky** uses a nonactivating floating panel near the cursor in `leanring-buddy/CompanionResponseOverlay.swift`. Offer a single optional coaching hint beside Proxa’s pointer. Check all display edges, avoid covering targets, support a fixed position and respect Reduce Motion. Measure whether people can resume after losing their place.
* **OpenWhispr** bounds vocabulary prompts and checks for echoed phrases in `src/helpers/localWhisperDictionary.js`. Evaluate user-chosen words against Australian English samples, silence and near matches. Keep vocabulary corrections out of the emergency and approval paths. Reject any change that increases unintended actions.
* **Supplied HeyClicky notes** suggest contextual visual coaching and writing. Start with a named target the user can verify. Explain why the target was chosen, allow repeat and dismiss, and invalidate guidance when the target changes. Avoid automatic screenshots and silent access to messages.

Clicky, Glide, Meetily and OpenWhispr include MIT licence material. Open-Cluely declares MIT in its package metadata but no root licence file was found. Recheck the relevant files, assets and dependencies before any future reuse.

## Source reuse from 0.23.0

The earlier source-only study describes 0.22. Proxa now ships [MIT notices and archive revisions](../ThirdPartyNotices.txt) in its app resources. Clicky’s `leanring-buddy/CompanionResponseOverlay.swift` supplied the flip and clamp logic for CoachPlacement. This adaptation uses Proxa’s own pointer, avoids its panels and falls back to corners. No cursor tracking service or cloud requests were imported.

## Local speech in 0.24.0

Glide’s `apps/macos/Glide/AppleSpeechTranscriptionProvider.swift` supplied the request and delivery guards in SpeechDelivery. Only the on-device path is eligible. OpenWhispr’s `src/utils/dictionaryPromptCap.js` and `src/utils/dictionaryEchoFilter.js` supplied the whole-entry budget and repetition checks ported to DictationHints. Proxa uses these checks on dictated payloads only. A suspected echo requires review. No hints are supplied to the command or approval recognisers.

## Meeting assistance in 0.25.0

Meetily’s `frontend/src-tauri/templates/standard_meeting.json` supplied the structure for decisions, actions, owners and deadlines. Proxa uses local Swift rules with numbered excerpts in place of timestamps or assumed speaker identities. The latest question takes priority. Open-Cluely remains a conceptual reference only. No project from the supplied archives was installed or executed.
