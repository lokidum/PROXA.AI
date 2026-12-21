import Foundation

/// "Proxa, email Sam that Thursday works". Pure Foundation: no Contacts, no AppKit, no audio, no log.
/// This file decides what is asked, who the recipient is, what the draft says and which steps may run. The
/// native part (apps/macos/EmailComposeFlow.swift) only looks names up, shows the review card and opens the
/// mailto: link. Nothing in this file has a send step: `EmailPlan.Step` has no case that sends, and the final
/// state of every plan is "waiting for you".
enum EmailCompose {
    static let key = "proxa.dictation.email"

    /// The longest request read, in UTF-16 units. A longer one is not an email request at all.
    static let maxSpoken = 1_200
    static let maxBody = 1_000
    static let maxSubject = 120
    static let maxSubjectWords = 8
    /// Numbered choices shown at once. More matches than this ask for the address instead.
    static let maxChoices = 9

    // MARK: Requests

    struct Request: Equatable {
        enum Kind: Equatable { case new, reply }
        var kind: Kind
        /// What was said for the recipient: a name or a spoken or typed address. Nil only for a reply.
        var recipient: String?
        var subject: String?
        var body: String?
    }

    enum Decision: Equatable {
        /// Not an email request. The caller carries on exactly as it did before this feature existed.
        case ignore
        /// An email request while the key is off. The text names the switch. Nothing is started.
        case off(String)
        /// "Reply saying ...": a reply needs the open message, which Proxa cannot see, so it says so.
        case reply(String)
        case start(Request)
    }

    static var title: String { ExperimentalFlags.flag(key)?.title ?? "Email by voice" }

    static var offHint: String { "Emailing by voice is off. Turn on “\(title)” in Settings, Experimental." }

    static let replyHint = "Proxa cannot reply inside a message yet. Say “email”, a name and “that”, then your words, to start a new email."

    /// What to do with a heard command. `spoken` may or may not start with the wake word.
    static func decide(_ spoken: String, enabled: Bool) -> Decision {
        guard let request = parse(spoken) else { return .ignore }
        guard enabled else { return .off(offHint) }
        if request.kind == .reply { return .reply(replyHint) }
        return .start(request)
    }

    // MARK: Cleaning

    private static func isBidiOrInvisible(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isBidiControl || scalar.properties.isDefaultIgnorableCodePoint { return true }
        return scalar.properties.generalCategory == .format
    }

