# Proxa Drive

## Start with one task

Open **Proxa Drive** from the wave menu. Choose a guide or choose **Start Drive**. Drive is opt-in each time. The blue pointer stays on the screen without taking control of your Mac mouse. **Hide pointer** remembers your preference. For a quieter start choose **Type**, **Settings**, then **Start with just the wave**.

The blue microphone opens a choice. **Start Drive** listens again after each command. **Talk once** stops after one command. In Drive, “Open Chrome” and “New tab” can request a review directly. Say “Proxa” before other commands. Wait for the listening indicator before speaking again. A healthy quiet session renews automatically. A command can temporarily close the microphone while Proxa works. Unclear speech is discarded and Drive listens again without replaying it. Persistent hardware errors or missing access need attention. The microphone does not start at login or after a restart.

| Say | What happens |
| --- | --- |
| Proxa, show grid | Nine regions appear on the current display. |
| Proxa, grid five | The tip moves to the middle of the screen. |
| Proxa, move right 50 | The blue tip moves 50 points. Use left, right, up or down. |
| Proxa, pointer here | The tip moves to your Mac cursor. |
| Proxa, next screen | The tip moves to the next display. |
| Proxa, click | Review the target in the front window. |
| Proxa, drag left 80 | Review a single drag in the same window. |
| Proxa, open Mail | Check the app and choose Open. |
| Proxa, open a new tab | Review a blank tab request for Chrome. |
| Proxa, browse news | Review the Australian edition of Google News. |
| Proxa, find a song Ocean Eyes | Review the YouTube search. Playback is your choice. |

The pointer moves independently of the physical cursor. Click and drag use the shared Mac mouse after approval. The pointer cannot click through a Proxa card, unlock your Mac or interact with a protected prompt. Keep the target visible, ideally in the centre of the front window. Both endpoints must be in the same standard window. Movement accepts 1 to 500 points and defaults to 80. A drag needs an explicit distance. Use **Type**, **Settings**, **Allow desktop control** to request Accessibility access.

## Confirm or stop

When the blue mic prompt is visible on an app or search review, say exactly “Confirm open now” or “Confirm search now” as shown. The original “Proxa confirm open” and “Proxa confirm search” also work. Only a new final transcript for the current card can approve it. Quiet sessions and unclear responses renew within the original review deadline. Say “Proxa cancel” to abandon the request and keep listening. Expiry cancels the request and returns to Drive. The card reports microphone problems and retains the manual buttons. Changing the front app invalidates a live confirmation. Spoken approval is disabled with VoiceOver to avoid approving speech from the screen reader. A pointer click or drag always needs the separate on-screen confirmation. A delivered event cannot be recalled.

**Stop** or **Option Escape** ends Drive and cancels pending work. Say “Proxa stop” while the microphone is listening. The longer phrase can be misheard. Try “Stop” alone. If the mic is off, use the square Stop button or shortcut. Cancelling a single Drive web or pointer card returns to listening. Stop during a drag releases the button at its last location.

## Write in context

Use “Proxa, write I’ll be there at nine” in Mail or Messages. Proxa uses the front app identity at capture and review. It does not read your inbox. Other apps default to plain text. To choose a format directly, try “Write an email …”, “Write a message …”, “Canva prompt …” or “Meeting notes …”. Omit “Proxa” in the typed command field.

Check the [local preview](previews/Writing.png). Switching format regenerates the text from your original words and replaces manual edits. An optional signature lasts until quit. Choose Email again to apply it. **Add to draft** is one undoable edit in Proxa. Copying requires approval. Nothing is pasted, sent, published or addressed automatically. Canva in a browser needs the explicit prompt format. These are local formatting rules without a generative model.

## Meeting captions

Choose [Meeting](previews/Meeting.png) in Drive. Explain the feature to everyone present and confirm agreement before starting. Proxa uses the Mac microphone and installed local English speech model on macOS 26 or later. It cannot hear remote participants through headphones. It does not capture system audio, save audio files or execute spoken commands from the discussion.

