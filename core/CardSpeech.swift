import Foundation

/// What Proxa says aloud when a card shows and VoiceOver is off, and in what order. Pure text: the app speaks it
/// (apps/macos/CardVoice.swift). Everything the card shows is said as the card shows it, so a masked value stays
/// masked, and nothing the card does not show is ever added.
enum CardSpeech {
    /// Characters a second at the system's default speech rate, for estimates only.
    static let pace: Double = 14
    /// Seconds a person needs after the description. A card that cannot give that says how to answer first.
    static let answerRoom: TimeInterval = 8

    /// For a card that listens: the exact phrases it accepts.
    static func voiceAnswer(action: String) -> String {
        "After this, say: Proxa, confirm " + action.lowercased() + ". Or say: Proxa, cancel."
    }

    /// For a card answered with its buttons. `other` is the second button when it is not Cancel ("Use original").
    static func buttonAnswer(confirm: String, other: String? = nil) -> String {
        var text = "To go ahead, choose the " + confirm + " button. "
        if let other { text += "Or choose the " + other + " button. " }
        return text + "Press Escape to cancel."
    }

    /// For a planned step's card, whose keys are in core/ReviewCardKeys.swift. No sentence here is one that Proxa's
    /// own microphone would take for Stop.
    static let keysAnswer = "The Cancel button is selected. Press Tab to move to Continue, wait a moment, then press Return or Space. Press Escape to close the card with nothing done."
    static let switchAnswer = "The switch scans the Cancel button, then the Continue button."

    // MARK: A step that cannot be checked again

    /// Such a card can only be answered for a few seconds, so it says the action and the target, then the keys, and
    /// nothing else. The rest is on the card.
    static let quickKeys = "Tab, Return, or Escape."
    static let quickSwitch = "Switch on Continue."
    /// Seconds the person must still have when the action and target have been said.
    static let quickRoom: TimeInterval = 3
    /// Seconds before the first word is heard.
    static let quickStart: TimeInterval = 0.3

    /// `after` is where the step came from, when there was no time to say it first (`placed`).
    static func quick(_ brief: String, switched: Bool, after: String? = nil) -> String {
        let keys = switched ? quickSwitch : quickKeys
        let words = brief + " " + keys
        guard let after else { return words }
        return words + " " + after
    }

    /// Whether the action and target can be heard with `quickRoom` seconds left of `seconds`. For a switch, Continue
    /// must also have been highlighted by then. When not, no card is offered.
    static func quickFits(_ brief: String, seconds: TimeInterval, scan: TimeInterval? = nil) -> Bool {
        let heard = quickStart + estimate(brief)
        return seconds - max(heard, scan ?? 0) >= quickRoom
    }

    /// What such a card says before its keys. `named` is false when the card itself shows no name for its target.
    /// `least` is the same without the app, and `place` says the app by itself, for a card with no time for all of it
    /// (`placed`). `place` is nil when `least` leaves nothing out.
    struct Brief: Equatable {
        let words: String
        let named: Bool
        var least = ""
        var place: String?
    }

    /// The ends of card texts that name nothing. Only these may be left unsaid.
    static let closings = [
        " This may send, delete or change something that cannot be undone.",
        " This usually opens a file, a link or an app. It may start something that cannot be undone. I will check that something changed.",
        typeClosing,
        " I will check that something changed.", " I will check that the pop-up shows your choice."]
    /// The end of a card for typing in a window that can send (`AgentWide.typeDetail`).
    static let typeClosing = ". This window has a send, post, submit or pay button, so check the text first."
    static let hiddenName = "a control with a hidden name"