    /// Controls and line breaks become spaces, direction marks and other invisible format characters are
    /// dropped, spaces are collapsed. A line break is kept as one only when `keepLines` is set.
    static func sanitise(_ text: String, keepLines: Bool = false) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            if isBidiOrInvisible(scalar) { continue }
            if scalar == "\n" || scalar == "\r" || scalar == "\u{2028}" || scalar == "\u{2029}" {
                out.append(keepLines ? "\n" : " ")
            } else if scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .lineSeparator
                        || scalar.properties.generalCategory == .paragraphSeparator {
                out.append(" ")
            } else {
                out.append(scalar)
            }
        }
        var value = String(out)
        if keepLines {
            let lines = value.components(separatedBy: "\n").map { collapse($0) }
            var kept: [String] = []
            for line in lines { if !(line.isEmpty && kept.last?.isEmpty == true) { kept.append(line) } }
            value = kept.joined(separator: "\n")
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return collapse(value)
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    // MARK: Parsing

    private static let prefixes: [(words: [String], reply: Bool)] = [
        (["email"], false),
        (["send", "an", "email", "to"], false),
        (["send", "email", "to"], false),
        (["write", "an", "email", "to"], false),
        (["write", "email", "to"], false),
        (["reply", "to", "this", "email", "saying"], true),
        (["reply", "saying"], true)
    ]

    private static let firstWordRefusals: Set<String> = [
        "the", "a", "an", "my", "me", "is", "was", "are", "were", "that", "this", "it", "about", "to", "from", "not", "no",
        "and", "or", "if", "in", "on", "of", "for", "with", "your", "our", "his", "her", "their", "any", "every", "each",
        "all", "some", "please", "also", "isn't", "wasn't", "address", "template", "list", "folder", "settings", "app"
    ]

    private static func wordsOf(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    private static func bare(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:"))
    }

    /// The wake word and its comma, if present, taken off the front.
    private static func withoutWake(_ words: [String]) -> [String] {
        guard let first = words.first, ["proxa", "proxy", "proxes", "peroxa"].contains(bare(first)), words.count > 1 else { return words }
        return Array(words.dropFirst())
    }

    private static let recipientCharacters: CharacterSet = {
        var set = CharacterSet.letters.union(.decimalDigits)
        set.insert(charactersIn: "'’-.@_+")
        return set
    }()

    /// The recipient phrase is words and address characters only, one to ten words, never opening with a
    /// function word, and a name (not an address) is at most four words.
    private static func plausibleRecipient(_ phrase: String) -> Bool {
        let words = wordsOf(phrase)
        guard (1...10).contains(words.count), phrase.utf16.count <= 120 else { return false }
        guard let first = words.first, !firstWordRefusals.contains(bare(first)) else { return false }
        for word in words {
            guard word.unicodeScalars.allSatisfy({ recipientCharacters.contains($0) }),
                  word.contains(where: { $0.isLetter || $0.isNumber }) else { return false }
        }
        guard phrase.contains(where: { $0.isLetter }) else { return false }
        let addressLike = phrase.contains("@") || spokenAddress(phrase) != nil
        return words.count <= 4 || addressLike
    }

    /// Reads one spoken request. Nil for anything that is not exactly one of the closed forms, for an empty
    /// recipient or body, and for text over the limits. Never throws and never looks anything up.
    static func parse(_ spoken: String) -> Request? {
        guard spoken.utf16.count <= maxSpoken else { return nil }
        var words = withoutWake(wordsOf(sanitise(spoken)))
        guard !words.isEmpty else { return nil }
        if let last = words.last, last.hasSuffix("."), words.count > 1 { words[words.count - 1] = String(last.dropLast()) }
        let lowered = words.map(bare)
        for form in prefixes where lowered.starts(with: form.words) && words.count > form.words.count {
            let rest = words.dropFirst(form.words.count).joined(separator: " ")
            return form.reply ? reply(rest) : compose(rest)
        }
        return nil
    }

    private static func reply(_ rest: String) -> Request? {
        guard let body = cleanedPart(rest, limit: maxBody) else { return nil }
        return Request(kind: .reply, recipient: nil, subject: nil, body: body)
    }

    private static func cleanedPart(_ text: String, limit: Int) -> String? {
        let value = sanitise(text).trimmingCharacters(in: CharacterSet(charactersIn: " ,:;"))
        guard value.utf16.count <= limit, value.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return value
    }

    private static func compose(_ rest: String) -> Request? {
        var best: (range: Range<String.Index>, mark: String)?
        for mark in [" that ", " about ", " saying "] {
            if let hit = rest.range(of: mark, options: .caseInsensitive), best == nil || hit.lowerBound < best!.range.lowerBound {
                best = (hit, mark.trimmingCharacters(in: .whitespaces).lowercased())
            }
        }
        if let colon = rest.firstIndex(of: ":"), best == nil || colon < best!.range.lowerBound {
            best = (colon..<rest.index(after: colon), ":")
        }
        guard let found = best else { return nil }
        let recipient = sanitise(String(rest[..<found.range.lowerBound])).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        guard plausibleRecipient(recipient), let tail = cleanedPart(String(rest[found.range.upperBound...]), limit: maxBody) else {
            return nil
        }
        if found.mark == "about" {
            guard tail.utf16.count <= maxSubject else { return nil }
            return Request(kind: .new, recipient: recipient, subject: tail, body: nil)
        }
        return Request(kind: .new, recipient: recipient, subject: nil, body: tail)
    }

    // MARK: Addresses

    /// One address, strictly: ASCII only, a plain local part (letters, digits, dot, underscore, plus, hyphen, no
    /// leading, trailing or doubled dot) and a domain of at least two labels. No comma, semicolon, space, quote,
    /// angle bracket, percent or any other character that could add a second recipient or a header.
    static func validAddress(_ text: String) -> Bool {
        guard text.utf8.count <= 254, text.unicodeScalars.allSatisfy({ $0.isASCII }) else { return false }
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let local = String(parts[0]), domain = String(parts[1])
        let localOK = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._+-")
        guard (1...64).contains(local.utf8.count), local.unicodeScalars.allSatisfy({ localOK.contains($0) }),
              !local.hasPrefix("."), !local.hasSuffix("."), !local.contains("..") else { return false }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2 else { return false }
        let labelOK = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-")
        for label in labels {
            guard (1...63).contains(label.utf8.count), label.unicodeScalars.allSatisfy({ labelOK.contains($0) }),
                  !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
        }
        guard let tld = labels.last, tld.count >= 2, tld.allSatisfy({ $0.isLetter }) else { return false }
        return true
    }

    private static let symbolWords: [String: String] = ["dot": ".", "dash": "-", "hyphen": "-", "underscore": "_", "plus": "+"]

    /// A spoken address such as "sam dot smith at example dot com". Words alternate with the symbol words dot,
    /// dash, hyphen, underscore and plus, one "at" in the middle. Two plain words side by side are refused, so a
    /// name is never glued into an address. Returns the address only when it also passes `validAddress`.
    static func spokenAddress(_ phrase: String) -> String? {
        let words = wordsOf(phrase.lowercased()).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
        guard words.count >= 5, words.filter({ $0 == "at" }).count == 1,
              let at = words.firstIndex(of: "at"), at >= 1, at < words.count - 1 else { return nil }
        func join(_ part: ArraySlice<String>) -> String? {
            var out = ""
            var expectWord = true
            for word in part {
                if let symbol = symbolWords[word] {
                    guard !expectWord else { return nil }
                    out += symbol
                    expectWord = true
                } else {
                    guard expectWord, word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
                    out += word
                    expectWord = false
                }
            }
            return expectWord ? nil : out
        }
        guard let local = join(words[..<at]), let domain = join(words[(at + 1)...]) else { return nil }
        let address = local + "@" + domain
        return validAddress(address) ? address : nil
    }

    /// What a typed or spoken recipient says when it is an address, valid or not. Nil when it is a name.
    private static func literal(_ phrase: String) -> (address: String?, isLiteral: Bool) {
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("@") {
            return (trimmed.contains(" ") ? nil : (validAddress(trimmed) ? trimmed : nil), true)
        }
        let lowered = wordsOf(trimmed.lowercased()).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
        if lowered.contains("at"), lowered.contains("dot") { return (spokenAddress(trimmed), true) }
        return (nil, false)
    }

    // MARK: Recipient resolution

    struct Candidate: Equatable {
        var name: String
        var addresses: [String]
        init(name: String, addresses: [String]) { self.name = name; self.addresses = addresses }
    }

    struct Option: Equatable {
        let number: Int
        let name: String
        let address: String
    }

    enum Resolution: Equatable {
        /// Exactly one person with one address, or a valid literal address. Goes on to the review card.
        case review(name: String, address: String)
        /// Several people or several addresses. Numbered, from 1.
        case choose([Option])
        /// Nobody found, Contacts not available, too many matches or a literal address that failed. Say or type it.
        case needAddress(String)
    }

    static let askForAddress = "Say or type the address."

    private static func words(_ name: String) -> [String] {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_AU"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Whole words only, any case and accent: "Sam" finds "Sam Taylor" and not "Samantha". If one contact's full
    /// name equals the phrase, only the exact matches count. Candidate addresses that are not strictly valid are
    /// ignored, and an address that appears twice counts once.
    static func resolve(recipient: String, candidates: [Candidate]) -> Resolution {
        let given = literal(recipient)
        if given.isLiteral {
            if let address = given.address { return .review(name: address, address: address) }
            return .needAddress("That does not look like a valid address. " + askForAddress)
        }
        let wanted = words(recipient)
        guard !wanted.isEmpty else { return .needAddress("I did not catch who to email. " + askForAddress) }
        var matches: [Candidate] = []
        for item in candidates {
            let have = words(item.name)
            guard wanted.allSatisfy({ have.contains($0) }) else { continue }
            let good = item.addresses.filter(validAddress)
            if !good.isEmpty { matches.append(Candidate(name: item.name, addresses: good)) }
        }
        let exact = matches.filter { words($0.name) == wanted }
        if !exact.isEmpty { matches = exact }
        var seen = Set<String>()
        var options: [Option] = []
        for item in matches {
            for address in item.addresses where seen.insert(address.lowercased()).inserted {
                options.append(Option(number: options.count + 1, name: item.name, address: address))
            }
        }
        if options.isEmpty { return .needAddress("I could not find “\(shown(recipient))” in your Contacts. " + askForAddress) }
        if options.count == 1 { return .review(name: options[0].name, address: options[0].address) }
        if options.count > maxChoices { return .needAddress("Too many people match “\(shown(recipient))”. " + askForAddress) }
        return .choose(options)
    }

    private static func shown(_ phrase: String) -> String { String(sanitise(phrase).prefix(40)) }

    /// A choice said or typed: a digit, a word one to nine, or "number" and either. Nil for anything else.
    static func pick(_ spoken: String, from options: [Option]) -> Option? {
        let names = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                     "first": 1, "second": 2, "third": 3]
        var tokens = wordsOf(sanitise(spoken).lowercased()).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?")) }
        if tokens.first == "proxa" { tokens.removeFirst() }
        if tokens.first == "number" || tokens.first == "choose" || tokens.first == "pick" { tokens.removeFirst() }
        guard tokens.count == 1, let token = tokens.first else { return nil }
        let number = Int(token) ?? names[token]
        return options.first { $0.number == number }
    }

    // MARK: Contacts lookup

    static func unavailable(_ access: EmailContactsAccess, name: String) -> String {
        switch access {
        case .allowed: return ""
        case .notAsked:
            return "Proxa has not been allowed to read your Contacts, so it cannot look up “\(shown(name))”. " + askForAddress
                + " Or allow Contacts in Settings, Experimental."
        case .denied:
            return "Contacts access is turned off for Proxa, so it cannot look up “\(shown(name))”. " + askForAddress
        case .restricted:
            return "Contacts access is restricted on this Mac, so Proxa cannot look up “\(shown(name))”. " + askForAddress
        }
    }

    /// Looks the recipient up, only when it is a name and only when access is already allowed. A literal
    /// address never touches Contacts.
    static func lookup(_ request: Request, using contacts: EmailContactsLookup) -> Resolution {
        guard let recipient = request.recipient else { return .needAddress(askForAddress) }
        if literal(recipient).isLiteral { return resolve(recipient: recipient, candidates: []) }
        let access = contacts.access
        guard access == .allowed else { return .needAddress(unavailable(access, name: recipient)) }
        return resolve(recipient: recipient, candidates: contacts.candidates(matching: recipient))
    }

    /// An address said or typed after "say or type the address". Valid or nil.
    static func typedAddress(_ text: String) -> String? {
        let trimmed = sanitise(text).trimmingCharacters(in: .whitespaces)
        if trimmed.contains("@") { return !trimmed.contains(" ") && validAddress(trimmed) ? trimmed : nil }
        return spokenAddress(trimmed)
    }

    // MARK: Draft

    struct Draft: Equatable {
        var name: String
        var address: String
        var subject: String
        var body: String

        /// The lines the review card shows, exactly as they will be written.
        var cardText: String {
            "To: \(address)\nSubject: \(subject.isEmpty ? "(none)" : subject)\nBody: \(body.isEmpty ? "(empty)" : body)"
        }
    }

    /// Existing Email format shaping with the protected-token check. If shaping loses or changes a name, number,
    /// link, address, quote or negation, it is discarded and the cleaned raw words are used.
    static func shape(_ raw: String) -> String {
        let cleaned = sanitise(raw)
        let shaped = DictationClean.shape(cleaned, as: .email)
        guard !shaped.isEmpty, ProtectedTokens.preserved(raw: cleaned, shaped: shaped) else { return cleaned }
        return sanitise(shaped)
    }

    /// First clause of the body, at most eight words, no trailing full stop. Empty when the clause holds a quote
    /// mark, because cutting a quotation would change it.
    static func suggestSubject(from body: String) -> String {
        let text = sanitise(body)
        guard !text.contains("\""), !text.contains("“"), !text.contains("”") else { return "" }
        var clause = text
        let marks: Set<Character> = [".", ",", ";", ":", "!", "?", "\u{2014}", "\u{2013}"]
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            let next = text.index(after: index)
            if marks.contains(char), next == text.endIndex || text[next].isWhitespace {
                clause = String(text[..<index])
                if (char == "!" || char == "?") { clause += String(char) }
                break
            }
            index = next
        }
        var parts = wordsOf(clause)
        if parts.count > maxSubjectWords { parts = Array(parts.prefix(maxSubjectWords)) }
        var subject = parts.joined(separator: " ")
        while subject.hasSuffix(".") || subject.hasSuffix(",") { subject.removeLast() }
        guard subject.contains(where: { $0.isLetter || $0.isNumber }) else { return "" }
        if let first = subject.first, first.isLowercase { subject = first.uppercased() + subject.dropFirst() }
        return subject
    }

    /// The draft for a request and a resolved recipient. Nil if the address is not strictly valid.
    static func draft(_ request: Request, name: String, address: String) -> Draft? {
        guard validAddress(address) else { return nil }
        let body = request.body.map(shape) ?? ""
        var subject = ""
        if let spoken = request.subject {
            let shaped = shape(spoken)
            subject = shaped
            while subject.hasSuffix(".") { subject.removeLast() }
            if let first = subject.first, first.isLowercase { subject = first.uppercased() + subject.dropFirst() }
        } else {
            subject = suggestSubject(from: body)
        }
        return Draft(name: sanitise(name), address: address, subject: String(subject.prefix(maxSubject)), body: String(body.prefix(maxBody)))
    }

    /// The draft after the person edited it. The address must be one valid address, the subject one line, the
    /// body plain text with line breaks. Nil with a plain reason when it cannot be used.
    static func edited(_ draft: Draft, to: String, subject: String, body: String) -> (Draft?, String?) {
        guard let address = typedAddress(to) else {
            return (nil, "Use exactly one valid address in To.")
        }
        let cleanSubject = sanitise(subject)
        let cleanBody = sanitise(body, keepLines: true)
        guard cleanSubject.utf16.count <= maxSubject else { return (nil, "The subject is too long.") }
        guard cleanBody.utf16.count <= maxBody else { return (nil, "The body is too long.") }
        var next = draft
        next.name = address == draft.address ? draft.name : address
        next.address = address
        next.subject = cleanSubject
        next.body = cleanBody
        return (next, nil)
    }
}

