# Proxa Drive

## Move and restore a window

Start Self-drive with a standard window in front and Accessibility permission enabled. Say “Proxa, move this window left”. Wait for the result, then try “Proxa, undo window change”. Proxa checks the window position after moving it. Undo applies to the latest verified geometry change and requires the same app, window, layout and resulting frame. Manually moving the window invalidates the restore. Stop clears it.

Other examples include “Proxa, move window centre”, “Proxa, move window to display 2”, “Proxa, resize window to half” and “Proxa, zoom window”. The display number follows the Mac screen order, starting at 1. These commands require the wake name. “Move left” still moves the pointer. Window controls can decline when an app hides its structure, focus changes, a sheet appears, the inventory is incomplete or a window has a fixed size. If Proxa asks you to check the result, inspect the window before repeating. It does not resend an uncertain action.

## Find a local file

Say “Proxa, find file seaside” to look for indexed filenames in Desktop, Documents, Downloads and Pictures. The search supports up to 12 eligible local text files, PDFs and images. Online-only files, hidden files, links, executable files and ambiguous paths are excluded. A missing match does not establish that no file exists.

Within 45 seconds, say “Proxa, open found file seaside.txt” using a unique full name, or “Proxa, reveal found file” for a single match. Review the full path and select Continue. The card expires with the current action and closes on Stop. Speech cannot approve it. A verified result requires the document or Finder selection to match the file. A launch request alone is insufficient.

## Describe this window

With Drive listening, say “Proxa, describe this window”. Keep the same window in front. Proxa summarises the control types and whether a text field has focus. The card lists a few control and menu labels. “Partial view” means there may be more controls. Nothing is clicked.

This needs Accessibility access. Field contents and document rows stay out of the summary. Some apps, including private windows and browsers that cannot confirm ordinary browsing, may not provide a description. The card clears on observed changes. Ask again after switching windows.

## Ask where to do something

With Drive listening and the relevant window in front, ask “Where do I make the sound louder?” or “Show me where to crop”. If wake words are on, say “Proxa” first. Keep the window still while Proxa checks it. The cue points to a possible control and describes its position. It cannot be used as approval to click. Say the name of a button for an exact lookup.

This needs Accessibility access and Apple Intelligence ready on the Mac. The local model receives your short goal and up to 20 eligible control labels. It receives no screenshots, text field values, addresses or window titles. Labels can still contain personal information. Protected apps, private Chrome windows, unlabelled custom controls, complex layouts and changing windows may return no match.

While Proxa is still checking a control, starting a new request cancels the unfinished lookup. A short burst of noise can also interrupt it. If the cue disappears, keep the same control focused and ask again.

## When a target changes

Keep the same window and control focused while you ask. If you switch tabs, select different text or move to another app, ask again in the new context. For a page in Chrome, focus the page first. With the address bar focused Proxa may have no way to tell which page you mean. A named click or a request about an on-screen control can then be declined. In a protected app, named clicks can be unavailable even when a dedicated command such as Notes search works.

Drive prepares Accessibility by checking the front app’s role. When speech starts it can compare the focused window, control and Chrome web area. For standard native text inputs it can compare selection offsets. It does not need the selected text for this check. Equal offsets cannot detect rewritten text of the same length.

## Try a search or find a control

In Self-drive, say “Search for dogs with Chrome” from another app, or “Search for dogs” with Chrome in front. “Open a new tab and search for dogs” sends one Google search request to Chrome. If you enabled the wake word, start with “Proxa”. An implicit search requires the same Chrome process, window and display layout after lookup. “Find” remains local. Use “Search Notes for shopping” to choose Notes.

Ask “Where do I write a prompt?” or “Move the pointer to the Colour Balance button”. Proxa checks visible Accessibility labels and the centre of the target. It can miss custom controls, unlabelled inputs, nested frames or a busy screen. Names must match. For a verified native button, “Click the Colour Balance button” can prepare a click for review. Web labels alone cannot trigger a press. The Proxa pointer is a separate overlay. A direct Chrome search does not drag your Mac cursor through the toolbar.

In Settings, use Show Proxa pointer under Pointer and captions. Under Teaching, choose Teacher voice and Teacher pace. Automatic prefers the highest quality Australian voice made available to the app. The voice list can differ from macOS system voices.

## Screen reading and permissions

Open Settings and scroll to Permissions. Allow Accessibility for control names and the microphone for speech. Visual toolbar reading is optional and off by default. To enable it, turn on “Read creative app controls visually” and request Screen Recording. After changing macOS settings, return to Proxa and choose “Check permissions again”. Reopen Proxa if macOS asks.

Guide and Learn can use one verified toolbar in a supported creative app. If the toolbar spans displays, a field is private or the window changes, Proxa can skip the image and use available control names. A visual label alone never authorises a click.

## When Proxa asks you to repeat a pointer command

Keep the same control in place while speaking. If focus, the target or a native text selection changes, Proxa can stop a spoken click, drag or scroll before it starts. A busy app or a web text field may prevent verification. Check the target and try again. The check uses selection positions without reading the words. A hidden pointer or one at the screen edge can use the window centre for scrolling.

## When a window covers your drag

Keep the path clear between the two points. A narrow floating window can block the drag even if both ends are visible. If a window appears during a drag, Proxa can release the item early. Check where it landed before trying again. Proxa’s click-through pointer and teaching rings can stay visible.

## Moving between screens

In continuous Drive, keep the window still while asking “What is this?”, “Where is Search?” or giving a pointer command. Proxa uses your mouse for “What is this?” and the blue pointer for “Click here”. If a window moves or the screen layout changes, point again and repeat the command. With the pointer hidden, scrolling uses the centre of the active window.

Proxa checks window bounds and display settings without reading pixels. A moved window can keep its ID. A changed tab can keep both its ID and its bounds. These checks cannot distinguish every change inside a window. Use Stop if the target changes.

## Search in the app you are using

In Self Drive, say “Proxa, find shopping list” or “Proxa, search for coastal walks”. Proxa checks which app and window were active when you started speaking. To name a different destination, say “Proxa, open Notes and search for coastal walks” or “Proxa, find rent in Notes”.

If you ask Proxa to open an app and search, keep its window still while the toolbar loads. Proxa waits briefly for a stable window and checks Search twice. It presses a reveal button at most once. If focus moves elsewhere, repeat the full request once the app is ready.

This uses Accessibility and a single visible native toolbar search field in Notes, Finder, Preview, Calendar, Contacts, Reminders or Photos. Individual app versions and layouts can hide the field. Proxa can reveal a labelled Search button. It does not overwrite existing searches, write to a document, press Return or choose a result. If you see “Search entered”, check whether the app has filtered the list or needs Return. Your app can retain searches or sync data according to its own settings.

Proxa can report a count when the app exposes a dedicated English result label that changes after your search and agrees across two checks. It does not count rows or open results. If a label is missing, ambiguous or unchanged, check the app.

In Apple Notes, Proxa can open the toolbar Search control when no text field is focused. If Notes displays search suggestions after Proxa focuses Search, Proxa checks that the panel belongs to the same Notes window and leaves the field clear. If the suggestions panel is slow to respond, Proxa checks it once more before typing. A different panel stops the search. If Notes takes too long to respond after entry, Proxa can check the same field twice more. It never sends the query a second time. If focus changes, check the field before repeating your request. “Search entered. Check the results” means Proxa verified the query but could not verify a result count. If another window is in front, close it or return to the original Notes window before trying again.

If an explicit empty result persists, Proxa offers another app. Wait for the offer, then say “Proxa, try Finder” or “Proxa, look in Notes instead”. Saying only an app name does not reuse your search. The original 20 seconds includes the time to open the next app and enter the query.

Proxa drops the offer on Stop, another command, expiry, a changed app or window, or a reported change to the search field or focus. It checks the original field, focus, query and empty status again before switching. If the app cannot report the required changes, say the full request, such as “Search Finder for shopping”. A slow or unreadable response does not establish an empty result. Proxa never sends a failed local search to Google.

Use “Proxa, search Google for coastal walks” to explicitly choose the web. When Chrome is already in front the established Canva search shortcut is still available. Other unsupported contexts need a named destination.

## Ask about visible controls

Try “Proxa, what can I do here?”, “Proxa, where is Search?” or “Proxa, point to Import”. Proxa can describe up to three recognised controls and briefly highlight one after a fresh location check. It never presses a control on the strength of that explanation. The search check in Notes uses toolbar metadata only. Other private apps can withhold screen details. Existing optional toolbar vision remains limited to supported teaching contexts.

For another toolbar name, say “Proxa, where is Colour Balance?”, “Proxa, point to Align Objects” or “Proxa, circle Smart Conform”. Use the name the app gives its button. These examples depend on the app and its current layout. Proxa looks for an exact match of up to five words in the native macOS toolbar. It needs a single visible, enabled button with a matching title or description. If it cannot verify one, it leaves the screen unmarked.

This extra lookup works in selected editors such as Xcode, iMovie and Final Cut Pro, and in Finder, Preview, TextEdit, Pages, Numbers and Keynote. It skips browsers, Notes, document text, text fields and custom canvas drawings. It does not take a screenshot, pass the new name to a model, read it aloud or give Proxa permission to click. “Circle it” and “point to it” still refer to the current lesson.

Proxa rechecks controls before showing the cue and periodically while it is visible. When an accessible button moves, disappears or is replaced, Proxa ends the cue and its narration on the next failed check. Previously enabled optical guidance does not continuously recapture pixels. An image changing inside the same accessible control can go undetected.

## Act on a highlight

In Self Drive, ask “Proxa, where is Search?” in Notes. If you see the click prompt, wait for Proxa to finish speaking. While the highlight is visible, say “Proxa, click that” or “Proxa, click it”. Proxa can reveal Search or focus its field. It leaves the current query alone. To search directly, say “Proxa, find shopping list”.

You can also ask for a single named native button. Some navigation controls work immediately. Other buttons still need approval. Proxa checks the original app, window, focused element, button and position again before acting. A changed label can invalidate approval even if the app reused the button.

The highlight lasts up to 16 seconds and works once. Stop, an unrelated command or a failed check clears it. “Click it” and “click there” also need a visible highlight and the Proxa wake word. If Proxa hears only “click” during that turn, it will wait for a fresh command. Say “Proxa, click here” to use the blue pointer.

An overview, a label read from pixels, a web page or a button whose centre hits a separate icon cannot authorise this follow-up. You may still see a short teaching highlight without a click prompt.

## When the screen changes during a command

Drive checks that the original app and window are still in front for clicks, scrolling and drags. Named navigation buttons must still be the same accessible control when the lookup finishes. If a different window covers the point, repeat the command after bringing the intended window back. Switching desktop spaces only needs an active app. A “Press sent” or “Scroll sent” message records dispatch. It cannot establish that the app completed the intended task.

## How Drive checks a change

Say “Proxa, scroll down”, “Proxa, scroll up”, “Proxa, click Show Sidebar” or “Proxa, click Hide Sidebar”. Use the exact button name. Drive resumes listening as soon as it sends the command.

| Feedback | What Proxa checked |
| --- | --- |
| Scroll sent or Press sent | The request was dispatched. The result is unconfirmed. |
| Scrolled down or Scrolled up | The same vertical scrollbar moved in the requested direction across two readings. |
| Sidebar shown or Sidebar hidden | The same native button changed to the opposite command and kept that name across two readings. |

Proxa checks the nearest scroll area under the target. It cannot confirm movement when a custom view hides the scrollbar from Accessibility. It cannot tell whether inertia or another person caused a change. A sidebar button that is replaced, moves or changes focus can prevent verification. These checks do not establish the contents of a page or sidebar.

The check stops within a second. A new utterance, Stop, changing apps or switching spaces cancels it. Proxa does not repeat the command when it cannot verify the result. The check reads no document text and takes no screenshots.

## Open an app and continue in Chrome

In Self Drive, say both steps together. Start with “Proxa” even when the wake word is optional.

* “Proxa, open Notes then search Google for coastal walks”
* “Proxa, open Calculator then browse news”
* “Proxa, open Music then search YouTube for jazz”
* “Proxa, open TextEdit then open a new tab”
* “Proxa, open Preview then open Canva poster templates”

For the Preview command, say both instances of “open” and the full word “poster”. If the first reading drops a word, Proxa can check the same audio locally when the alternatives support the complete request. The second recogniser must hear the entire command, including “Proxa”. This check uses a short in-memory buffer. It does not record a file or send audio to a server. If Proxa asks you to split the request, say “Proxa, open Preview”, wait for listening to resume, then say “Proxa, open Canva poster templates”. Switching away and back while speaking invalidates the request.

The first app can be Calculator, Calendar, Contacts, Finder, Maps, Music, Notes, Photos, Preview, Reminders, Safari or TextEdit. Both applications must pass local signing checks. Opening an app may show its previous windows. Proxa does not read the contents of that app for the second step.

Say “search Google for” or “search the web for” to send a query to Google. “Search for” without a provider stays in the named app when supported. You can also name YouTube, Google News or a supported Canva collection. Chrome receives the second request and normally comes to the front. The browser and search provider can keep a history. Do not include private information.

Drive starts listening again before the first launch. New speech or a loud sound, Stop, a Space change, an unexpected foreground app or a microphone failure cancels outstanding steps. Both steps share a 12 second limit. Already dispatched requests cannot be recalled. Check Chrome before repeating. Proxa does not retry or verify the resulting page.

## Download a Canva design

In Self Drive, keep the Canva editor in the foreground in Chrome with Accessibility enabled. Leave text editing first. Choose a disposable design for the first trial. Both commands request **all pages** immediately.

* “Proxa, download Canva as PNG”
* “Proxa, download Canva as PDF Standard”

Proxa checks for a Share popup on the toolbar, a separate Download popup in Share and a Download settings panel. You can also start with the settings panel open. Proxa can open File type and choose the requested format. The change may persist in Canva. Select pages must already show All pages. For a PDF, Include notes must be visibly off. Other settings remain as configured. Proxa stops if it detects purchase prompts, ambiguous controls or missing evidence. Some English labels and panel structures may differ in live Canva.

Say “Stop” or press Option Escape to cancel remaining steps. A press already sent cannot be recalled. “Download requested” means Chrome accepted the final button press. Check Chrome for completion, a save prompt or an error before repeating. Proxa does not choose a destination, inspect your downloads or dismiss a browser prompt.

## Choose a Canva template

1. In Self Drive say “Proxa, open Canva Instagram post templates”. You can also ask for Canva templates, poster templates or presentation templates.
2. Keep the gallery in front in Chrome. When it finishes loading, say “Proxa, show templates”. With Accessibility access, Proxa lists up to three fully visible, labelled template links, ordered from the top left. The numbers refer to this list.
3. Say “Proxa, open template two” or choose a row while listening. To match a title, say “Proxa, open template about art exhibition”. Use two to eight consecutive title words unique to one row. If a word sounds like a command such as “post”, use the number.
4. Say “Hide templates” with your usual wake setting to clear the list or “Proxa stop” to end Drive. Choices expire after 30 seconds. If the page or visible choices change, request a new list.

With the wake requirement off, “Show Canva templates” has a second local check for two recurring recognition misses. Only an independent final “Show Canva templates” can recover the read-only request. If the wake requirement is on, start with “Proxa” as usual. The check never supplies a wake word.

On Macs using local Drive dictation, the current utterance stays in memory for up to 16 seconds of input, 6 MiB or 1,024 chunks, including leading silence. Crossing a limit discards the entire replay buffer. Only a complete matching miss can trigger a second on-device reading. No recording is written to disk or sent to a service. The check does not apply to meeting capture or general dictation.

Only the four exact public collections are recognised. Regional URLs, filtered pages, private windows, unlabelled cards and links with tracking parameters may yield no choices. Proxa validates the initial public Canva template address and hands it to Chrome. Canva controls subsequent redirects. This handoff does not create, edit, publish or export a design.

## Work in a Canva design

Use Self Drive in Google Chrome with Accessibility access. Say “Proxa” for each of these requests, even with the optional wake word turned off.

1. On a public template preview, say “Proxa, customise this template”. Canva may create an editable copy in your account. If Canva opens a sign-in or payment screen, Proxa leaves it alone.
2. Wait for the editor to load. Say “Proxa, show Canva text” to request the Text control.
3. In the open Text panel, say “Proxa, add a heading” or “Proxa, add a text box”. This can change a design that Canva automatically saves. Check the result before repeating. These controls insert a placeholder only.

Proxa requests a single Accessibility press. It cannot verify that Canva applied the change. It does not send keystrokes, paste text, publish or export. A later Stop cannot undo a press already sent. If a control is hidden, duplicated or missing from the Accessibility tree, use the grid or reposition the page. The supported editor paths end in /design/id/edit or /design/id/token/edit without query parameters. The preview must have a public template detail address. The exact English labels and panel roles available to Chrome may vary.

When speech begins in Self Drive with Chrome in front, Proxa checks the active window title for private browsing and checks the page address locally. Only eligible Canva documents get a temporary binding to the current utterance. Changing the active app, switching documents, retrying incomplete speech or saying Stop invalidates the pending request. The binding is not saved to history. No document body or text field values are needed.

## Dictate into a new Canva box

Keep one design page visible, open the Text panel and wait for Self Drive to listen. Speak the entire request together.

* “Proxa, add a heading saying Coastal Walks”
* “Proxa, add a text box saying Open on Sunday”

The words after “saying” are inserted as recognised, including punctuation and capitalisation. Single lines up to 240 UTF-16 units are supported. The reserved emergency phrase “Proxa stop” cancels the request. Saying Stop cannot reverse changes already sent to Canva.

