# Proxa 0.119.2 | Voice control for Mac

21 December 2026 · Local founder build

**Status.** This is a local founder build and is not ready for public download. Almost every feature below was checked by `./test.sh`, generated fixtures or reading code, not by a person using a real Mac. What has and has not been run, and what is still missing, is in [docs/Readiness.md](docs/Readiness.md). The hands-on checks a person needs to run are in [docs/ManualTests.md](docs/ManualTests.md). Every experimental switch is off by default.

## If you downloaded Proxa

There is no public download yet. These notes are for the first one.

**Requirements.** A Mac with macOS 14 or later. No run on macOS 14 has been recorded. Each build runs natively only on the kind of processor (Apple silicon or Intel) it was built on. Live captions need macOS 26 or later. Some features need Apple Intelligence or a local Ollama model.

**Install.** Move `Proxa.app` to your Applications folder and open it. If macOS says it cannot check the app, do not override the warning for a copy you did not get from the project's own release page.

**First run.** A short setup offers each permission, lets you practise saying "Proxa" and Stop, and asks two optional questions that default to No. You can skip it. See [docs/Onboarding.md](docs/Onboarding.md).

**Permissions.** Microphone and Speech Recognition for voice. Accessibility to read and act in other apps. Screen Recording and Contacts are optional. Only you can give them, and you can take them back in System Settings.

**Stop.** Say "Proxa stop", press Option Escape, or use the Stop or X button. Stop cancels waiting work. It cannot take back what another app has already received.

**Uninstall.** Follow [docs/Help.md](docs/Help.md), "Uninstalling completely", so the stored data and Keychain items go too.

**Help.** [docs/Help.md](docs/Help.md). To report a security problem, see [SECURITY.md](SECURITY.md).

## Build from source

You need a Mac with Apple's command line developer tools. `./build.sh` builds an ad hoc signed app to `~/Applications/Proxa.app`, or to the path you give it. `./test.sh` runs the checks. An ad hoc build may need its permissions granted again after a rebuild, and cannot install updates. Signing and release steps are in [docs/Build.md](docs/Build.md).

## Try it

