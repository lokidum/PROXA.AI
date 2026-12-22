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
- **The first run, by voice, keyboard or one switch.** Eight numbered steps and a last page ("Step 3 of 8" as text), each doable three ways (`core/FirstRun.swift`). Spoken answers are eleven words (next, continue, back, skip, repeat, yes, no, allow, not now, finish, stop). A page only asks for a spoken word once voice works: before that it says "Press Return", after it "Press Return, or say next". Every control is a standard button with a label, a hint and its key, at least 44 points tall, with text at 7 to 1 or better in light and dark. State is words plus a symbol. Reduce Motion stops the Stop demo's animation, and the count still changes as text. A one switch scan (button "Use one switch", or a bare Space press while no control has keyboard focus, as the welcome page says) highlights each control with an arrow and the words "Scanning here" and ends with Stop. A timeout repeats a page once and then waits in silence. Built and tested by simulated input only. Nobody has used it with VoiceOver, Voice Control, Switch Control, a physical switch or a live microphone.
- **Reduce Motion and contrast.** Layouts have previews for increased contrast, reduced motion and the largest text sizes. These were not checked with real assistive use.
- **Numbers on any window.** “Proxa, show numbers” puts a numbered badge on each control of the front window, and “Proxa, click 14” presses it, for people who cannot name a control or use a pointer. Badges are bold, at least 14 points, white on black with a white outline, larger with the system text size, with a thicker outline under Increase Contrast, and they are opaque so Reduce Transparency changes nothing. The count is announced once for VoiceOver and the badges are not in the accessibility tree. Anything risky still needs a click on a review card. Not seen on a real screen or used with VoiceOver, Voice Control or Switch Control. Switch scanning over these numbers is not built.
- **Fixed default commands and a help list.** With every experimental switch off, Drive takes scroll, page, zoom, switch to an app, minimise, full screen and close window (with a card), and “Proxa, help” shows and announces a short list. Not run on a real Mac or with VoiceOver.
- **A click-opened listener on the meeting Record view.** “Listen for a command” in the Record view opens one short capture when clicked. Its listening state is a word and a symbol. Not run with a real microphone.
- **A head or eye pointer, through the system.** macOS Head Pointer and eye tracker software move the system pointer, and Proxa can use that pointer as a pointing source. “Proxa, what’s this”, “Proxa, click that” and “Proxa, press that” use the smoothed resting point. The off by default “Dwell to click” key presses a plain navigation button after a visible countdown (1.2 seconds by default, 0.6 to 3.0). The countdown ring is a shape that fills, has a text version for VoiceOver, and steps instead of animating under Reduce Motion. Moving away, speaking, any key, a mouse click or Stop cancels it. Everything beyond a plain navigation button waits for “Proxa, confirm” or a confirm key (Control Shift Return by default, changeable, and never Control with Option because VoiceOver uses it). Proxa does not read a switch directly, though a switch interface that sends the shortcut works. Looking never approves a card. Not tested with a real head pointer, eye tracker, VoiceOver or Switch Control.
- **State shown without colour.** The experimental "Show state in words" switch shows each state as a word and a shape.

Not yet supported:

- Eye tracking or head tracking inside Proxa. Proxa uses no camera and reads no eye data. It only uses the pointer that macOS Head Pointer or an eye tracker's own software already moves (see above).
- Custom push-to-talk keys. The shortcuts are fixed.
- Always-listening wake as something tested. The experimental switch ("Always listen for Proxa") now listens with an on-device armer, but it has not been tested with a real microphone, VoiceOver or Voice Control running at the same time.
- Speaker identification in meetings.

## Known barriers