    /// The action, the target and the app of the step in a few words, made only from `card`, the card's own text, so
    /// the two can never name different things. Every name in the card's quote marks and every payload is kept (names
    /// never contain quote marks, `AgentPlan.clean`). A text this does not know is said whole. "Risky" is said for a
    /// step that matters. `bare` is for a press whose card is only the control's name under the title “Press this
    /// control?”. `app` is the app the step is in, as the card names it. `payload` is the person's or the planner's own text when the
    /// card ends in it (typing, a search): nothing in it is ever left out, even words that are also Proxa's.
    /// Nil when the card says nothing.
    static func brief(card: String, payload: String? = nil, bare: Bool = false, app: String? = nil, risky: Bool) -> Brief? {
        guard !card.isEmpty else { return nil }
        var short = Short(words: card, app: "", rest: "", named: true)
        if bare {
            short.words = "Press " + card
            if let app, !app.isEmpty { short.app = " in " + app }
        } else if card != payload {
            let known = app ?? ""
            let text = calm(card, app: known)
            if let undo = shortUndo(text) {
                short = undo
            } else {
                short = shortened(open(text, payload: payload), app: spoken(known))
            }
        }
        if !short.app.isEmpty { short.app = " " + spoken(short.app) }
        var said = sentence(short.words + short.app + short.rest)
        var least = sentence(short.words + short.rest)
        guard !said.isEmpty else { return nil }
        if risky {
            said += " Risky."
            least += " Risky."
        }
        guard !short.app.isEmpty else { return Brief(words: said, named: short.named, least: said) }
        let place = sentence("In " + String(short.app.dropFirst(" in ".count)))
        return Brief(words: said, named: short.named, least: least, place: place)
    }

    /// A card in a few words. `app` is " in " and the app, when it can be said on its own.
    private struct Short {
        var words: String
        var app: String
        var rest: String
        var named: Bool
    }

    /// An app's name as it is said: marks that end a sentence become spaces, so no part of it sounds like a sentence of
    /// Proxa's own. The card still shows the name as it is.
    private static func spoken(_ app: String) -> String {
        var plain = ""
        for letter in app { plain.append(".?!…".contains(letter) ? " " : letter) }
        let parts = plain.split(whereSeparator: { (letter: Character) -> Bool in letter.isWhitespace })
        return parts.joined(separator: " ")
    }

    /// The card's text with the app's name as it is said, where Proxa itself wrote that name: at the start of a typing,
    /// menu or selection card, or after the first " in " that is outside quote marks. No other text changes.
    private static func calm(_ text: String, app: String) -> String {
        let plain = spoken(app)
        guard !app.isEmpty, plain != app else { return text }
        for start in [typeStart, "Choose ", "Select the object in "] where text.hasPrefix(start + app) {
            return start + plain + String(text.dropFirst(start.count + app.count))
        }
        // A typing or menu card that names another app holds no name of this one to change.
        if text.hasPrefix(typeStart) || (text.hasPrefix("Choose ") && !text.hasPrefix("Choose “")) { return text }
        var from = text.startIndex
        while let found = text.range(of: " in " + app, range: from..<text.endIndex) {
            let before = String(text[..<found.lowerBound])
            if before.components(separatedBy: "“").count == before.components(separatedBy: "”").count {
                return before + " in " + plain + String(text[found.upperBound...])
            }
            from = found.upperBound
        }
        return text
    }

    private static let typeStart = "Type into the focused field in "

    /// The card without the one fixed ending Proxa put on it. A card that ends in someone's own text loses only the
    /// ending known to come after that text.
    private static func open(_ card: String, payload: String?) -> String {
        if payload != nil || card.hasPrefix(typeStart) {
            guard let payload, !card.hasSuffix(": " + payload), card.hasSuffix(": " + payload + typeClosing) else { return card }
            return String(card.dropLast(typeClosing.count))
        }
        for end in closings where card.hasSuffix(end) { return String(card.dropLast(end.count)) }
        return card
    }

    // MARK: Where a step came from

    /// The first line of a card whose step the person did not say themselves, and how it is said on a short card.
    static let origins: [(line: String, words: String)] = [
        ("Suggested by the planner.", "Planner step."),
        ("From your saved routine.", "Routine step."),
        ("From the app’s notes.", "App notes step."),
        ("From your notes file.", "Your notes step.")]

