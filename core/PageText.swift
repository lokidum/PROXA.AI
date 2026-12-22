import Foundation

/// "Read this page": the main text of the front Chrome page, chosen here from rows the native side read from
/// the accessibility web area (no network, no script, no pixels). Decisions only: nothing here reads a screen.
///
/// Page text is data. It is spoken to the person and shown as captions. It is never handed to the planner as an
/// instruction: the planner gets one fixed sentence and a capped excerpt through `AgentReach.shown`, exactly like
/// every other read result, and a step the text suggests faces every gate a model's own step faces.
enum PageText {
    // MARK: What the native side hands over

    enum Kind: Equatable, Sendable {
        case heading(Int)
        case paragraph
        case listItem
        case link
    }

    /// One text row of the web area, with where it sat. The native side sets `chrome` for navigation, banner,
    /// footer, complementary and search landmarks, and `form` for anything inside a form or a control.
    struct Block: Equatable, Sendable {
        let kind: Kind
        let text: String
        var chrome = false
        var form = false

        init(_ kind: Kind, _ text: String, chrome: Bool = false, form: Bool = false) {
            self.kind = kind
            self.text = text
            self.chrome = chrome
            self.form = form
        }
    }

    /// The switch that lets Proxa read a page aloud (core/ExperimentalFlags.swift). Off by default.
    static let key = "proxa.page.read"

    // MARK: Limits

    static let maxCharacters = 24_000
    static let maxBlocks = 600
    static let unitLimit = 500
    /// Three or more short links in a row are a menu, a share bar or an advertisement block, not the article.
    static let linkRun = 3

    // MARK: Fixed wording

    static let nothing = "I can’t find the main text of this page to read."
    static let notChrome = "I read the page in Chrome. Switch to Chrome and say it again."
    static let privateWindow = PrivateWindow.sentence
    /// A real read failure (not a private signal): the window could not be read as one plain page.
    static let cantRead = "I couldn’t read this page."
    static let finished = "Finished reading the page."
    static let longPage = "This is the first part of a long page."
    static let notReading = "I am not reading anything."
    static let atEnd = "That was the last part."
    static let atStart = "Back at the start."

    // MARK: Extraction

    struct Unit: Equatable, Sendable {
        let text: String
        let heading: Bool
    }

    struct Page: Equatable, Sendable {
        let units: [Unit]
        let headings: [String]
        let truncated: Bool
    }

    private static let adWords: Set<String> = [
        "advertisement", "advertisements", "sponsored", "promoted", "ad", "ads", "ad choices", "skip to content",
        "skip to main content", "related articles", "related stories", "read more", "share", "subscribe", "sign up",
        "log in", "sign in", "cookie settings", "accept all", "reject all", "menu", "search", "close", "back to top"
    ]

