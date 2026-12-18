# Proxa 0.1 | First local build

19 December 2026 · Founder prototype · Mac only  
Source of scope is the founder's master build brief, sections Day 0 and day 1, Workstreams 9 to 12. Proxa is a working name. Codex implemented this slice. Independent engineering, accessibility and security reviews remain open.

## First five minutes

1. Open Proxa from your personal Applications folder. The menu bar item brings the floating strip back if closed. Choose **Commands** for the full list.
2. Type **time** and press Return. Try **open TextEdit**. Use a blank scratch document. Avoid confidential content. The strip displays transcripts.
3. Choose **Enable voice** if wanted. Allow microphone and speech recognition when macOS asks. Hold Option Space, say **current app**, then release. Alternatively choose **Listen**, speak and choose **Finish**. A switch or pedal that sends Option Space down and up can use the same shortcut. If the shortcut is occupied use the buttons. Unavailable offline English recognition leaves typing available.
4. For document control choose **Accessibility**, allow Proxa in System Settings, then return to a blank TextEdit document. Try **type Hello Nunik**, then **undo**. Keep a single caret, with no text selected. TextEdit must remain the front app. Use voice if typing in the strip changes the front app.
5. Choose **Stop** or press Option Escape to discard pending work. Say **stop**, **wait** or **cancel** as a standalone utterance while listening. The microphone is off after release. Stop cannot retract an action already dispatched. Clear captions and Stop also discard local undo. To quit, use the menu bar.

For a separate hands-free fallback, System Settings > Accessibility > Voice Control offers system control. Try “Show numbers” with the Proxa buttons. If needed use the Commands settings to assign a phrase to Option Escape. Check Dictation under Keyboard separately. System speech settings have their own privacy choices. No system settings, switch assignments or permissions were changed by the build.

## Build and evidence

Run `./test.sh` and `./build.sh` from this folder with the Swift command line tools. The latter replaces the local build in ~/Applications. Quit first. Rebuilding may require granting permissions again. Use a path outside synced folders for the app. Signing is ad hoc for local use. The workflow in .github runs the same checks once hosted. No remote has been configured.

Local results on 19 December, Apple silicon target, Swift 6.4, macOS 27.2 SDK. Build, plist, strict signature verification, 372 parser and insertion checks and an app launch smoke test passed. The smoke test displayed the panel, parsed time, queued an app launch, stopped immediately and checked the stopped state after 600 ms. It does not measure end-to-end stop latency. The SDK warns about the older microphone tap API. No external packages.

See [engineering notes](docs/Engineering.md) and [acceptance tasks](evals/First-ten.md). Next priority is testing the microphone and TextEdit with consent, then isolating cancellation and measuring latency. No cloud, autonomous workflows, Canva, meetings, gaze adapter or separate approval window in this build.