    /// What the card shows before the step itself, said in two or three words. `shown` is the whole card text and
    /// `card` the step's own part of it. Nil when the card shows nothing more. Words this does not know are said whole.
    static func origin(shown: String, card: String) -> String? {
        guard shown != card, shown.hasSuffix(card) else { return nil }
        let line = String(shown.dropLast(card.count))
        for origin in origins where line.hasPrefix(origin.line) { return origin.words }
        let whole = sentence(line)
        return whole.isEmpty ? nil : whole
    }

    /// What is said before the keys, and what is said after them. The action, the target (with the site of a web press)
    /// and the app come first when they can be heard in time, with where the step came from before them when there is time for that too. What does
    /// not fit is said after the keys, so it is never left out and never the reason there is no card. Nil when not
    /// even the action and target can be heard in time.
    static func placed(_ brief: Brief, origin: String?, seconds: TimeInterval, scan: TimeInterval? = nil) -> (words: String, after: String?)? {
        if let origin {
            let all = origin + " " + brief.words
            if quickFits(all, seconds: seconds, scan: scan) { return (all, nil) }
        }
        if quickFits(brief.words, seconds: seconds, scan: scan) { return (brief.words, origin) }
        guard let place = brief.place, quickFits(brief.least, seconds: seconds, scan: scan) else { return nil }
        guard let origin else { return (brief.least, place) }
        return (brief.least, place + " " + origin)
    }

    /// The names in quote marks, in order.
    static func names(_ text: String) -> [String] {
        var found: [String] = []
        for part in text.components(separatedBy: "“").dropFirst() {
            if let end = part.range(of: "”") { found.append(String(part[..<end.lowerBound])) }
        }
        return found
    }

    /// The text between the first `from` and the next `to` after it.
    private static func between(_ text: String, _ from: String, _ to: String) -> String? {
        guard let start = text.range(of: from), let end = text.range(of: to, range: start.upperBound..<text.endIndex) else { return nil }
        return String(text[start.upperBound..<end.lowerBound])
    }

    /// " in " and the app, from the words after the last name on the card up to `end`, or to the end of the text.
    private static func place(_ text: String, before end: String? = nil) -> String? {
        var tail = text
        if let quote = text.range(of: "”", options: .backwards) { tail = String(text[quote.upperBound...]) }
        guard let start = tail.range(of: " in ") else { return nil }
        tail = String(tail[start.lowerBound...])
        if let end {
            guard let stop = tail.range(of: end) else { return nil }
            return String(tail[..<stop.lowerBound])
        }
        return tail.hasSuffix(".") ? String(tail.dropLast()) : tail
    }

    private static func shortened(_ text: String, app: String) -> Short {
        let whole = Short(words: text, app: "", rest: "", named: true)
        if text.hasPrefix("Double click the ") || text.hasPrefix("Right click the ") { return shortClick(text) ?? whole }
        if text.hasPrefix("Choose “") { return shortChoice(text) ?? whole }
        if text.hasPrefix("Drag “") { return shortDrag(text) ?? whole }
        if text.hasPrefix("Move the selected object") || text.hasPrefix("Make the selected object") { return shortObject(text) ?? whole }
        if text.hasPrefix("Select the object in ") { return Short(words: text, app: "", rest: "", named: false) }
        if text.hasPrefix("Press the ") { return shortPress(text, app: app) ?? whole }
        if text.hasPrefix(typeStart) { return shortTyping(text) ?? whole }
        return whole
    }

    private static func shortClick(_ text: String) -> Short? {
        let shown = names(text)
        if text.hasPrefix("Double click the ") {
            guard shown.count == 1, let app = place(text) else { return nil }
            return Short(words: "Double click " + shown[0], app: app, rest: "", named: true)
        }
        guard shown.count <= 1, let app = place(text, before: " to open its menu") else { return nil }
        let name = shown.first ?? hiddenName
        return Short(words: "Right click " + name, app: app, rest: "", named: !shown.isEmpty)
    }