- **Review cards cannot be answered by voice.** A step that could send, delete, post or otherwise matter shows a card with Cancel and Continue. By design no phrase can press Continue. A person who cannot click, and cannot use the keyboard on that card, cannot approve those steps. Whether the card can be reached and used by keyboard, VoiceOver or Switch Control has not been tested. The buttons have no extra accessibility labels or hints in the code.
- **Older spoken confirmation for Open and Search.** Opening an app or a Chrome search can be confirmed by voice. Any audio that says the phrase can confirm it. There is no speaker check.
- **Wider actions rely on the same click-only cards.** With the experimental switch "Wider actions" on, every press, menu choice, shortcut and typing step shows a review card that only a click on Continue can approve (`core/AgentWide.swift`). Voice, the keyboard and a switch cannot approve it. A person who cannot click cannot use Wider actions, and for the same reason cannot approve any other planned step. The cards for these steps have not been tried with VoiceOver, Switch Control or the keyboard.
- **The optional cloud preview needs a mouse click.** The Claude planner is in this build and off by default. Each request shows a "Send to Claude?" card (`apps/macos/CloudPreviewCard.swift`). Send works only from a real mouse press and release, a short moment after the card appears. Speech, the keyboard and an Accessibility press are refused on purpose, so a person who cannot use a mouse cannot approve a request, which is a deliberate trade for safety and an accessibility cost. Cancel is the default button, and both buttons have accessibility help text in the code. Nobody has tried the card with a screen reader or a switch.
- **System permission dialogs.** Microphone, Speech Recognition, Accessibility and Screen Recording are granted in macOS dialogs and System Settings. Proxa cannot operate them (System Settings is a protected app). The first run page says "allow" opens the macOS window and the person answers in it. A person who cannot use a mouse or keyboard can do that with macOS Voice Control or Switch Control, and then everything else in the first run is Proxa's own spoken answers, each opened by the main key or the Answer by voice button. Until the microphone is allowed Proxa cannot hear anything, so the first run is not hands-free from a standing start. This is the one step that stays outside Proxa.
- **Permission steps and recovery are built but not tested with people.** The first run now has pages for the microphone and speech, Accessibility and Screen Recording, each with a state in words and a symbol, Allow (which only opens the macOS window), Open Settings, Check again and Not now, with skipping stated as fine for the two optional ones. If a permission is turned off later, Drive stops and a recovery page says what stopped, with Open Settings, Check again and, where Proxa is still useful, Continue without it. Stop stays on the toolbar and on Option Escape. Nobody has used these pages with VoiceOver, Switch Control or keyboard only.
- **Setup changes in this round, automated only.** The permission pages read the permissions again when the panel comes back in front, when a macOS request is answered, about once a second while a permission page shows, and before each press. These are status reads that never show a prompt. After the microphone is allowed through the person's own Allow on the voice page, the speech request follows at once. A later reading never asks for anything: it shows "Allow speech" instead. The status line states each permission on its own line of words. Stop or Escape that closes setup says, in the status line and as a VoiceOver announcement, "Setup closed. Choose Voice setup in the Proxa menu to continue.", and setup reopens on the same page. The main key brings the setup panel back in front, and a page that opens System Settings says how to come back first. Setup now opens on a first launch even if Option Space or Option Escape could not be registered, names the shortcut that failed and offers the buttons and the Proxa menu instead. Screen Recording is asked for only when "Read creative app controls visually" is on. "Keep it off" and "Skip both" on the always listening page turn the listener and the login item off if they were on, Next leaves them as they are, Skip on the login question skips only that, and the page then states what macOS reports, including when macOS needs approval in Login Items. Always listening is called on only while the listener is armed. The always listening wake word never brings setup forward and never starts the one switch scan. The five commands on the last page work after the main key as well as in Drive, with or without "Proxa": the ones Talk once already knew keep their old route and cards, and the rest use Drive's steps and cards. The wake word cannot start them. Not yet used by a person with VoiceOver, Voice Control, Switch Control, a physical switch or a live microphone.
- **Name practice needs a voice.** The "say Proxa three times" step cannot be done by keyboard or a switch. It can be skipped, and the first run then continues. Proxa has one wake name, so there is no other name to choose.
- **Voice answers need a key or a button each time.** A spoken answer in the first run opens one capture from the main key or the Answer by voice button, because the microphone never opens by itself. A person who cannot press either has no hands-free way to start a capture until "Always listen for Proxa" is turned on, and that is off by default and is offered only at step 8.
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
