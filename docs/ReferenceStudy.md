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

## Screen awareness review, 20 December 2026

The Clicky and Glide download archives matched the upstream revisions below. LocalClicky and the proactive tutor were inspected from pinned upstream source because their local checkouts were unavailable. All four root licences are MIT. The existing bundled ThirdPartyNotices.txt covers Clicky and Glide. Build 92 uses original Swift for the new capture and onset checks. No external services, models, dependencies or source modules were added. Review each dependency and model licence before distribution.

| Source and revision | What to retain | What to leave out |
| --- | --- | --- |
| [Clicky](https://github.com/farzaa/clicky/tree/e71105ce091d71dff4d89cf5d8d37ea1df460961/leanring-buddy) | Match the display ID to the Mac screen and transform positions once. See CompanionScreenCaptureUtility.swift and OverlayWindow.swift. | Serial capture of every display, transcript telemetry and clamping invalid model coordinates to the nearest edge. |
| [Glide](https://github.com/shujanshaikh/glide/tree/b2914f19b758b63927fcd6430fcffddeed6f171e/apps/macos/Glide) | Separate ordered speech updates from the final event. Retain display identity while the pointer moves. See AssemblyAIStreamingTranscriptionProvider.swift and CompanionManager.swift. | An 850 ms minimum wait, treating partial recognition as final on failure, and enabling all connected tools without a named scope. |
| [LocalClicky](https://github.com/dikshantrajput/LocalClicky/tree/e82440c73a5f4a7d02723162590ee6b884fbaa75) | Separate speech duration from the meter animation. Consider scoped reuse of one observation per turn and bounded tool rounds. See audio_recorder.py and ollama_client.py. | Fixed temporary images, Desktop debug copies, unrestricted shell execution and automatic physical clicks from text. |
| [Proactive tutor](https://github.com/danpeg/clicky/tree/ea13eb81b0d490a15b8e2460d0fec9dd2aa10a49/leanring-buddy) | Tie observations to a specific active window. For a future opt-in tutor, use one suggestion per idle period and cancel on activity. See UserActivityIdleDetector.swift and CompanionScreenCaptureUtility.swift. | Broader capture when the active window cannot be found, observing outside a lesson or inferring completion from narration. |

### Capture contract

[Apple documents](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/sourcerect) that a single-window capture can ignore the requested source rectangle. Use a display filter restricted to one window. Determine the display from the requested region and convert global Quartz points to display-local points. Use the filter’s [pointPixelScale](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/pointpixelscale), round edges inward and convert Vision coordinates using the actual global crop. The AppKit overlay applies one vertical flip. Decline uncertain geometry rather than broadening the sample.

Synthetic checks cannot establish which pixels the OS returned. For live acceptance, use a fixture app with a native toolbar and distinct non-sensitive markers outside it. Verify the captured pixels in memory at 1x and 2x, including a negative display origin, a straddling window, the menu bar, a change of Space and revoked access. Confirm no external pixels reach OCR. Never use real documents for this test.

## Cursor motion and local control discovery in 0.110.0

Clicky e71105ce091d71dff4d89cf5d8d37ea1df460961, leanring-buddy/OverlayWindow.swift, animateBezierFlightArc. Adapted its quadratic arc, bounded lift and smoothstep easing into ProxaPointer.show. Proxa uses AppKit coordinates, elapsed time, a 150 to 300 ms duration and the shared display’s clearance. It stops on replacement and respects Reduce Motion. The existing Clicky MIT notice in ThirdPartyNotices.txt applies.

Compared Glide b2914f19b758b63927fcd6430fcffddeed6f171e, CompanionScreenCaptureUtility.swift and CompanionManager.swift. Retained Proxa’s speech-time display binding, window coordinates and hit checks. No additional image capture, remote provider or Glide code was added. LocalClicky and the tutor fork remain covered by the earlier comparison. The new Accessibility lookup is original Swift.