    private static func shortChoice(_ text: String) -> Short? {
        let shown = names(text)
        if text.contains("” from the context menu") {
            guard shown.count == 1 || shown.count == 2, let app = place(text) else { return nil }
            let owner = shown.count == 2 ? shown[1] : hiddenName
            return Short(words: "Choose " + shown[0] + " of " + owner, app: app, rest: "", named: shown.count == 2)
        }
        guard text.contains("” in the pop-up menu “"), shown.count == 3,
              let app = between(text, "” in the pop-up menu “" + shown[1] + "”", ". It shows “") else { return nil }
        return Short(words: "Choose " + shown[0] + " in " + shown[1], app: app, rest: ", now " + shown[2], named: true)
    }

    private static func shortDrag(_ text: String) -> Short? {
        let shown = names(text)
        guard shown.count == 2 else { return nil }
        let warning = ". This may move or change things"
        let words = "Drag " + shown[0]
        if text.contains("” onto “") {
            guard let app = between(text, "” onto “" + shown[1] + "”", warning) else { return nil }
            return Short(words: words + " onto " + shown[1], app: app, rest: "", named: true)
        }
        guard let way = between(text, "” ", " inside its window"), let app = between(text, " inside its window", warning) else { return nil }
        return Short(words: words + " " + way + " onto " + shown[1], app: app, rest: "", named: true)
    }

    private static func shortObject(_ text: String) -> Short? {
        let shown = names(text)
        let makes = text.hasPrefix("Make")
        guard shown.count <= 1, let way = between(text, shown.isEmpty ? "selected object " : "” ", " in ") else { return nil }
        guard let app = place(text, before: makes ? " by changing its " : " with the arrow keys") else { return nil }
        var words = makes ? "Make " : "Move "
        words += shown.first ?? hiddenName
        words += " " + way
        var rest = ""
        if makes {
            guard let field = between(text, " by changing its ", " field.") else { return nil }
            rest = ", " + field
        }
        return Short(words: words, app: app, rest: rest, named: !shown.isEmpty)
    }

    /// Pressing the same checkbox again is the undo, and is said as one, so it is never heard as a plain press. Judged on
    /// the whole card: a card for a plain press always ends in another sentence, whatever its app is called.
    private static func shortUndo(_ text: String) -> Short? {
        let ending = " again to undo the last step."
        guard text.hasPrefix("Press the checkbox “"), text.hasSuffix(ending) else { return nil }
        let shown = names(text)
        guard shown.count == 1, let close = text.range(of: "”") else { return nil }
        let app = String(text[close.upperBound...].dropLast(ending.count))
        guard app.hasPrefix(" in ") else { return nil }
        return Short(words: "Undo: press " + shown[0] + " again", app: app, rest: "", named: true)
    }

    private static func shortPress(_ text: String, app: String) -> Short? {
        if text.hasPrefix("Press the unnamed ") {
            guard let number = between(text, " numbered ", " in ") else { return Short(words: text, app: "", rest: "", named: false) }
            let words = "Press " + hiddenName + ", number " + number
            let place = firstSentence(text, after: " numbered " + number)
            return Short(words: words, app: place, rest: "." + rest(text, after: " numbered "), named: false)
        }
        guard let name = names(text).first else { return nil }
        // The app, the site of a web press, any other name the control has, and what is selected are all said. Only the
        // app may be said late (`placed`): the site is part of what is being pressed.
        let words = "Press " + name
        let place = firstSentence(text, after: "”")
        let others = "." + rest(text, after: "”")
        let known = " in " + app
        if !app.isEmpty, place == known || place.hasPrefix(known + " on ") {
            return Short(words: words, app: known, rest: String(place.dropFirst(known.count)) + others, named: true)
        }
        // Not told the app's name, a place that may hold a site is never said late.
        if place.contains(" on ") { return Short(words: words + place, app: "", rest: others, named: true) }
        return Short(words: words, app: place, rest: others, named: true)
    }

    private static func shortTyping(_ text: String) -> Short? {
        guard let split = text.range(of: ", without pressing Return: ") else { return nil }
        let place = String(text[..<split.lowerBound].dropFirst("Type into ".count))
        let typed = String(text[split.upperBound...])
        return Short(words: "Type in " + place + ": " + typed, app: "", rest: "", named: true)
    }

