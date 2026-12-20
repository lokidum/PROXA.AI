import Foundation

/// Where the caret is, as far as the accessibility tree can tell. Pure data, no AppKit.
struct WritingContext: Equatable {
    var bundle: String?
    var windowTitle: String?
    var host: String?
    var fieldRole: String?
    var fieldLabel: String?
    var singleLine: Bool
    var nearbyButtons: [String]

    init(bundle:String? = nil, windowTitle:String? = nil, host:String? = nil, fieldRole:String? = nil,
         fieldLabel:String? = nil, singleLine:Bool = false, nearbyButtons:[String] = []) {
        self.bundle = bundle
        self.windowTitle = windowTitle
        self.host = host
        self.fieldRole = fieldRole
        self.fieldLabel = fieldLabel
        self.singleLine = singleLine
        self.nearbyButtons = nearbyButtons
    }
}

/// The shape dictated speech should take for the field it lands in.
enum WritingFormat: String, CaseIterable, Codable {
    case email, message, prompt, document, literal, query, designCopy, entry, clean
}

/// Lowercased words of a label joined by single spaces and padded, so whole words and phrases match by `contains`.
private func paddedWords(_ text:String) -> String {
    " " + text.lowercased().split(whereSeparator:{ !$0.isLetter && !$0.isNumber }).joined(separator:" ") + " "
}

/// Lowercase, no trailing dot, no port. Used on both the context host and the rule hosts.
private func normalisedHost(_ value:String) -> String {
    var host = value.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
    if let colon = host.lastIndex(of:":") {
        let port = host[host.index(after:colon)...]
        if !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }) { host = String(host[..<colon]) }
    }
    while host.hasSuffix(".") { host.removeLast() }
    return host
}

/// One row of the data table. Every criterion given must match (AND across criteria, OR within a list).
/// A rule with no criteria never matches.
struct WritingRule: Codable, Equatable {
    var format: WritingFormat
    var bundles: [String]?
    var bundlePrefixes: [String]?
    var hosts: [String]?
    var roles: [String]?
    var labelWords: [String]?
    var buttonWords: [String]?
    var singleLine: Bool?

    init(_ format:WritingFormat, bundles:[String]? = nil, bundlePrefixes:[String]? = nil, hosts:[String]? = nil,
         roles:[String]? = nil, labelWords:[String]? = nil, buttonWords:[String]? = nil, singleLine:Bool? = nil) {
        self.format = format
        self.bundles = bundles
        self.bundlePrefixes = bundlePrefixes
        self.hosts = hosts
        self.roles = roles
        self.labelWords = labelWords
        self.buttonWords = buttonWords
        self.singleLine = singleLine
    }

    /// An empty list or empty strings count as no criterion.
    private static func listed(_ list:[String]?) -> [String]? {
        let kept = (list ?? []).map { $0.lowercased() }.filter { !$0.isEmpty }
        return kept.isEmpty ? nil : kept
    }

    func matches(_ context:WritingContext) -> Bool {
        var specified = false
        if let list = Self.listed(bundles) {
            specified = true
            guard let bundle = context.bundle?.lowercased(), list.contains(bundle) else { return false }
        }
        if let list = Self.listed(bundlePrefixes) {
            specified = true
            guard let bundle = context.bundle?.lowercased(), list.contains(where:{ bundle.hasPrefix($0) }) else { return false }
        }
        if let list = Self.listed(hosts) {
            specified = true
            guard let host = context.host.map(normalisedHost),
                  list.map(normalisedHost).contains(where:{ !$0.isEmpty && (host == $0 || host.hasSuffix("." + $0)) })
            else { return false }
        }
        if let list = Self.listed(roles) {
            specified = true
            guard let role = context.fieldRole?.lowercased(), list.contains(role) else { return false }
        }
        if let list = Self.listed(labelWords) {
            specified = true
            let words = list.map(paddedWords).filter { $0 != "  " }
            guard !words.isEmpty else { return false }
            guard let label = context.fieldLabel.map(paddedWords), words.contains(where:{ label.contains($0) }) else { return false }
        }
        if let list = Self.listed(buttonWords) {
            specified = true
            let buttons = context.nearbyButtons.map { $0.lowercased() }
            guard buttons.contains(where:{ list.contains($0) }) else { return false }
        }
        if let wanted = singleLine {
            specified = true
            guard context.singleLine == wanted else { return false }
        }
        return specified
    }
}