Try **Proxa, move this window left** in Self-drive, then **Proxa, undo window change**. [Supported windows and local file search](docs/Drive.md#move-and-restore-a-window)

Try **Proxa, describe this window** in Drive for a read-only control summary. [How it works](docs/Drive.md#describe-this-window)

With Drive listening, ask **Where do I make the sound louder?** On a supported Mac, Proxa can suggest a visible control using Apple Intelligence. [How to ask about a control](docs/Drive.md#ask-where-to-do-something)

**Settings > Permissions** shows microphone and Accessibility access. Visual reading is optional. Proxa checks for a single supported toolbar on one display before reading any pixels. [Permission recovery](docs/Drive.md#screen-reading-and-permissions)

In Self Drive, ask **Proxa, where is Search?** in Notes. If the highlight offers a click, wait until listening resumes and say **Proxa, click that**. This focuses or reveals Search without changing your query. [How follow-ups work](docs/Drive.md#act-on-a-highlight).

In Self Drive, try **Proxa, scroll down** or **Proxa, click Show Sidebar**. Where macOS exposes the control, Proxa checks the result while listening for your next command. [What the feedback means](docs/Drive.md#how-drive-checks-a-change).

Try **Proxa, where is Colour Balance?** in a supported editor with that named toolbar button. Proxa checks the visible control before pointing. It withdraws the cue if the target changes. [What Proxa can see](docs/Drive.md#ask-about-visible-controls).

In Self Drive, say **Proxa, open Notes and search for coastal walks** to use the Notes toolbar. With Notes already active, try **Proxa, find shopping list**. Ask **Where is Search?** for a visual cue. [App search and follow-ups](docs/Drive.md#search-in-the-app-you-are-using).

To choose the web, say **Proxa, open Notes then search Google for coastal walks**. Drive checks both apps before it opens Notes, then sends the search to Chrome. [Supported app pairs and privacy](docs/Drive.md#open-an-app-and-continue-in-chrome).

For Canva’s gallery, try **Show templates**. For Premiere marks, say **Proxa, go to mark in** or **Proxa, go to mark out**. If the target sounds unclear, Proxa can prompt you to repeat it without moving the playhead.

Self Drive can request a Canva download in Chrome. Say **Proxa, download Canva as PNG** for all pages. This is experimental. [Check the required settings](docs/Drive.md#download-a-canva-design) before trying it.

In a disposable Canva design, focus an editable text box containing “Coastal Walks”. In Self Drive, say **Proxa, change Canva text from Coastal Walks to Ocean Views**. If verified, say **Proxa, undo Canva edit** as the next command within 30 seconds. This can change an autosaved design. [Check the limits](docs/Drive.md#replace-canva-text-and-undo).

With one page visible in a disposable Canva design and the Text panel open in Chrome, try **Proxa, add a heading saying Coastal Walks**. The new Self Drive command can change an autosaved design. Check the page before repeating. [Canva dictation](docs/Drive.md#dictate-into-a-new-canva-box) explains the safeguards and limits.

In Chrome, try **Proxa, customise this template** on a public Canva preview. This can create a copy in your Canva account. In a test design, try **Proxa, show Canva text**, then **Proxa, add a heading** or **Proxa, add a text box**. Each phrase requests one visible control. Check the page before repeating. These commands still need a live Canva trial.

In **Self Drive**, say “Proxa, open Canva poster templates”. Once Chrome shows the gallery, say “Proxa, show templates”. Choose a visible option with “Proxa, open template two” or select its row. See [Drive](docs/Drive.md) for title choices and limits.

Open **Show draft** from the Proxa menu and choose **Dictate note**. If you see **Voice access**, check permissions first, then choose **Dictate note** to start. Speak one phrase without saying “Draft”. You can say “bus stop” or “open Chrome” as text. Pause or choose **Finish**. Use **Undo** to remove the last phrase. Notes clear on quit.

Say **Proxa stop** to cancel, or use the X or Option Escape. **Talk once** and Option Space still listen for commands. Incomplete notes stay out of the draft and the command box.

On your first full launch with voice setup, choose **Practise voice and Stop** or **Skip for now**. Both leave the microphone off. Reopen **Voice setup** from the Proxa menu when idle. Compact launch keeps the logo only. If a shortcut is unavailable, Proxa shows the shortcut warning first.

In practice, choose **Enable voice** if prompted, then **Start mic check** and say “What time is it?” For the second check, choose **Start Stop check** and say “Proxa stop”. The toolbar X and Option Escape stop the check immediately. After practice, choose **Exit practice**, **Drive**, then **Start Drive** when you want to control apps.

Say “Proxa, teach me to navigate cuts in Premiere Pro” to learn where the controls are. In Self Drive, try [moving between cuts](docs/Drive.md#move-between-cuts-in-premiere-pro) with “Proxa, next cut”.

In Chrome, say “Proxa, show results”, then “Proxa, open result about coastal walks” if those words appear in one [visible title](docs/Drive.md#choose-a-visible-search-result). You can also choose a number.

Correct the end of a note in Self Drive with “Proxa, replace last word with Friday”. In Talk once, a spoken draft can offer [other wordings](docs/Drive.md#review-other-wordings) beside Undo.

The side bubble shows what Proxa is doing. Hold the pointer over it for a description. The Hurricane P narrows between two waves and a ring responds to live sound, a writing wave indicates transcription and a question mark means Proxa needs an answer. A tick appears only for verified outcomes. The privacy bars indicate a pause or Stop. A slashed P means the network is unavailable. Local controls still work. Reduce Motion keeps the shapes still.

Open Proxa in your personal Applications folder. The **Hurricane P logo** in the menu bar reopens the panel. Only one interactive copy can own the shortcuts. If an older version is running, copy any draft you want to keep, quit that version in its menu bar menu and reopen Proxa.

In **Guide** or **Learning mode**, start listening, hold the Mac cursor over a toolbar button and ask “Proxa, what’s this?” A recognised control gets a short explanation and a temporary highlight. [How pointing works](docs/Drive.md#ask-about-a-control).

In **Self Drive**, focus a Google or YouTube search in Chrome and say “Proxa, show results”. Check the domain, then say “Proxa, open result two”. [Choosing visible results](docs/Drive.md#choose-a-visible-search-result).

[MVP readiness and remaining work](docs/Readiness.md)

[Local AI plan, provider options and automated tests](docs/Intelligence.md)

## Learn the app in front of you

Ask **“How do I split a strip in Blender?”** or **“How do I make a beat in FL Studio?”**. Proxa chooses the lesson, explains the first step and shows its source. Say **Next**, **Back** or **Repeat**. A recognised front app can supply the product name.

Midway through a lesson, try **“Simpler”**, **“Why do I do that?”** or **“What is a playhead?”**. Say **“Resume lesson”** to return to the step. Proxa uses the current step or supporting passage as context. This is temporary memory. It does not retrain the model.

When a guide has a matching task heading and two to six short numbered instructions, Proxa can walk you through them in order. Try **“How do I align clips?”** in an app with an **Align clips** section. Say **“Next step”**, **“Previous step”**, **“Repeat”** or **“Show source”**. You can ask **“Why?”** and say **“Resume lesson”** afterwards. **Stop** clears the lesson. The guide cannot perform actions on your Mac.

You can also ask **“How do I line up my clips?”**. On a Mac with the on-device model available, Proxa can match that wording to **Align clips**. The model chooses among existing task headings. Proxa reads the documented steps and keeps their source locations. If the wording changes the object, app or direction, Proxa can decline the match. Exact matches still work without the model.

For unfamiliar apps, ask about the task in your own words. Proxa checks several local guides and help topics automatically. Say **“Show source”** to see which file and passage supported the answer. If Proxa detects conflicting instructions, it shows the excerpts so you can see why it held back. If there is no relevant material, the tutor can offer separately labelled general guidance.

**Settings > Check publisher guides automatically** is optional. With it on, ask **“What are keyframes in Blender 5.0?”** or **“How do I use reverb in Audacity?”**. Proxa matches the topic on your Mac and can request one selected article. Add **“offline only”** to skip the publisher request for that question. The site sees the topic, your IP address and the time. Your questions and screen stay on your Mac. [How Proxa chooses a source](docs/Drive.md#automatic-teaching)

Try **“How do I bevel selected edges in Blender?”** for a specific task. If you ask **“How do I use bevel in Blender?”** with automatic lookup enabled, Proxa can ask whether you mean the edge tool or the modifier. Say **“Proxa, option two”** or choose a topic on the card.

## Live captions

Choose **Live captions** from the menu bar or say **“Caption this video”**. Review the scope and choose **Start Mac audio captions**. The floating panel uses local English speech recognition on macOS 26 or later. It can hear all available Mac audio except Proxa, including other calls and notifications. Get agreement before captioning anyone. The microphone stays off. Use the X or Option Escape to end capture. Protected media and some audio routes may be unavailable.

In a consented meeting, choose **Float meeting captions**. Closing that view hides the text while the meeting continues. Use the main Stop control to end the meeting.

## Use an installed editor

Say **“Edit a video”** to see available choices, then **“Open CapCut”** or **“Open Premiere Pro”**. In Learning mode try **“Teach me to trim a clip in CapCut”** with that app in front. Lessons also cover Final Cut Pro, DaVinci Resolve and iMovie. Drive can open recognised installations and offers general pointer and window controls. Automatic timeline edits in external apps remain unverified. The older local clip tool, **Legacy clip studio**, is in the menu bar of development (DEBUG) builds only.

## Take a lesson one part at a time

Longer on-device tutor answers pause after each section. Say **More** or **Previous part**, or use the buttons beside the part number. Say **Repeat** to hear the current section again. Proxa uses the current section for follow-up questions and shows generated diagrams with the last section. Say **Stop** to clear the lesson.

## Learn from a document

Choose the paperclip in Learning mode, or say “Learn from a file”. Select a local PDF, TXT or Markdown file. Ask a question using a term from your document. Check the supporting quote, then say “Explain that” or “Show source”. [File lesson guide](docs/Drive.md#learn-from-one-file)

## Proxa Drive

Select **Self-drive** and **Start Drive** once. When the mic is listening, say **“Open Chrome”**, **“New tab”**, then **“Search for coastal walks”**. These commands run directly. Say **“Stop”**, use the curved X or press **Option Escape**. Spoken Stop requires the mic to be listening. Suspected incomplete commands are dropped. A brief gap remains during recognition and restart.

![Proxa Drive](docs/previews/Drive.png)

**Assisted drive** offers tasks and accepts goals such as “Help me edit a photo”. **Guide mode** walks through a task. **Learning mode** asks what you want to learn. Say “I wanna learn music”, then choose a beat or melody. Try “Next”, “Back”, “Repeat” or “Simpler”. Dismissing a lesson stops listening. Some later steps still need your input.

**Meeting** starts only after consent. Select microphone only or add a call app, enter context and review captions, suggested answers and the summary on your Mac. [Read the controls and limits](docs/Drive.md).

## Browser lessons

Google and YouTube lessons check for a visible result matching the requested search before moving on. Google News checks for two distinct headlines. The search boxes treat your words as search terms, even when they sound like another command. See [browser guide checks](docs/Drive.md#browser-guide-checks).

## Chrome and Canva

In Drive, **“Search Canva poster templates then open link”** sends the query to Google. Proxa checks for one visible result matching the official collection in Chrome before sending the Canva address. For two separate commands, wait until the results appear, keep the page focused and say **“Open the link”** within 30 seconds. If Proxa cannot verify the result, it stops there. After sending the official address, Proxa checks whether the matching Canva page is visible in Chrome. If the check fails, inspect the tab before trying again. **“Open Canva”** still goes straight to the official site. Typed requests and Talk once retain their review screens. [Search checks and limitations](docs/Drive.md#follow-a-canva-search).

Speech recognition is local. Search terms go to Google or YouTube. Avoid speaking private data. Enable **Require “Proxa” before commands** in Settings for shared rooms. Use the exact installed app name. Some system utilities, protected apps and ambiguous installations are unavailable.

## Appearance and voice

Open [Settings](docs/previews/Appearance.png) and choose **Liquid**, **Frosted** or **Contrast**. Adjust **Transparency** and **Idle fade** or choose **Reset**. Increased contrast and reduced transparency keep the logo fully visible. Reduce Motion disables the flowing waveform.

Say **“Proxa stop”** while the microphone is listening. The phrase is reserved even at the end of a command, so “New tab, Proxa stop” can cancel the tab request before it runs. You can still search for “bus stop”. Use **Option Escape** or the curved X during work and approvals. Stop cancels pending steps. It cannot recall a request already sent to macOS. If room noise prevents a clean pause, check the recovered text and choose **Run** only when it is correct.

## Switch apps in order

With Preview and Finder already running, start in a different app and type or say **“Switch to Preview then Finder”**. The [review card](docs/previews/AppRoute.png) shows the order and marks the current step. Choose **Switch** to bring just that app forward. Only after Proxa verifies the frontmost app will it offer the next switch. **Cancel remaining** leaves completed switches in place. **Option Escape** stops pending work. Spoken Stop is available during voice capture only.

Use two to four supported app names. The first destination must differ from the current app. You can return to the original app. The sequence expires after two minutes, including pauses and verification. If the next app closes, restarts or loses focus, start again. “Switch to” always asks before switching, even for a single app. Use “Open” to launch a closed app.

## Switch between running apps

Type or say **“Show running apps”**, or choose **Running apps** from the Proxa menu. Proxa lists supported Mac apps already running in the background. Select a row, press a number from 1 to 9, or start Talk again and say **“Choose Finder”** or **“Choose two”**. Voice accepts numbers up to twelve. Only displayed choices work.

For single-switch scanning, use **“Scan running apps”**. The [highlight](docs/previews/RunningApps.png) moves through the list and Exit. Press Space to review the highlighted app. Choose **Switch** separately to bring it forward. You can pause or stop before Proxa sends the request. Once macOS receives a switch request, Stop cannot reverse it.

The list keeps its numbering even when other apps open or quit. A changed destination, a different front app or an expired review cancels the switch. This chooser never launches a closed app. The separate **Open** command can launch one. Neither workflow needs Accessibility permission.

## Find text in a TextEdit document

With TextEdit control enabled, put the caret in a document and type or say **“Find the meeting in the text editor”**. Proxa reads the focused document locally for this search. It shows up to 20 matches in document order. Use **Previous** and **Next** to check the line number and highlighted phrase in the [review card](docs/previews/SearchReview.png).

Choose **Select** to change the TextEdit selection. The text and clipboard stay unchanged. Choose **Cancel** to leave the selection alone. You have 23 seconds from the start of the command, including speech. Switching documents, moving the caret or editing the text can invalidate the search. If verification fails, check the selection before trying again.

Search ignores case and treats punctuation and spaces literally. It supports phrases up to 160 UTF-16 units in documents up to 50,000 units. Some symbols use more than one unit. Proxa does not search other apps or insert a replacement.

## Insert a reviewed draft into TextEdit

1. Prepare your draft in Proxa. You can use a draft plan or text you reviewed from an image.
2. With TextEdit control enabled, place the caret in a TextEdit document. Leave no text selected.
3. Choose **Draft > Insert in TextEdit** or say or type **“Insert draft”**. Check the entire [review card](docs/previews/DraftTransfer.png). Choose **Insert** or **Cancel**. You have 23 seconds from the start of the command, including speech time. If it expires, refocus the document and repeat the command.
4. Proxa checks the resulting text. **Undo** requires another approval and the exact original insertion. The draft stays in Proxa and the clipboard stays unchanged. If verification fails, inspect TextEdit before trying again.

Only plain text and line breaks are supported. Hidden formatting characters, including those in some joined emoji, can prevent insertion. A draft plan never inserts text automatically. The handoff always needs a separate request.

## Review a draft plan

Type **Plan draft Hi Mia then new line then draft The samples are ready**. For speech, try **“Create a plan draft good morning then new line then draft welcome back”**. If you use the shorter “Plan” opening, pause briefly before “draft”. Speech recognition can mishear that opening or add punctuation. Check the [review card](docs/previews/PlanReview.png) before running.

Use two to six steps separated by **then**. Start and finish with **draft** followed by text. Use **new line** between phrases. Choose the pencil to change a phrase, then **Apply edit**. You can skip or restore steps. Check the exact text below the steps and choose **Run plan**.

While it runs, **Pause** holds the plan, **Review steps** takes you back for fresh approval and **Stop** discards unfinished work. You have three minutes including edits and pauses. Proxa adds the whole plan to your temporary draft at the end. **Undo** removes the addition in one go. Plans cannot control other apps or send anything.

## Read text from an image

Open **Draft** and choose **Read image**, or type or say **“read an image”**. Choose a downloaded PNG or JPEG. Proxa reads it on this Mac without capturing your screen. The [line selector](docs/previews/ImageSelection.png) outlines selected text on the original image. It adds matching numbers where they fit. Use the numbered rows to include or exclude individual lines. **None** clears the selection and **All** restores it. If the text is too long, select fewer lines.

Choose **Review text** and check names, numbers and reading order in the [final preview](docs/previews/ImageReview.png). Choose **Back to lines** to revise the selection, **Discard** on the selection screen to cancel, or **Add to draft** to keep the preview. Both screens share one three minute limit. The image itself is never added to the draft.

The text goes into your temporary draft as one edit. Undo removes the whole addition. Words in the image never run as commands. Stop cancels reading or review. Complex layouts, small print and some languages may give poor results. Try a clearer crop if necessary.

## Floating controls

Select the Hurricane P to expand the toolbar. Choose Drive, Guide, Meeting, Listen, Stop or Settings. Drag the logo to dock on either side. Use **Settings > Commands and draft** to type or choose **Talk once**.

The listening capsule uses live microphone levels. Thinking means Proxa is finishing recognition or checking an insertion. A progress card appears for queued actions and read-aloud playback. Pause holds a queued command or pauses playback. It cannot recall a request already sent to another app. Resume starts a fresh countdown for queued work. A long pause can expire the original document target.

Review clipboard replacement and TextEdit insertion or undo in the confirmation card. Use Stop to cancel. A verified single-line insertion can show a short blue location cue when TextEdit supplies its position. This never moves the system pointer. Undo on a draft addition removes the last phrase. Undo on a verified insertion requires fresh approval and a matching TextEdit document.

[View the six states and activity panel](docs/previews/States.png)

## Single-switch navigation

Choose **Scan panels** from the menu bar, use the switch icon beside **#**, or type or say **“scan panels”**. The [switch menu](docs/previews/SwitchScan.png) highlights Draft, Words, Activity, Commands and Settings in turn. Press **Space** or use a switch mapped to Space to open the highlighted panel. Holding the switch makes one selection.

The highlight also visits **Speed**, **Pause** and **Exit**. Speed cycles through 1, 2, 3 and 5 seconds per item. It starts at 2 seconds and lasts until quit. While paused, press Space to resume from Draft. Escape stops scanning. Leaving the menu or switching apps ends the scan, as does the five minute limit.

Panel scanning only works in the focused switch menu. A separate window scan can open a TextEdit review. Neither scanner can approve a request. Starting Talk while scanning moves to the regular numbered menu when voice is available. Practice mode keeps both menus off.

## Numbered navigation

Choose the **#** button in the command panel or say **“show numbers”**. The [numbered menu](docs/previews/Numbers.png) opens for one minute. Click a row, press a digit from 1 to 5, or start Talk and say **“choose two”** to open Words. The other choices are Draft (1), Activity (3), Commands (4) and Settings (5). Escape or Stop closes the menu.

This menu only opens Proxa panels. A number cannot approve a request. A recording started inside the menu ends when you leave it. Practice mode disables the menu.

### Scan TextEdit with a switch

With the caret in a TextEdit document, choose **Scan window controls** from the Proxa menu bar or type or say **“scan window controls”**. Proxa needs Accessibility access. The [window scanner](docs/previews/WindowScan.png) highlights only the available Zoom and Minimise controls, then Exit. The pace follows the Speed setting in Scan panels.

Press **Space** to review the highlighted control. Holding Space cannot approve it. Use the separate confirmation card to approve or cancel. Press Escape to stop. Loss of focus ends scanning. Starting Talk with voice enabled ends the scan and lets you choose by name or number. You have up to 15 seconds for the entire sequence, including approval and the final countdown. Switches that can only send Space cannot complete the confirmation on their own.

### TextEdit window controls

With a document focused in TextEdit, say or type **“show window controls”**. Proxa needs Accessibility access for this command. The [TextEdit panel](docs/previews/WindowControls.png) lists available controls. **1** means Zoom and **2** means Minimise. If one is missing, the other keeps its number.

Click a blue badge or a row, press the corresponding digit while the panel has focus, or start Talk again and say **“choose the zoom button”**, **“choose minimise”** or **“choose number two”**. Review the action and confirm or cancel. The direct commands **“press zoom”** and **“press minimise”** also require confirmation. Stop cancels pending work. Moving the window, changing the selection or switching apps can invalidate the controls. You have at most 15 seconds including the short countdown. Repeat the command if it expires.

## Personal spellings and corrections

Open the speech bubble and choose **Words**. Enter the words you usually hear in **Heard** and the preferred spelling in **Write**. Review the pair before using it. You can also type or speak these commands.

| Command | Result |
| --- | --- |
| Teach new nick as Nunik | Review a temporary spelling for spoken drafts |
| Save spelling new nick as Nunik | Review a spelling to keep on this Mac |
| Show vocabulary | View and edit your spellings |
| Forget new nick | Review removal of one spelling |
| Change Tuesday to Thursday | Preview a one-off correction in the latest draft phrase |
| Show activity | See recent actions and undo the latest eligible draft edit |

When a spoken draft matches a spelling, compare the [original and proposed text](docs/previews/SpellingReview.png). Choose **Use original** or **Add to draft**. Stop cancels the entire pending addition. Names are never substituted in typed drafts, recovered text, command targets or TextEdit. **Undo draft** reverses the latest change, including a one-off correction. **Redo draft** restores it.

Temporary spellings and drafts disappear on quit. **Settings > History** retains up to 2,000 action labels and dates for seven days on this Mac. Delete individual rows, clear history or turn it off to erase all entries. No queries, transcript content or undo handles are saved in history. **Save on this Mac** stores only the confirmed pairs, in Proxa's encrypted memory file on this Mac. Avoid secrets. To remove them, use **Words > Clear all** and confirm. [View the vocabulary panel](docs/previews/Vocabulary.png).

## Speaking pace

In **Settings > Talk pauses**, Standard waits for 1.4 seconds of quiet and Longer waits for 3.5 seconds. Manual waits for Finish. The microphone still closes at the safety limit of 35 seconds. If the recogniser finishes early in Manual mode, choose Finish within eight seconds or review the text. The setting lasts until quit. Holding Option Space and the guided checks keep their own timing.

## Check voice

1. Start with **Settings > Check a sample**. Proxa recognises a generated “What time is it?” without opening the microphone or dispatching an action. On this Mac the installed Australian English model handles speech. When unavailable, the classic on-device path needs a separate Speech Recognition permission.
2. Choose **Enable voice** if prompted. Microphone access is required for live capture. **Mic settings** opens the corresponding privacy pane if access was denied.
3. Open **Settings > Check microphone and spoken Stop**. Choose **Start mic check**, wait for **Mic on** and say **“What time is it?”**. Pause. Once the phrase matches, choose **Start Stop check** and say **“Proxa stop”**. If the Stop check misses, try saying just **“Stop”**. If speech is incomplete, choose **Finish** after speaking. No command runs, and the check saves neither audio nor transcripts. Each recording has its own 15 second limit. Pressing Stop or Escape cancels the check without counting as spoken success. [See the panel](docs/previews/GuidedCheck.png).
4. To check the hardware without speaking, use **Test mic with spoken time sample** and then **Test mic with spoken Stop sample** in the guided check. Each button starts one brief microphone session and plays a local phrase through the current output. If the longer Stop phrase is unclear, the next sample plays just “Stop”. A cautious cancellation can close the microphone without passing the check. Use speakers in a quiet room. Headphones or muted speakers may prevent recognition. No system volume or routing settings change.
5. Turn off Practice mode to run commands. Choose **Talk**, speak and pause. You can also hold **Option Space** and release to run. A pedal should send matching key down and key up. Use the visible buttons when the shortcut is busy.
6. If the meter stays flat, check System Settings > Sound > Input. Outside practice, check any recovered text before pressing **Run**. Stop discards an incomplete command. Typing is available without microphone access.

## Stop

**Option Escape** stops pending work globally when the shortcut is available. **Escape** works inside Proxa. The panel and menu both offer **Stop**. During recognition say **“stop”**, **“wait”** or **“cancel”**. Use **Stop** or **Option Escape** if the microphone is closed or speech is unreliable. The longer “Proxa stop” phrase missed in a live speaker check on this Mac. To cancel after other words, say **“Proxa stop”** anywhere in the utterance. “Proxy stop” and “Proxes stop” are also reserved in speech because of the Australian voice samples. A typed draft preserves it.

The microphone turns off after capture. Spoken Stop cannot interrupt playback or work after the microphone closes. Use the button or shortcut. Completed actions cannot be recalled. Stop hides your draft, discards recovered speech awaiting review and clears TextEdit undo. It preserves unsent typed text. Clear captions also clears the command field.

## Try a draft

Say **“Draft Hello Nunik”**, **“new line”** then **“Draft my next idea”**. Use **undo draft**, **redo draft**, **read draft** or **show draft**. In Drive, say **“Proxa, clear the draft”** to empty it in one step: a card says how many words will be removed, you say **“Proxa, confirm clear”** or press Clear, and Undo brings it all back. Choose Copy and confirm to replace the local clipboard; the copied text is marked concealed so clipboard history apps that honour that convention skip it. Quit discards the draft and its history. The limit is 500 phrases or 10,000 UTF-16 units.

## TextEdit

Choose **Settings > Allow TextEdit control** and grant Accessibility if wanted. Use a blank scratch document, place a caret and try **“type Hello”**, then **“undo”**. The text area must stay focused. If the target becomes stale, check the document before pressing Run. Plain undo only reverses the last verified Proxa insertion.

[Build evidence and limitations](docs/Build.md) · [Architecture](docs/Engineering.md) · [Live acceptance tasks](evals/First-ten.md) · [Panel preview](docs/previews/Ready.png)

Release documents (drafts): [Support matrix](docs/Support.md) · [Privacy](docs/Privacy.md) · [Accessibility statement](docs/AccessibilityStatement.md) · [Terms outline](docs/Terms.md) · [First run](docs/Onboarding.md) · [Help](docs/Help.md) · [Security reports](SECURITY.md) · [Changelog](CHANGELOG.md) · [Outside testers](docs/Testers.md) · [Soak test](docs/Soak.md) · [Briefs](docs/Briefs.md)
