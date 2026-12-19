# Engineering record 0.3.0

19 December 2026 · Codex implementation · Founder decisions and independent review pending  
Evidence is the supplied brief and this source tree, especially core/Command.swift, apps/macos and tests/main.swift.

## ADR-001 | Native Mac first | Proposed, prototype implemented

Use Swift and AppKit for a floating nonactivating panel, Carbon hot keys, Apple Speech with on-device recognition required and AX for document access. This avoids bundling model weights or requiring a server. A bundled recogniser may improve locale coverage but needs size, licence and latency tests. Cross-platform UI would still require native permission and focus handling. Keep command parsing independent of AppKit. Split the stop listener and executor into separate processes before expanding privileges. No background memory database is needed for the current session.

## ADR-003 | Installed speech models | Implemented

Prefer SpeechAnalyzer with an existing Australian or US English model on supported Macs. Wait up to three seconds for selection. Keep the classic recogniser local-only and separately authorised. No automatic asset downloads. Live and diagnostic processing share the selected engine in the app. The audio queue holds up to 96 chunks in RAM. Queue overflow or failed conversion must not produce an executable final. The sample test uses file buffers with the microphone off. Practice skips desktop capture and leaves incomplete speech out of the Run field.

## ADR-002 | Routing | Proposed, first two paths implemented

First handle Stop, then exact local intents. Only recognised app names map to fixed system paths. Text payloads are data. Unknown commands fail closed. For future complex tasks prefer the platform's native AI or official API with scoped permission, then structured accessibility controls, then verified visual targets. Cloud requests require a redacted preview and explicit per-task consent. Never promote a failed local action into a more privileged route automatically.

## Threat model and review queue

| Boundary | Current control | Remaining test or design |
|---|---|---|
| Ambient voice or replay | User opens a 35 second session. Only final results after release or tap-mode endpoint can act. Stop also uses partial results. | Background speech can still trigger commands. Test speaker overlap. Add independent local keyword listener. |
| Malicious instructions | Exact grammar, no shell, no web input or general button pressing | Test near matches, recognition errors and audio injection. |
| Wrong document | Capture process, window, field, length and selection. Recheck before mutation and verify inserted text | Equal-length content changes, a change before the asynchronous capture returns, and changes between AX calls remain possible. Scratch files only. |
| Sensitive data | No app transcript files, audio logs or cloud calls. Clipboard writes require Copy. One undo record retains document contents in RAM. The separate draft and its redo history live until quit. | Clear captions, Stop or quit to clear that record. Review OS retention and crash reports before private use. |
| Cancellation | Session tokens discard stale callbacks. Pending work has a 450 ms cancellation window. | AX runs on a serial worker. The main loop still handles the hotkey and speech callbacks. A dispatched AX call cannot be recalled. No guaranteed latency or rollback after dispatch. |
| Consequential actions | No command for sending, deleting files, buying, publishing or unrestricted clicks | Keep disabled until an isolated approval surface and independent review exist. |

Proposed desktop lease binds one user action to process, window, field, expected selection, content fingerprint and a short expiry. Revoke on focus change, physical intervention, sleep or Stop. The executor must check the lease before each write. For high-impact operations an isolated native window must show target, exact payload and consequence and accept a fresh accessible user gesture. Bind consent to a single-use action digest. Reject simulated events, stale grants and changed targets. No model or screen text can mint consent.

## Research and release gates

Treat inherited competitor claims as unverified. Record primary URL, publisher, publication and access dates, version, geography, test evidence and reviewer for each capability. Distinguish vendor claims from independently reproduced behaviour. Start with offline speech, stop access and platform permissions. LAWYER review required for public naming, distribution terms, recording consent and future model and integration licences. No legal or competitor findings are asserted here.


## ADR-004 | Guided checks and single ownership | Implemented

Use a separate Voice instance for each explicitly started rehearsal. Only capture-bound events can advance the check. Microphone buffers and a final time intent are necessary for step one. Step two consumes the speech-origin Stop callback. Neither path invokes desktop execution. The controller checks that its capture resources were released before displaying success. A manual Stop never awards a spoken pass. No automatic microphone restart occurs. Practice stays on after leaving the check.

For each user, the new app takes a kernel file lock before acquiring global shortcuts. It also checks for earlier versions that do not implement the lock. It will not close them because their temporary drafts are in memory. The lock file holds no user content.