// MARK: Contacts boundary

enum EmailContactsAccess: Equatable { case allowed, notAsked, denied, restricted }

/// The only thing the flow may ask Contacts. There is no way to request access through this protocol: the real
/// one reads the authorisation status, and when that is not "allowed" it is never asked for names.
protocol EmailContactsLookup: Sendable {
    var access: EmailContactsAccess { get }
    func candidates(matching name: String) -> [EmailCompose.Candidate]
}

// MARK: Plan

/// What may be done for one reviewed draft, in order. There is no send step: the type has no such case, and
/// `finalState` has one value. The only thing that acts is the link opened in the default mail app, and the To,
/// Subject and Body fills ride inside that link, so the app types nothing into another app.
struct EmailPlan: Equatable {
    enum Step: Equatable {
        /// Open a new message in the default mail app through this mailto: link.
        case openCompose(String)
        /// These three are carried by the link. They are listed so the plan reads as what the person will see.
        case fillTo(String)
        case fillSubject(String)
        case fillBody(String)

        var label: String {
            switch self {
            case .openCompose: return "Open a new email in your mail app"
            case .fillTo: return "Fill in To"
            case .fillSubject: return "Fill in Subject"
            case .fillBody: return "Fill in Body"
            }
        }
    }

    enum FinalState: CaseIterable, Equatable {
        case waitingForYou
        var words: String { "Waiting for you to check it and press Send yourself" }
    }