    static func clean(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) || $0 == "\n" || $0 == "\t"
        }.filter { !$0.properties.isDefaultIgnorableCodePoint }
        var text = String(String.UnicodeScalarView(scalars))
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text
    }

    private static func words(_ text: String) -> Int { text.split(separator: " ").count }

    /// A run of 13 or more digits in a row, or spaced groups of them, looks like a card or account number.
    private static func looksLikeNumber(_ text: String) -> Bool {
        var digits = 0, best = 0
        for ch in text {
            if ch.isNumber { digits += 1; best = max(best, digits) }
            else if ch == " " || ch == "-" { continue }
            else { digits = 0 }
        }
        return best >= 13
    }

    /// Cut a long row into units at sentence ends, each within `unitLimit`.
    static func split(_ text: String) -> [String] {
        guard text.count > unitLimit else { return [text] }
        var out = [String](), current = ""
        var sentence = ""
        func flush(_ piece: String) {
            if current.isEmpty { current = piece }
            else if current.count + 1 + piece.count <= unitLimit { current += " " + piece }
            else { out.append(current); current = piece }
        }
        for ch in text {
            sentence.append(ch)
            if ".!?".contains(ch) || sentence.count >= unitLimit {
                flush(sentence.trimmingCharacters(in: .whitespaces))
                sentence = ""
            }
        }
        if !sentence.trimmingCharacters(in: .whitespaces).isEmpty { flush(sentence.trimmingCharacters(in: .whitespaces)) }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// A planned `readPage` is allowed only when the person's own spoken goal is a whole request to read the page: one
    /// of the fixed read phrases, or "read" then optionally "me", then this or the, then page or article, then
    /// optionally "aloud" or "to me", with "please" allowed at either end. A goal that denies, stops or reports
    /// ("don't read this page", "I already read this", "stop reading this", "I've read it") is never a request. Decided
    /// here from the goal alone, never from anything on screen or from the model.
    static func goalAsksToRead(_ goal: String) -> Bool {
        let folded = goal.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        var words = folded.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        let denials: Set<String> = ["don't", "dont", "do", "not", "never", "stop", "already", "can't", "cant", "cannot", "won't",
                                    "wont", "didn't", "didnt", "no", "without", "instead", "unread"]
        if !denials.isDisjoint(with: Set(words)) { return false }
        for index in words.indices.dropLast() where words[index + 1] == "read" {
            if ["i", "ive", "i've", "we", "weve", "we've", "had", "have", "has", "just", "ill", "i'll", "they", "he", "she"].contains(words[index]) {
                return false
            }
        }
        if words.first == "please" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        guard words.first == "read" else { return false }
        let joined = words.joined(separator: " ")
        if phrases.contains(where: { $0.voice == .read && $0.text == joined }) { return true }
        var rest = Array(words.dropFirst())
        if rest.first == "me" { rest.removeFirst() }
        guard rest.count >= 2, ["this", "the"].contains(rest[0]), ["page", "article"].contains(rest[1]) else { return false }
        let tail = rest.dropFirst(2).joined(separator: " ")
        return ["", "aloud", "out loud", "to me"].contains(tail)
    }

    /// The same whole request rule for a summary: "summarise this page", "please summarize the article for me".
    /// A denial or a report is never a request. Decided from the spoken goal alone.
    static func goalAsksToSummarise(_ goal: String) -> Bool {
        let folded = goal.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        var words = folded.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        let denials: Set<String> = ["don't", "dont", "do", "not", "never", "stop", "already", "can't", "cant", "cannot", "won't",
                                    "wont", "didn't", "didnt", "no", "without", "instead"]
        if !denials.isDisjoint(with: Set(words)) { return false }
        if words.first == "please" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        guard let first = words.first, ["summarise", "summarize"].contains(first) else { return false }
        var rest = Array(words.dropFirst())
        if rest.first == "me" { rest.removeFirst() }
        guard rest.count >= 2, ["this", "the"].contains(rest[0]), ["page", "article"].contains(rest[1]) else { return false }
        return ["", "for me", "to me"].contains(rest.dropFirst(2).joined(separator: " "))
    }

    /// Whether the spoken goal is a whole request to read or to summarise the page.
    static func asksToReadOrSummarise(_ goal: String) -> Bool {
        goalAsksToRead(goal) || goalAsksToSummarise(goal)
    }

    /// The readable units of a page, or nil when nothing worth reading is left.
    static func extract(_ blocks: [Block]) -> Page? {
        var rows = [(kind: Kind, text: String)]()
        for block in blocks.prefix(maxBlocks) where !block.chrome && !block.form {
            let text = clean(block.text)
            guard !text.isEmpty, !adWords.contains(text.lowercased()), !looksLikeNumber(text) else { continue }
            rows.append((block.kind, text))
        }
        // The same short line again and again is page furniture, not text.
        var seen = [String: Int]()
        for row in rows where words(row.text) <= 6 { seen[row.text.lowercased(), default: 0] += 1 }
        rows = rows.filter { words($0.text) > 6 || (seen[$0.text.lowercased()] ?? 0) < 3 }
        // A run of short links is a link list: drop the whole run.
        var kept = [(kind: Kind, text: String)]()
        var run = [(kind: Kind, text: String)]()
        func endRun() {
            if run.count < linkRun { kept += run }
            run = []
        }
        for row in rows {
            let linkLike = row.kind == .link || (row.kind == .listItem && words(row.text) <= 6)
            if linkLike && words(row.text) <= 8 { run.append(row) } else { endRun(); kept.append(row) }
        }
        endRun()
        var units = [Unit](), headings = [String]()
        var total = 0, truncated = false
        for row in kept {
            let heading: Bool
            if case .heading = row.kind { heading = true } else { heading = false }
            if !heading {
                let count = words(row.text)
                let sentence = row.text.last.map { ".!?\"”’".contains($0) } ?? false
                if row.kind == .link { continue }
                if row.kind == .paragraph && count < 6 && !sentence { continue }
                if row.kind == .listItem && count < 4 { continue }
            } else if row.text.count > 160 { continue }
            for piece in split(row.text) {
                if total + piece.count > maxCharacters { truncated = true; break }
                total += piece.count
                units.append(Unit(text: piece, heading: heading))
            }
            if truncated { break }
            if heading { headings.append(row.text) }
        }
        guard units.contains(where: { !$0.heading }) else { return nil }
        return Page(units: units, headings: headings, truncated: truncated)
    }

    // MARK: The result line

    /// What the person sees and the planner is told when reading starts. Fixed wording and a capped start of
    /// the page, which is data: callers pass the whole line through `AgentReach.shown`, so a start that could
    /// pass for an approval or a prompt section is withheld whole.
    /// The fixed first sentence of a result line, without the start of the page text.
    static func introOnly(_ line: String) -> String {
        guard let range = line.range(of: " It begins: ") else { return line }
        return String(line[..<range.lowerBound])
    }

    static func resultLine(_ page: Page, cut: Bool = false) -> String {
        let parts = page.units.count
        let lead = page.headings.first ?? page.units.first?.text ?? ""
        let start = String(lead.prefix(80))
        let intro = "Reading the page aloud in \(parts) part\(parts == 1 ? "" : "s")."
        let tail = (page.truncated || cut) ? " " + longPage : ""
        return intro + tail + " It begins: " + start
    }

    // MARK: Voice

    enum Voice: Equatable, Sendable {
        case read, skipAhead, back, pause, resume
    }

    // MARK: The reading session

    /// Where a reading is. Pure: native code speaks the unit it names and tells this when the speech ended.
    struct Session: Equatable, Sendable {
        enum State: Equatable, Sendable { case idle, speaking, paused, done }
        enum Action: Equatable, Sendable {
            case speak(Int)
            case pause, resume
            case finish(String)
            case say(String)
        }

        private(set) var state = State.idle
        private(set) var index = 0
        let count: Int

        init(count: Int) { self.count = count }

        /// Start at the first unit.
        mutating func begin() -> Action {
            guard count > 0 else { return .finish(PageText.nothing) }
            state = .speaking
            index = 0
            return .speak(0)
        }

        /// The unit just spoken ended on its own.
        mutating func unitFinished() -> Action {
            guard state == .speaking else { return .say(PageText.notReading) }
            if index + 1 < count {
                index += 1
                return .speak(index)
            }
            state = .done
            return .finish(PageText.finished)
        }

        mutating func apply(_ voice: Voice) -> Action {
            guard state == .speaking || state == .paused else { return .say(PageText.notReading) }
            switch voice {
            case .read: return .say(PageText.notReading)
            case .pause:
                guard state == .speaking else { return .say(PageText.notReading) }
                state = .paused
                return .pause
            case .resume:
                guard state == .paused else { return .say(PageText.notReading) }
                state = .speaking
                return .resume
            case .skipAhead:
                guard index + 1 < count else { state = .done; return .finish(PageText.atEnd) }
                index += 1
                state = .speaking
                return .speak(index)
            case .back:
                // The previous unit, or the first again at the start.
                index = max(0, index - 1)
                state = .speaking
                return .speak(index)
            }
        }

        mutating func stop() { state = .idle }
    }

    // MARK: Grammar

    /// Exact phrases after the wake name, lower case and normalised. A near miss is nil.
    static let phrases: [(text: String, voice: Voice, listed: Bool)] = [
        ("read this page", .read, true), ("read the page", .read, false), ("read page", .read, false),
        ("read this article", .read, false), ("read the article", .read, false), ("read article", .read, false),
        ("read this page aloud", .read, false), ("read the page aloud", .read, false),
        ("read this page to me", .read, false), ("read the page to me", .read, false),
        ("read the article to me", .read, false), ("read this article aloud", .read, false),
        ("skip ahead", .skipAhead, true), ("skip paragraph", .skipAhead, false),
        ("skip this paragraph", .skipAhead, false), ("next paragraph", .skipAhead, false),
        ("go back a paragraph", .back, true), ("back a paragraph", .back, false),
        ("previous paragraph", .back, false), ("go back one paragraph", .back, false),
        ("pause reading", .pause, true), ("resume reading", .resume, true), ("continue reading", .resume, false)
    ]

    static func parse(_ normalised: String) -> Voice? {
        phrases.first { $0.text == normalised }?.voice
    }
}