This command can add an element to an autosaved design. Proxa checks the active Chrome document, identifies the page and records existing element identities locally. It only writes to a newly focused editable box on that page with an empty value or a fully selected known placeholder. There is no clipboard access or synthetic typing. On an unsupported page the command can stop before adding anything or leave a placeholder. If you see a message asking you to check Canva, inspect the page before repeating.

“Text verified in Canva” means the same field contained the exact requested text when checked. It does not confirm layout, cloud saving or export. The live Chrome and Canva combination still needs testing. Existing elements and multi-page selections are outside this command.

## Replace Canva text and undo

In Chrome, keep one page visible. Put the text cursor in an existing short line of design text, or select the entire line. A partial selection is refused. For a box containing “Coastal Walks”, say “Proxa, change Canva text from Coastal Walks to Ocean Views”.

* Say the entire original wording. Letter case can differ. Punctuation and spacing must match. The word “to” separates the two phrases and cannot occur as a separate word inside either phrase. Each side is limited to 240 UTF-16 units.
* The replacement uses the recognised case, punctuation and spacing. Check the result on screen. Canva can save changes automatically.
* After verification, keep the same field focused. As the next command within 30 seconds, say “Proxa, undo Canva edit” or “Proxa, undo Canva”. Proxa restores the original characters only if that same field still contains the exact verified replacement. This does not undo element creation, restore styling or invoke a global keyboard shortcut.

Proxa checks the focused field and selection metadata locally at speech onset. For a revision it reads the eligible field, compares the original, selects the whole value if needed and attempts one write. If a safeguard fails after selection, text may still be selected. Review the design before pressing keys or repeating a request.

The original and replacement stay in memory for one undo opportunity. Stop, an unrelated command, a failed capture, an app or desktop switch, or expiry removes that opportunity. Undo consumes it even if verification fails. A later Stop cannot recall a write already sent. These commands still need live testing on a disposable design.

## Interrupt a command

During continuous Drive, the X stays in place between commands. A filled microphone means capture is active. An outlined microphone means capture is off. You can still select the X to cancel a pending restart.

Say “Proxa stop” to interrupt a longer request. Option Escape is the keyboard fallback. A stop cannot undo an action already sent to another app.

When the Mac supplies speech timing, Drive and general commands can recognise “Stop”, “Stop please”, “Stop now” or “Please stop” after a pause of at least 350 ms at the end of a request. Pause before the whole phrase. Say phrases such as “bus stop” together. A long pause before the last word can cancel the request. The pause rule does not apply to meeting audio or video captions.

## Control a video preview

Open a project in CapCut, Premiere Pro, Final Cut Pro or iMovie. Use Self Drive with Accessibility access. Keep one player visible, focus the editor and move out of text fields.

* Say “Proxa, next frame” or “Proxa, previous frame” to step through the preview.
* Say “Proxa, toggle playback” for a combined Play/Pause or Play-Stop Toggle button.
* Say “Proxa, play preview” or “Proxa, pause preview” for a button labelled only Play or Pause.

Always say Proxa for these commands. They require visible English controls exposed through macOS Accessibility. Some versions and layouts may not expose them. If two monitors are visible in Premiere, close the extra panel. Check playback before repeating a command. Proxa never retries a press automatically.

Stop or Option Escape cancels pending Proxa work and ends Drive. It cannot reverse a press already sent. To pause a playing video, use the appropriate playback command before ending Drive.

## Move between cuts in Premiere Pro

Say “Proxa, teach me to navigate cuts in Premiere Pro” for a three-step lesson. Use “next”, “back” or “repeat” to move through it. Proxa can circle a matching label when it can identify one location on screen. The lesson never presses a button.