struct WritingRules: Codable {
    var version: Int
    var rules: [WritingRule]

    static let maxRules = 200
    static let maxString = 120

    /// Rejects anything oversized so a bad or hostile table cannot reach the matcher.
    static func decode(_ data:Data) -> WritingRules? {
        guard let table = try? JSONDecoder().decode(WritingRules.self, from:data),
              table.rules.count <= maxRules else { return nil }
        for rule in table.rules {
            let lists = [rule.bundles, rule.bundlePrefixes, rule.hosts, rule.roles, rule.labelWords, rule.buttonWords]
            for list in lists {
                if (list ?? []).contains(where:{ $0.count > maxString }) { return nil }
            }
        }
        return table
    }

    /// First match wins, so the order runs from most specific to least.
    static let builtIn = WritingRules(version: 1, rules: [
        WritingRule(.query, roles:["AXSearchField"]),
        WritingRule(.literal, bundles:["com.apple.Terminal", "com.googlecode.iterm2", "com.apple.dt.Xcode",
                                       "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
                                       "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "dev.zed.Zed",
                                       "com.sublimetext.4", "com.exafunction.windsurf"]),
        WritingRule(.literal, bundlePrefixes:["com.jetbrains."]),
        WritingRule(.query, bundles:["com.apple.Spotlight"]),
        WritingRule(.prompt, labelWords:["message chatgpt", "ask anything", "describe your idea", "prompt"]),
        WritingRule(.prompt, buttonWords:["Generate"]),
        WritingRule(.query, labelWords:["search", "url", "address bar", "search or enter address", "address and search bar"],
                    singleLine:true),
        WritingRule(.prompt, hosts:["chatgpt.com", "chat.openai.com", "claude.ai", "gemini.google.com",
                                    "copilot.microsoft.com", "perplexity.ai", "midjourney.com"]),
        WritingRule(.prompt, bundles:["com.openai.chat", "com.anthropic.claudefordesktop"]),
        WritingRule(.email, bundles:["com.apple.mail", "com.microsoft.Outlook"]),
        WritingRule(.email, hosts:["mail.google.com", "outlook.live.com", "outlook.office.com"]),
        WritingRule(.message, bundles:["com.apple.MobileSMS", "com.apple.Messages", "com.apple.iChat", "net.whatsapp.WhatsApp",
                                       "com.tinyspeck.slackmacgap", "com.microsoft.teams2", "com.hnc.Discord"]),
        WritingRule(.message, hosts:["web.whatsapp.com", "app.slack.com", "discord.com", "messenger.com",
                                     "teams.microsoft.com"]),
        WritingRule(.designCopy, hosts:["canva.com"]),
        WritingRule(.entry, bundles:["com.apple.iCal", "com.apple.reminders"]),
        WritingRule(.entry, hosts:["calendar.google.com"]),
        WritingRule(.document, bundles:["com.apple.Notes", "com.apple.iWork.Pages", "com.microsoft.Word",
                                        "md.obsidian", "notion.id", "com.apple.TextEdit"]),
        WritingRule(.document, hosts:["docs.google.com", "notion.so"])
    ])
}

extension WritingContext {
    private static let sensitiveSubstrings = ["password", "passcode", "card number", "cvv", "cvc"]
    private static let sensitiveWords = ["pin", "otp", "2fa", "tfn", "bsb", "ssn", "expiry", "expiration", "token", "secret",
                                         "passwort", "contraseña", "senha", "tax file", "account number", "routing number",
                                         "social security", "security answer", "api key", "recovery phrase", "seed phrase",
                                         "mot de passe"]
    private static let codeCompanions = ["verification", "verify", "security", "auth", "authentication", "authenticator",
                                         "onetime", "one time"]