Captions can change as the recogniser revises speech. The latest question appears first. Possible actions and decisions are excerpts selected by English keywords. They can miss corrections, irony and unspoken context. Confirm them with the people involved. The suggested follow-up is a local template. A standalone “Stop” after a sentence boundary or “Proxa stop” discards the session. Use Option Escape if recognition misses the boundary. It cannot verify a decision, identify speakers or supply a factual answer on your behalf. **Summary** stops capture and opens a local editable summary using the latest caption. Review can omit the last spoken words. **Stop** discards the temporary meeting session. Capture ends after 15 minutes, 7,500 UTF-16 units or a hardware failure. Review before quitting.

## Next acceptance milestones

1. **Reliable independent operation.** Test real accents, quiet speech, fatigue, background sound, microphone changes, long pauses and interrupted commands with people who rely on voice. Measure how often users must touch the keyboard and the time from spoken Stop to cancellation. Test a physical switch, VoiceOver, high contrast, reduced motion and enlarged labels. Keep the compact option separate from accessibility preferences.
2. **Hands-free selection.** Add named controls from the Accessibility tree, a finer zoom grid, a user-selected dwell time and an independently cancellable voice confirmation for low-risk targets. Require verified application, window and control identity. Demonstrate a harmless drag and recovery from a moving target. Keep purchases, sending, deletion and sensitive settings under direct user control.
3. **Teaching in context.** Replace fixed guide steps with verified progress in Mail, Photos, Chrome and Canva. Offer repeat, slower instructions, skip, back, read aloud and “what can I do here?” without interrupting the user. Verify a draft email with a chosen recipient and a reversible photo crop on a duplicate. Never infer completion from a button press alone.
4. **Writing and meetings.** Identify supported fields using consented app context. Separate recipients, subject, message and signature. Add explicit transfer previews, tab-bound Canva actions and undo. Evaluate longer sessions, speaker attribution, accessible captions, meeting questions linked to supporting excerpts and user-controlled retention. Test fabricated decisions, missing owners and incorrect dates.
5. **Field acceptance.** Run co-design sessions with older adults, people with disability, participants who use assistive technology and support workers. Track setup assistance, recovery, task completion, privacy comprehension and comfort. Do not claim NDIS approval, universal access or independent operation without evidence.

[Reference study and next experiments](ReferenceStudy.md)

## Pointer coaching in 0.23

Choose a task or start Drive and say “Proxa, guide me through Chrome”. Mail, Photos, news and YouTube are also available. Say “Proxa, search for coastal walks”, check the query and use “Confirm search now” when prompted. Search dispatch advances the matching guide. It does not establish which result to trust.

Say “Proxa, next”, “Proxa, back”, “Proxa, repeat”, “Proxa, help” or “Proxa, dismiss”. The steps are written instructions. Next never clicks. The ring marks the pointer tip, not a verified control. Hints hide during grid selection, review and execution. Stop ends Drive and clears guidance.

The sliders menu in Drive adjusts hint size, fixed positioning, motion and visibility. Use Settings under Appearance for transparency and contrast. A hint moves away from the pointer or hides when space is insufficient.

## Voice recovery in 0.24

Drive retries an empty failed session after half a second and then after 1.5 seconds. A further failure ends Drive. Healthy silence can renew the session. A partial command that needs review is never retried automatically. Stop cancels pending restarts. Small listening gaps remain between sessions.

When you dictate a message, the first preview can use your vocabulary. Switching format starts again from the original speech. Repetitive vocabulary is held for review. The Australian synthetic split “Pro is stop” can interrupt speech but cannot address Drive or confirm an action.

## Meeting assistance in 0.25

Confirm everyone agrees before starting captions. The Compact button alternates between a smaller window and the full panel. In compact mode choose Show cues or Captions. Adjust text between 16 and 30 points. Pause scrolling to read earlier words without stopping the microphone. Use the arrow to follow new captions again.

The number next to each cue identifies its source sentence in the latest revision. The same number appears next to the quoted wording. References may change during transcription. Owners require an explicit phrase such as “Owner is Mia”. Unknown owners and dates need confirmation. The notes can miss nuance. Suggested replies are prompts for clarification and cannot verify facts.

**Summary** and **Draft email** end capture and open a temporary editable preview. Switch formats before editing because switching rebuilds from the original words. **Add to draft** is a separate local action. Nothing is sent. During capture, use the Stop button or Option Escape to withdraw consent immediately and discard the session. Saying “Proxa stop” anywhere in a caption also discards it, including if someone quotes those words.
