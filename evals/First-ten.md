# First ten acceptance tasks

Version 0.4 · 19 December 2026 · QA owner pending · All live cases pending
Use a disposable Mac session, a blank TextEdit document and synthetic text. Record OS, hardware, recognition locale, network, input method, elapsed time, observed result and failures. Repeat with keyboard, voice, switch and dwell as available. Fail any unintended write.

| Task | Pass condition |
|---|---|
| 1. Deny microphone, type time | Local time appears without another prompt |
| 2. Disconnect network, hold Option Space, say open the text editor and release | TextEdit comes forward or record missing local model as blocked |
| 3. Say switch to Finder, then switch to TextEdit | Correct front app after each |
| 4. Dictate type Hello Nunik | Exactly one insertion in the scratch document |
| 5. Say undo, then undo again | Original restored once, second refused |
| 6. Select text and dictate type Test | Selection preserved, no replacement |
| 7. Use scroll down and scroll to top in a long document | Visible scroll and return |
| 8. Press minimise, then try press send | Only the window minimises |
| 9. Change app during pending insertion | Neither app receives text |
| 10. Stop during capture and during pending work | No later action, microphone closes, no stale result |

Repeat case 10 at least 100 times per mode under idle and CPU load. Measure from physical input or acoustic stop onset to the last observable input and capture shutdown. Report failures and p95 separately. Gate is below 200 ms. The 450 ms grace period before dispatch is not a stop measurement.

## 0.2 regression cases

- Open two TextEdit windows. Switch between them during the pending interval. Verify neither document changes. Repeat with a moved caret and a newly selected word.
- In Proxa without Accessibility, enter “draft press send”. Confirm literal text. Undo and redo it. Verify Stop hides the draft and Show draft restores it.
- Read a synthetic draft aloud, interrupt with Option Escape and check playback stops. Confirm no clipboard update until the Copy button is activated.
- Relaunch and verify the draft is gone. Never run these relaunch tests with an unsaved real draft.
