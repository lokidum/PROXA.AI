# Proxa 0.4.0 | Voice control for Mac

19 December 2026 · Local founder build

Open Proxa in your personal Applications folder. The **waveform** in the menu bar reopens the panel. If another copy owns the shortcuts, use the buttons until you have copied any draft and quit the older copy. The new app retries the shortcuts when an app exits.

## Check voice

1. Start with **Settings > Check a sample**. Proxa recognises a generated “What time is it?” without opening the microphone or dispatching an action. On this Mac the installed Australian English model handles speech. When unavailable, the classic on-device path needs a separate Speech Recognition permission.
2. Choose **Enable voice** if prompted. Microphone access is required for live capture. **Mic settings** opens the corresponding privacy pane if access was denied.
3. Switch on **Practice mode** in Settings. Choose **Practise** and say **“Open the text editor”**. Proxa shows what it understood without opening anything. Say **“Proxa stop”** during a new practice recording. Recovered practice text never enters the live command field.
4. Turn off Practice mode to run commands. Choose **Talk**, speak and pause. You can also hold **Option Space** and release to run. A pedal should send matching key down and key up. Use the visible buttons when the shortcut is busy.
5. If the meter stays flat, check System Settings > Sound > Input. Outside practice, check any recovered text before pressing **Run**. Stop discards an incomplete command. Typing is available without microphone access.

## Stop

**Option Escape** stops pending work globally when the shortcut is available. **Escape** works inside Proxa. The panel and menu both offer **Stop**. During recognition say **“stop”**, **“wait”** or **“cancel”**. To cancel after other words, say **“Proxa stop”** anywhere in the utterance. “Proxy stop” is also reserved in speech because of the Australian voice sample. A typed draft preserves it.

The microphone turns off after capture. Spoken Stop cannot interrupt playback or work after the microphone closes. Use the button or shortcut. Completed actions cannot be recalled. Stop hides your draft and clears unsubmitted commands and TextEdit undo.

## Try a draft

Say **“Draft Hello Nunik”**, **“new line”** then **“Draft my next idea”**. Use **undo draft**, **redo draft**, **read draft** or **show draft**. Copy replaces the local clipboard only on request. Quit discards the draft and its history. The limit is 500 phrases or 10,000 UTF-16 units.

## TextEdit

Choose **Settings > Allow TextEdit control** and grant Accessibility if wanted. Use a blank scratch document, place a caret and try **“type Hello”**, then **“undo”**. The text area must stay focused. If the target becomes stale, check the document before pressing Run. Plain undo only reverses the last verified Proxa insertion.

[Build evidence and limitations](docs/Build.md) · [Architecture](docs/Engineering.md) · [Live acceptance tasks](evals/First-ten.md) · [Panel preview](docs/previews/Ready.png)
