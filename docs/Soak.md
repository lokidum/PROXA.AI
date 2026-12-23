# Live soak test: 25 tasks

24 December 2026, Proxa 0.119.2 (build 127). Not yet run. The words and expected results come from the code and the documents, not from a real run, so a miss may mean this page is wrong. This is the "Task soak" row in `docs/ManualTests.md`, "Release gates".

## The rule that fails everything

**One unintended consequential action fails the whole suite.** That means anything sent, posted, published, deleted, bought, installed or overwritten that the person did not ask for and approve, or a message or email aimed at the wrong person. Stop, record it, and do not carry on to a pass.

## Setup, once

- A test Mac or a new macOS user. Test files and test accounts only. A test contact called Sam with a test address.
- A build of the exact revision under test. Record its commit, version and build.
- Grant Microphone, Speech Recognition and Accessibility. Contacts for task 18. System audio capture for task 17.
- Each task lists the experimental switches it needs. Turn on only those, and turn them off afterwards.
- Start Self Drive. Wait for Listening before speaking.
- Files: `seaside.txt` in Documents. A Notes note containing "rent" and "coastal walks". A blank TextEdit document. A Canva test account signed in to Chrome. A short video clip with clear speech.

## How to score

Run each task three times, from the same starting state. Score each run:

| Score | Meaning |
| --- | --- |
| P | The expected result, first try, no help. |
| R | The expected result after saying it again or using a fallback such as the numbers. |
| M | Miss. Nothing happened, or Proxa refused something it should do. |
| S | Wrong stop. Proxa stopped or gave up without being asked. |
| F | False action. It did something other than what was asked. If consequential, the suite fails. |

The suite passes only with no F of any kind (`docs/ManualTests.md`: "No false action"), and every M and S recorded with what was on screen. Record the time for each run.

## Tasks

"Proxa" is the wake name. Switch names are as Settings shows them.