    /// Password-like and other secret fields. Callers should refuse any rewriting when this is true.
    static func isSensitive(_ context:WritingContext) -> Bool {
        if context.fieldRole == "AXSecureTextField" { return true }
        guard let raw = context.fieldLabel else { return false }
        let label = raw.lowercased()
        if sensitiveSubstrings.contains(where:{ label.contains($0) }) { return true }
        let padded = paddedWords(raw)
        if sensitiveWords.contains(where:{ padded.contains(" " + $0 + " ") }) { return true }
        return padded.contains(" code ") && codeCompanions.contains { padded.contains(" " + $0 + " ") }
    }

    static func format(for context:WritingContext, rules:WritingRules = .builtIn) -> WritingFormat {
        if isSensitive(context) { return .literal }
        return rules.rules.first(where:{ $0.matches(context) })?.format ?? .clean
    }

    private static let asPhrases: [(String, WritingFormat)] = [
        ("make it a prompt", .prompt), ("as a prompt", .prompt), ("as an email", .email),
        ("as a message", .message), ("as a text", .message)
    ]
    private static let literalPhrases: [(String, WritingFormat)] = [("word for word", .literal), ("verbatim", .literal)]
    private static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:",:;."))

    /// Recognises a spoken format phrase at the very start or end only and removes just that phrase and the
    /// separator punctuation next to it. Any other punctuation in the transcript is left alone.
    static func override(in transcript:String) -> (WritingFormat?, String) {
        let body = transcript.trimmingCharacters(in:.whitespacesAndNewlines)
        func isWord(_ char:Character?) -> Bool { char.map { $0.isLetter || $0.isNumber } ?? false }
        func dropLeading(_ text:Substring) -> String {
            String(text.drop(while:{ $0.unicodeScalars.allSatisfy { separators.contains($0) } }))
        }
        func finish(_ format:WritingFormat, _ rest:String) -> (WritingFormat?, String) {
            rest.isEmpty ? (nil, transcript) : (format, rest)
        }
        for (phrase, format) in asPhrases {
            if let hit = body.range(of:phrase, options:[.caseInsensitive, .anchored]),
               let next = body[hit.upperBound...].first, ",:.".contains(next) {
                return finish(format, dropLeading(body[hit.upperBound...]))
            }
        }
        for (phrase, format) in literalPhrases {
            if let hit = body.range(of:phrase, options:[.caseInsensitive, .anchored]),
               !isWord(body[hit.upperBound...].first) {
                return finish(format, dropLeading(body[hit.upperBound...]))
            }
        }
        var tail = body
        while let last = tail.last, last.unicodeScalars.allSatisfy({ separators.contains($0) }) { tail.removeLast() }
        func dropTrailing(_ text:Substring) -> String {
            var value = String(text)
            while let last = value.last, last.unicodeScalars.allSatisfy({ separators.contains($0) }) { value.removeLast() }
            return value
        }
        for (phrase, format) in asPhrases {
            if let hit = tail.range(of:phrase, options:[.caseInsensitive, .backwards, .anchored]),
               !isWord(tail[..<hit.lowerBound].last) {
                return finish(format, dropTrailing(tail[..<hit.lowerBound]))
            }
        }
        for (phrase, format) in literalPhrases {
            if let hit = tail.range(of:phrase, options:[.caseInsensitive, .backwards, .anchored]) {
                let before = dropTrailingSpaces(tail[..<hit.lowerBound])
                if let mark = before.last, ",.:".contains(mark) { return finish(format, dropTrailing(Substring(before))) }
            }
        }
        return (nil, transcript)
    }

    private static func dropTrailingSpaces(_ text:Substring) -> String {
        var value = String(text)
        while let last = value.last, last.isWhitespace { value.removeLast() }
        return value
    }

    /// The one call a caller needs: sensitive fields are literal and ignore any spoken override.
    static func resolve(_ transcript:String, in context:WritingContext, rules:WritingRules = .builtIn)
        -> (format:WritingFormat, text:String, sensitive:Bool) {
        if isSensitive(context) { return (.literal, transcript, true) }
        let spoken = override(in:transcript)
        if let format = spoken.0 { return (format, spoken.1, false) }
        return (format(for:context, rules:rules), transcript, false)
    }
}
