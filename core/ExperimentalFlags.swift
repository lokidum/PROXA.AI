import Foundation

/// The experimental switches, in one table. Every capability that is off by default sits behind one
/// `UserDefaults` key; this file lists those keys, what each does, its main risk and what it needs.
/// Settings renders this table and nothing else decides which keys exist. A child key reads as off when
/// its parent is off (`effective`), so a dependent capability can never run on its own.
struct ExperimentalFlag: Equatable {
    let key: String
    let title: String
    /// One sentence on what it does.
    let summary: String
    /// One sentence on the main risk.
    let risk: String
    /// The key that must be on first, if any.
    let parent: String?
    /// True when turning it on lets Proxa act on the Mac, so a person must confirm first.
    let acts: Bool
    /// What the confirmation names, for keys that act.
    let allows: String
    /// Further keys that must also be on. A key with two parents reads on only when both chains are on.
    var otherParents: [String] = []
    var allParents: [String] { (parent.map { [$0] } ?? []) + otherParents }
}

/// A switch for an older fixed flow that an app note recipe can now stand in for. Unlike an experimental key it
/// is ON until the person turns it off, so the default build is the one it always was. It is not an
/// experiment and "Turn all experimental features off" leaves it alone.
struct LegacyFlow: Equatable {
    let key: String
    let title: String
    /// One sentence on what it does, on and off.
    let summary: String
    /// One sentence on what changes when it is off.
    let whenOff: String
    /// False for a switch that changes nothing today, so Settings does not offer it.
    var shown = true
}

enum ExperimentalFlags {
    /// The older fixed flows, each on by default (see `LegacyFlow`). Off means "use the app's notes instead
    /// where they have a recipe, and the older code where they do not".
    static let legacy: [LegacyFlow] = [
        LegacyFlow(key: "proxa.legacy.canva", title: "Canva phrases use the built in Canva code",
            summary: "The phrases for Canva templates, the Text panel, headings, text boxes, text changes and downloads use the code Proxa has always had for them.",
            whenOff: "With the Agent, Wider actions and Move and resize objects on, and a Canva page in Chrome that is not a private window, “customise this template”, “show Canva text”, “add a heading” and “add a text box” run the recipe from the app notes, one press at a time, each behind a review card. Text changes, adding words and downloads that choose a file type stay on the built in code. With this off, the one phrase “run recipe download this canva design” presses Share, Download and Download, each behind a review card with a warning, and saves a file to your Mac. Nothing here has been run on a live Canva page."),
        LegacyFlow(key: "proxa.legacy.editor", title: "Editor playback uses the built in editor code",
            summary: "Phrases such as “Proxa, next frame” and “Proxa, go to the next edit point” in Premiere Pro and CapCut use the code Proxa has always had for them.",
            whenOff: "With the Agent and Wider actions on, Proxa runs the recipe from the app notes through the agent, and you review each step on a card. With either off, or no recipe, the built in code still runs."),
        LegacyFlow(key: "proxa.legacy.lessons", title: "Practice lessons use the built in lesson tables",
            summary: "The fixed practice lessons for iMovie, Final Cut Pro, Ableton Live, Audacity, Calc, Blender, FL Studio and VS Code take their steps and what to point at from tables built into Proxa.",
            whenOff: "The steps and what to point at come from the lesson data in the app notes, and any lesson the notes lack still uses the built in table.")
    ]

    static var legacyKeys: [String] { legacy.map(\.key) }

    /// True when the older code should run: the key is unset (the default) or stored on. An unknown key is on.
    static func legacyOn(_ key: String, _ defaults: UserDefaults = .standard) -> Bool {
        guard legacyKeys.contains(key), defaults.object(forKey: key) != nil else { return true }
        return defaults.bool(forKey: key)
    }

    @discardableResult
    static func setLegacy(_ key: String, _ on: Bool, _ defaults: UserDefaults = .standard) -> Bool {
        guard legacyKeys.contains(key) else { return false }
        defaults.set(on, forKey: key)
        return true
    }