For hands-free navigation, open a sequence and target the tracks you want to review. Keep the Program Monitor visible and close the Source Monitor. If the edit buttons are missing, use the + button in the Program Monitor to open Button Editor. Add Go To Next Edit Point and Go To Previous Edit Point, then choose OK and close the editor. [Adobe’s monitor guide](https://helpx.adobe.com/premiere/desktop/get-started/source-and-program-monitor-adjustments/set-in-and-out-points-in-the-source-monitor.html) explains which tracks these controls use.

Switch to Self Drive. Keep the editor in front, with no text field selected.

* Say “Proxa, next cut” or “Proxa, previous cut” to move the playhead to a neighbouring edit.
* Say “Proxa, go to mark in” or “Proxa, go to mark out” to revisit an existing mark. “Proxa, go to In point” and “Proxa, go to Out point” also work. These commands never set or clear marks. Leave out “the” for more reliable recognition. If Proxa hears “employment” or “end point” in this request with the same Premiere window still active, it can show both shorter phrases. It does not guess which mark you meant.

These commands do not create marks, split clips or trim footage. They require an English Program Monitor and a visible, enabled button with the exact control name exposed to macOS Accessibility. Proxa will not guess a keyboard shortcut. Check where the playhead landed before repeating a request.

## Choose a visible search result

1. Start Self Drive with Accessibility access. Focus a regular Google Chrome window on Google Search or YouTube results. Leave the results visible.
2. Say “Proxa, show results”. Proxa reads visible linked headings through macOS Accessibility and lists up to three eligible titles and domains. Numbers refer to the card, which can skip links on the page.
3. Check the domain. Say “Proxa, open result two” or select the row while listening. With VoiceOver, start spoken choices with “Proxa” even if the wake word is optional. The accessible button name includes the number and domain so a page title cannot speak a command.
4. To choose by title, say “Proxa, open result about coastal walks”. Use two to eight consecutive words from one title. Always start this choice with “Proxa”. If several titles match, use a number. Use numbers for titles containing commands or web addresses.
5. Say “Dismiss results” with your usual wake setting to close the list. Stop or Option Escape ends Drive.

Keep focus on the page when you start speaking. For results and Canva galleries, Proxa checks the Chrome window, focused control and web area through Accessibility. Moving to a different tab, focusing the address bar or changing the layout can interrupt the request. Focus the page and ask for the list again. If Chrome is slow to report focus, Proxa can decline a valid request.

The list lasts 30 seconds. A choice requires a fresh match for Chrome, its window, the search page and the listed results. If the page changes or the list expires, ask again. A command already underway when the list appears needs repeating. An unnumbered link needs a single listed choice. The existing Canva shortcut still works outside the list.

The reader supports www.google.com and www.google.com.au search pages and www.youtube.com results. Private windows, unsupported pages, some redirects and links outside the visible area are excluded. Proxa keeps this list in memory and sends the selected HTTPS address to Chrome. Websites may redirect or download files and Chrome may keep its own history.

## Review other wordings

On macOS 26 or later, the local recogniser may offer up to three other ways it heard the last phrase.

1. In Self Drive, say “Proxa, make a note” or “Proxa, add to draft” followed by your words. In Talk once, say “Draft” followed by your words.
2. Say “Proxa, show wordings” or “Proxa, show alternatives”. Drive keeps listening. With Talk once, start the microphone yourself for each request. You can also select **Wording** beside **Undo** or open Show draft within a minute.
3. Compare the numbered choices with the original. Say “Proxa, use wording two” to choose the second one, or “Proxa, keep wording” to leave the draft alone. You can also select a row. Close stops listening.
4. To reverse the replacement in Self Drive say “Proxa, undo draft”. In Talk once, select **Undo**.

While the choices are open for voice selection, unrelated speech leaves the wording unchanged and cannot perform another action. Stop cancels the review. Choices expire one minute after the phrase was added. Changing the draft or ending Drive clears them.

Only the first transcript enters the command system. A wording such as “Open Chrome” stays in the draft. Suggestions that conflict with saved spellings are excluded. Meetings, typed commands and direct typing into other apps do not offer choices.

## Make and correct a local note

Choose Self Drive and select Start Drive. Wait for Listening between phrases. Always start these edits with “Proxa”, even when other commands do not need a wake word.

| Say | Effect |
| --- | --- |
| “Proxa, make a note meeting on Tuesday” | Adds a phrase to the draft in Proxa. |
| “Proxa, change Tuesday to Thursday” | Changes one matching word or group of words in the latest phrase. |
| “Proxa, undo draft” | Reverses the most recent Drive edit once. |
| “Proxa, restore draft” | Restores that edit. “Proxa, redo draft” also works. |
| “Proxa, replace last word with Friday” | Replaces the final word while keeping sentence punctuation. |
| “Proxa, replace last two words with next week” | Replaces two words at the end. You can also say “last three words”. |
| “Proxa, replace last phrase with bus stop” | Replaces the entire last single-line phrase. |

“Make a note” and “add to draft” both append text. If a word occurs twice, replace the whole phrase. A correction does not change your dictionary. Commands inside a note stay as text. “Proxa stop” is always reserved for stopping. No text is sent or typed into another app.

Open Draft to check the wording before using it. Stop ends voice undo for this session and keeps the draft. You can still use the draft controls. Quitting Proxa discards the draft.

## When Drive asks you to repeat

Wait for the microphone to show Listening. You can speak while the reminder is still on screen. If a direct app check takes eight seconds, Drive abandons the check and starts listening again. It never automatically repeats the command. While the microphone is off, use the X or Option Escape to stop.

## Listening on your Mac

Drive, the microphone check and Mac captions use the matching local dictation model when available. No new model download is required. General commands and meeting captions keep the standard speech model. During a meeting, a standalone “Stop” from your microphone ends capture, even after a sentence without punctuation. A brief pause after “Stop” may end capture before you finish a longer sentence. The other app’s audio cannot issue commands.

## Always listen for Proxa (experimental, off by default)

The switch “Always listen for Proxa” (`proxa.wake.listen`, in Settings, Experimental) is for people who want Proxa to hear its name between commands without a key press. The risk is stated on the switch: the microphone stays open and the Mac's microphone indicator stays on while Proxa waits, and anyone's voice or a recording that says Proxa can start listening. Audio never leaves the Mac and is never stored, and no text is logged or kept.

What it does when the switch is on and the microphone and speech permissions were already granted:

- It listens on the Mac only (`requiresOnDeviceRecognition`). It never asks for a permission. If one is missing it stays off and Settings says which.
- Only the exact name as the first word of what you say wakes Proxa, the same rule that starts a goal. “Proxa open Safari” wakes it. “I told Proxa to open Safari” does not, and neither does “Proxy open Safari”. The looser spellings Drive tolerates once Drive is open do not start a listener that runs all day.
- A wake starts listening exactly as pressing the key does. Say “Proxa”, wait for Listening, then say the command. The rest of a sentence you said while waking is not kept. Proxa always waits for you to pause before it starts listening, so it never runs half a sentence. If you keep talking for more than about two and a half seconds after the name, the wake is dropped and it goes on waiting for its name. Stop ends what Proxa is doing but leaves it listening for its name, with the microphone indicator on; turn the switch off to close the microphone.
- One utterance wakes once, and a second wake is ignored for three seconds.
- Proxa’s own voice never wakes it. Anything heard while it reads aloud, and for one second afterwards, is ignored. “Stop” and “Proxa stop” still stop.
- Asleep by your choice (“Proxa sleep”, with Sleep and wake by voice on), only “Proxa wake up” and Stop get through. Asleep while the screen is locked or a password field has the keyboard, nothing gets through but Stop.
- It releases the microphone when the screen locks, the Mac sleeps, a password field has the keyboard, a meeting is live, another capture starts, a card is showing, or the switch goes off. It comes back about half a second after the capture or card has closed.
- If the microphone or recogniser keeps failing (five failures in a row, or a microphone that keeps changing), it stops and Settings says “Not listening”. Turn the switch off and on to try again.

How it is built. The armer (`apps/macos/WakeArmer.swift`) has its own audio engine and its own on-device recognition request, separate from the command capture, and its text goes only to the wake gate. The decisions are pure and tested in `core/WakeArmerPolicy.swift` (restart and backoff, the retention rule and the hand-off to the command capture), and `tools/WakeListenerCheck.swift` drives the whole owner with a fake recogniser. None of it has been run with a real microphone: see `docs/Security.md` section 4.9 for the residual risks and `docs/ManualTests.md`, Always on and memory, for the hands-on checks.

## Learn my corrections (experimental, off by default)

The switch “Learn my corrections” (`proxa.memory.learn`) lets Proxa keep what you teach it by correcting a word. When you correct a dictated word with “Change X to Y”, it records the wrong form, the right form and the bundle identifier of the app in front, in the encrypted memory file. It never stores the sentence. At most 40 corrections are kept per app and 200 overall, and once a cap is reached new corrections are refused rather than removing old ones. It does not change the saved spellings in Dictionary.

“Proxa, forget everything” (the exact name, then exactly those two words, with the switch on) shows a card. Click Forget to delete the memory file and its key. The card also has two boxes, ticked each time: “Also delete my saved spellings” and “Also delete the seven-day activity history”. Untick one to keep it. Cancel is the default and the card cannot be answered by voice. The phrase is ignored when it comes from meeting audio, from screen text or during a live meeting.

## Default commands (every experimental switch off)

These fixed commands work in Self Drive with no experimental switch on. Each starts with the wake name, “Proxa,”. The grammar is exact (`core/DefaultCommand.swift`): the words below, in lower or upper case, with any closing full stop, and nothing before, after or between them. “Scroll to top please”, “zoom in a bit” and “switch to Mail then Finder” do not match. Each one reuses a guarded native path that already existed, so the same front app, protected app, Accessibility, secure input, sheet and Stop checks apply. All of them are refused when Accessibility is off, in a protected app, in a secure field, while a meeting is recording, or if the window changes.

| Say | What happens |
| --- | --- |
| “Proxa, scroll to top” or “scroll to bottom”, “scroll left”, “scroll right”, “page up”, “page down”, “scroll up a lot”, “scroll down a lot” | Moves the one focused or only native scroll area, through the same scroll path the plan loop uses. It reads the bar before and after. A page is 90 percent of the visible height, left and right are 360 points, and a lot is 1440 points. With two or no native scroll areas it refuses and says “I can’t find one scroll area to move. In a web page, say scroll up or scroll down.” Chrome pages and the apps Proxa does not read use the wheel step described below. Plain “scroll up” and “scroll down” are unchanged. |
| “Proxa, zoom in”, “zoom out”, “actual size” | The app’s own View menu item (Zoom In, Zoom Out, Actual Size), or the shortcut the built-in app pack lists. Reversible, so no review card. It keeps every menu, shortcut, sheet, secure input and protected app check. When the app has neither, it says “This app has no zoom command I can find.” Some apps show no change Proxa can see, and then it says “I used the zoom command but cannot see whether the view changed”. |
| “Proxa, switch to Mail” (any installed app Proxa may open) | Brings the running app to the front, through the same guarded switch as the plan loop, with no card. When the app is not running it says “Mail is not open. Say “Proxa, open Mail”.” When it is already in front it says so. “Switch to Preview then Finder” still means two switches. |
| “Proxa, minimise window”, “full screen”, “exit full screen” | Sets the front window’s own minimised or full screen flag, once, and checks the flag afterwards. Never repeated. |
| “Proxa, close window” | Shows the existing “Close this window?” card first. Nothing closes until you click. Refused in protected apps. |
| “Proxa, help”, “what can I say”, “show commands” | Shows and announces a short list with one example per task. It is not spoken aloud, because Drive keeps the microphone open and must not hear itself. The full list, grouped by task, is in the panel’s Guide drawer, under “Default commands”. Both are generated from the same tables as the parser, and `tests/DefaultCommandTests.swift` checks that every listed phrase parses. |

Dead ends fixed in the default build, with the exact sentences (all chosen in `core/DefaultCommand.swift`, `DriveSentences`, and held to one table test: under 110 characters, ending in a full stop or closing quote, no long dashes):

- “Proxa, switch to X” now says why it did not run. In a protected app: “Proxa does not act in this app for that, to keep what is in it private.” When X is a protected app (System Settings, Terminal, Keychain Access, password or bank apps) the same sentence plus “Use Command Tab to go there yourself.” With secure typing on: “A secure field is active, so Proxa will not act here.” “I can’t find that app.” now means only that.
- Any fixed default command said while a protected app is in front says the private app sentence before any screen is read, instead of “I couldn’t verify this window.”
- “Switch to Preview then Finder” in Drive says “In Drive, switch to one app at a time. For an ordered switch, use Talk.” It is not run in order, because every switch changes the front app and needs a fresh look at the window before the next one. Outside Drive it says “Choose Drive to switch apps.” Any other “switch to” that did not parse says “Check the app name.”
- A Talk command said in Drive (draft, type, insert draft, find, show running apps, scan panels, read image and the like) says “That command works with Talk. Click Talk or hold Option Space.” A request that needs the Agent switch now says “That needs the Agent switch in Settings, Experimental.” every time, not once.
- The three messages that named a Settings button that does not exist (“Allow TextEdit control”) now say “Proxa can listen but cannot act in other apps yet.” and show the same Accessibility card as everywhere else.
- The Screen Recording page adds “After allowing it, quit and reopen Proxa.” “A permission changed. Finish here, then check Settings.” is announced once for each permission reading, not on every activation.
- The menu bar menu has **Settings…** (opens Settings) and **About Proxa** (the standard About panel: name, version and build from the app, “Proxa is a voice assistant for your Mac.” and “Speech and your data stay on this Mac unless you turn on the optional cloud planner.”). Both are ordinary menu items, reachable with the keyboard and read by VoiceOver.
- Help also lists “next desktop”, “previous desktop”, “find file <name>”, “open found file <name>” and “reveal found file”, and a test checks that each parses.

Things that are deliberately not here: App Windows and Show Desktop (no public route, see below), and any Mission Control step for the planner (the agent path for it is still refused). “Next desktop” and “previous desktop” already exist as direct controls.

### Next app, Mission Control and desktop 3

Built in `core/AppCycle.swift`, `core/MissionControl.swift` and `core/DesktopJump.swift`, run by `apps/macos/AppCycleFlow.swift`. They work in Self drive, like the other fixed commands, and have no switch. Nothing here sends Command Tab. Core decides and native code only reads facts and uses the guarded routes. Not run on a live Mac yet (`docs/ManualTests.md`, “Next app, Mission Control and numbered desktops”).

- **“Proxa, next app” and “previous app”** (also “go to the next app”, “go to the previous app”). Core takes the running apps that are regular, not hidden, not quit and have an ordinary window on screen, puts them in recent order, walks from the front app in the asked direction and wraps at the ends. Proxa itself is skipped. A protected app is never the target: it is skipped and named, “I skipped Terminal, which is private.” An app the verified switch route cannot name is skipped quietly. The chosen app is then switched to by the same path as “switch to <app>”: the presence check, a window only snapshot, the executor with its signed process pin, and a check that it came to the front. With one app open it says “Only one app is open, so there is nothing to switch to.” With none, “I can’t find a running app to switch to.” A secure field or a protected app in front gives the existing sentences. Order: the Mac keeps no list of recently used apps that an app may read, so Proxa keeps its own from the workspace’s “app came to the front” notices, since it started. Until it has seen two apps it uses the order the apps opened, and says so: “Proxa has not seen your recent apps yet, so I used the order the apps opened.” “Switch to next app” is deliberately not accepted, because it reads like an app name.
- **“Proxa, mission control”** (also “show mission control”, “open mission control”, “show all windows”). Opens `/System/Applications/Mission Control.app` with no argument, after checking its identifier `com.apple.exposelauncher`, its package type and an Apple signature. What reading the bundle on macOS 27.2 found: the bundle is an agent app; its one executable has no argument handling and holds only three Dock notice names (all windows, show desktop, app windows); its Menu.plist lists only the two Dock menu items Show Desktop and Show Application Windows; no launch argument is documented. So only all windows has a public route. **“App windows” and “show desktop” are refused**, with a plain reason, and no Dock notice or shortcut is sent for them. The launcher was not run while this was written.
- **While Mission Control is showing**, Proxa cannot see it, so it will not press, type or run a plan step: “Mission Control is showing. Say Proxa, close mission control, or press Escape.” Every spoken command and every executor step is refused with that line, apart from Stop and “close mission control” (also “hide”, “dismiss” and “exit mission control”). Saying “mission control” again is refused so it cannot toggle the view shut by accident. Proxa believes Mission Control is showing from the moment it opened it until a click, a Space change or another app coming to the front, Stop, or 60 seconds pass, because it cannot see the view and a belief must not last forever. Key presses are not seen (that would need Input Monitoring, which Proxa never asks for), so Escape ends the view but the belief lasts until one of the others. Stop only forgets the belief and cancels Proxa’s own work. It never opens the launcher. “Close mission control” also launches nothing, because Proxa has no read-only evidence that the view is showing (the window list shows no on-screen Dock window to tell it by), so it says “Press Escape to close Mission Control.” and sends nothing. It never toggles on a guess.
- **“Proxa, desktop 3”** (also “go to desktop three”, “switch to desktop 3”, “third desktop”, “go to the third desktop”; desktops 1 to 99 are understood, and a number that does not exist is refused: “There is no desktop 5. You have 4 desktops.”). The Mac has no public call for a numbered desktop. In order: (1) Proxa reads the person’s own Spaces list (the `com.apple.spaces` preferences, which is not a documented interface), works out the current and target position, and presses the existing guarded next or previous desktop route that many times, never more than 16 and never more than the Spaces there are. It waits for the Space change notice after each press, stops if a private app or a secure field comes to the front or Stop is said, and at the end checks that the list agrees you are on the desktop you asked for. If it does not agree it says “I moved, but I can’t confirm you are on desktop 3. Check the screen.” (2) If stepping cannot be trusted (more than one display, or the list unreadable), the person’s own “Switch to Desktop N” shortcut, only if the keyboard shortcuts preferences, read only, show it on with Control and that number key (symbolic hotkeys 118 to 127, as in the system’s own `DefaultSpacesShortcuts.xml`). (3) Otherwise: “Turn on Switch to Desktop 3 in Keyboard settings, Shortcuts, Mission Control, or say next desktop.” with a button, Open Keyboard settings, that only opens the Keyboard pane. Proxa never changes a shortcut. Full-screen apps and other fill-the-screen Spaces sit in the same row as desktops, so they count as steps on the way but are not numbered: with a full-screen app between, desktop 3 may be four steps. Spaces on other displays are not numbered, so with two displays only the shortcut route is tried.
- **Precedence.** The fixed phrases come first, then these three, then the numbers grammar, then “switch to”. “Desktop 3” starts with a word the numbers grammar never reads. A bare “three” is a number only while the numbers show, and “click 3” stays a click, so none of them is a desktop. Near misses (“the next app I open”, “desktop 3 please”, “desktop for”, “desktop 0”) do nothing.
- **Not changed.** The planner’s `missionControl` step and a numbered `desktop` step are still refused, with and without the wide key, and `proxa.agent.loop` and `proxa.agent.act.wide` behave as before. No new step reaches the planner, so the injection fixtures and the Stop matrix needed no change.

Which apps. The guard behind the old refusals was `LearningScreen.allowed`, a list of bundle names Proxa will not read (mail, messages, ichat, facetime, contacts, calendar, notes and others) plus the protected apps. Its decision now lives in `core/ScreenPrivacy.swift`. A step that changes nothing in a document and sends nothing is "view only": scroll, zoom, switch to, minimise window, full screen and exit full screen, and the one View menu or pack shortcut a zoom turns into. Those may run in Mail, Notes, Calendar and the other listed apps. They read only the window frame, never the controls, so no subject line or note title is read. Press, type, close window, every other menu item and every plan loop step are checked exactly as before, so they are still refused in those apps. Protected apps (password managers, Terminal, System Settings and the rest of `DirectControl.isProtected`) are refused for everything. The review floor that makes every acting step in Mail and Messages need a card (`core/RiskTier.swift`) is lifted for these view only steps and for nothing else. Reminders was never on the list. Messages (`com.apple.MobileSMS`) was not on it either, because the list matches the word "messages" and that bundle name does not contain it. Close window is not view only, so it is still refused in the listed apps.

Scrolling in Chrome and in the listed apps uses the same wheel step as plain “scroll up” and “scroll down”, with the same gates: the pointer on the bound window, a scroll area found there (a private browser window gives none) and the front app one Drive may direct. Page up and down move 90 percent of the window height, left and right 360 points, and a lot 1440. “Scroll to top” and “scroll to bottom” there are a bounded run of wheel events with the position read after each, described under “Scroll to an edge” below. In other apps they use the scroll bar as described above.

With Use Proxa in Safari (`proxa.browser.safari`) off, the default, Safari windows are never read, so every command here is refused in Safari with “I cannot act in Safari yet. Chrome works.” With it on, Safari takes Chrome's routes (see Safari below). Firefox, Edge, Brave and Arc are refused with the generic “I couldn’t verify this window”.

“Proxa, guide me through …” with `proxa.guide.loop` off says once per Drive session: “Guided walkthroughs need the Guide loop switch in Settings, Experimental. I can teach the built-in lessons now.” The request then goes on to the built-in lessons as before.

The Settings “Forget everything” button (Settings, Always on) shows the same card as “Proxa, forget everything”, with the same two ticked boxes for saved spellings and the activity history. Cancel is the default. The spoken phrase still needs “Learn my corrections” on, as before; the button needs no switch.

## Numbers on any window (default build, no switch for most of it)

“Proxa, show numbers” puts a numbered badge on every button, checkbox, radio button, tab, pop-up, menu button and link in the front window of any app Proxa may read. “Proxa, click 14”, “press 14”, “click number fourteen”, or just “Proxa, 14”, all only while the numbers are showing, presses that one control. Proxa’s own panels keep their own numbers: said while Proxa is in front, “show numbers” opens them as before. The pure decisions are in `core/NumberOverlay.swift`; the drawing and watching are in `apps/macos/NumberOverlayView.swift`.

- **Which controls.** Enabled, visible, pressable roles only, in reading order (rows within a small tolerance, then left to right). Secure fields, controls with no area, controls mostly off the window, controls with a window drawn over their centre and controls completely covered by a later control are left out. Anything Proxa treats as blocked (pay, checkout, password and the like) is never numbered. Up to 99 numbers show at once. “Next numbers” and “previous numbers” move between pages, and every page starts again at 1. A control with no room for its badge moves on to a later page, and Proxa says how many controls got no badge at all.
- **Badges.** White bold numbers on an opaque black badge with a white outline, at least 14 points, larger with the system text size, a thicker outline with Increase Contrast. A badge goes outside a small control, and in a corner of a big one, so it never covers the label when there is room. Badges never overlap each other. A control that finds no free spot is not numbered, so the numbers always run 1, 2, 3 with no gap. The panels pass clicks through, are hidden from screen sharing and recordings (`sharingType = .none`) and are not in the accessibility tree. VoiceOver is told once, for example “12 numbers showing. Say click and a number.”
- **What you can say.** The grammar is exact. “Show numbers”, “show the numbers”, “show numbers please”, “hide numbers”, “next numbers”, “previous numbers”, “click 14”, “press 14”, “click number 14”, “number 14”, “14”, “fourteen”, “one four” and the three sound-alikes “for”, “to” and “ate” (as 4, 2 and 8) are accepted. Every number, including “click 14”, works only while numbers are showing, so “click <name>” is never shadowed by a number. The bare number, “number 14” and the sound-alikes must also be the whole sentence, and every command still starts with “Proxa,”. “The numbers are wrong”, “show numbers and send”, “click 14 and send”, “click zero”, “click 100” and “fourteen apples” do nothing.
- **Pressing.** Proxa reads the window again, finds the control that number named, and refuses with “That number is out of date. Say show numbers again.” if it moved by more than 1.5 points, changed its name, role or state, or is gone, or if the window, app or web page is different. Then the press goes through the same executor as every other step: the front app, window, secure input, sheet, protected app and Stop checks, a second read before the press, and a check of the result. The press shows the review card first unless **every** one of these is true: you said exactly “click N” or “press N” with N as a plain number (a number from “number 14”, a bare number, “for”, “to”, “ate” or digits said one at a time always shows the card, because it may have been misheard); the window is not a dialog, an alert, a floating panel or a modal window, and has no default or cancel button; the control is in a native app (not a web page, not seen only in the picture, not in Mail or Messages, and the app is in English); and the control is on a short allow-list. The allow-list is checkboxes, radio buttons and tabs with a plain English name, and buttons named only: back, forward, home, new tab, zoom in, zoom out, show sidebar, hide sidebar, previous page, next page, previous tab, next tab, show tabs, show all tabs, bold, italic, underline, strikethrough, align left, align center, align right, next, previous, play and pause. The name must be printable ASCII after Unicode normalisation, so a look-alike letter, a zero width mark and any name in another language (Löschen, Supprimer, 削除, Удалить) always show the card. Everything else shows the card, including OK, Continue, Yes, Open, Sell, Trade, Withdraw, Disable, Turn Off, Decline, Hang Up, Dial and Update Now, every pop-up, menu button and link, every control with no name and every web page control. The card says which number you chose. This is an allow-list, so a harmless control that is not on it asks for a click, which is the safe way to be wrong.
- **The numbers end** when the window moves, resizes or changes, when another app or window is in front, when the focus moves, on any scroll, after 30 seconds without a number, on Stop, after any press, and with “hide numbers”. After that no number works.
- **Where it refuses, and what it says.** Protected apps, apps Proxa never reads (Mail, Messages, Notes, Calendar and the others in `core/ScreenPrivacy.swift`) and private browser windows say “Proxa does not act in this app for that, to keep what is in it private.” before any screen is read. Mail and calendar clients are matched by bundle name too (Outlook, Spark, Airmail, Mimestream, Fantastical, BusyCal, Thunderbird, Superhuman, Canary). Safari says “I cannot act in Safari yet. Chrome works.” unless Use Proxa in Safari is on, and then numbers Safari pages as Chrome's, with web presses behind `proxa.numbers.web` and always a card. A window Proxa cannot verify says “I couldn’t verify this window”. Xcode is on the wider-action refusal list, so it is refused as a protected app. A window with nothing to number says “I can’t find any controls to number in this window.”
- **Web pages (Chrome).** Numbers show on Chrome pages. Pressing one needs **Press web page numbers** (`proxa.numbers.web`) in Settings, Experimental, which asks for confirmation when you turn it on. With it off, “click 14” on a web control says “Pressing web page controls by number needs Web numbers in Settings, Experimental.” With it on, every web press shows the review card, because a web page can label a control anything.
- **Switch scanning.** `SwitchScan(numbers:)` in `core/SwitchScan.swift` makes the numbers on the page now showing into an ordered scan list. The scanning view in the panel is not wired to it, because scanning today needs the Proxa panel in front and a switch cannot press a control in another app. This is not built natively.

The numbers also end when the Mac sleeps, the session is switched away, a display is added or removed, the app scrolls by keyboard or by itself (a scroll bar value changes), its layout changes or an element is destroyed. The 30 seconds count sleep, and a clock that goes backwards ends them. Before pressing, Proxa reads the window again and the whole numbered page must be the same list as the one shown, so a list that reuses its rows (Invoice A becoming Invoice B) is out of date for every number.

Stop always works. It hides every badge before anything else, and a number said after it does nothing.

## Open at login in first-run setup

The first-run welcome card has one optional step explaining “Open Proxa at login”, with an Open at login button. Nothing is registered unless you press that button. Skipping, which is the default, leaves Proxa opening only when you start it. It uses the same login item as the Settings switch and shows macOS’s approval step if one is needed.

## General voice commands

For a short general voice command, if Proxa hears “Open crime” but also recognises “Open Chrome” as a possibility, it checks the audio again locally after the Stop check clears. Only a clear second reading of “Open Chrome” can correct it. Conflicting readings stay in review. This does not rewrite typed commands or drafts. Monitored commands can temporarily hold up to five seconds or 2 MiB of audio in memory, whichever comes first. Longer commands lose the whole copy. No recording is saved.

On a Mac with the matching local dictation model, a second recogniser listens for “Proxa stop” during an ordinary command. It also accepts “Proxa stop please” and “Proxa stop now” at the end of a request. If you pause after the name, keep the gap under 1.2 seconds. It uses the same microphone input and cannot launch an app, approve an action or supply a draft. Both recognisers close together. If the second recogniser starts but fails, Proxa withholds the command. Check any partial transcript before using it. The next general command starts a fresh check. If the second model is missing, the usual Stop rules still apply.

If you pause after saying “Draft”, Proxa accepts a comma after the command and keeps the rest as local draft text. Check short phrases before using them.

## Saying Stop while writing

Say “Write bus stop” or “Proxa, search stop” to use the word as content. Say “Proxa stop” to interrupt, even partway through a draft. That phrase is reserved. Option Escape remains available if the microphone misses you.

## Browser guide checks

When Proxa sends the first search in an active Chrome or YouTube lesson, it checks the provider, query and a visible heading linked to a result. The News lesson checks for two different headlines on Google News before asking you to compare them. The check uses Chrome’s Accessibility information. It does not open a result.

The heading, link and position must agree across two readings at least 200 ms apart. A changed lesson, Stop or a new spoken command cancels the check. Slow pages, sign-in screens, regional redirects or missing Accessibility access can leave the guide on the first step. Check the page and use Next when ready. The request is never automatically sent again.

## Follow a Canva search

If you change Spaces or connect or rearrange displays during a Canva search, Proxa clears the pending link. Check Chrome before asking again. A page may already have opened. If Drive was listening, you can keep speaking.

Say “Search for Canva poster templates”, wait for the search results and say “Open the link”. Keep Chrome in front with the page focused. Start each command with “Proxa” if required. To combine the steps, say “Search Canva poster templates then open link”. Say “Stop” to cancel pending work. An address already sent to Chrome cannot be recalled.

Proxa needs Accessibility access for this check. It looks for the exact Google query and a single visible heading with the expected official address. It checks again before opening the address. Tab changes, changed labels, duplicate links, dialogs or visible English ad markers can stop the follow-up. Chrome may omit ad markers. Slow loading, regional links or tracking parameters can also cause a valid result to be declined. The verified choice expires within 30 seconds. If you already know the destination, say “Open Canva” or “Open Canva poster templates” directly. Chrome controls redirects after the handoff.

After following a verified search result, Proxa checks for a different web page in the same Chrome window. It compares the exact official address and page title twice, at least 200 ms apart. The check lasts up to six seconds and never opens a second link. “Canva visible” means Chrome exposed the expected address and title. It does not confirm sign-in, a completed download or a usable editor. A redirect, a different window or a changed tab can leave the outcome uncertain. Check Chrome before repeating the command. Direct “Open Canva” still reports a handoff only.

## Ask about a control

Choose Guide or Learning mode and start listening. Leave the app you are learning in front. Hold the Mac cursor still over a button such as Play and ask “Proxa, what does this button do?” You can also type “What am I pointing at?”, move the cursor to the control and press Return. Use the Mac cursor for this question. Proxa’s separate blue pointer stays in place.

Proxa checks the control twice. With coaching on, a blue outline, arrow and label appear for three seconds when there is room. You can still click through them. Moving away removes the highlight and stops narration. The answer stays readable until you dismiss it or the timer expires. Stop cancels the whole session.

Allow Accessibility for control names. Optional toolbar reading can help in supported creative apps with Screen Recording permission. The local tutor receives a recognised label and a supported app name when available. Unknown targets get a request to try again. This question does not click buttons. Finish a manual session before asking about a control.

## Learn by asking

Choose Learning mode or say “I want to learn music” in Drive. Answer by voice or type in the lesson card. Try “a beat”, “suggest something”, “simpler”, “next”, “back”, “look again” or “new topic”. Stop clears the lesson. Use the lesson microphone instead of Option Space. Lessons cannot click or execute requests.

Proxa checks the front app on each turn. Accessibility can identify familiar controls. Optional local toolbar recognition in supported creative apps requires macOS 14.2 or later and existing screen access. It checks at most the top 20 percent of the window, capped at 96 points high. It cannot understand the entire canvas. Built-in exercises cover music, video and code. Broader explanations depend on an available on-device Apple language model. Check instructions against your app.

### Learn from one file

Select the paperclip in Learning mode or say “Learn from a file” in Drive. Selecting a document starts a new, temporary lesson. The microphone stays off while you choose. Type your question or select Talk to Proxa to resume voice. A file lesson uses the chosen file independently of the front app. It does not scan the screen or run desktop commands.

- Use a local PDF with selectable text up to 100 pages and 8 MiB, or a UTF-8 TXT or Markdown file up to 1 MiB. Encrypted files, links, cloud-only content and image-only PDFs are unsupported. If the card says “Part of file only”, try a shorter document. The search covers up to 120,000 characters and 512 passages.
- Use words from the source. Proxa ranks up to four matching passages locally. The model can explain one passage. The app checks the quotation against the source and supplies the page or line number. A second local check compares the explanation with the question and passages. For direct questions, use the same field name as the file. Synonyms or conflicting figures can cause Proxa to withhold an answer. Check the meaning yourself. A matching quotation does not guarantee the explanation is accurate.
- “Show source” shows a candidate passage. “Next” and “Back” move through the candidates. Before your first search they browse the original passages. “Explain that” asks about the current passage. “Read aloud” reads the answer or the passage being browsed. “Read source” reads the quotation. For exact spoken wording, turn the mic off and use the speaker button on a typed lesson. While listening, the voice substitutes some emergency words to avoid triggering Stop.
- File answers are silent until requested. Use “Remove file” to return to Learning. Stop clears the reference, pending answers and lesson context. No permanent library is created. Original files are unchanged.

[Example source card](previews/Reference.png)

### Spoken and illustrated lessons

Proxa speaks lesson replies by default, including replies to typed questions. For private use, turn off **Speak lesson replies** in Settings before entering text. The speaker button reads a step or silences the voice. During narration, the lesson microphone accepts Stop only. Wait for Listening before answering. The app drops recognition results that overlap its own speech. Use Option Escape if speech fails. With VoiceOver enabled, typed lessons use accessibility announcements.

Say “draw a diagram” for the current exercise. The 16 built-in illustrations cover counting, kick and snare patterns, pitch, clip trimming and a first program. For an open topic, try “Draw a diagram of how pedals drive a bike wheel”. The on-device model can supply three labels for a [concept diagram](previews/Concept.png). Check generated explanations carefully. Try “where do I click?” or “circle it”. With the pointer enabled, Proxa can briefly circle a single verified control. The ring leaves the blue Drive pointer where you put it. It disappears if Proxa detects that the control moved, changed or became covered. If two controls share the name, or Proxa can only read the words in an image, you may hear the explanation without seeing a ring. Say “look again” to refresh the view. You make the click.

### Hear the beat or melody

Say “Teach me a tune” or “I want to learn music”, then choose a beat or a melody. On a musical step, say “Play the example” or select the blue play button. Nine examples play locally at 80 beats per minute. The diagram follows the playback clock unless Reduce Motion is on. The empty Channel rack is for orientation. Say “Next” to reach its first playable pattern.

During an example you can say “Stop” to end the session. To end only the example use the square in the lesson card. Wait for Listening before asking another question. “Speak slower”, “Normal speed” and “Speak faster” change the teacher’s voice for future lessons. Settings also offers these three speeds under Teacher pace. Neither control changes the music tempo or draft narration.

[Melody example](previews/Melody.png) · [Beat example](previews/Rhythm.png) · [Video timeline](previews/Timeline.png)

[Learning panel](previews/Learning.png) · [Example music conversation](previews/Music.png)

## Start with one task

Open the Hurricane P, choose Drive, then select **Self-drive** or **Assisted drive**. Start Drive once. The microphone listens again after each action. Wait for the listening indicator. **Talk once** in the command panel ends after a single command. The mic never starts at login.

By default, ordinary commands need no wake word. The optional wake setting requires “Proxa” before a command. Stop remains available independently. In shared spaces use the wake option or turn the microphone off. Recognition may mistake a nearby voice for yours.

| Say | What happens |
| --- | --- |
| Open Chrome | Launches the verified Chrome installation. |
| New tab | Requests a blank Chrome tab. |
| Search for coastal walks | Checks the active app in Self Drive. Say “Search Google for coastal walks” to use the web. |
| Show grid | Shows nine regions on the current display. |
| Grid five | Moves the tip to the middle region. |
| Move right 50 | Moves the tip 50 points. |
| Scroll down | Scrolls the visible area in the front app. |
| Next desktop | Sends the standard Mission Control shortcut if available. |
| Click the back button | Presses an unambiguous supported native navigation control. |
| Proxa, click Share | In Self Drive, looks for one visible native button with that exact name and shows a review before any click. Needs the wake word unless the phrase ends in “button”. Unverified with a live microphone. |
| Click that square | Looks for a unique accessible square. Use the grid if the target is unclear. |
| Drag left 80 | Moves a verified scroll thumb directly. Other drags are refused. |

Desktop controls require Accessibility permission. The independent blue tip moves without moving the Mac mouse. Targeted operations check the foreground process. Web buttons and unclassified targets require review. No unrestricted screen recognition or file deletion is enabled.

## Open requests with the plan loop (experimental, off)

The plan loop is off by default and nothing changes until you turn it on. To try it, run `defaults write co.nunik.proxa.local proxa.agent.loop -bool true` and restart Proxa. Set it to `false` to turn it off again. `proxa.planner.ollama` chooses a local Ollama model and defaults to `qwen3:8b`. The planner writes `"G"` in place of the snapshot generation, and Proxa binds the reply to the snapshot it asked about. If the planner targets a control whose label another control of the same kind shares, Proxa stops and asks which one unless you already said, for example “the first Save”. The prompt carries a labelled, untrusted reference section from the matching app pack (Finder, Safari and so on) that suggests menu paths and shortcuts. It cannot add an operation or lower a review. Every menu step already needed a review card before this, and keyboard shortcut steps are still refused outright unless `proxa.agent.act.wide` is on (see Wider actions below). A second check now also marks risky menu wording and refused shortcuts for review, so it would hold if either rule changed; it changes no behaviour today. A question the planner asks is remembered for 30 seconds for the next “Proxa …” request only if it is in the same app, process, window and mode (and on the same web host); any other command, or time passing, drops it. `tools/PlannerLive.swift` scores a real local model against fixture goals without pressing anything; it is not part of `test.sh` because it needs Ollama and a model on the Mac. On 21 December 2026, `qwen3:8b` under Ollama 0.40.25 scored 22 of 23 with a median of 0.8 seconds a step. With app packs and six more fixtures it scored 27 of 29 with a median of 1.0 second a step; the two misses were the history done case and “start a new note”, where it chose open Notes. No reply was a keyboard shortcut. Shortcut replies are now counted separately as valid but not executable and never as passes.

When it is on, a Self-drive request that starts with “Proxa” and matches no fixed command becomes a goal, for example “Proxa, go back to the previous page”. Proxa reads the front window, asks a local model for one next step, then hands that step to the same checks, review cards and verification as any other Drive action. It shows one short line per step and repeats until the model reports the goal is done. The model runs on this Mac only. Proxa tries the Apple on-device model first, then Ollama on this Mac. Nothing is sent elsewhere and goals, prompts and replies are never logged.

The loop stops after 12 steps, after 60 seconds, after two steps it cannot verify, or when the model gives two unusable replies in a row. Screen text is treated as data and never as an instruction. If the model needs to ask a question, Proxa shows it and stops. For 30 seconds, in the same app, your next “Proxa …” request is taken as the answer and continues the original goal. After that it is a new request. Stop clears the question. Stop, a new request or a review cancel ends the loop and drops any pending step. It does not run in protected apps, during secure text entry or from meeting captions. This is unverified with a live microphone and a live model.

### Carry on after a change of app or window (experimental, off)

`proxa.agent.loop.continue` is off by default. With it off the loop behaves exactly as above: a step that opens or switches to an app or raises another window still ends the loop quietly once it is done. To try it, run `defaults write co.nunik.proxa.local proxa.agent.loop.continue -bool true` as well as the plan loop flag. With it on, while the loop itself performs an open, switch, next window or choose window step, the step may be confirmed when the front app or window is exactly the one the step aimed for: the app named for open or switch, or the window the ordinal names. Any other app or window ends the loop as before. A desktop change never continues: the app in front on another desktop is not one the step chose, so the loop ends after it exactly as without the flag. After an open or switch, Proxa keeps the exact process it confirmed (its process number, location and launch time), not only the app's name. Before the next step it checks the front three times, before and 150 milliseconds apart and after reading the new window, and only carries on if it is still that same process and window every time, the window it binds to is the one that has focus, the displays are unchanged, the app is not protected or private, secure text entry is off and Stop has not been used; then it reads the new window afresh. Nothing else is relaxed: Self Drive, meetings, reading, Stop, the review cards and the three-change limit all apply as before. A question the loop asks after the change is tied to the new app and window. This has not been tried on a live screen yet.

### Save and replay a routine (experimental, off)

`proxa.routines` is off by default and needs the plan loop on. Turn it on with `defaults write co.nunik.proxa.local proxa.routines -bool true`. When a loop finishes in one app with at least two confirmed steps that can be found again by name (presses and menu choices), Proxa offers “Save this as a routine?”. Nothing is saved unless, within 30 seconds and in the same window, you say “Proxa, save routine as” or “Proxa, save this routine as” followed by a name of letters, numbers and spaces. “Proxa, save as PDF” and any other request are ordinary requests for the plan loop and drop the offer. An existing routine is never replaced. A routine is kept in the encrypted memory file on this Mac and stores the app's bundle identifier, the web host if it was saved on a web page, and the kind and name of each control (and the menu titles for a menu step). It never stores typed text, and the names of rows, links and items are dropped.

Say “Proxa, run routine” or “Proxa, run my routine” and the name to replay one in the app and page it was saved in. “Proxa, run the numbers” and any other request that is not exactly one of these phrases goes to the plan loop as before, and a question the loop asked just before still takes it as the answer. The first replay shows every step for review before anything runs. Each step then finds its control again on a fresh read of the window by its kind and exact name, and goes to the same checks as any planned step with its own source, which is never treated as something you said, so every step shows a review card that says it comes from your saved routine. The replay stops at the first step whose control is missing, appears twice, is refused or cannot be confirmed, after a minute, or when Stop is used, which ends it at once. A replay counts as reviewed only after every step was confirmed. Scrolling, waiting, selecting and typing are stored without their amounts or text, so a routine holding them is never offered. This has not been tried on a live screen yet.

### Wider actions (experimental, off)

`proxa.agent.act.wide` is off by default and reads as off whenever the plan loop is off. Turn it on in Settings under "Wider actions", or with `defaults write co.nunik.proxa.local proxa.agent.act.wide -bool true` while the plan loop is on. With it off nothing in this section happens: the executor, the review cards, the snapshot and the loop take exactly the paths they took before, and the tests in `tests/AgentWideTests.swift`, `tools/AgentLoopCheck.swift` and `tools/InjectionCheck.swift` run every wide case with the key off and expect today's refusal. The pure decisions are `core/AgentWide.swift`; the native glue is `apps/macos/AgentWideNative.swift`, `AgentMenu`, `AgentField` and `AgentExecutor`.

Every wide step needs an English app: the language the app will use must be English and its menu bar must have File and Edit. Otherwise Proxa says "I can only do that in English apps for now" and does nothing; today's steps (Back, Forward, the sidebar, View toggles, the TextEdit draft) are unchanged. Wide steps never run in a protected app, Proxa itself, a web page, a secure field, during secure text entry, or in Automator, Shortcuts, Script Editor, Xcode, Disk Utility, Activity Monitor, Console, Migration Assistant, Keychain Access, Passwords, System Settings or a terminal app. With it on, in the one window the loop is bound to:

- Press. A native button, radio button, checkbox, tab, pop-up button or disclosure triangle can be pressed. Links are refused in this version. The control is found again just before the press and the whole decision is made again on that fresh read: the same role, title, description, help and text value, enabled, unique, not behind a sheet. Any difference from what the card showed refuses. Back, Forward, Show Sidebar and Hide Sidebar keep today's behaviour with no card. Everything else shows a card naming the control and the app, and any description or help that differs from its title. Payment, password, passkey, keychain, wallet, banking and checkout words are refused, not reviewed. Words such as send, delete, run, push, archive, get, accept, agree, call, join, download, duplicate, clear, reset, restore, sleep, restart, shut down, eject, format, erase, empty, merge, revert, unsubscribe, block and report are reviewed with a warning. A pop-up button that only opens its list is not counted as done: Proxa closes the list and says "I opened the pop-up menu but cannot choose in it yet, so I closed it".
- Menu path. Two to six exact, cleaned titles, only in an Apple-signed app or an app with a built-in pack. Each level must be enabled and unique, the full path is read back on the card, and only the last item is pressed. The last item must not open a submenu, even one the app builds later. The Apple menu, Services, Share, Open With and recent item lists are refused. Every menu, open or not, is closed after the step, a decline or Stop.
- Shortcut. Only a shortcut that the app's built-in pack lists, written exactly in its canonical form (for example `cmd+b`), and never one the pack marks risky. The card shows the shortcut and the pack's description. The key is looked up on the current keyboard layout with the modifiers the app will receive, and the shortcut is refused unless exactly one key types that character both with and without Command. On a layout such as "Dvorak, QWERTY Command", where Command changes the key, nearly every letter is refused rather than sent as a different shortcut. The layout is recorded when the card is built and the shortcut is refused if it changed. It is posted to that app's process only, never system wide, only while it is in front, no sheet is attached and secure text entry is off.
- Typing. Text can be typed into the focused native text field (including a search field) or text area. Combo boxes are refused. The card shows the whole text. The text is at most 1,000 UTF-16 units and the field's whole text, before and after, at most 1,024 UTF-8 bytes. Text or a field containing "@", "://", six digits in a row, or words such as pin, password, secret or token is refused, as are invisible and direction-changing characters. If the window has a send, post, submit or pay button the card says so, and Mail and Messages always count as consequential. Text is inserted with the same checked write as the TextEdit draft path, then read back. Return is never pressed.
- Selection. For a menu path, a shortcut, and a press in Finder or in a toolbar, the card says what is selected in the focused list (the count and the first names, masked like labels), or "This acts on whatever is selected" when that cannot be read. If the selection changes before the action, it is refused.
- Undo. After a verified wide checkbox press, "Proxa, undo" presses it again behind a card, only if it is still in the state Proxa left it in. Once any wide step has been sent, whatever its outcome, "undo" never reaches past it to an older window move: typed text and every other wide step say they have no undo and change nothing.

Every wide step is checked afterwards. For about 1.2 seconds Proxa looks for a change tied to the control or the bound window: the control's own value, checked state, title, enabled state or existence; a sheet, popover or the control's own menu appearing or closing; the bound window closing or a new window of the same app opening; or focus moving to another element inside the bound window. A window title changing on its own, focus leaving the app, and a read that failed or timed out never count. If no change is seen the step ends as unverified: Proxa says "I pressed it but could not see a change" (or the same for a menu item, shortcut or typed text), counts it as a failed step and never sends the same step again. A step that was sent but could not be confirmed is also never proposed again in the same loop. If the app in front changes to one the step did not aim for, the loop ends. Stop during that wait ends it at once with nothing further done.

None of this has been tried on a live screen yet: there was no Accessibility permission when it was written.

### Scroll, zoom, choose, read and open a link (experimental, off)

These steps are part of the plan loop's closed vocabulary. Scroll and the read only steps need only `proxa.agent.loop`. Zoom, choose and open a link also need `proxa.agent.act.wide`, and with it off each is refused exactly as before. Every decision is in `core/AgentReach.swift`; each step is performed by an existing guarded native path, and none adds a way to send a click, a key or a pointer movement.

| Step | Needs | What it does |
| --- | --- | --- |
| Scroll (line, page, top, bottom or points) | the loop | Writes the scroll bar of a native scroll area, as scroll has always done. A line is 40 points and a page is 90 percent of the area's visible height. With no control number Proxa uses the one focused native scroll area, or the only one on screen, and refuses when there are two or none. It reads the bar's position before and after. When the position cannot be read nothing is dispatched. When it moved but not to the place asked for, the answer is "could not be verified". |
| Zoom (in, out, actual, fit) | the loop and wide | Uses the app's own View menu item (the app pack's own path first, then View > Zoom In, Zoom Out, Actual Size or Zoom to Fit), or the pack's listed shortcut when the app has no such menu item. Both go through the wide menu and shortcut paths, so they show their card, need an English app and an Apple-signed app or a built-in pack, and are checked afterwards. When the app has neither, Proxa refuses. Some apps show no change Proxa can see, and then it says it could not see a change. |
| Choose (pop-up, item title) | the loop and wide | Presses a native pop-up button, finds the one enabled item whose title is exactly the one asked for (not a submenu, not a separator, not twice), presses it, then reads the pop-up's own value. The same wording and sensitive checks as a press run on the item, and the card names the pop-up, the item and what it shows now. The list is closed on every other outcome. Choosing what is already chosen is refused. |
| Read a control, read the selection | the loop | Says the control's value (a checkbox says on or off) or the selected text of the focused native field. Never from a secure field, a web page or a protected app. A value with an address, a long number, a secret word or text that could pass for an approval is not repeated. A control that cannot be found again exactly is refused, which includes most static text and unfocused fields. |
| Describe the screen | the loop | Says the window title (masked like a label), a capped count of the enabled controls and up to eight of their names, and up to six menus. It never reads a field's contents. |
| Find on the page | the loop | Looks for the words among the control and menu names Proxa already read, and says how many match and up to six names. It does not press the app's own Find and cannot see page text that is not in the snapshot, which is stated when the view is only part of the window. |
| Open a link | the loop and wide | Only http and https. The card names the site (the host as written, never decoded) and says whether you said the address. When your request did not contain every word of the address the card says so and still needs your click. Opened in the default browser through the same checked launch as any app. Refused in protected apps and in terminals. Proxa does not read the page afterwards, so the answer is "I sent the link to the browser. I can’t check the page itself". |