    let steps: [Step]
    let url: URL
    var finalState: FinalState { .waitingForYou }

    private static let unreserved: Set<UInt8> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)

    /// Strict percent-encoding: every byte that is not an unreserved character becomes %XX, so a space, a
    /// percent sign, an ampersand, an equals sign, a line break and a direction mark can never act as syntax.
    static func encode(_ text: String, keep: Set<UInt8> = []) -> String {
        var out = ""
        for byte in text.utf8 {
            if unreserved.contains(byte) || keep.contains(byte) { out.append(Character(UnicodeScalar(byte))) }
            else { out += String(format: "%%%02X", byte) }
        }
        return out
    }

    static func mailto(_ draft: EmailCompose.Draft) -> String? {
        guard EmailCompose.validAddress(draft.address) else { return nil }
        var link = "mailto:" + encode(draft.address, keep: [UInt8(ascii: "@")])
        var query: [String] = []
        if !draft.subject.isEmpty { query.append("subject=" + encode(draft.subject)) }
        if !draft.body.isEmpty { query.append("body=" + encode(draft.body)) }
        if !query.isEmpty { link += "?" + query.joined(separator: "&") }
        return link
    }

    static func make(_ draft: EmailCompose.Draft) -> EmailPlan? {
        guard let link = mailto(draft), let url = URL(string: link), url.scheme == "mailto" else { return nil }
        var steps: [Step] = [.openCompose(link), .fillTo(draft.address)]
        if !draft.subject.isEmpty { steps.append(.fillSubject(draft.subject)) }
        if !draft.body.isEmpty { steps.append(.fillBody(draft.body)) }
        return EmailPlan(steps: steps, url: url)
    }
}