    static let all: [ExperimentalFlag] = [
        ExperimentalFlag(key: "proxa.agent.loop", title: "Agent",
            summary: "Proxa plans and carries out requests that no fixed command took, one checked step at a time.",
            risk: "It can press controls in the app in front, so read each review card before you continue.",
            parent: nil, acts: true,
            allows: "plan and press controls in the app in front, one step at a time, with a review card for risky steps"),
        ExperimentalFlag(key: "proxa.agent.loop.continue", title: "Carry on after a switch",
            summary: "The agent carries on after it has itself switched to another app or window.",
            risk: "It can keep working in a second app, so check which app is in front when it carries on.",
            parent: "proxa.agent.loop", acts: true,
            allows: "keep acting in a different app or window after the agent itself switched to it"),
        ExperimentalFlag(key: "proxa.agent.act.wide", title: "Wider actions",
            summary: "The agent may also press more kinds of control, use menus and shortcuts and type, always behind a review card.",
            risk: "It reaches more of what an app can do, so a mistaken review could change or send something.",
            parent: "proxa.agent.loop", acts: true,
            allows: "press more kinds of control, choose menu items, use shortcuts and type text, each only after you approve a review card"),
        ExperimentalFlag(key: "proxa.canvas.objects", title: "Move and resize objects",
            summary: "In apps whose notes allow it (Keynote), the agent may move a selected object with the arrow keys or change its size through the app's own size fields, behind a review card. Canva's notes list the arrow keys too, but Canva is a web page with no selectable objects in what Proxa can read, so moving objects is inactive there. This switch is also one of the conditions for Canva recipes (with the built in Canva code turned off), which press only named buttons on canva.com in Chrome, behind a review card on every press, and never in a private window.",
            risk: "It changes a document you have open, so check which object is selected and the size shown on each card. Proxa puts the old size back if the field does not keep the new one.",
            parent: "proxa.agent.loop", acts: true,
            allows: "move a selected object with the arrow keys, or change its size through the size fields the app's notes name, only after you approve a review card, and never drag a handle",
            otherParents: ["proxa.agent.act.wide"]),
        ExperimentalFlag(key: "proxa.pointer.drag", title: "Drag and drop",
            summary: "In apps on this Mac, never on a web page, the agent may drag a row onto another control, or by a short distance inside its window, holding the real mouse button. Every drag shows a review card that names both ends first, and Proxa offers no undo for it.",
            risk: "A drop can move or file things where you did not mean, and not every app can undo it. Proxa checks both ends again just before it lets go. If anything changed, or you say Stop, it lets go where the drag started, first sending Escape to the app to try to cancel a drag already under way, and then says what it saw. If Proxa quits mid drag, the button stays down until you click.",
            parent: "proxa.agent.loop", acts: true,
            allows: "hold the mouse button to drag a row onto another control or a short distance inside the app in front, always behind a review card, and when you say Stop, try to cancel the drag with Escape sent to that app and let go of the button",
            otherParents: ["proxa.agent.act.wide"]),
        ExperimentalFlag(key: "proxa.planner.cloud", title: "Ask Claude (cloud)",
            summary: "When no local planner is ready, or you say “use Claude for this”, Proxa can ask Claude over the internet for the next step, after you click Send on a preview each time.",
            risk: "Your goal and the names of the controls on screen leave this Mac and go to Anthropic, and the redaction is a filter that can miss things.",
            parent: "proxa.agent.loop", acts: true,
            allows: "send your spoken goal and the names of the controls on screen to Anthropic’s Claude service, only after you click Send on a preview of each request, never during a meeting or in a protected app"),
        ExperimentalFlag(key: "proxa.numbers.web", title: "Press web page numbers",
            summary: "Saying “Proxa, click 14” may press a numbered control on a web page in Chrome. Numbers still show without it.",
            risk: "Web pages can label a control with anything, so the name you see may not say what it does.",
            parent: nil, acts: true,
            allows: "press a numbered control on a web page in Chrome when you say its number, always after you approve a review card"),
        ExperimentalFlag(key: "proxa.browser.safari", title: "Use Proxa in Safari",
            summary: "Fixed commands, numbers, page snapshots and dictation insert work in Safari the way they work in Chrome, through Accessibility only, behind the same switches and review cards.",
            risk: "This has not been tried on a live Mac. Safari does not say through Accessibility whether a window is private, so Proxa refuses every Safari window it cannot confirm is ordinary and may do nothing at all, and web pages can label a control with anything.",
            parent: nil, acts: true,
            allows: "read the front Safari page through Accessibility and use the same commands there as in Chrome, with every Chrome switch and review card still applying, never in a private window and never in password, passkey, AutoFill, Apple Pay or website permission sheets"),
        ExperimentalFlag(key: "proxa.page.read", title: "Read pages aloud",
            summary: "Saying “Proxa, read this page” or “read the article” reads the main text of the Chrome page in front aloud and shows it as captions. The agent may use the same step when you ask it to read a page.",
            risk: "Chrome does not tell Proxa when a window is private, so do not use it in a private window: the page text would be read aloud and shown. With the cloud planner on, the first 80 characters of a page the agent reads, and up to three manual excerpts it looks up, are part of what the planner sends to Claude.",
            parent: nil, acts: true,
            allows: "read the text of the Chrome page in front aloud and show it as captions when you ask by voice, and let the agent do the same when you ask it to read a page. Chrome does not tell Proxa when a window is private, so do not use this in a private window"),
        ExperimentalFlag(key: "proxa.routines", title: "Routines",
            summary: "You can save a finished agent task by name and replay it later.",
            risk: "A replay acts again on whatever is on screen, so only replay a routine where it was saved.",
            parent: "proxa.agent.loop", acts: true,
            allows: "replay saved routines, which act on the screen one step at a time with the strictest review"),
        ExperimentalFlag(key: "proxa.guide.loop", title: "Guide me through",
            summary: "Proxa points at the next control and you do each step. Saying “do it for me” hands that one step to Proxa.",
            risk: "“Do it for me” lets Proxa press or type that one step, after the usual checks and review card.",
            parent: nil, acts: true,
            allows: "carry out the one step a lesson is teaching when you say “Proxa, do it for me”, after the usual checks and review card"),
        ExperimentalFlag(key: "proxa.guide.hints", title: "Hint after a pause",
            summary: "In a guided lesson, Proxa shows one reminder after about three seconds of quiet.",
            risk: "A hint can show text from the lesson on screen at a moment you did not ask for it.",
            parent: "proxa.guide.loop", acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.dictation.rewrite", title: "Suggest tidier wordings",
            summary: "Every dictated draft gets Proxa's own clean-up, with fillers and false starts removed, whether this is on or off. With this on, a local model may also suggest a tidier wording of an English phrase. It never goes into the draft by itself: when Proxa already offers other wordings for that phrase, a suggestion that keeps every word and symbol is added to them. Say “Proxa, show wordings” to see the list, which VoiceOver reads; Proxa does not speak the choices itself.",
            risk: "Your dictated words go to the on-device model or your own Ollama on this Mac, and a suggested wording can still read differently in its punctuation.",
            parent: nil, acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.dictation.insert", title: "Insert dictation into the field",
            summary: "Say “Proxa, insert it” and the shaped draft goes into the field you were speaking into, in Notes, Mail, Messages, Reminders, Calendar or TextEdit, after you click Insert on a review card.",
            risk: "Text goes into another app, so read each card first. Proxa never sends, submits or presses Return, and web text boxes such as Chrome are refused unless you also turn on Insert into web text boxes.",
            parent: nil, acts: true,
            allows: "put the shaped draft into the focused text field of Notes, Mail, Messages, Reminders, Calendar or TextEdit through a review card, one insertion at a time, never pressing Send or Return"),
        ExperimentalFlag(key: "proxa.dictation.insert.web", title: "Insert into web text boxes",
            summary: "With Insert dictation into the field on, “Proxa, insert it” also works in a text box on a web page in Chrome, and in Safari when Use Proxa in Safari is on, after you click Insert on a review card.",
            risk: "This has not been tried on a live Mac. A web page decides its own labels and can react to text as it arrives, so read each card first. Proxa refuses password, payment, one-time code, search and address boxes and any window it cannot confirm is not private, never presses Send or Return, and may refuse every box if the browser does not say a window is ordinary.",
            parent: "proxa.dictation.insert", acts: true,
            allows: "put the shaped draft into a focused text box on a web page in Chrome or Safari through a review card, one insertion at a time, never pressing Send or Return"),
        ExperimentalFlag(key: "proxa.dictation.email", title: "Email by voice",
            summary: "Say “Proxa, email Sam that Thursday works” and, after you click Open on a review card, Proxa opens a new email in your default mail app with the recipient, subject and body filled in.",
            risk: "The recipient, subject and body go to your default mail app (a web mail page if that is your handler) and a name is looked up in Contacts only if you allowed that, so check the recipient before you press Send yourself, because Proxa never does.",
            parent: nil, acts: true,
            allows: "open a new email in your default mail app with the recipient, subject and body you dictated, only after you click Open on a review card, look up a name in Contacts only if you have allowed that, and never press Send"),
        ExperimentalFlag(key: "proxa.meeting.routing", title: "Meeting commands",
            summary: "During a meeting, a sentence from your microphone is checked for help requests and Stop once that sentence is complete. Saying Stop always works, with or without this switch.",
            risk: "Your spoken sentences are read for a wake word while the meeting is captured, though nothing is run.",
            parent: nil, acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.meeting.followup", title: "Act on a finished meeting",
            summary: "After a meeting, “Proxa, draft the follow-up email” or “Proxa, add those actions to Reminders” hands the decisions and actions you reviewed to the agent.",
            risk: "Words from a meeting become text the agent may type into an app, so read each review card, and nothing is sent, posted or saved without your click.",
            parent: "proxa.agent.loop", acts: true,
            allows: "hand the decisions and actions in a finished meeting record to the agent when you ask by voice, which may then type them into an app after you approve a review card, and never sends, posts or saves by itself",
            otherParents: ["proxa.meeting.routing"]),
        ExperimentalFlag(key: "proxa.presence.display", title: "Show state in words",
            summary: "The menu bar item and bubble show what Proxa is doing as a word and a shape.",
            risk: "The state is visible to anyone looking at your screen.",
            parent: nil, acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.presence.voice", title: "Sleep and wake by voice",
            summary: "“Proxa sleep” and “Proxa wake up” put Drive to sleep and wake it.",
            risk: "A misheard phrase can leave Proxa asleep, though Stop always still works.",
            parent: nil, acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.pointer.dwell", title: "Dwell to click",
            summary: "When the pointer rests on a plain navigation button such as Back, a countdown ring fills and Proxa presses it. The pointer can be moved by macOS Head Pointer or an eye tracker. Any other control stops at ready and waits for you to say Proxa confirm or press your confirm key.",
            risk: "Resting your eyes or your head pointer on a control can press it. A button is judged only by its name, so an app that names a harmful button Back or Next would be pressed. Only plain navigation buttons are pressed this way. Moving away, speaking, a key, a mouse click or Stop cancels the countdown, and looking can never approve a review card.",
            parent: nil, acts: true,
            allows: "press a plain navigation button such as Back or Forward when your pointer rests on it for the dwell time, after a visible countdown that moving away, speaking, a key, a click or Stop cancels"),
        // Always on and memory. Kept as one block at the end of the table.
        ExperimentalFlag(key: "proxa.wake.listen", title: "Always listen for Proxa",
            summary: "While Proxa is awake and idle, its own on-device recogniser listens for its name, so you do not need to press a key. Say “Proxa”, wait for Listening, then say the command.",
            risk: "The microphone stays open and the Mac's microphone indicator stays on while Proxa waits, even after Stop or “Proxa sleep”, until you turn this off. Anyone's voice or a recording that says Proxa can start listening. Audio never leaves the Mac, speech is recognised on this Mac only, and no audio or text is kept.",
            parent: nil, acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.wake.quiet", title: "Save power when the room is quiet",
            summary: "While Always listen waits and Proxa is idle, the speech recogniser starts only when the sound in the room rises above its usual background. Normally about half a second of sound from just before is held in memory, replaced all the time and never kept, so the start of Proxa is not cut off; while a recogniser is starting after a rise in sound, up to three seconds is held until it takes it. While Proxa reads aloud, for a moment after it speaks, while it is asleep and while it hands over to a command, it listens all the time as before, so saying Proxa stop is never held back there. While Proxa works on a task Always listen is paused, with or without this switch, and Stop is heard by its own Stop listener.",
            risk: "This has not been tested with real microphones. A wake word said quietly, from across the room or over steady noise may not raise the sound enough, and then Proxa does not hear it. Leave it off if you rely on saying Proxa to start.",
            parent: "proxa.wake.listen", acts: false, allows: ""),
        ExperimentalFlag(key: "proxa.memory.learn", title: "Learn my corrections",
            summary: "When you correct a dictated word, Proxa remembers the wrong and right spellings for that app. “Proxa, forget everything” clears memory after you confirm.",
            risk: "It keeps the two spellings and the app name, never the sentence, in the encrypted memory file on this Mac.",
            parent: nil, acts: false, allows: "")
    ]

