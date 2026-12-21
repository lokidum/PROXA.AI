# Proxa first run

21 December 2026, Proxa 0.119.2 (build 127). This is the first-run flow as the code does it today, then what the release plan wants that does not exist. Source files are under `apps/macos/`. Nothing here was run on a real Mac for this document, and no clean-Mac install or outside tester has run it (`docs/ManualTests.md`, Release).

## The script today

1. **Launch.** If the preference `proxa.voiceSetup.seen` is not set, the panel opens on the Welcome page. Otherwise it opens on Drive. If a keyboard shortcut could not be registered, the Console opens with a shortcut warning first. A compact launch shows the logo only (`VoiceSetup.swift`). The microphone is never started at login or at launch.
2. **Welcome card** (`DesignSystem/SetupContent.swift`). It says "Welcome to Proxa" and "Use your voice to open apps, search the web and write on your Mac." Two notes: "Your microphone is off", with the text that your Mac processes your voice locally and that practice will not control your apps, and "Stop at any time" (the X on the toolbar or Option Escape, and you can practise "Proxa stop").
3. **Optional step: Open Proxa at login** (`LoginOfferRow.swift`, shown on the Welcome card through `WaveControls.swift`). It has no experimental switch behind it. One button, with a skip note. Nothing is registered unless you press it, and skipping never registers anything. The row is hidden once the login item is on or waiting for approval. If macOS needs approval, the card says so. The same choice is a switch in Settings, Always on, under "Open Proxa at login".
4. **Choice.** "Practise voice and Stop" or "Skip for now". Both leave the microphone off. Either choice marks setup as seen. "Skip for now" opens Drive without starting the microphone. The setup can be reopened from the Proxa menu ("Voice setup") when Proxa is idle.
5. **Practice, if chosen** (`Rehearsal.swift`, `core/GuidedCheck.swift`). The Console opens in practice mode, which cannot control apps.
   - If voice access is not ready, the button reads **Enable voice**. It asks for Microphone, then Speech Recognition, through the macOS prompts. If a permission was denied it opens the matching Privacy & Security pane ("Mic settings").
   - Check 1: **Start mic check**, say "What time is it?". Choose **Finish** after speaking if needed.
   - Check 2: **Start Stop check**, say "Proxa stop". If that is hard to recognise, the screen suggests just "Stop".
   - The panel shows "Both checks passed". Choose **Exit practice**.
   - The checks can also run through a built-in sample played through the speakers.
6. **Start using Drive.** Choose **Drive**, then **Start Drive**. Self drive listens again after each command.
7. **Accessibility.** It is not part of the welcome card. Settings, Permissions has **Allow Accessibility**, which triggers the macOS prompt, and **Check permissions again**. Without it Proxa cannot see or act in other apps. Screen Recording is optional, behind "Read creative app controls visually", with a **Request Screen Recording** button and an **Open Screen Recording settings** link.

## Gaps against the plan

| Item in the plan | Exists? | What the code does |
| --- | --- | --- |
| Hands-free permission steps | No | macOS permission dialogs and System Settings are answered with a mouse or keyboard. Proxa cannot operate them, and System Settings is a protected app. Accessibility is not even offered in first run. |
| Wake word practice | No | Check 1 is a plain question ("What time is it?"). No step has you say "Proxa" then a command. The wake name is practised only inside the Stop check. |
| Stop practice | Yes | Check 2 ("Proxa stop"), plus the X and Option Escape described on the Welcome card. The longer phrase failed strict recognition in some noisy generated tests, so the live result is not proven (`docs/Build.md`). |
| Model choice | Not in first run | Settings has a local Ollama picker (under Experimental), which lists installed non-remote models, and the planner order is Apple on-device first. First run asks nothing about models. The default `qwen3:8b` has no pinned digest. |
| Permission-loss recovery screens | Partly | There is no dedicated recovery screen. Settings, Permissions shows Accessibility, microphone and screen access state, with buttons to allow and recheck. The microphone path reports "Choose Enable voice for microphone access" and opens Settings on denial. The executor checks `AXIsProcessTrusted` on every step and stops if access goes. Recovery without a relaunch and the "clean Mac install and permission recovery" gate are untested (`docs/ManualTests.md`, Release). |
| Hands-free start of Drive | No | Choosing Drive and Start Drive is a click. The "Always listen for Proxa" switch (`proxa.wake.listen`, off by default) has tested decision logic, but the native part that would hold the microphone is a stub (`UnavailableWakeArmer` in `apps/macos/WakeListener.swift`), so it cannot start listening in this build. |
| Telling a new person about memory and forgetting | Partly | First run says nothing about memory. Settings, Always on, "What Proxa remembers" shows counts and has a "Forget everything" button that needs no switch. "Proxa, forget everything" by voice exists only when the experimental switch "Learn my corrections" (`proxa.memory.learn`) is on, and opens a click-only card with Cancel as the default (`apps/macos/CorrectionMemory.swift`). |
| Telling a new person about the experimental switches | No | First run does not mention them. They are off, and each one that lets Proxa act shows a confirmation sheet when turned on (`core/ExperimentalFlags.swift`). The optional cloud planner needs three more things first: the Agent switch, an API key of your own and a click on Send for each request. |
