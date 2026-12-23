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

    static func quick(_ brief: String, switched: Bool) -> String {
        brief + " " + (switched ? quickSwitch : quickKeys)
    }

    /// Whether the action and target can be heard with `quickRoom` seconds left of `seconds`. For a switch, Continue
    /// must also have been highlighted by then. When not, no card is offered.
    static func quickFits(_ brief: String, seconds: TimeInterval, scan: TimeInterval? = nil) -> Bool {
        let heard = quickStart + estimate(brief)
        return seconds - max(heard, scan ?? 0) >= quickRoom
    }

    /// What such a card says before its keys. `named` is false when the card itself shows no name for its target.
    struct Brief: Equatable {
        let words: String
        let named: Bool
    }

    /// The ends of card texts that name nothing. Only these may be left unsaid.
    private static let closings = [
        " This may send, delete or change something that cannot be undone.",
        " This usually opens a file, a link or an app. It may start something that cannot be undone. I will check that something changed.",
        ". This window has a send, post, submit or pay button, so check the text first.",
        " I will check that something changed.", " I will check that the pop-up shows your choice."]
    static let hiddenName = "a control with a hidden name"

    /// The action and target of the step in a few words, made only from `card`, the card's own text, so the two can
    /// never name different things. Every name in the card's quote marks and every payload is kept (names never
    /// contain quote marks, `AgentPlan.clean`). A text this does not know is said whole. "Risky" is said for a step
    /// that matters. `bare` is for a press whose card is only the control's name under the title “Press this control?”.
    /// Nil when the card says nothing.
    static func brief(card: String, bare: Bool = false, risky: Bool) -> Brief? {
        if bare {
            let name = sentence("Press " + card)
            return card.isEmpty ? nil : Brief(words: risky ? name + " Risky." : name, named: true)
        }
        var text = card
        for end in closings where text.hasSuffix(end) {
            text.removeLast(end.count)
            break
        }
        let short = shortened(text)
        let said = sentence(short.words)
        guard !said.isEmpty else { return nil }
        return Brief(words: risky ? said + " Risky." : said, named: short.named)
    }

    /// The names in quote marks, in order.
    static func names(_ text: String) -> [String] {
        text.components(separatedBy: "“").dropFirst().compactMap { part in
            part.range(of: "”").map { String(part[..<$0.lowerBound]) }
        }
    }

    /// The text between the first `from` and the next `to` after it.
    private static func between(_ text: String, _ from: String, _ to: String) -> String? {
        guard let start = text.range(of: from), let end = text.range(of: to, range: start.upperBound..<text.endIndex) else { return nil }
        return String(text[start.upperBound..<end.lowerBound])
    }

    private static func shortened(_ text: String) -> (words: String, named: Bool) {
        let names = names(text)
        let whole = (words: text, named: true)
        if text.hasPrefix("Double click the ") {
            guard names.count == 1 else { return whole }
            return ("Double click " + names[0], true)
        }
        if text.hasPrefix("Right click the ") {
            guard let name = names.first else { return ("Right click " + hiddenName, false) }
            return names.count == 1 ? ("Right click " + name, true) : whole
        }
        if text.hasPrefix("Choose “"), text.contains("” from the context menu") {
            if names.count == 1 { return ("Choose " + names[0] + " of " + hiddenName, false) }
            return names.count == 2 ? ("Choose " + names[0] + " of " + names[1], true) : whole
        }
        if text.hasPrefix("Choose “"), text.contains("” in the pop-up menu “"), names.count == 3 {
            return ("Choose " + names[0] + " in " + names[1] + ", now " + names[2], true)
        }
        if text.hasPrefix("Drag “") {
            if names.count == 2, text.contains("” onto “") { return ("Drag " + names[0] + " onto " + names[1], true) }
            guard names.count == 2, let way = between(text, "” ", " inside its window") else { return whole }
            return ("Drag " + names[0] + " " + way + " onto " + names[1], true)
        }
        if text.hasPrefix("Move the selected object") || text.hasPrefix("Make the selected object") {
            let verb = String(text.prefix(4))
            guard names.count <= 1, let way = between(text, names.isEmpty ? "selected object " : "” ", " in ") else { return whole }
            var words = verb + " " + (names.first ?? hiddenName) + " " + way
            if verb == "Make" {
                guard let field = between(text, " by changing its ", " field.") else { return whole }
                words += ", " + field
            }
            return (words, !names.isEmpty)
        }
        if text.hasPrefix("Select the object in ") { return (text, false) }
        if text.hasPrefix("Press the unnamed ") {
            guard let number = between(text, " numbered ", " in ") else { return (text, false) }
            return ("Press " + hiddenName + ", number " + number + "." + rest(text, after: " numbered "), false)
        }
        if text.hasPrefix("Press the "), let name = names.first, let close = text.range(of: "”") {
            // The site of a web press, any other name the control has, and what is selected are all said.
            let first = String(text[close.upperBound...].components(separatedBy: ". ").first ?? "")
            let last = first.components(separatedBy: " on ").last ?? ""
            let site = first.contains(" on ") && last.contains(".") ? " on " + last : ""
            return ("Press " + name + site + "." + rest(text, after: "”"), true)
        }
        let typing = ", without pressing Return: "
        if text.hasPrefix("Type into the focused field in "), let split = text.range(of: typing) {
            let place = text[..<split.lowerBound].dropFirst("Type into ".count)
            return ("Type in " + place + ": " + text[split.upperBound...], true)
        }
        return whole
    }

    /// Everything after the sentence that `after` is in, without quote marks.
    private static func rest(_ text: String, after: String) -> String {
        guard let start = text.range(of: after), let end = text.range(of: ". ", range: start.upperBound..<text.endIndex) else { return "" }
        return " " + text[end.upperBound...].filter { !"“”".contains($0) }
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
            let words = part.split { $0.isWhitespace || $0.isPunctuation }
            let risky = (1...3).contains { count in
                words.count >= count && VoiceSession.interrupts(words.prefix(count).joined(separator: " "), driveInput: true)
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

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().split { $0.isWhitespace || $0.isPunctuation }.map(String.init)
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
        for start in 0...(said.count - words.count) where Array(said[start..<(start + words.count)]) == words { return false }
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