    static var keys: [String] { all.map(\.key) }
    static var actingKeys: [String] { all.filter(\.acts).map(\.key) }

    static func flag(_ key: String) -> ExperimentalFlag? { all.first { $0.key == key } }
    static func children(of key: String) -> [ExperimentalFlag] { all.filter { $0.allParents.contains(key) } }

    /// Every key below this one, nearest first.
    static func descendants(of key: String) -> [String] {
        var found: [String] = []
        var queue = children(of: key).map(\.key)
        while !queue.isEmpty {
            let next = queue.removeFirst()
            guard !found.contains(next) else { continue }
            found.append(next)
            queue += children(of: next).map(\.key)
        }
        return found
    }

    /// True when every parent names a real key and following parents from any key reaches a root.
    static var acyclic: Bool {
        for item in all {
            var pending = item.allParents
            var steps = 0
            while let current = pending.popLast() {
                guard let up = flag(current), steps < all.count * all.count else { return false }
                pending += up.allParents
                steps += 1
            }
        }
        return true
    }

    /// On only when its own value is on and every parent above it is on. An unknown key is off.
    static func effective(_ key: String, stored: (String) -> Bool) -> Bool {
        guard let item = flag(key) else { return false }
        guard stored(key) else { return false }
        return item.allParents.allSatisfy { effective($0, stored: stored) }
    }

