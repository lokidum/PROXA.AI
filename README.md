# Proxa 0.2.0 | Local drafts and desktop commands

19 December 2026 · Founder prototype · Mac only  
Source of scope is the founder's master build brief, sections Day 0 and day 1, Workstreams 9 to 12. Proxa is a working name. Codex implemented this slice. Independent engineering, accessibility and security reviews remain open.

## Try a draft without desktop access

Type **draft Hello Nunik**, then **new line**, then **draft Here is the first caption.** Each command adds a phrase. The same commands work through Listen with speech permissions. Phrases after “draft” are literal text, even if they sound like commands.

- **Undo draft** or **scratch that** removes one phrase. **Redo draft** restores it. Plain **undo** still targets TextEdit.
- **Read draft** asks the Mac to speak the draft aloud. Option Escape interrupts playback and hides the preview. **Show draft** brings it back.
- **Copy** replaces the system clipboard on this Mac. Other apps may read it. Proxa never copies automatically.
- **Quit discards the draft**, including redo history. Stop, closing the panel and clearing captions leave the draft in memory. Limit of 500 phrases or 10,000 UTF-16 units per session.

## First five minutes

1. Open Proxa from your personal Applications folder. The menu bar item brings the floating strip back if closed. Choose **Commands** for the full list.
2. Type **time** and press Return. Try **open TextEdit**. Use a blank scratch document. Avoid confidential content. The strip displays transcripts.
3. Choose **Enable voice** if wanted. Allow microphone and speech recognition when macOS asks. Hold Option Space, say **current app**, then release. Alternatively choose **Listen**, speak and choose **Finish**. A switch or pedal that sends Option Space down and up can use the same shortcut. If the shortcut is occupied use the buttons. Unavailable offline English recognition leaves typing available.
4. For document control choose **Accessibility**, allow Proxa in System Settings, then return to a blank TextEdit document. Try **type Hello Nunik**, then **undo**. Keep a single caret, with no text selected. TextEdit must remain the front app. Use voice if typing in the strip changes the front app.
5. Choose **Stop** or press Option Escape to discard pending work. Say **stop**, **wait** or **cancel** as a standalone utterance while listening. The microphone is off after release. Stop cannot retract an action already dispatched. Clear captions and Stop also discard local undo. To quit, use the menu bar.

For a separate hands-free fallback, System Settings > Accessibility > Voice Control offers system control. Try “Show numbers” with the Proxa buttons. If needed use the Commands settings to assign a phrase to Option Escape. Check Dictation under Keyboard separately. System speech settings have their own privacy choices. No system settings, switch assignments or permissions were changed by the build.

## Build and evidence

Run `./test.sh` and `./build.sh` from this folder with the Swift command line tools. The latter replaces the local build in ~/Applications. Quit first. Rebuilding may require granting permissions again. Use a path outside synced folders for the app. Signing is ad hoc for local use. The workflow in .github runs the same checks once hosted. No remote has been configured.

Local results on 19 December, Apple silicon target, Swift 6.4, macOS 27.2 SDK. Build, plist, strict signature verification, 390 parser, draft, cancellation and insertion checks and an app launch smoke test passed. The smoke test displayed the panel, checked draft text and undo/redo, parsed time, queued an app launch, stopped immediately and checked the stopped state after 600 ms. It does not measure end-to-end stop latency. The SDK warns about the older microphone tap API. No external packages.

See [engineering notes](docs/Engineering.md) and [acceptance tasks](evals/First-ten.md). Next priority is testing the microphone and TextEdit with consent, then isolating cancellation and measuring latency. No cloud, autonomous workflows, Canva, meetings, gaze adapter or separate approval window in this build.