    /// What is left of the sentence that `after` is in, without its full stop.
    private static func firstSentence(_ text: String, after: String) -> String {
        guard let start = text.range(of: after) else { return "" }
        let tail = String(text[start.upperBound...])
        if let end = tail.range(of: ". ") { return String(tail[..<end.lowerBound]) }
        return tail.hasSuffix(".") ? String(tail.dropLast()) : tail
    }

    /// Everything after the sentence that `after` is in, without quote marks.
    private static func rest(_ text: String, after: String) -> String {
        guard let start = text.range(of: after), let end = text.range(of: ". ", range: start.upperBound..<text.endIndex) else { return "" }
        let tail = String(text[end.upperBound...])
        return " " + tail.replacingOccurrences(of: "“", with: "").replacingOccurrences(of: "”", with: "")
    }

    /// How many characters of `script` have been said once the action and target have: up to the end of the detail,
    /// or all of it when the detail is not in it word for word.
    static func essential(_ script: String, detail: String) -> Int {
        let body = sentence(detail)
        guard !body.isEmpty, let range = script.range(of: body, options: .backwards) else { return script.utf16.count }
        return script.utf16.distance(from: script.startIndex, to: range.upperBound)
    }

    /// The most of a payload a second card says again. A longer one was already read out word for word.
    static let stillLimit = 60