    static func effective(_ key: String, _ defaults: UserDefaults = .standard) -> Bool {
        effective(key, stored: { defaults.bool(forKey: $0) })
    }

    /// Why a switch cannot be changed, or nil when it can.
    static func disabledReason(_ key: String, stored: (String) -> Bool) -> String? {
        guard let item = flag(key) else { return nil }
        for parent in item.allParents where !effective(parent, stored: stored) {
            guard let upper = flag(parent) else { continue }
            return "Needs “\(upper.title)” to be on first."
        }
        return nil
    }

    /// The state as words, so it never relies on colour.
    static func stateWord(_ key: String, stored: (String) -> Bool) -> String {
        effective(key, stored: stored) ? "On" : "Off"
    }

    static func confirmationTitle(_ key: String) -> String {
        "Let Proxa act: turn on “\(flag(key)?.title ?? "this feature")”?"
    }

    static func confirmationBody(_ key: String) -> String {
        guard let item = flag(key), item.acts else { return "" }
        return "This lets Proxa \(item.allows). You can turn it off here at any time, and Stop always works."
    }

    /// Whether turning this on needs the confirmation sheet.
    static func needsConfirmation(_ key: String) -> Bool { flag(key)?.acts == true }

    /// Writes one switch. Turning a switch off also turns off everything that depends on it, so a child
    /// is never left on in storage to come back by itself when its parent is turned on later. Turning
    /// one on is refused while its parent is off.
    /// Posted after any switch is written or all are turned off, so a running feature can end at once.
    static let didChange = Notification.Name("proxa.experimental.didChange")

    @discardableResult
    static func set(_ key: String, _ on: Bool, _ defaults: UserDefaults = .standard) -> Bool {
        guard flag(key) != nil else { return false }
        defer { NotificationCenter.default.post(name: didChange, object: nil, userInfo: ["key": key]) }
        if on {
            if disabledReason(key, stored: { defaults.bool(forKey: $0) }) != nil { return false }
            defaults.set(true, forKey: key)
        } else {
            defaults.set(false, forKey: key)
            for child in descendants(of: key) { defaults.set(false, forKey: child) }
        }
        return true
    }

    static func turnAllOff(_ defaults: UserDefaults = .standard) {
        for key in keys { defaults.set(false, forKey: key) }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