// MARK: Stages

/// One email request from the first word to the end. Every stage can be stopped, and once stopped nothing can
/// move on or open. The native flow drives this and does nothing the session has not allowed.
struct EmailSession: Equatable {
    enum Stage: Equatable { case lookingUp, choosing, askingAddress, reviewing, editing, opened, cancelled }

    let request: EmailCompose.Request
    private(set) var stage = Stage.lookingUp
    private(set) var options: [EmailCompose.Option] = []
    private(set) var draft: EmailCompose.Draft?
    /// Plain words for the person at this stage.
    private(set) var message = ""

    init(request: EmailCompose.Request) { self.request = request }

    static let allStages: [Stage] = [.lookingUp, .choosing, .askingAddress, .reviewing, .editing, .opened, .cancelled]
    var finished: Bool { stage == .opened || stage == .cancelled }

    /// The result of the name lookup. Only while looking up.
    mutating func resolved(_ resolution: EmailCompose.Resolution) {
        guard stage == .lookingUp else { return }
        switch resolution {
        case .review(let name, let address): review(name: name, address: address)
        case .choose(let list):
            options = list
            stage = .choosing
            message = "Which one? " + list.map { "\($0.number), \($0.name), \($0.address)" }.joined(separator: ". ")
        case .needAddress(let words):
            stage = .askingAddress
            message = words
        }
    }