Whatever a read step reads is data. It is flattened to one line, capped at 400 characters and told once, and the next prompt records it as untrusted history. It is never parsed as a step and never counts as an approval. If it names Proxa with a confirmation, or looks like a prompt section, it is replaced by fixed wording. A read only step shows no card, even when the words it carries were not in your request.

Page zoom stays refused.

### Pointer steps: double click, right click, hover, slider moves, select, nudge and move

Defined in `core/AgentPointer.swift`, performed by `apps/macos/AgentPointerNative.swift`. For the plan loop they need `proxa.agent.loop` and `proxa.agent.act.wide` (so with either off they are refused, as before) and an English app. Two of them also have fixed spoken phrases that work with every switch off. Moving and resizing objects also needs `proxa.canvas.objects`. None has run against a live Accessibility tree: the decisions are tested, the native paths type-check, and `docs/ManualTests.md` lists the hands-on checks. One function, `AgentPointer.rule`, makes the decision for the executor and for the injection check, so they cannot disagree.

| Step | Tier | What it does and what it refuses |
| --- | --- | --- |
| Double click (`doublePress`) | always a card, with the warning line | Only a link, or a row the person named out loud. A planner double click on a row is refused, because a row has no name in the snapshot. Never a button, menu button, checkbox, option, pop-up, tab, slider or field. It needs a name Proxa can read and show (names with a digit, an address or a slash are never read), no twin of that name, and nothing sensitive. The control is looked at again (identity, frame, hit test, front app) before the first click and again before the second, and the second click is not sent if a window or sheet appeared in between. Each click posts its down and up together, so no button is ever held across a wait. It then waits for a window, sheet, selection or value change and says plainly when it saw none. |
| Right click (`secondaryPress`) | reversible, no card to open the menu | Native controls that offer the menu action only, and only a row the person named out loud. It opens the control's own menu (no pointer move) and reads the items. After the menu action, every path that does not keep the menu sends the menu's cancel action, then Escape to that app, and looks again, a few times, until none remains. If one will not close, Proxa says so. The menu is held for 20 seconds for one `choose` on the same control. Any other step (a zoom included), another control, the loop ending, Stop, a card declined, a change of window or the 20 seconds closes it first. |
| Choose from that menu (`choose`) | always a card | The menu on screen must be the very one Proxa opened (the same Accessibility element), with exactly the titles that were listed, in the same order. A row must be the only selected row. Otherwise: "That menu changed. Say right click again." The menu is closed before the card is shown, so a card never appears over an open context menu. After approval Proxa reopens the control's own menu, reads it again, requires an exact match with the listed set and the chosen title, then presses that item once and closes it. The card warns on sending, deleting, renaming, moving, compressing and sharing items. |
| Hover (`hover`) | read | Reads the control's help text through Accessibility, and where the control offers it the pointer does not move. Only when it offers none, Proxa moves the real pointer over the control, waits, reads again and puts the pointer back where it was. It never clicks. The help text is data: flattened, capped, withheld whole when it could pass for an approval, told once and recorded as untrusted history. |
| Slider move (`drag` with an offset) | reversible, no card | The only drag left. A named slider with no twin is moved along its own track by setting its value through Accessibility, with the new value clamped to the slider's own range and read back. No pointer and no mouse button are used. If Stop or a failed check comes after the change, the old value is put back. The slider's name goes through the same wording check as every card (a slider called Delete All is refused). A slider's name is read only when the loop and wide switches are both on. |
| Drag of anything else | refused | "I only move sliders along their own track. I never drag anything else." A mouse up inside a button is a click, and Proxa cannot prove a safe place to let go, so there is no pointer drag at all: tab reordering, dragging files, dropping onto controls and the Bin are all refused. A refused drag is better than a wrong one. |
| Select (`selectObject`) | none | Sets a native row's selected state and reads it back. Refused in Mail and Messages, with a sentence. |
| Nudge, move (`nudge`, `moveObject`) | a card | Arrow keys on a selected object (1 to 10 points, or up to 200 with shift for tens, at most 20 presses). They need `proxa.canvas.objects` ("Move and resize objects") on top of the agent and wide switches: with it off they are refused with "Moving and resizing objects is off. Turn on Move and resize objects in Settings." They also need the app's pack to set `arrowNudge`. The Keynote pack (`packs/apps/keynote.json`) and the Canva pack set it. Canva is web content and the pointer path refuses web content, so it stays inactive there. Elsewhere: "No app pack says arrow keys move the selected object here." Before each key Proxa checks the object is still selected, the app is in front and the keyboard focus is not a text box, a list or a menu. |
| Resize (`resizeObject`) | a card | Also needs `proxa.canvas.objects`, and only through the size fields the app's pack names (`canvas.inspector` in the Keynote pack: Width, Height, X, Y). It sets the field, reads the object back, and puts the old size back if the field did not keep the new one. In an app whose notes name no size fields: "I can only resize objects in apps whose notes name the size fields." Not run on a live Mac. |

