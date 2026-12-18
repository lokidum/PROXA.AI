# Proxa 0.3.0 | Voice control for Mac

19 December 2026 · Local founder build

Open Proxa in your personal Applications folder. The **waveform** in the menu bar reopens the panel. If another copy owns the shortcuts, use the buttons until you have copied any draft and quit the older copy. The new app retries the shortcuts when an app exits.

## Check voice

1. Click **Enable voice**. Allow Microphone and Speech Recognition when prompted. If previously denied, check both under System Settings > Privacy & Security. Local signing can require renewed access after an update.
2. Under **Settings**, choose **Check speech with a sample**. This sends a generated phrase through Apple’s on-device English recogniser. The sample cannot open an app. The microphone stays off.
3. Click **Talk**, say **“What time is it?”** and pause. A moving meter shows incoming sound. You can also hold **Option Space** and release to run. With a pedal use matching key down and key up. If the sample works and the meter stays flat, check System Settings > Sound > Input.
4. If speech is interrupted, review any text in the command field. **Run** deliberately submits it. Clear unwanted text before starting another recording. If speech is unavailable, type a command and press Return.

## Stop

**Option Escape** stops pending work globally when the shortcut is available. **Escape** works inside Proxa. The panel and menu both offer **Stop**. During recognition say **“stop”**, **“wait”** or **“cancel”**. To cancel after other words, end with **“Proxa stop”**. That phrase is reserved in speech. A typed draft preserves it.

The microphone turns off after capture. Spoken Stop cannot interrupt playback or work after the microphone closes. Use the button or shortcut. Completed actions cannot be recalled. Stop hides your draft and clears unsubmitted commands and TextEdit undo.

## Try a draft

Say **“Draft Hello Nunik”**, **“new line”** then **“Draft my next idea”**. Use **undo draft**, **redo draft**, **read draft** or **show draft**. Copy replaces the local clipboard only on request. Quit discards the draft and its history. The limit is 500 phrases or 10,000 UTF-16 units.

## TextEdit

Choose **Settings > Allow TextEdit control** and grant Accessibility if wanted. Use a blank scratch document, place a caret and try **“type Hello”**, then **“undo”**. The text area must stay focused. If the target becomes stale, check the document before pressing Run. Plain undo only reverses the last verified Proxa insertion.

[Build evidence and limitations](docs/Build.md) · [Architecture](docs/Engineering.md) · [Live acceptance tasks](evals/First-ten.md) · [Panel preview](docs/previews/Ready.png)