    private mutating func review(name: String, address: String) {
        guard let made = EmailCompose.draft(request, name: name, address: address) else {
            stage = .askingAddress
            message = "That does not look like a valid address. " + EmailCompose.askForAddress
            return
        }
        draft = made
        stage = .reviewing
        message = "Check the email, then choose Open in Mail."
    }

    mutating func choose(_ option: EmailCompose.Option) {
        guard stage == .choosing, options.contains(option) else { return }
        review(name: option.name, address: option.address)
    }

    /// An address said or typed. A bad one stays here and says why.
    mutating func address(_ text: String) {
        guard stage == .askingAddress else { return }
        guard let found = EmailCompose.typedAddress(text) else {
            message = "That does not look like a valid address. " + EmailCompose.askForAddress
            return
        }
        review(name: found, address: found)
    }

    mutating func edit() {
        guard stage == .reviewing else { return }
        stage = .editing
    }

    @discardableResult
    mutating func applyEdit(to: String, subject: String, body: String) -> Bool {
        guard stage == .editing, let current = draft else { return false }
        let result = EmailCompose.edited(current, to: to, subject: subject, body: body)
        guard let next = result.0 else { message = result.1 ?? ""; return false }
        draft = next
        stage = .reviewing
        message = "Check the email, then choose Open in Mail."
        return true
    }

    mutating func cancelEdit() {
        guard stage == .editing else { return }
        stage = .reviewing
    }

    /// The plan to run, once, and only from the review card. Nil from every other stage, and after Stop.
    mutating func open() -> EmailPlan? {
        guard stage == .reviewing, let current = draft, let plan = EmailPlan.make(current) else { return nil }
        stage = .opened
        message = "Your email to \(current.name) is ready. Check it and press Send yourself."
        return plan
    }

    /// Stop. Works at every stage and leaves nothing that can still open.
    mutating func stop() {
        guard stage != .opened else { return }
        stage = .cancelled
        options = []
        draft = nil
        message = "Stopped. Nothing was opened."
    }
}