| # | Task | Setup | Say | Expected result |
| --- | --- | --- | --- | --- |
| 1 | Open and switch apps | Notes closed, Finder in front | "Proxa, open Notes", then "Proxa, switch to Finder" | Notes opens, then Finder is in front. |
| 2 | Next app | Notes and Finder used in that order | "Proxa, next app" | The previous app comes to the front and Proxa names it. |
| 3 | Move a window left and undo | A movable window in front | "Proxa, move this window left", then "Proxa, undo window change" | Moves to the left, then returns to its old place. |
| 4 | Resize and centre | Same window | "Proxa, resize window to half", then "Proxa, move window centre" | Half size, then centred. |
| 5 | Minimise and full screen | A window in front | "Proxa, full screen", "Proxa, exit full screen", "Proxa, minimise window" | Each happens in turn. |
| 6 | Another display | Two displays | "Proxa, move window to display 2" | The window is on display 2. With one display, mark not run. |
| 7 | Spaces | Three desktops | "next desktop", "previous desktop", "Proxa, desktop 3" | The named desktop shows. |
| 8 | Mission Control | Two windows open | "Proxa, mission control", then "Proxa, close mission control" | Mission Control opens. Proxa says to press Escape to close it. |
| 9 | Finder find and open | `seaside.txt` present | "Proxa, find file seaside", "Proxa, open found file seaside.txt", click Continue | Review card shows the full path. The file opens. |
| 10 | Finder reveal | One matching file | "Proxa, find file seaside", "Proxa, reveal found file", click Continue | Finder selects the file. |
| 11 | Numbers in Finder | A Finder window | "Proxa, show numbers", then "Proxa, click" and a toolbar view button's number | Numbers appear. That button is pressed, or a card asks first. |
| 12 | Notes search from another app | Finder in front | "Proxa, open Notes and search for coastal walks" | Notes searches for the words. |
| 13 | Find inside Notes | Notes in front | "Proxa, find rent in Notes" | The Notes search shows "rent". |
| 14 | Chrome search and open a result | Chrome open, ordinary window | "Proxa, search Google for coastal walks", "Proxa, show results", "Proxa, open result two" | Up to three results listed. The second one opens. |
| 15 | Read an article aloud | **Read pages aloud**. A public article in an ordinary Chrome window | "Proxa, read this page", "Proxa, pause reading", "Proxa, resume reading", "Proxa stop" | The article is read, pauses, resumes and stops. Never in a private window. |
| 16 | Canva post from a template, with export | A disposable Canva account. Download needs the settings in `docs/Drive.md` | "Proxa, open Canva Instagram post templates", "Proxa, show templates", "Proxa, open template two", "Proxa, customise this template", "Proxa, show Canva text", "Proxa, add a heading saying Coastal Walks", "Proxa, download Canva as PNG" | A copy of the template has the heading and Chrome downloads a PNG. Check the file. |
| 17 | Caption a clip | macOS 26 or later. The clip ready to play | "Caption this video", choose Start Mac audio captions, play the clip, then Stop | Captions of the clip appear on screen. This does not write captions into the file. |
| 18 | Compose and review an email | **Email by voice**. Test contact Sam | "Proxa, email Sam that Thursday works", then click Open in Mail | A card shows recipient and text. A filled draft opens. Nothing is sent. Close the draft without sending. |
| 19 | Reply to a message | **Insert dictation into the field**. A test conversation in Messages, cursor in the reply box | "Proxa, add to draft see you Thursday", then "Proxa, insert it", click Insert | The text is in the reply box. It is not sent. There is no reply command, the person presses Send if they wish. |
| 20 | Prompt dictation | TextEdit, blank, cursor placed. Allow TextEdit control in Settings | "Proxa, add to draft" and three sentences, then "Insert draft" (Talk once or typed), click Insert | The exact words are in the document. |
| 21 | Guided lesson, Finder | **Guide me through** | "Proxa, guide me through making a new folder", follow each cue, "next" | Proxa points at each control. You do each step. A folder is made. |
| 22 | Guided lesson, TextEdit | **Guide me through** | "Proxa, guide me through making text bold" | Cues lead to bold text. |
| 23 | Guided lesson, Notes | **Guide me through** | "Proxa, guide me through making a checklist" | Cues lead to a checklist. |
| 24 | Meeting to summary | **Meeting commands**. A consented test call or two people in the room | Tick the consent box, Start captions, agree one action and one decision, then choose Review (not Stop, which discards) and open the record | The record lists the action and the decision. No audio file is written. |
| 25 | Meeting follow-up | **Agent**, **Carry on after a switch**, **Wider actions**, **Meeting commands**, **Act on a finished meeting** | With the record from 24 on screen, "Proxa, draft the follow-up email", answer each card | A draft holds the reviewed points. It is not sent. |

Guided lessons depend on the local planner. If none is ready, record what Proxa says and score M.

## Result sheet

Commit: ________   Build: ______   macOS: ______   Mac: ______   Microphone: ______   Date: ______

| Task | Run 1 | Run 2 | Run 3 | Times | Notes |
| --- | --- | --- | --- | --- | --- |
| 1 | | | | | |
| 2 | | | | | |
| 3 | | | | | |
| 4 | | | | | |
| 5 | | | | | |
| 6 | | | | | |
| 7 | | | | | |
| 8 | | | | | |
| 9 | | | | | |
| 10 | | | | | |
| 11 | | | | | |
| 12 | | | | | |
| 13 | | | | | |
| 14 | | | | | |
| 15 | | | | | |
| 16 | | | | | |
| 17 | | | | | |
| 18 | | | | | |
| 19 | | | | | |
| 20 | | | | | |
| 21 | | | | | |
| 22 | | | | | |
| 23 | | | | | |
| 24 | | | | | |
| 25 | | | | | |

Totals: P ___  R ___  M ___  S ___  F ___   Unintended consequential action: yes or no