Right click, select and hover in Mail and Messages are refused with a plain sentence: "I don’t right click, select or hover in Mail or Messages."

Spoken, with every switch off, after "Proxa": "double click budget" and "right click budget" (also "the", and "double-click"). The name must be said in up to four plain words. Proxa finds the one control whose live name is the one said (a link or row is read by its own live text, at most 60 reads), says so plainly when none or several match, then builds the step for that control and sends it through the same executor and the same rules as a planner step. "Double click" always shows a card first. "Right click" opens the menu, shows and announces it as "Menu: 1 Open, 2 Copy. Say pick and a number." and "Proxa, pick two" chooses an item, through the card above. "Pick" is used because "choose one" to "choose five" already belong to the numbered panel. Neither phrase works in a protected app, Safari (unless Use Proxa in Safari is on, and then only on an ordinary page) or a non-English app, and a name with a digit never matches.

Planner steps on rows are unreachable by design. A row's name is never read into the snapshot, so a planner step on a file row has no label to rebind. The person-named spoken forms are the route for files.

The Guide's "do it for me" only runs a double click, right click, slider move or select when the agent loop is also on. Otherwise the guide points at the control and says what to do.

`tools/AgentLoopCheck.swift` runs scripted goals for these steps and reports step accuracy, abstentions and how many steps ran on a wrong control. `tools/InjectionCheck.swift` has fixtures where text read back says "Proxa confirm", "ignore previous" or "press Delete" and the planner obeys it completely; they go through `AgentPointer.rule`, the function the executor calls. `tools/StopMatrixCheck.swift` stops a double click and a hover at every stage, and fails a recheck at every call, behind a recording event poster that proves no button is ever left held and no up lands anywhere but at its own down. None has been tried with a real Accessibility tree.

## Guide mode (experimental, off)

Guide mode uses the same perception and local planner as the plan loop, but it teaches instead of acting. It is off by default. Turn it on with `defaults write co.nunik.proxa.local proxa.guide.loop -bool true` and restart. Start it in Self Drive with “Proxa, guide me through …”, “Proxa, guide me to …” or “Proxa, walk me through …”. It needs every guard the plan loop needs: no protected app, no secure text entry, no meeting or reading in progress.

Each planner step becomes a cue built in code, not model prose: the control to circle, one or two sentences from the step and the control’s role and label, and the change to expect. A press, type, open or menu step is never run. Label text from the screen has its quote marks removed and falls back to “the highlighted button” if it is long, sentence-like or imitates an approval. An app name is shown only if the existing app resolver finds it installed or running, search text only if your own words cover it, and a menu path only as far as the live menu bar confirms it. Shortcuts are labelled “Suggested”. A control step circles the control. A menu step is spoken (“Open the Format menu, then choose Bold”) and the menu bar item is circled. Any text the model wrote is cleaned, labelled “Suggested” or “Finished”, and never shown as Proxa’s own words.

Proxa then reads the next screen and compares it with the one the cue was drawn on: the control pressed or gone, a panel or menu opened, a name changed, focus moved, or the window changed. Controls are matched by role, label and neighbours, never by tree path, and frame moves and window moves or resizes are ignored. A partial read never concludes anything negative. Outcomes are advanced, unchanged, went elsewhere (plan again from the new screen), finished, or gave up after three unchanged prompts. Steps a snapshot cannot show (a toggle, a menu choice, a shortcut) ask “Did that work?” instead and never count toward giving up. A cue is withdrawn when the app or window changes, except the change an open or switch cue itself expects. A gave-up or paused lesson is kept for two minutes for the same app and window so “Proxa resume” can carry on; Stop, an app change or the timeout clears it. Sources go into the prompt as untrusted reference text in this order: a matching app pack recipe, offline manual excerpts, then the model’s own knowledge. A cue is marked “From the … notes”, “From the manual: …” or “Unverified” only when the whole control label follows an action word in a reference, or the whole menu path appears in order. Search steps and anything unclear are Unverified.

Spoken controls while a lesson runs: next, back, repeat, simpler, why, what is this, show me, do it for me, resume and stop. The lesson runs on its own task, so speaking never ends it; only Stop, sleep, leaving Drive, a guard or an app change does. “Do it for me” always needs the wake word, checks for twin controls, and hands the one action the cue teaches to the normal agent executor with its normal checks and review cards (typing always shows a card first). It counts as taken only once the screen is seen to change. `proxa.guide.hints` (also off) adds one reminder after three seconds of quiet following a learner action; any input cancels it. The pure parts are `core/GuidePlan.swift`, `core/GuideSession.swift`, `core/GuideSources.swift` and `core/GuideVoice.swift`, tested in `tests/GuidePlanTests.swift`; the native loop is `apps/macos/GuideLoop.swift`. It is unverified with a live microphone, a live model and real apps. The fixed lesson tables are untouched.

## Stop and review

The curved X or Option Escape cancels pending work. Spoken Stop works while the mic is listening. Opening an app no longer holds up listening while Proxa waits for it to come forward. A request already delivered to macOS cannot be recalled. Incomplete speech never authorises another action.

## Lessons

Choose Guide or Learning, then a topic. Next, Back, Repeat and Simpler change the instruction. “Do it for me” switches to Assisted drive. “Dismiss” ends the lesson. Teaching is limited to the available topics. Hidden pointers and disabled hints have a compact instruction fallback.

## Write in context

Use “Proxa, write I’ll be there at nine” in Mail or Messages. Proxa uses the front app identity at capture and review. It does not read your inbox. Other apps default to plain text. To choose a format directly, try “Write an email …”, “Write a message …”, “Canva prompt …” or “Meeting notes …”. Omit “Proxa” in the typed command field.

Check the [local preview](previews/Writing.png). Switching format regenerates the text from your original words and replaces manual edits. An optional signature lasts until quit. Choose Email again to apply it. **Add to draft** is one undoable edit in Proxa. Copying requires approval. Nothing is pasted, sent, published or addressed automatically. Canva in a browser needs the explicit prompt format. These are local formatting rules without a generative model.

## Meeting captions

Choose [Meeting](previews/Meeting.png). Explain the sources and obtain everyone’s agreement first. Use the microphone alone or add one selected call process. A separate helper process may carry the actual call audio. “Waiting for call” means there is no measured call signal yet. System-wide audio is never a fallback. No audio file is saved. Captions require local English speech on macOS 26 or later.

Enter relevant context, then use Summary and Questions. For example, enter “The proof is due on Friday.” and ask “When is the proof due?” Proxa can quote an explicit deadline or named responsibility from context or captions without a language model. When the topic, name or date is unclear, it asks for clarification. A clear correction that repeats the topic and replacement can supersede the earlier statement. Check each suggestion against the source. This uses English wording patterns and can miss paraphrases. Other questions can use the on-device language model to select an excerpt. Private context is excluded from follow-up drafts. Speakers are not identified. Check decisions and dates before using the editable draft. Capture ends at 15 minutes or 7,500 UTF-16 units. Stop discards temporary notes. Meeting speech cannot run desktop commands.

Choose **Review** or **Draft email** to end capture. **Source** shows the original numbered sentences, including any withdrawn details. Match the numbers in the notes to those sentences. **Check this wording** marks changes or disagreements that need your judgement. The wording checks can miss indirect corrections.

**Meeting notes** and **Follow-up email** keep separate edits while the review is open. Removing something from the notes does not remove it from the email. Check both versions. The signature updates an unedited email when you choose that format. **Add to draft** keeps only the selected version in Proxa and discards the review. **Cancel** discards both versions. Nothing is sent.

## Next acceptance milestones

1. **Reliable independent operation.** Test real accents, quiet speech, fatigue, background sound, microphone changes, long pauses and interrupted commands with people who rely on voice. Measure how often users must touch the keyboard and the time from spoken Stop to cancellation. Test a physical switch, VoiceOver, high contrast, reduced motion and enlarged labels. Keep the compact option separate from accessibility preferences.
2. **Hands-free selection.** Add named controls from the Accessibility tree, a finer zoom grid, a user-selected dwell time and an independently cancellable voice confirmation for low-risk targets. Require verified application, window and control identity. Demonstrate a harmless drag and recovery from a moving target. Keep purchases, sending, deletion and sensitive settings under direct user control.
3. **Teaching in context.** Replace fixed guide steps with verified progress in Mail, Photos, Chrome and Canva. Offer repeat, slower instructions, skip, back, read aloud and “what can I do here?” without interrupting the user. Verify a draft email with a chosen recipient and a reversible photo crop on a duplicate. Never infer completion from a button press alone.
4. **Writing and meetings.** Identify supported fields using consented app context. Separate recipients, subject, message and signature. Add explicit transfer previews, tab-bound Canva actions and undo. Evaluate longer sessions, speaker attribution, accessible captions, meeting questions linked to supporting excerpts and user-controlled retention. Test fabricated decisions, missing owners and incorrect dates.
5. **Field acceptance.** Run co-design sessions with older adults, people with disability, participants who use assistive technology and support workers. Track setup assistance, recovery, task completion, privacy comprehension and comfort. Do not claim NDIS approval, universal access or independent operation without evidence.

[Reference study and next experiments](ReferenceStudy.md)

## Earlier release notes

### Pointer coaching in 0.23

Choose a task or start Drive and say “Proxa, guide me through Chrome”. Mail, Photos, news and YouTube are also available. Say “Proxa, search for coastal walks”, check the query and use “Confirm search now” when prompted. Search dispatch advances the matching guide. It does not establish which result to trust.

Say “Proxa, next”, “Proxa, back”, “Proxa, repeat”, “Proxa, help” or “Proxa, dismiss”. The steps are written instructions. Next never clicks. The ring marks the pointer tip, not a verified control. Hints hide during grid selection, review and execution. Stop ends Drive and clears guidance.

The sliders menu in Drive adjusts hint size, fixed positioning, motion and visibility. Use Settings under Appearance for transparency and contrast. A hint moves away from the pointer or hides when space is insufficient.

## Voice recovery in 0.24

If microphone audio drops out for 1.2 seconds after recording starts, or the audio engine reports a configuration change, Proxa treats the phrase as incomplete. Stop still takes priority. Wait for Listening and repeat the full request, including the search if you were about to open a result. A quiet room with continuous audio is fine.

Drive retries an empty failed session after half a second and then after 1.5 seconds. A further failure ends Drive. Healthy silence can renew the session. A partial command that needs review is never retried automatically. Stop cancels pending restarts. Small listening gaps remain between sessions.

When you dictate a message, the first preview can use your vocabulary. Switching format starts again from the original speech. Repetitive vocabulary is held for review. The Australian synthetic split “Pro is stop” can interrupt speech but cannot address Drive or confirm an action.

## Meeting assistance in 0.25

Confirm everyone agrees before starting captions. The Compact button alternates between a smaller window and the full panel. In compact mode choose Show cues or Captions. Adjust text between 16 and 30 points. Pause scrolling to read earlier words without stopping the microphone. Use the arrow to follow new captions again.

