# Proxa accessibility statement

**Draft. Not reviewed by an accessibility specialist or a lawyer.**

21 December 2026, Proxa 0.119.2 (build 127). Written from the code and the existing docs. This statement does not claim conformance with any standard, and does not claim NDIS approval, universal access or independent operation.

## Who Proxa is for

Proxa is a Mac menu-bar helper for people who cannot easily use a mouse or keyboard. It offers voice control, dictation, guided lessons and meeting captions. It has not yet been tested with the people it is for (see below).

## Input methods

Supported today:

- **Voice.** On-device recognition. Fixed commands, a wake name "Proxa", and Stop by voice ("Proxa stop").
- **Keyboard and the command bar.** A typed command field accepts the same fixed commands. Option Escape stops. Option Space starts a single spoken command (Talk once). Stop uses fixed keys.
- **The X button.** Stops pending work.
- **Switch scanning, in one place.** Scanning of the numbered app and window choosers uses a single bare Space key as the switch, only while the Proxa panel is in front (`apps/macos/SwitchInput.swift`). A press selects the highlighted row. Only simulated key events have been tested. No physical switch has been used.
- **Reduce Motion and contrast.** Layouts have previews for increased contrast, reduced motion and the largest text sizes. These were not checked with real assistive use.
- **Numbers on any window.** “Proxa, show numbers” puts a numbered badge on each control of the front window, and “Proxa, click 14” presses it, for people who cannot name a control or use a pointer. Badges are bold, at least 14 points, white on black with a white outline, larger with the system text size, with a thicker outline under Increase Contrast, and they are opaque so Reduce Transparency changes nothing. The count is announced once for VoiceOver and the badges are not in the accessibility tree. Anything risky still needs a click on a review card. Not seen on a real screen or used with VoiceOver, Voice Control or Switch Control. Switch scanning over these numbers is not built.
- **Fixed default commands and a help list.** With every experimental switch off, Drive takes scroll, page, zoom, switch to an app, minimise, full screen and close window (with a card), and “Proxa, help” shows and announces a short list. Not run on a real Mac or with VoiceOver.
- **A click-opened listener on the meeting Record view.** “Listen for a command” in the Record view opens one short capture when clicked. Its listening state is a word and a symbol. Not run with a real microphone.
- **State shown without colour.** The experimental "Show state in words" switch shows each state as a word and a shape.

Not yet supported:

- Gaze or eye tracking.
- A head pointer.
- Custom push-to-talk keys. The shortcuts are fixed.
- Always-listening wake as something tested. The experimental switch ("Always listen for Proxa") now listens with an on-device armer, but it has not been tested with a real microphone, VoiceOver or Voice Control running at the same time.
- Speaker identification in meetings.

## Known barriers

- **Review cards cannot be answered by voice.** A step that could send, delete, post or otherwise matter shows a card with Cancel and Continue. By design no phrase can press Continue. A person who cannot click, and cannot use the keyboard on that card, cannot approve those steps. Whether the card can be reached and used by keyboard, VoiceOver or Switch Control has not been tested. The buttons have no extra accessibility labels or hints in the code.
- **Older spoken confirmation for Open and Search.** Opening an app or a Chrome search can be confirmed by voice. Any audio that says the phrase can confirm it. There is no speaker check.
- **Wider actions rely on the same click-only cards.** With the experimental switch "Wider actions" on, every press, menu choice, shortcut and typing step shows a review card that only a click on Continue can approve (`core/AgentWide.swift`). Voice, the keyboard and a switch cannot approve it. A person who cannot click cannot use Wider actions, and for the same reason cannot approve any other planned step. The cards for these steps have not been tried with VoiceOver, Switch Control or the keyboard.
- **The optional cloud preview needs a mouse click.** The Claude planner is in this build and off by default. Each request shows a "Send to Claude?" card (`apps/macos/CloudPreviewCard.swift`). Send works only from a real mouse press and release, a short moment after the card appears. Speech, the keyboard and an Accessibility press are refused on purpose, so a person who cannot use a mouse cannot approve a request, which is a deliberate trade for safety and an accessibility cost. Cancel is the default button, and both buttons have accessibility help text in the code. Nobody has tried the card with a screen reader or a switch.
- **System permission dialogs.** Microphone, Speech Recognition and Accessibility are granted in macOS dialogs and System Settings. Proxa cannot operate them (System Settings is a protected app), so first-run permissions are not hands-free.
- **Permission steps and recovery are built but not tested with people.** First run now offers Accessibility ("Allow desktop control") with a state shown as words and a symbol, a Check again button and a stated skip. If a permission is turned off while Proxa runs, Drive stops and a page says what stopped, with Open Settings, Check again and, where Proxa is still useful, Continue without it. Every control has an accessibility label and hint and is a standard button, and Stop stays on the toolbar and on Option Escape. Nobody has used these pages with VoiceOver, Switch Control or keyboard only, and the macOS dialogs and System Settings still need a mouse or keyboard.
- **Refusals now say why.** When Proxa will not start a request it gives one plain sentence (protected app, secure typing, meeting live, window changed, another card open, no model ready, the Agent switch off, Accessibility missing) instead of a generic hint. These lines have not been heard through a screen reader.
- **Voice reliability.** The long phrase "Proxa stop" failed strict recognition in some noisy and accelerated generated tests (`docs/Build.md`). Saying only "Stop", pressing the X or Option Escape also stop. Voice has not been tested with accents, quiet speech, fatigue or interrupted speech by real people (`docs/Drive.md`, Next acceptance milestones).
- **Anyone can speak to Proxa.** No speaker verification. Replayed or nearby audio can start a listen.
- **English only in places.** Meeting captions need local English speech on macOS 26 or later. Control matching uses English labels.
- **Apps that hide their structure.** Proxa depends on what apps expose through Accessibility. Some controls, web pages and private browser windows cannot be read, and Proxa then declines.
- **Timing.** Cards and choices expire (for example 30 seconds for a template list or a follow-up answer). No setting to lengthen them was found.
- **Bubble and pointer.** The side bubble and pointer are visual. A compact instruction fallback exists when the pointer is hidden.

## What has not been tested

- The numbered badges on a real screen, with VoiceOver, with Increase Contrast, Reduce Transparency and the largest text size.
- VoiceOver on any screen, card or the review panel.
- Switch Control, a physical switch or a switch interface.
- Keyboard-only use with Full Keyboard Access.
- A live microphone with real users, noise, echo or Proxa hearing itself.
- High contrast, Reduce Motion and large text on a real Mac with a person using them.
- Setup by someone who has never seen Proxa. The "three outside testers" gate in `docs/ManualTests.md` has not been run.
- Co-design with older adults, people with disability or support workers.

## Reporting a barrier

[contact to be added by the owner]

Please say what you were trying to do, which app was in front, and what assistive technology you use. Do not include passwords or private content.