    /// A second card whose words are exactly the first card's: short, so the answer is not late again.
    static func still(title: String, detail: String, switched: Bool) -> String {
        let body = detail.count <= stillLimit ? sentence(detail) : "The details are the same as before."
        let answer = switched ? "The switch scans Cancel, then Continue." : "Press Tab, wait a moment, then Return. Escape closes it."
        return ["Still: " + sentence(title), body, answer].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The most of a title said on a card whose own time is running. The card shows all of it.
    static let titleLimit = 100

    /// The whole description. `room` is the time the card has when something else ends it (a screen reading that
    /// goes stale, a task's own limit); nil when the time to answer starts after the description. When the words
    /// would leave too little of that time, how to answer comes first.
    static func script(title: String, detail: String, answer: String, room: TimeInterval? = nil) -> String {
        let short = room != nil && title.count > titleLimit
        let head = short ? sentence(String(title.prefix(titleLimit))) + " The card shows the rest of the title." : sentence(title)
        let body = sentence(detail)
        let usual = [head, body, answer].filter { !$0.isEmpty }.joined(separator: "\n")
        guard let room else { return usual }
        let left = room - estimate(usual)
        if left >= answerRoom {
            return left >= 30 ? usual : usual + "\n" + closing(left)
        }
        return [closing(room), answer, head, body].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func estimate(_ text: String) -> TimeInterval { Double(text.count) / pace }

    /// The longest a description may keep a card open: twice the estimate and twenty seconds. Speech that stalls
    /// ends there, and the card with it.
    static func longest(_ text: String) -> TimeInterval { estimate(text) * 2 + 20 }

    /// Whether speech that says it finished after `elapsed` seconds can really have been said.
    static func plausible(_ text: String, elapsed: TimeInterval) -> Bool {
        elapsed >= Double(text.count) / 60
    }

    private static func closing(_ seconds: TimeInterval) -> String {
        "This card closes in about " + String(max(1, Int(seconds.rounded(.down)))) + " seconds."
    }

    // MARK: Proxa's own voice and Stop

    private static let wakeForms = "proxa|proxy|proxes|peroxa|prox[\\s\\p{P}]+ah?|pro[\\s\\p{P}]+(?:xa|ksa|is)|proro[\\s\\p{P}]+is"

    /// What a card shows, worded so that Proxa's own voice saying it is never a spoken Stop or cancel. No word is
    /// dropped: "Proxa stop" is said "Proxa then the word stop", and a part that is only "Stop" or "bus stop" is
    /// said "the card shows bus stop".
    static func safe(_ text: String) -> String {
        let pattern = "(?i)(?<![^\\s\\p{P}])(" + wakeForms + ")[\\s\\p{P}]+(stop|cancel)(?![^\\s\\p{P}])"
        let named = text.replacingOccurrences(of: pattern, with: "$1 then the word $2", options: .regularExpression)
        var out = ""
        var part = ""
        func close() {
            let words = tokens(part, lower: false)
            var risky = false
            for count in 1...3 where words.count >= count {
                let opening = words.prefix(count).joined(separator: " ")
                if VoiceSession.interrupts(opening, driveInput: true) { risky = true }
            }
            if risky {
                let lead = part.prefix { $0.isWhitespace }
                out += lead + "the card shows " + part.dropFirst(lead.count)
            } else {
                out += part
            }
            part = ""
        }
        for char in named {
            if ".,;:?!\n".contains(char) {
                close()
                out.append(char)
            } else {
                part.append(char)
            }
        }
        close()
        return out
    }

    private static func tokens(_ text: String, lower: Bool = true) -> [String] {
        let source = lower ? text.lowercased() : text
        let parts = source.split(whereSeparator: { (letter: Character) -> Bool in letter.isWhitespace || letter.isPunctuation })
        return parts.map { String($0) }
    }

    /// Whether words heard while Proxa reads `script` aloud are the person's Stop. "Proxa, stop" always is, because
    /// no script says it. Any other Stop counts unless the script itself says those words. "Cancel" is in the
    /// script of every card that listens, so it is not a Stop here.
    static func stops(_ heard: String, script: String) -> Bool {
        guard VoiceSession.interrupts(heard, driveInput: true) else { return false }
        let words = tokens(heard)
        if words.contains("stop"), VoiceSession.containsWakeStop(heard.lowercased().split { $0.isWhitespace || $0.isPunctuation }) { return true }
        let said = tokens(script)
        guard !words.isEmpty, said.count >= words.count else { return true }
        for start in 0...(said.count - words.count) {
            let part = Array(said[start..<(start + words.count)])
            if part == words { return false }
        }
        return true
    }

    /// Trimmed, with an arrow said as "to" and an end mark so the voice pauses. No word is dropped or cut.
    private static func sentence(_ text: String) -> String {
        let plain = safe(text.replacingOccurrences(of: "→", with: "to")).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = plain.last else { return "" }
        return ".…?!:".contains(last) ? plain : plain + "."
    }
}

/// One card from when it shows until it ends: whether it has been described, whether it may take a spoken answer,
/// and when it expires.
///
/// - VoiceOver on: VoiceOver announces the card. Proxa adds no voice, and the card does not listen.
/// - VoiceOver off: Proxa describes the card. The time to answer starts when that ends.
/// - A card tied to a screen reading (`leased`) keeps that reading's own end. It is never made longer.
/// - A spoken answer counts only after the whole description was said. A description that could not be said, or was
///   cut short, leaves the card to its buttons and keys.
struct CardTurn: Equatable, Sendable {
    enum State: Equatable, Sendable { case announced, describing, described, unspoken }

    let shown: TimeInterval
    /// When the card would end with no description.
    let base: TimeInterval
    let leased: Bool
    private(set) var state: State
    private(set) var deadline: TimeInterval

    init(shown: TimeInterval, base: TimeInterval, leased: Bool, spoken: String?) {
        self.shown = shown
        self.base = base
        self.leased = leased
        state = spoken == nil ? .announced : .describing
        let hold = spoken.map { CardSpeech.longest($0) } ?? 0
        deadline = leased ? base : base + hold
    }

    /// The description ended after `taken` seconds, or could not be said. Counts once.
    mutating func finished(after taken: TimeInterval, completed: Bool) {
        guard state == .describing else { return }
        state = completed ? .described : .unspoken
        guard !leased else { return }
        // Words that took no time at all move nothing.
        deadline = min(deadline, taken < 0.05 ? base : base + taken)
    }

    /// The screen locked. A card that was read, or was being read, across a lock takes no spoken answer.
    mutating func locked() {
        if state == .described { state = .unspoken }
    }

    /// Seconds the person has to answer, not counting a description still being said.
    func answerTime(at now: TimeInterval) -> TimeInterval {
        state == .describing ? base - shown : deadline - now
    }

    /// The one state in which a spoken confirmation may count.
    var listens: Bool { state == .described }
}