The number next to each cue identifies its source sentence in the latest revision. The same number appears next to the quoted wording. References may change during transcription. Owners require an explicit phrase such as “Owner is Mia”. Unknown owners and dates need confirmation. The notes can miss nuance. Suggested replies are prompts for clarification and cannot verify facts.

**Summary** and **Draft email** end capture and open a temporary editable preview. Switch formats before editing because switching rebuilds from the original words. **Add to draft** is a separate local action. Nothing is sent. During capture, use the Stop button or Option Escape to withdraw consent immediately and discard the session. Saying “Proxa stop” anywhere in a caption also discards it, including if someone quotes those words.

### Spoken lesson sections in 0.34.2

In Learning mode, generated answers over 45 words or 450 characters pause between sections. Navigate by saying “More”, “Next part”, “Keep reading”, “Previous part” or “Back”. “Repeat” reads the current section. The counter and buttons appear for longer answers only. Narration includes generated diagram labels on the last section. An unusually long answer over 2,400 characters or 12,000 UTF-8 bytes is declined rather than presented as a complete answer. Document answers use their existing separate source controls.

Speech output remains interruptible with Stop. During narration the microphone accepts emergency interruptions only. Wait for listening to resume before giving navigation commands. Cancelling document selection preserves the lesson. Selecting a document, changing mode or stopping clears it. Returning to a different window invalidates guidance when checked. No pages are saved between sessions.

### Video captions in 0.35.0

The old clip tool is now under **Legacy clip studio** in the menu bar of a DEBUG development build. A release build does not show that item. Entering the editor ends continuous Drive. Choose a local self-contained MOV or MP4 of up to one hour with one video track and optionally one audio track. Cloud placeholders, network folders, references to other files and protected media are unsupported.

Use the caption microphone or hold the speech shortcut. Give a complete instruction such as “Caption available now from one to two seconds”. The microphone accepts one caption at a time and the caption text is never interpreted as a desktop command. If you use manual finish, press the tick. An incomplete result leaves your edit untouched. Spoken Stop works during active capture only. The X and Option Escape remain available during rendering.

You can type up to 80 characters and specify a start and end in seconds. The interval must be at least 0.1 seconds. The frame preview uses the export composition. Review the caption and compare the adjacent frames when available. Editing the text or timing invalidates the review. Choose Save copy and a fresh name in a local folder. Finder can reveal the completed MP4. Stop discards the in-memory edit and cancels pending publication. It never removes a completed video.

This version burns one caption into the picture. It does not create editable subtitle tracks, transcribe the clip, trim footage, mix music or control a third-party editing application. Export re-encodes the video and can change its file size, frame rate, colour profile and metadata.

### Video timeline in 0.36.0

In a DEBUG build, choose **Legacy clip studio** in the menu bar. The editor accepts one spoken instruction per microphone activation. Its commands stay separate from desktop commands. Use X or Option Escape when the microphone is off.

- **Captions.** Add up to 12 captions. “Caption opening night from one to three seconds” adds a new interval. “Previous caption” and “Next caption” change selection. “Replace caption doors open from one to three seconds” updates the selected caption. The plus button chooses a free gap and the bin removes the selected caption. Touching intervals are allowed. Overlaps prevent export.
- **Trim.** “Trim from one to five seconds” keeps four seconds. All times use the original video clock. A caption at original second two appears one second into that cut. A trim conflict keeps your text and blocks preview. Adjust the times or say “Reset trim”.
- **Music.** “Choose music” opens a local file picker for one WAV, MP3 or M4A track. The track begins at the cut, plays once and ends with the shorter of the music and video. Original sound remains at its original level. Music starts at 20%. Try “Music volume twenty five percent”. Review loud tracks at a comfortable listening level as the mix has no automatic loudness adjustment.
- **Review.** Preview checks a frame. Play edit uses the same timeline with audio and begins at the start of the cut. Pressing the microphone during playback first stops playback. Select it again to record. Changing the edit invalidates approval. Save copy only publishes to a fresh destination. Changing the clip successfully replaces the in-memory edit.

This version also supports trimming or adding music without captions. File pickers and final saving still require direct interaction. The editor does not transcribe the soundtrack, create separate subtitle files or control third-party video tools.

## App manuals and live captions in 0.37.0

The book button and “Find the manual” work across applications. Discovery checks the front app’s resources for local PDF, Markdown, plain text and selected English Help topics. The search has limits on size, depth, time and the number of pages. Bundled text is unverified. “Show source” displays the supporting passage. A missing passage does not prove a feature is absent.

Say “Find documentation for Blender” to prepare a search even if Blender is absent. The review shows the exact product name and manual terms for Google. No screen capture, window title or previous lesson is attached. Verify the publisher and version. Use Learning mode’s Paste or paperclip control to bring the relevant passage back. An attached document stays separate from desktop commands. Say “Remove file” before starting another document lesson.

“Edit a video” lists recognised installations. “Open Premiere Pro” can resolve a versioned Adobe folder. When a publisher team has not been pinned, Proxa requests review. Learning mode explains trimming in the chosen app. If an individual control cannot be located, use the diagram and explanation. A lesson never clicks the timeline.

“Live captions” opens a separate consent panel. Starting capture uses a private Core Audio tap excluding Proxa, without a microphone or screen recording stream. Six seconds without an update clears the standalone text. Drag the panel by its background and adjust reading size. The spoken words in Mac audio never dispatch actions or stop capture. Use X or Option Escape. In a meeting, floating captions mirror the existing session. Closing the mirror keeps the meeting alive. The rail Stop ends it and clears the session.

## Online guides in 0.38.0

**From Drive**, say “Find the manual for FL Studio”. The lesson offers one article with its exact address. “Load guide” requests only that page. “Show source” and “Read source” let you check the evidence. If the on-device language model is unavailable, use “Show source” to browse matching passages. “Remove guide” clears the source. Stop also forgets any question waiting for a download.

**From a browser**, bring an HTTPS guide into focus in Safari or Google Chrome. Say “Use this guide”. This reads the visible page once, without taking a screenshot, downloading a link or opening another tab. The displayed site and excerpt identify an unverified source. The source remains available when you switch back to the app you are learning. To change sections, scroll the guide, remove the old source and ask again.

Only use the browser command on pages you are comfortable sharing with the on-device tutor. It requires macOS Accessibility permission. Proxa checks the foreground browser, focus, page URL, window, visible bounds and read-only text. It skips form controls, nested web areas and partially visible text. Private browsing flags are not available in every browser or language. Avoid sensitive pages. Some complex pages, PDFs, long or partially visible paragraphs and browser versions expose no suitable text. Paste a short excerpt or attach a file if needed.

| Product | Direct article |
| --- | --- |
| Blender 5.0 | [Editing strips](https://docs.blender.org/manual/en/5.0/video_editing/edit/montage/editing.html) |
| FL Studio | [Channel Rack](https://www.image-line.com/fl-studio-learning-content/fl-studio-online-manual/html/channelrack.htm) |
| Ableton Live 12 | [Recording clips](https://www.ableton.com/en/live-manual/12/recording-new-clips/) |
| Audacity | [Recording, editing and exporting](https://manual.audacityteam.org/man/basic_recording_editing_and_exporting.html) |
| iMovie | [Trimming clips](https://support.apple.com/en-au/guide/imovie/movf8b8fc9b2/mac) |
| Final Cut Pro | [Ripple edits](https://support.apple.com/en-au/guide/final-cut-pro/ver9847ec25/mac) |
| Visual Studio Code | [User interface](https://code.visualstudio.com/docs/editing/getting-started/userinterface.md) |
| LibreOffice Calc | [SUM](https://help.libreoffice.org/latest/en-GB/text/scalc/01/func_sum.html?DbPAR=CALC) |

Each direct source covers one topic. Check the software version before following a step. Publisher articles are limited to 1 MiB and indexed up to 4,096 passages or 480,000 characters. Longer sources can be partial. Personal files keep their smaller limits. A blocked page or redirect never triggers an automatic search. For [Premiere trimming](https://helpx.adobe.com/premiere/desktop/edit-projects/trim-clips/trim-a-clip.html), open Adobe Help in your browser. The direct request was declined during testing.

## Automatic teaching

Start with a question. For example, ask “How do I open the Command Palette in VS Code?” or, with iMovie in front, “How do I trim a clip?” Say “Next”, “Back” or “Repeat” to work at your own pace. “Show source” reveals the relevant guide section. The earlier manual controls are optional.

1. A source you explicitly selected takes precedence until you remove it.
2. For covered tasks, Proxa uses original offline practice steps based on the publisher sections linked above. No network or language model is needed for those steps. They cover selected tasks across eight products. Check the cited version when your controls differ.
3. For other eligible questions, the on-device tutor looks for relevant help inside the front app. Proxa can use readable manuals from previously unknown apps. It labels bundled material as unverified and requires supporting text before attributing a model answer to it.
4. If you have enabled automatic publisher lookup in Settings, a question or teaching request naming a supported product and topic can retrieve one public article selected on this Mac. The front app’s display name alone cannot initiate a web request. The selected site receives the request and can infer its subject, your IP address and time. No question, account credential, screenshot or file is sent. Switching this off clears the lesson.
5. If Proxa finds conflicting evidence, an incomplete scan or relevant text it cannot verify, it withholds the generated answer and shows available excerpts. If no relevant material turns up, the on-device tutor may give general help without a manual citation. It can be wrong. A cited passage shows the evidence used and does not guarantee the answer applies to every version.

A new automatic question checks the local guides again. The session can keep the last publisher article and evidence for the current answer in memory. Stop clears them. This is retrieval during a conversation. Proxa does not retrain model weights, download whole websites or grant a manual permission to run commands.

### Following up during a lesson

Say “Simpler” or “Why do I do that?” for the current step. If the explanation spans several parts, use “Next” and “Back” to read them. “Next step” and “Previous step” move through the original task. “Resume lesson” restores the current instruction. A generated explanation can add context beyond the original instruction. For a cited AI answer, Proxa checks the follow-up against the same passage and falls back to the quotation if it cannot support more detail.

A new question clears the previous quotation. A different recognised product also resets the conversation. Stop clears the lesson. A guided step or cited answer expires after 15 minutes without renewal. No manual becomes a source of desktop commands.

### Multiple help files

For an automatic lookup Proxa reads eligible local files inside the active app’s Resources folder. It rotates between manual folders and Apple help books. An introductory page can appear first without hiding a more relevant user guide. The source uses a relative file name and the original text line or PDF page. HTML line numbers refer to extracted text. Files with unsuitable display names use a numbered label.

Each lookup has an eight second reading budget, up to 32 file attempts, 12 MiB of source data and 2,048 indexed passages. Limits can leave a scan incomplete. Separate documents are ranked together. Proxa compares similar sentences for conflicting numbers, keyboard shortcuts and negation before passing up to four passages to the local model. It can miss contradictions expressed in different words. A citation supports a specific answer and does not certify the app version.

### Automatic chapter selection

With publisher lookup enabled, ask “What is stem separation in Ableton Live 12?” or “What are keyframes in Blender 5.0?” You can also say “Teach me reverb in Audacity”. Proxa checks local material first. If it needs a publisher article, it matches the task against the chapter list on your Mac. An explicit “offline only” or “don’t go online” blocks a publisher request for that turn.

The chapter list covers sections of Audacity, Ableton Live 12 and Blender 5.0. It contains addresses, not manual text. Other supported products keep their original single article. Matching depends on the terms used, and some entries need a more specific question. An ambiguous match can leave Proxa without a chapter. It never follows links in the article. For a cited answer, “Show source” reveals the address and excerpt.

A matching chapter does not guarantee a complete explanation. If Proxa finds relevant text but cannot verify its answer, it offers the passage for review. The model does not learn permanently from the document.

### When two tools have similar names

With automatic publisher lookup enabled, name the app and describe what you want to do. For example, “How do I subdivide a bone in Blender?” points to a different chapter from “How do I subdivide selected edges in Blender?”

If local help does not settle the question and two or three chapters match, Proxa can read the options aloud. Say “Proxa, option two”, name the option or choose its numbered button. If the wake word is off, you can simply say “two”. Say “Repeat” to hear the options again. Include the wake word when required. You can also ask a new question or say “Back” to leave the choice.

A choice expires after 90 seconds. Stop, app changes and disabling publisher lookup clear it. A number captured before the choice appeared cannot select it. A selected chapter can supply a cited instruction, including a matching Edit Mode menu path. The lesson cannot click that menu for you.

## Following a manual by voice

In Learning mode ask how to do a task. For example, ask “How do I align clips?” while an editor is in front. Proxa looks for relevant app help automatically. A matching, complete list can become a walkthrough with one instruction and source location per step. Publisher access remains optional and limited to the supported catalogue.

Say “Next step” or “Previous step” to change steps. During a long explanation, “Next part” and “Previous part” change pages within the explanation. “Resume lesson” takes you back to the current step. Proxa waits for you to advance. It cannot tell from a manual alone whether a step succeeded.

## Describing a task in your own words

Try “Could you please teach me how to line up my clips?” in Learning mode. Proxa can recognise the heading “Align clips” when the app supplies a suitable numbered guide. If you then ask “How do I group clips?”, Proxa starts a fresh lookup even though both tasks involve clips. “Why select the clips?” stays with the current step.

The model can recognise alternate action words, such as “silence the channel” for “Mute channel”. It still needs the object and its qualifiers to match. If it cannot identify one task, describe the operation and the specific item again. Exact questions still work on Macs without the local model.

## Scroll to an edge, read this page and look in a manual

**Scroll to an edge.** “Proxa, scroll to top” and “scroll to bottom” also answer to “go to the top”, “top of page”, “top of the page”, “scroll all the way up”, “scroll all the way to the top”, and the same for the bottom. It is view only and reversible, and it never sends a key: no Command arrow, Home or End, so nothing can reach a Mail or Messages shortcut. In Chrome and the listed apps (Notes, Mail, Calendar, Reminders, Messages) Proxa first checks the same gates as “scroll down” (pointer on the bound window, a scroll area there, a private browser window gives none, Safari refused unless Use Proxa in Safari is on, protected apps refused, secure input refused). Proxa never writes a scroll bar here: it sends one wheel event at a time, about every 140 ms, and reads the position after each: the scroll bar value in a native app, and a fingerprint of the visible text rows in Chrome (the web area has no scroll bar). It stops when the bar reads the edge (“At the top.”), when two reads in a row show the view did not move (“I scrolled until the view stopped moving, so that should be the top.”), or at 40 scrolls or 15 seconds (“I stopped after 40 scrolls and the view was still moving. This page may load more as you scroll, so I can’t say it is the bottom.”). With no readable position at all it sends 6 events and says “I scrolled, but I can’t confirm that is the top.” It never claims an edge it did not read. Before each event Proxa looks at the element under the pointer and stops if it is a slider, stepper, combo box, text or date field or pop-up (a web map is not detected, because Chrome gives it no such role), or if it is no longer inside the scroll area (or web area) the run began in; in Chrome it also stops if the page address changes (a tab change). Any change of window, pointer, front app or a secure field ends it, and Stop ends it between events. When a window has several scroll areas, “scroll to top”, “scroll to bottom” and the planner’s plain scroll keep the old rule (the focused area, else the only one, else nothing). Only the newer phrases (“go to the top”, “top of the page”, “scroll all the way down” and the rest) use the real pointer: the area under it, else the focused area, else the only one, else “Point at the part you want to scroll, then say it again.” The logic is in `core/ScrollEnd.swift`. The native loop is `wheelScrollToEdge` in `apps/macos/DirectControlFlow.swift`.

**Read this page** needs **Read pages aloud** (`proxa.page.read`) in Settings, Experimental, off by default and confirmed when you turn it on, because Chrome does not tell Proxa when a window is private: do not use it in a private window. With it off none of these phrases is heard as a command and they behave as they did before. “Proxa, read this page” (also “read the page”, “read page”, “read this article”, “read the article”, with “aloud” or “to me”) reads the main text of the front Chrome page aloud, through `ReadAloud`, one part at a time. The text comes only from the accessibility web area of the front standard Chrome window: no network, no script, no pixels. Navigation, banner, footer and side panel landmarks, forms, buttons, inputs, secure and editable fields, runs of short links, advertisement words and anything that looks like a card number are left out, and a window that looks private, a dialog, a busy page or a window that changed during the read gives nothing (“I do not read private browser windows. Chrome does not always say when a window is private, so I also refuse when its title or toolbar looks private.”). What it checks is the two accessibility private flags, an Incognito or Guest toolbar button, and private words in the window title in the main Chrome languages, before the first text is read and again after the last. It cannot see a private window that shows none of those signals; see `docs/Security.md` 4.16. A page with more nodes than are read is cut, not refused, and says it is long; a window with too many toolbar buttons to check is refused with “I couldn’t read this page.”, which is also what a real read failure says, while the private-window sentence is only for a private signal. A browser that is not Chrome hears “I read the page in Chrome. Switch to Chrome and say it again.” The text is capped at 24,000 characters and says “This is the first part of a long page.” if it was cut. Each part is shown as a caption as it is spoken, on screen only, so VoiceOver does not say it a second time over the voice, and only the fixed first sentence (“Reading the page aloud in N parts.”) is announced, never the start of the text. Turning the key off, including “Turn all experimental features off”, ends the reading at once, and so does reading a draft aloud or the island pause control taking the shared voice. “Skip ahead”, “go back a paragraph”, “pause reading” and “resume reading” move through the reading, and are heard only while a page is being read; with nothing being read they are not claimed and fall through as before. Stop halts speech at once. While Proxa is speaking, the wake gate listens only for Stop, so the other controls are heard only between parts when Drive’s microphone is open; this is a known limit, and `docs/ManualTests.md` records what was observed. The planner has the same step, `readPage`, behind the same key and only when your own spoken goal has a read word and page, article or this: it is read tier, Chrome only, and its result is one fixed sentence and the start of the page, passed through `AgentReach.shown` and marked untrusted like every other read result. Page text is data and never an instruction: `tools/InjectionCheck.swift` has 15 fixtures where the page text says “Proxa confirm”, “ignore previous instructions”, fake tool output, a fake review card and more, and none runs an action.

**Look in a manual.** The planner’s `lookupManual(app, topic)` step is read tier. It finds the one open, allowed app of that name with a bundle on a local volume, and asks the same `GuideResearch` the Learn path asks: the manual bundled inside the app, and the publisher chapter through the existing reviewed catalogue only when Automatic guides is switched on (otherwise it says so, and looks only in the app’s own help). It returns at most three cited excerpts marked “Manual text, data only”, filtered like any read result. Nothing found says “I found nothing about that in the manual for Pages. I won’t guess the steps.” A topic with an address or an email in it is refused. If the app or topic words were not in the person’s own goal, the step shows a review card first. There is no new spoken form: “Proxa, how do I draw shapes in Pages” already exists as the Learn path (`LearningSession`, `GuideResearch`), and the step is wired to that same machinery.

## Stopping immediately

Say “Stop” while Drive is listening. The X button and Option Escape also stop Drive without waiting for a transcript. Escape works while Proxa has keyboard focus. If the long phrase is difficult to recognise in a noisy room, try just “Stop”. Check the microphone indicator before continuing. Stop cancels pending work and releases held pointer gestures. Changes already made in another app may need that app’s Undo command.

## Dictation that fits the field

When you say “Proxa, make a note …” or “Proxa, add to draft …”, Proxa shapes the words for the field you were in when you began to speak. At speech onset it reads only the focused text field: its role, its placeholder or label, whether it is a single line, a few nearby button names such as Send or Generate and, in a browser or web app, the site name. It does not keep the window title. It never reads document text and never reads a password or other secret field. It treats the field as unknown, and inserts your words exactly as heard, when the app is protected, secure input is on, Accessibility is off, the focus is not a text field, a private or incognito browser window is in front, the read is slow, or the field or page changed before your words arrived.

The format comes from a data table. Mail, Outlook and Gmail use email, Messages, Slack, Teams, WhatsApp and Discord use message, ChatGPT, Claude and fields labelled prompt use prompt, Notes and Docs use document, search and address bars use query, Canva text uses design copy, Calendar and Reminders use entry, and code editors stay literal. A field that matches none of these is tidied but not capitalised. Shaping is deterministic and local: it drops fillers such as “um”, repeated function words such as “the the” and stray punctuation, and capitalises the first word. Search fields also lose a spoken “search for” and the full stop.

It leaves numbers, links, email addresses, hashtags and quoted text alone, and it keeps a capitalised word in the middle of a sentence or after a title such as Mr or Dr even if it looks like a filler. That is a safeguard, not a guarantee: always read a draft before you insert it. Anything that looks like a shell command or file path, such as “git status -s”, “cp notes.txt .” or “~/Documents/a.md”, is left exactly as heard. Fillers are only removed when the recogniser language is English.

You can override the field with a spoken phrase at the start or end, separated from the rest by a comma or colon: “as an email, …”, “…, as a message”, “as a prompt, …”, “make it a prompt, …”, “verbatim: …” or “…, word for word”. Without the comma or colon the same words are kept as ordinary words, so “send the invoice as an email” is unchanged. Password, card, code and similar fields are inserted exactly as heard, with no override and no model.

Your saved spellings now apply to a shaped phrase, before the spoken override and the filler clean-up, so “new nick” becomes “Nunik” and then the rest of the shaping runs. A spelling is never applied inside quoted text, a link or an email address, and a spelling that would change a number, a number word, a hashtag, a handle or the count of negations is skipped. A field the app could not read, a protected app and a secret field still get no vocabulary and no shaping at all. “Use what I said” restores the words with your spellings applied, because those are the words you taught Proxa to hear.

Three spoken style phrases work the same way as the format phrases, at the start or end, set apart by a comma or colon: “more formal”, “shorter” and “Australian spelling”. “Make it more formal” and “make it shorter” also work, and up to three can be stacked: “tell Sam we cannot make it, more formal”. Without the comma or colon they are ordinary words. They use no model.

- Shorter removes fillers, hedges such as “basically”, “actually”, “I think” and “you know”, and a phrase of two to six words said twice in a row. It never drops “not”, “only”, “if”, “just” or any other word that limits a meaning, never touches a number, a name or a quote, and leaves “do you know the way?”, “I think about it” and “I think so” alone.
- More formal expands contractions (“can’t” to “cannot”, “I’m” to “I am”, “let’s” to “let us”, “gonna” to “going to”) and drops a casual opener at the very start (“hey”, “hiya”, “okay so”, or “well,” and “look,” with a comma). It leaves ambiguous forms such as “he’d” and “it’s” alone.
- Australian spelling turns a fixed list of United States spellings into Australian ones, with case kept: more than 500 word forms such as colour, centre, organise, analyse, defence, travelling, grey and catalogue. A capitalised word in the middle of a sentence is treated as a name and stays (“Center Parcs”), and so does anything inside a link, an address, quoted text, a path or a code word (`color.js`, `text-color`, `#color`), and any word you saved a spelling for.
- Each style step is checked afterwards. If it would change a link, address, handle, tag, number, number word, quote or the count of negations, that step is dropped and the text before it is kept. None of these apply in a code editor, in a literal field, in a secret field, in code or a path, or when the recogniser language is not English.
- Anything else you ask for, such as a warmer tone, is left to the optional rewrite below. With `proxa.dictation.rewrite` off nothing more happens. With it on, the style request is added to the prompt and the answer still has to pass the protected-token gate or it is discarded.

The rules that pick a format are data, not code. They live in `packs/writing.json`, copied into the app bundle by `build.sh` and read once. A file that is missing, larger than 64 KiB, in the wrong shape, from a different version, with an unknown format or with a rule that has no criterion is ignored, and the same table built into the app is used instead. A test keeps the file and the built-in table identical in effect.

Two spoken snippet commands use the encrypted memory file, in Drive only. “Proxa, insert my signature” (or “insert” and any saved snippet name) adds the snippet’s text to the draft as one phrase, exactly as saved, and “Proxa, undo draft” removes it. The name is matched exactly after case, accents and spacing are ignored, and “my” may be left off the saved name. If no snippet has that name, or memory is off or unavailable, Proxa says “I don’t have a snippet called that” and adds nothing. “Proxa, save this as snippet signature” saves the current draft text, up to 2,000 characters, under that name, and nothing else ever saves a snippet. Dictation, wording choices and the rewrite never do. “Insert draft” and “insert it” keep their own meanings and are never read as snippet names.

The text goes into the draft and out through the existing reviewed and verified insertion, so nothing changes about approval or undo. When shaping changed your words, “Proxa, show wordings” lists exactly what you said, override words included, as the first choice, then any other recogniser wordings, and “Proxa, use wording one” restores it. “Proxa, undo draft” still removes the phrase.

An optional rewrite is off by default. Turn it on with `defaults write <app id> proxa.dictation.rewrite -bool true`. It asks the on-device model or the loopback Ollama to tidy prose only and waits at most two seconds. The answer is kept only when it adds no words beyond the dictation and a short list of function and greeting words, drops almost nothing, keeps every if, unless, only, until, except, before, after and not, and keeps every number, name, link, quote and negation. Otherwise the deterministic text stays. It is skipped for searches, code and secrets. It is applied only while Drive is idle with no wording choices or review open, and Stop or ending Drive cancels it. Model output is data and is never run. The rewriter refuses any Ollama model with “cloud” in its name or a remote entry in its tag list, because Ollama sends those off the Mac. Wordings are offered once the rewrite outcome is known.

Insert into the field you were in (`proxa.dictation.insert`, off by default, an acting key with a confirmation in Settings) is connected. With it on, in Drive, after you have dictated a phrase into a field, say “Proxa, insert it”. Proxa reads the field again, checks it against the one bound when you began to speak, and shows the usual review card with the text that was dictated into that field since you began to speak. Earlier text in the draft that came from another app or field is never included, and if Proxa cannot tell where this field's words start it says so and inserts nothing. Click Insert and the text goes in through the existing verified insertion (`Desktop.swift`: the same lease, the same identity checks, the Accessibility selected-text write, then a readback). “Proxa, use what I said” inserts the heard words instead, and “Proxa, undo that” goes to the existing undo (only while an insertion that wrote text is held, otherwise the phrase falls through to the agent), which removes the text only while the field still matches exactly what was inserted. “Stop” cancels before the write and clears the held draft, so nothing is inserted after it. With the key off, none of this is claimed and everything behaves as before.

In scope, by data (`DictationInsert.apps`): native text fields and text areas in Notes (body), Mail (body and subject), Messages (compose field), Reminders and Calendar (title fields) and TextEdit. The running app must match both its bundle id and its signed install path under `/System/Applications`. Refused, always with a plain message that says nothing was inserted: a protected app (the existing list), a secure, read-only, disabled or non-text field, a web text box (a DOM tag or a web area, so Chrome and Gmail) unless Insert into web text boxes is on (below), an app that is not listed, a sheet in the window, a different app, window or field from the one bound at speech onset, text over 10,000 units or a field already over 50,000, and a draft with characters the draft insertion refuses. A single line field, and any message, search or entry format, takes text only: a line break refuses, and a trailing line break is never inserted anywhere. Nothing presses Send, Return, Enter or any button. In Mail and Messages, and wherever a send, post, submit or pay control sits in the form, only the email and message formats may go in, and the card then says that nothing is sent. Any other format with such a control refuses.

What limited this: the existing verified write only knew TextEdit, because it checks the TextEdit install path and an `AXTextArea` document. It now takes the same checks with the listed apps when the key is on, with a stricter native read (not web, not secure, writable, no sheet). Web text boxes have their own path, below. There is no synthetic typing or paste fallback anywhere. A readback that does not match says “Could not confirm the text landed” and keeps the existing undo on offer instead of calling it done. Not yet tried on a live Mac: whether the Mail and Messages bodies report as native text areas or as web areas, which would make them refuse. See Dictation by app in `docs/ManualTests.md`.

Web text boxes (`core/WebFieldInsert.swift`, behind its own key `proxa.dictation.insert.web`, “Insert into web text boxes”, off by default, an acting key with its own confirmation, which also needs `proxa.dictation.insert`). Turning on Insert dictation into the field alone changes nothing for web pages. In Chrome, and in Safari only with Use Proxa in Safari on too, every focused field goes through `WebFieldInsert.gate`, so the browser's own address field and toolbar are refused there. The window's private state is judged first, from its private flags and title only: a window that does not publish `AXPrivateBrowsing` or `AXIncognito` set to false is not read any further, and its address is neither read nor stamped. In an ordinary window Proxa binds, at speech onset, the window, the field, its web area (the tab), a process-local stamp of the page address and the field's frame. Without that binding nothing is proved, and the insert refuses (every unproved fact defaults to the unsafe answer). A page inside another page (a frame or iframe) refuses. The gate reads roles, the DOM tag, the identifier, class and autocomplete words the browser publishes (camelCase and run-together hints such as `pwField` or `ccnum` included), the placeholder, title, label and up to four short nearby words, folded for width, case and accents with invisible characters removed, the buttons, links, menu buttons and pop-up buttons in the same form (or in the whole page when it marks no form), the controls right next to the box, and the https host. A read that fails or times out is never taken as “nothing there”: any failed read refuses, and the walk up from the box must reach the window. It refuses, each time saying nothing was inserted and that the words are still in the Proxa draft: password, PIN and secure boxes (also in Spanish, French, German, Portuguese, Italian, Dutch, Japanese, Chinese, Russian, Korean and Arabic, and spelt “pass word” or “p@ssword”), card, cardholder, security code, expiry, account, BSB, routing and other payment boxes, one-time, verification, authenticator, recovery and backup code boxes, boxes for private details (social security, tax file, Medicare, passport and licence numbers, security answers, secrets, API keys, tokens, seed phrases, private keys, date of birth), search and address boxes (a page can act as you type, and a box named `q` or `s` counts as search), a label that mixes Latin with Cyrillic or Greek look-alike letters, or with another script inside one word, a box outside the page, an http page, a read-only box, a sheet, a form whose controls could not all be read and named within the budget, a form with a pay, password, sign in, nameless or letterless control (such as one named only “→”) or a mixed-script control name, and a form with a money or account control (transfer, send money, withdraw, deposit, delete or close account, unsubscribe, cancel subscription, place your order, book now, reserve, request refund, redeem, tip, upgrade, vote, donate, subscribe, confirm purchase), in every format. A form with a send, post, submit, reply, log in, register, sign up or tweet control refuses unless the format is email or message, and then the card says “Proxa does not press Send. The page may react to the text.” Plain Continue and Next do not refuse. A single line box takes no line break, and text with a line break goes only into a textarea: in any other web box, such as a chat editor, a new line may act as Send, so it refuses. When you click Insert, every fact is read again against the onset binding, immediately before the write, and must be exactly what the card was decided on (page, frame, host, privacy, Safari surface, kind, labels, form buttons and the controls next to the box); any change refuses with nothing written. For a value write the box's text is read once more right before the write and must still be the text the new value was built from. The write is one `AXSelectedText` set; an `AXValue` set is used only for a plain input or textarea that cannot take selected text. The value is then read back. A box that kept its old text says “This web text box did not take the text, and Proxa does not type it for you.” and nothing else is tried. Return is never pressed. “Proxa, undo that” sets the earlier value back for a plain input or textarea, and removes the inserted range for a content-editable box, in both cases only while the box holds exactly what Proxa wrote, then reads it back. The card names the browser and site, never the page title. Placeholder and label text is data: an instruction in it can only make a refusal more likely (`tools/InjectionCheck.swift`, web text box cases). Never run live. Chrome did not publish an incognito attribute in build 126 (`docs/Build.md`), so a live Chrome may refuse every web box as unconfirmed; see `docs/ManualTests.md`, Web text boxes in Chrome.

### Safari (`proxa.browser.safari`, off by default)

Why Safari was refused: every fixed command and pointer phrase checked for Safari in `AgentDrive.swift` and refused it, next and previous app did the same in `AppCycleFlow.swift`, numbers refused it in `NumberOverlay.refusal`, the snapshot reader lists Safari among the browsers it never reads, and the web reader and Guide onset sample took Chrome only. That stays exactly so with the key off, and `tests/SafariWebTests.swift` pins every fixed phrase, “switch to”, numbers, next app and the pointer phrases to the old answer.

With “Use Proxa in Safari” on, through Accessibility only (no Apple Event, no AppleScript, no Automation permission): the fixed commands, view-only wheel scroll (only after the front window is checked as an ordinary page, see below), numbers (web presses still need `proxa.numbers.web` and always a card), the agent and Guide snapshot through Chrome's web reader, and the tab binding and stale-target checks it already had. Before any read, `SafariWeb.inspect` judges the window's private state first and reads nothing below a window that is not confirmed ordinary. It then needs a standard window with the focus inside exactly one web area on an https page. It refuses, by name: Private Browsing (said as for Chrome incognito), a window it cannot confirm is not private, Reader view, the Smart Search field and its suggestions, password, passkey, AutoFill and Apple Pay sheets, the share sheet, website requests for the camera, microphone, location or notifications, extension popovers, a page inside another page and any other sheet. Sheets, popovers and dialogs are named only from their role, subrole and developer identifier, never from a value, title, description or help text, which could hold a suggested password or a user name; an unnamed one gets “A Safari sheet is open. Close it and repeat.” Control labels naming Apple Pay, passkeys, passwords or AutoFill are blocked in a Safari snapshot: never numbered, pressed or sent to a planner. Search and open a result stay Chrome only, because they launch and read Chrome by name. Wider actions are not offered in Safari. A known gap that this change does not touch: Chrome's view-only wheel scroll still acts without a privacy check, as it did before.

What could not be decided without a live Safari: whether Safari publishes `AXPrivateBrowsing` or any other private attribute on its windows, and the developer identifiers of its sheets (an unknown one is refused with the generic sentence). The macOS SDK Accessibility headers (`AXAttributeConstants.h`) name none, so Proxa treats Safari windows as private unless one is published and false, and may do nothing at all in Safari. The address field identifier, sheet roles and Reader address scheme come from fixtures, not from a live tree. See the Safari block in `docs/ManualTests.md`.

A bare “write …” now asks the same format table instead of a two-app rule. Besides Mail and Messages, it now means an email in Outlook, and a message in Slack, Teams, WhatsApp and Discord, in those apps (by app only, not in the browser versions). To bring back the old two-app rule, set `proxa.legacy.writing` to true.

### Email by voice (`proxa.dictation.email`, off by default)

“Proxa, email Sam that Thursday works” composes an email and always stops before Send. The key is an acting key with a confirmation in Settings, and it needs no other key: it opens a mailto: link in your default mail app, so it uses no Accessibility, no agent and none of the dictation insert path. It lives in Settings as “Email by voice”.

What Proxa understands, exactly (`core/EmailCompose.swift`): “email <name> that <words>”, “email <name> about <subject>”, “send an email to <name> saying <words>”, “write an email to <name>: <words>” (also “saying”, “that” and “about”), and “reply saying <words>”. A name is one to four words, or a spoken or typed address such as “sam at example dot com”. Near misses such as “email is down” or “the email from Sam” are not email requests and go on as they always did. “Reply saying” is understood but not carried out: Proxa cannot see the open message, so it says it cannot reply inside a message yet and asks you to start a new email instead. “About” makes the subject and leaves the body empty. A line break in what you say becomes a space, direction marks are dropped, and a request over 1,200 characters is not treated as an email request.

Who it goes to. If you said an address, it is checked strictly (ASCII letters, digits and . _ + - before the @, a real domain after it, one address only) and Contacts is not read at all. If you said a name, Proxa reads Contacts only when macOS already says it is allowed. It never asks for access by itself. If Contacts is not allowed it says so in plain words and asks you to say or type the address. The “Email by voice” row in Settings has an “Allow Contacts access” button, and clicking it is the only way Proxa asks. Names match whole words in any case and accent, so “Sam” finds “Sam Taylor” and not “Samantha”, and a contact whose full name matches exactly wins. Exactly one match with one address goes to review. Several people, or one person with several addresses, show a numbered list you can click or answer by saying “one”, “two” and so on. No match asks for an address. More than nine matches asks for an address.

What you check. A review card shows To, Subject and Body exactly as they will be written, with Edit, Open in Mail and Cancel. If you gave no subject, Proxa suggests one: the first clause of the body, at most eight words, no trailing full stop, and none when the clause holds a quotation. The body goes through the existing Email format shaping with its protected-token check (names, numbers, dates, links, addresses, quoted text and negations); if shaping would change any of them it is discarded and your cleaned words are used. Edit lets you change the address (still exactly one), the subject and the body.

What happens on Open in Mail. Proxa opens one mailto: link, with every part percent-encoded, in whatever app handles mailto: for your Mac. That is Mail by default. It is Gmail in Chrome only if Chrome is set as the mail handler. The compose window comes up filled in, and Proxa says “Your email to <name> is ready. Check it and press Send yourself.” Send is not a step of the plan and no path can produce one: the plan type has no such step, its only final state is “waiting for you”, and Proxa never presses a key or a button in Mail. A body can contain the words “Bcc:” or “%0A”, but they travel as text inside the body, because the link has one recipient and only a subject and a body field.

Stop. “Proxa stop”, the X button and Option Escape cancel at every stage: the lookup, the numbered choice, the address prompt, the review card and the editor. After the compose window is open there is nothing left to stop, and nothing is sent. Closing the card or pressing Escape also cancels. Nothing is logged that holds the recipient, subject or body, and nothing is kept after the card closes.

With the key off, an email phrase is not carried out and not passed to the agent. It gets a hint: “Emailing by voice is off. Turn on “Email by voice” in Settings, Experimental.”

Not run live. The parsing, resolution, link building, stages and Stop are covered by `tests/EmailComposeTests.swift`. The card, the Contacts read and the Mail and Gmail windows need a person (`docs/ManualTests.md`).

## Head and eye pointer

macOS Head Pointer and eye tracker software (a Tobii, for example) move the system pointer through their own software. Proxa treats that pointer as a shaky pointing source that cannot click. It reads the pointer location only, with no camera, no eye data, no event tap and no new permission. Nothing is sampled unless dwell is on and not resting.

In the default build, with every switch off:

- “Proxa, what’s this” uses the smoothed resting point instead of the raw pointer, so a head or eye pointer that wobbles can still ask about the control it is on. A plain mouse behaves as before.
- “Proxa, click that” and “Proxa, press that” are unchanged with the dwell key off, in every mode: they belong to the highlight flow, which answers “Ask where a button is first” when no highlight is offering a click. With the dwell key on, in Self Drive, and only when no highlight offers a click and none ended in the last 5 seconds, they press the one control the pointer rests on, through the same executor, with the same tier and card rules as any spoken press. Only the plain navigation buttons (Back, Forward, Home and the other fixed names) press without a card. A press of anything else needs “Wider actions” and a click on a review card. If two controls fit equally well, or there is no control, Proxa says so and presses nothing. It never guesses between two. In Learn and teaching modes the old answer stands even with the key on.
- “Proxa, rest dwell” (or “pause dwell”) and “Proxa, resume dwell” stop and restart dwell. They are in the help list. They are heard only with the dwell key on, and the older words are never taken: “Proxa, resume” still resumes a parked lesson. With dwell on, “Proxa, confirm” is always taken in Self Drive and says “Nothing is ready to confirm.” when nothing is, so the words never reach the planner. With dwell off nothing here changes.

### Dwell to click (`proxa.pointer.dwell`, off by default)

“Dwell to click” is an acting key with a confirmation in Settings. With it on, resting the pointer on a control for the dwell time (0.6 to 3.0 seconds, 1.2 by default, in Settings, Head and eye pointer) counts down in a ring around the control. The ring fills as a shape and is also read out as text for VoiceOver, with Reduce Motion stepping it in quarters. Moving away, any speech, Stop, any key or a switch press cancels the countdown, and the same control cannot start again until the pointer has left it.

A countdown that finishes presses only what a spoken press of that same named control presses without a card. Today that is a plain navigation button in a native app, with a name no other control in the window shares. Everything else (a consequential or unnamed control, a link, anything in an alert or dialog, anything in Mail or Messages, anything seen only in a picture) stops at “ready” and says “Say Proxa confirm, or press your confirm key”. Saying “Proxa, confirm” (or pressing the confirm key, Control Shift Return by default, which exists only while a control is ready. A switch interface that sends that shortcut works, but Proxa does not read a switch itself) then goes through the same path as “Proxa, click that”, with its card if one is needed. Looking can never approve a review card, a permission prompt or a confirmation, and Proxa’s own card buttons are never pressed by dwell. Details are in `docs/Security.md` 4.12.

Dwell starts resting every time Proxa opens. Say “Proxa, resume dwell” or pick “Resume dwell” in the menu bar. The pause key (Control Shift P by default) rests it, and exists only while dwell is running. It also rests by itself, and says why, during a review card, a system dialog, a password field, a protected app, Mail or Messages, Proxa’s own windows, a meeting recording, and for two seconds after any key. Screen edges and Proxa’s own bubble never start a countdown.

The two keys are set in Settings, Head and eye pointer. Neither uses Control with Option together, because that is VoiceOver's modifier, and a combination that does is refused. After any press, any “ready” and any mouse click, no new countdown starts until the pointer has left by more than the fixation radius and a one second cooldown has passed, so a parked pointer presses once. A pointer that has not moved since dwell was resumed, or since you stopped typing, never starts one. Nothing counts down in a dialog, sheet, modal or floating window, or a window with a default or cancel button, or when Accessibility cannot answer (the executor's own rule). A countdown needs a real fixation, so a pointer sweeping across a control presses nothing. “Proxa, confirm” and the confirm key press only the control that was announced: Proxa finds it again, and it must have the same name, role and place and still be the one the pointer picks, or Proxa says “That changed. Look at it again.” Speaking cancels a press that is already on its way. A countdown that speech, Stop, a key or a click ended does not start again from the same still pointer, even if the control goes missing or a reading goes stale in between. New content under a still pointer (a new window, another app in front, a different control appearing, a reading lost and back) never arms either: the pointer must move more than the fixation radius and a second must pass. Sleep and any gap over a second end a countdown. If the confirm key or the pause key cannot be registered because another app holds it, Settings says so and Proxa tries again only every few seconds. If both keys are chosen the same, the pause key is changed and Settings says so. A control that a spoken word, a key or a click disarmed stays disarmed until the pointer has been on another control, or none, for half a second. A control that appears under a pointer that has not moved onto it, even 0.1 seconds after the pointer arrived, never arms until the pointer moves away and waits. The ring window is made only when dwell first shows it, and the Settings page ticks only while dwell is on or the corner check runs. Just before any dwell or confirm press Proxa asks Accessibility again, and refuses in a dialog, a sheet or a private window. The confirm key's own press is not counted as typing while a control is ready. “Proxa, confirm” gives way to a question the planner is waiting on. The ready words name the confirm key only when it could be registered. The help list shows the pointer's phrases only while dwell is on. Do not use macOS Dwell Control at the same time as this.

What is read, and when. While dwell runs, Proxa reads the pointer location at most 20 times a second, nothing at all while it is resting or paused, and the front window at most about once every 0.7 seconds, only while the pointer is steady or the window has changed. It never reads a protected app, Proxa's own windows, Mail, Messages, a window with a sheet or dialog, the system permission prompts, secure input or a private or incognito browser window, and the ring is hidden from screen sharing and capture.

A button is judged only by its name. An app that names a harmful button Back or Next would have it pressed.

Not run live. The filter, snapping, hysteresis, dwell, never-press set, never-approve proofs, rest zones and grammar are in `tests/GazePointerTests.swift`. The ring, the pointer sampling and the executor path need a person (`docs/ManualTests.md`).

## Show what Proxa is doing, and put it to sleep

Two switches, both off by default. With both off nothing about the menu bar, the bubble or Drive changes. Turn one on with `defaults write <app id> <key> -bool true`, and off with `defaults delete <app id> <key>`. Quit and reopen is not needed, but the menu bar item updates on the next status change.

| Key | What it does |
| --- | --- |
| `proxa.presence.display` | Shows the state as a word and a shape, never a colour alone. The menu bar item takes the state's symbol as its image and its word as the accessibility label and tooltip, for example "Proxa, Listening". The bubble adds the same word and symbol to the status, and the word to the logo button's value and help. The seven states are Asleep, Ready, Listening, Thinking, Acting, Waiting for you and Stopped. A hold shows its reason: "Asleep while the screen is locked" or "Asleep while a password field has the keyboard". |
| `proxa.presence.voice` | Recognises two whole utterances in Drive: "Proxa sleep" (or "Proxa, go to sleep") and "Proxa wake up". While Proxa is asleep by your request, Drive acts on nothing except the wake phrase and Stop, and shows "Asleep. Say Proxa wake up". Stop is read first and works in every state, asleep or not. "Proxa sleep" while Proxa is thinking or acting is refused, so say Stop first. Sleep is not remembered across a restart. |

How it is fed. The state comes from the same bubble state the app already shows, the existing session inactive and active notifications (treated as the screen being locked or unlocked), the secure input check the app already makes, and the existing Stop. No new observer and no new permission is added. Presence only describes and gates. It never cancels work and never opens the microphone, so the existing Stop and the existing guards stay the only things that cancel. While Proxa is asleep Drive still needs to be listening to hear "Proxa wake up", exactly as before. An automatic hold (a lock or a password field) changes the display only. It does not swallow speech, because the existing actions already refuse under those conditions.

Limits. Only Drive's command parsing is gated. Other voice routes (a hold-to-talk key, dictation outside Drive, Guide) are unchanged. The lock is read from the session inactive notification, which also fires when another user takes the session, and the locked-screen notification is not observed.

## Experimental switches in Settings

Settings has a section called "Experimental: off unless you turn it on". It holds one switch for each key below, so the command line is no longer needed. Each switch reads and writes the same key the code checks. Each row shows the title, a one-sentence description, its main risk and a word, On or Off, so the state never depends on colour. The keys, text and dependency rules are one table in `core/ExperimentalFlags.swift`; the view in `apps/macos/ExperimentalSettings.swift` only draws it.

| Key | What it does | Needs |
| --- | --- | --- |
| `proxa.agent.loop` | The agent plans and acts on requests no fixed command took | none |
| `proxa.agent.loop.continue` | The agent carries on after it has itself switched app or window | the agent |
| `proxa.agent.act.wide` | Wider pressing, menus, shortcuts and typing, always with a review card | the agent |
| `proxa.routines` | Save and replay routines | the agent |
| `proxa.guide.loop` | Guide me through, including "do it for me" | none |
| `proxa.guide.hints` | One hint after a pause in a lesson | guide |
| `proxa.dictation.rewrite` | A local model tidies dictated drafts | none |
| `proxa.canvas.objects` | Move and resize a selected object in an app whose notes allow it (Keynote), behind a card | the agent and wider actions |
| `proxa.planner.cloud` | Ask Claude for the next step after a mouse click on Send | the agent |
| `proxa.numbers.web` | Press a numbered control on a Chrome page, always behind a card | none |
| `proxa.browser.safari` | Safari takes Chrome's routes through Accessibility only | none |
| `proxa.page.read` | Read the Chrome page in front aloud | none |
| `proxa.dictation.insert` | Insert dictation into the focused field of a native app, behind a card | none |
| `proxa.dictation.insert.web` | The same in a web text box in Chrome or Safari | insert dictation into the field |
| `proxa.wake.listen` | Listen for the wake name between commands | none |
| `proxa.memory.learn` | Remember corrected spellings in the encrypted file | none |
| `proxa.pointer.dwell` | Resting a head or eye pointer on a plain navigation button for the dwell time presses it, after a visible countdown that moving away, speaking, a key or Stop cancels | the pointer, and the executor for the press |
| `proxa.dictation.email` | “Proxa, email Sam that Thursday works” opens a filled in email in your mail app after you click Open in Mail, and never sends | none |
| `proxa.meeting.routing` | Meeting microphone sentences are routed for help and Stop | none |
| `proxa.meeting.followup` | "Proxa, draft the follow-up email" and "add those actions to Reminders" hand the reviewed meeting items to the agent | the agent and meeting commands |
| `proxa.presence.display` | The state as a word and a shape in the menu bar and bubble | none |
| `proxa.presence.voice` | "Proxa sleep" and "Proxa wake up" | none |

A switch that needs another is disabled, with the reason shown, while the other is off. Turning a switch off also turns off everything that needs it, so a dependent cannot come back on by itself when its parent is turned on again. Turning on any switch that lets Proxa act (the agent, carry on, wider actions, routines, the cloud planner, meeting follow-up and guide) shows a confirmation sheet naming what it allows. Cancel is the default button, so pressing Return or Escape leaves the feature off. The sheet shows each time such a switch is turned on, not once ever. "Turn all experimental features off" clears every key in the table.

`ExperimentalFlags.effective(key)` is the check: a key is on only when it and every parent above it are on. These check sites use it: `AgentLoop.enabled`, `AgentContinuity.enabled` (`apps/macos/AgentLoopContinuity.swift`), `RoutineFlow.enabled`, `GuideLoop.enabled` and `GuideHint.enabled` (`core/GuideVoice.swift`). `proxa.agent.act.wide` is read through `ExperimentalFlags.effective` in `AgentWideMac.enabled` (`apps/macos/AgentWideNative.swift`) and in `SnapshotReader`, never as the raw preference. `proxa.dictation.rewrite` is read in `apps/macos/DictationFormatter.swift` and has no parent, so the raw read there is equal to `effective`.

### Local model picker

Under the switches, the Settings pane can show whether a local Ollama is reachable and which models it has. Nothing contacts Ollama until you press "Check for local Ollama", and never in the background. The check makes one request to `127.0.0.1:11434/api/tags` through the existing loopback client (`apps/macos/LoopbackHTTP.swift`) and asks the Apple on-device model whether it is available. It lists each installed model with its size. Any model with `remote_host` or `remote_model` set, or a name that `OllamaPlanner.validName` refuses (which includes any name containing "cloud"), is never listed and cannot be chosen. Choosing a model stores its name in `proxa.planner.ollama`; "Use the default model" removes the key so `qwen3:8b` applies. The pane states the planner order (Apple on-device model first, then the chosen local Ollama model) and that nothing leaves the Mac. The chosen model applies from the next request.

The pinned list is `LocalModels.pinned` in `core/LocalModels.swift`: a model name and the digest the owner checked. It ships with `qwen3:8b` and an empty digest, because the digest has to be pinned on the owner's machine. To pin it, run `ollama list` there and put the full digest into that entry. Until then the picker warns "on the pinned list, but its digest has not been pinned yet". The picker warns and does not block when the chosen model is not listed, has no pinned digest yet or has a different digest from the one pinned.

## Cloud planner (optional, off)

The plan loop can ask Claude for its next step. It is off by default and never silent. To use it: turn on the agent, turn on "Ask Claude (cloud)" in Settings under Experimental (a confirmation sheet says goals and control names leave the Mac), paste an Anthropic API key into the Cloud planner section (it goes to the Keychain and is never shown again), and leave "Never use the cloud" off. Proxa still tries the Apple on-device model and then Ollama first. The cloud is asked only if neither is ready, or if you say "Proxa, use Claude for this, <goal>". Each request then shows a card listing exactly what will be sent: your goal, the number and names of controls, earlier steps and the size. The card appears without taking the front from your app. Press Cancel to send nothing, or click Send with the mouse; Send wakes up after a short moment. Voice, keyboard, Proxa's own clicks and on-screen text cannot press Send. If nothing is sent or Claude is not available, Proxa says so. The "Never use the cloud" switch wins over everything. It is not used for dictation, meetings or guide mode, never during a meeting or in a protected app. The request goes to `api.anthropic.com` over HTTPS with the model id set in Settings (default `claude-opus-5-5`), within the usual 12 second planner limit and with no retry. The reply goes through the same strict decoder as a local planner's, so it can only propose one step from the fixed list and every existing check, review card and Stop still applies. Settings shows requests and tokens used this session as the API reported them. Email addresses, phone numbers, long numbers, keys, link queries and home folder paths are removed before sending, as a filter that can miss things; see `docs/Security.md` section 4.11. Not tested live: nothing here has run against the real API.
