import Foundation

/// The one place the cloud planner may talk to. The host is a constant, not a setting.
enum CloudEndpoint {
    static let host = "api.anthropic.com"
    static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    /// The API version header the claude-api skill documents for raw HTTP.
    static let version = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    static func allowed(_ candidate: URL) -> Bool {
        candidate.scheme == "https" && candidate.host == host && (candidate.port == nil || candidate.port == 443) &&
            candidate.user == nil && candidate.password == nil && candidate.query == nil && candidate.fragment == nil &&
            candidate.path == "/v1/messages"
    }
}

/// Model ids are a setting, but only plain `claude-...` names are accepted.
enum CloudModels {
    /// Claude Opus 5.5, the default the claude-api skill documents.
    static let defaultID = "claude-opus-5-5"

    static func valid(_ id: String) -> Bool {
        guard (8...64).contains(id.utf8.count), id.hasPrefix("claude-"), !id.hasSuffix("-"), !id.contains("--") else { return false }
        return id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    /// `output_config.effort` is accepted by the current families only. Haiku 4.5 and older reject it.
    static func supportsEffort(_ id: String) -> Bool {
        ["claude-fable-5", "claude-mythos-5", "claude-opus-5", "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6",
         "claude-sonnet-5", "claude-sonnet-4-6", "claude-haiku-5"].contains { id.hasPrefix($0) }
    }

    /// Server-side refusal fallback (`fallbacks: "default"`) is documented for these ids only.
    static func supportsFallbacks(_ id: String) -> Bool {
        ["claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"].contains(id)
    }
}

/// Best effort removal of things that should not leave the Mac. It is applied to everything sent. It is a
/// pattern filter, not a guarantee: see docs/Security.md for what it misses. Every replacement is a fixed
/// placeholder, so the result never carries a hint of what was removed beyond its kind. Running it again on its
/// own output changes nothing.
enum CloudRedaction {
    /// What was removed, as a kind only. The counts are content free.
    enum Kind: CaseIterable, Sendable {
        case email, phone, card, account, number, key, network, street, link, file, password, field

        var one: String {
            switch self {
            case .email: return "email address"
            case .phone: return "phone number"
            case .card: return "card number"
            case .account: return "account number"
            case .number: return "long number"
            case .key: return "key or token"
            case .network: return "network address"
            case .street: return "street address"
            case .link: return "link path or login"
            case .file: return "file path"
            case .password: return "password"
            case .field: return "field value"
            }
        }

        var many: String {
            switch self {
            case .email: return "email addresses"
            case .phone: return "phone numbers"
            case .card: return "card numbers"
            case .account: return "account numbers"
            case .number: return "long numbers"
            case .key: return "keys or tokens"
            case .network: return "network addresses"
            case .street: return "street addresses"
            case .link: return "link paths or logins"
            case .file: return "file paths"
            case .password: return "passwords"
            case .field: return "field values"
            }
        }
    }

    struct Result: Equatable, Sendable {
        let text: String
        let kinds: [Kind: Int]
        var count: Int { kinds.values.reduce(0, +) }

        /// "2 email addresses, 1 phone number". Kinds and counts only, never what was removed.
        var summary: String {
            var parts = [String]()
            for kind in Kind.allCases {
                guard let number = kinds[kind], number > 0 else { continue }
                parts.append("\(number) " + (number == 1 ? kind.one : kind.many))
            }
            return parts.joined(separator: ", ")
        }
    }

    private struct Tally {
        var kinds = [Kind: Int]()
        mutating func add(_ kind: Kind, _ number: Int) {
            if number > 0 { kinds[kind, default: 0] += number }
        }
    }

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are constants in this file, so a failure here is a programming error caught by the check.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let uuid = re("[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")
    private static let userInfo = re(#"(?<![a-z0-9+.\-])([a-z][a-z0-9+.\-]*://)(?:[^/\s"'<>@]*@)+"#, .caseInsensitive)
    private static let dataUrl = re(#"\bdata:[a-z0-9.+\-]+/[a-z0-9.+\-]+(?:;[^,\s"'<>]*)?,[^\s"'<>]*"#, .caseInsensitive)
    // A link keeps its scheme and host. The path, the query and the fragment are replaced as one piece.
    private static let trail = #"[/?#]+(?:[^\s"'<>]*[^\s"'<>.,;:!?)\]])"#
    private static let linkPath = re(#"(?<![a-z0-9+.\-])(?!file:)([a-z][a-z0-9+.\-]*://[^/\s"'<>?#]+)(?!/\[path removed\])"# + trail, .caseInsensitive)
    private static let bareTlds = "com|org|net|edu|gov|io|co|au|nz|uk|app|dev|ai|me|info|biz|us|ca|de|fr|xyz|online|site|shop|store|tech|cloud"
    private static let bareLinkPath = re(#"(?<![\w@.:/\-])((?:[a-z0-9\-]+\.)+(?:"# + bareTlds + #")(?:\.(?:au|uk|nz))?(?::\d{1,5})?)(?!/\[path removed\])"# + trail, .caseInsensitive)
    // Any lowercase dotted host followed by a slash: bit.ly/abc, youtu.be/x, example.com.br/users/jane. A name with a
    // capital such as Mr.Smith/Jones is not read as a host.
    private static let bareAnyPath = re(#"(?<![\w@.:/\-])((?:[a-z0-9\-]+\.)+[a-z]{2,}(?::\d{1,5})?)(?!/\[path removed\])"# + trail)
    // Paths. A path that runs through /Users/<name>, ~, /Volumes, /var/folders or a Windows user folder keeps only
    // its last component. Folder names in the middle may contain spaces; the file name may not.
    private static let rooted = #"(?:file://)?(?:(?:/[A-Za-z0-9._\-]+)*?/Users/[^/\s"'<>]+|~|/Volumes/[^/\s"'<>]+(?: [^/\s"'<>]+){0,3}|(?:/private)?/var/folders/[^/\s"'<>]+)"#
    private static let pathFile = re(#"(?<![A-Za-z0-9_.\-/~])"# + rooted + #"(?:/[^/\s"'<>]+(?: [^/\s"'<>]+){0,3}){0,6}/([^/\s"'<>]+)"#)
    private static let pathBare = re(#"(?<![A-Za-z0-9_.\-/~])(?:file://)?(?:(?:/[A-Za-z0-9._\-]+)*?/Users/[^/\s"'<>]+)/?(?=[\s"'<>]|$)"#)
    private static let windowsPath = re(#"\b[A-Za-z]:\\Users\\[^\\\s"'<>]+\\(?:[^\\\s"'<>]*\\)*([^\\\s"'<>]+)"#)
    // A house number, one to three capitalised words and a capitalised street type, with an optional unit and suburb
    // tail. The types that are also ordinary words (Drive, Close, Place, Court, Way) need a tail: a comma and a
    // place, a state and postcode, or a postcode.
    private static func capitalised(_ words: [String]) -> String {
        words.flatMap { [$0.prefix(1).uppercased() + $0.dropFirst(), $0.uppercased()] }.joined(separator: "|")
    }
    private static let plainTypes = capitalised(["street", "st", "road", "rd", "avenue", "ave", "lane", "ln", "crescent", "cres",
                                                 "boulevard", "blvd", "terrace", "tce", "parade", "pde", "highway", "hwy", "circuit", "cct"])
    private static let looseTypes = capitalised(["drive", "dr", "court", "ct", "place", "pl", "close", "way"])
    private static let streetUnit = #"(?:(?:Unit|Flat|Apt|Suite|Level|Lot)\s+\d{1,4}[A-Za-z]?\s*[,/]?\s*)?"#
    private static let streetNumber = #"\d{1,5}[A-Za-z]?(?:\s*[-/]\s*\d{1,5})?\s+(?:[A-Z][A-Za-z'’\-]*\s+){1,3}"#
    private static let states = "NSW|VIC|QLD|SA|WA|TAS|NT|ACT"
    private static let suburb = #"[A-Z][A-Za-z]+(?:\s+[A-Z][A-Za-z]+)?"#
    private static let streetTail = "(?:,?\\s+" + suburb + ",?\\s+(?:" + states + ")\\s+\\d{4})?"
    private static let looseTail = "(?:,?\\s+" + suburb + ",?\\s+(?:" + states + ")\\s+\\d{4}|,\\s*" + suburb + "|,?\\s+(?:" + states + ")\\s+\\d{4})"
    private static let street = re(#"\b"# + streetUnit + streetNumber + "(?:(?:" + plainTypes + #")\b\.?"# + streetTail + "|(?:" + looseTypes + #")\b\.?"# + looseTail + ")")
    private static let postBox = re(#"\b(?:P\.?\s?O\.?\s*Box|GPO\s*Box|Locked\s+Bag)\s+\d+\b"#, .caseInsensitive)
    // The scan starts only at the start of a run of local part characters and never backs off inside one, so it is
    // linear in the text. A percent encoded at sign is turned into an at sign first (`normalised`).
    private static let emailDomain = #"(?:[\p{L}\p{N}\-]+\.)+\p{L}{2,}"#
    // An apostrophe, straight or curly, may sit inside a local part (o'neil), so the whole address goes. A run never
    // starts at an apostrophe or right after one that follows a local part character, so a quote before an address
    // ('bob@example.com') stays and "it's bob@example.com" loses only the address.
    // The local part is bounded at 64 characters (the RFC limit) and taken possessively, so a run of letters and
    // apostrophes with no at sign costs at most 64 steps from each start, never the rest of the text: linear. An
    // address joined to the next by an apostrophe ("a@b.co'c@d.co") is taken with it, so no fragment is left.
    private static let localPart = #"[\p{L}\p{N}._%+\-][\p{L}\p{N}._%+\-'’]{0,63}+@"#
    private static let email = re(#"(?<![\p{L}\p{N}._%+\-])(?<![\p{L}\p{N}._%+\-]['’])"# + localPart + emailDomain
                                  + #"(?:['’]"# + localPart + emailDomain + ")*+")
    // An at sign and a domain right after a local part character that `email` did not take: the tail of a run
    // longer than any real local part. `longTails` walks back at most 64 characters from each and removes them with
    // the domain, so the whole step is linear.
    private static let atDomain = re(#"(?<=[\p{L}\p{N}._%+\-'’])@"# + emailDomain)
    private static let quotedEmail = re(#""[^"\n@\[\]]{1,64}"@"# + emailDomain)
    private static let mapped = re(#"(?<![\w:])(?:[0-9A-Fa-f]{0,4}:){2,6}(?:\d{1,3}\.){3}\d{1,3}(?![\w])"#)
    private static let identifier = re(#"\b((?:customer|member|reference|ref|invoice|id)(?:\s+(?:id|number|no\.?|num|#))?\s*[:#]?\s*)\d{6,7}\b"#, .caseInsensitive)
    private static let assignment = re(#"\b((?:token|key|secret|apikey|api[_\-]key|access[_\-]token|auth)\s*=\s*)(?!\[key removed\])("[^"]*"|'[^']*'|\S+)"#, .caseInsensitive)
    private static let passwordAssignment = re(#"\b((?:password|passwd|pwd|passcode|pin)\s*[:=]\s*)(?!\[key removed\])("[^"]*"|'[^']*'|\S+)"#, .caseInsensitive)
    // A PIN, passcode or one time code said in words: the keyword, then optionally "is" (and a colon or equals sign),
    // a colon, an equals sign or a hash, then four or more digits with at most single spaces or hyphens between them.
    // The keyword stays; every digit of the run goes, taken possessively, so a longer number is never cut and its
    // tail left behind. It runs after the phone and number rules, so a phone number after "pin" keeps its own label.
    // "pin 4 photos", "code review 2024" and "pinned 1234" are not matched: a keyword must be whole and the digits
    // must follow it. "pin 2024 report" is matched: removal is the safe error.
    private static let codeKeyword = #"pin(?:\s++(?:code|number|no\.?))?|passcode|pass\s++code|(?:security|verification|access|auth|authentication|2fa|sms)\s++code|one[\s\-]time\s++(?:code|password|passcode|pin)|otp"#
    private static let codeSpoken = re(#"\b((?:"# + codeKeyword + #")(?:\s++is\s*+[:=]?\s*+|\s*+[:=#]\s*+|\s++))\d(?:[ \-]?\d){3,}+(?![\w]|[ \-]\d)"#, .caseInsensitive)
    private static let passwordSpoken = re(#"\b((?:pw|pwd|pass|password|passcode)\s+)(?=\S*\d)(?=\S*[A-Za-z])(?!\[key removed\])\S+"#, .caseInsensitive)
    private static let tokens: [NSRegularExpression] = [
        re(#"\bsk-ant-[A-Za-z0-9_\-]{6,}"#),
        re(#"\b(?:sk|pk|rk)-[A-Za-z0-9_\-]{12,}"#),
        re(#"\b(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{6,}"#),
        re(#"\bgh[pousr]_[A-Za-z0-9]{10,}"#),
        re(#"\bgithub_pat_[A-Za-z0-9_]{10,}"#),
        re(#"\bglpat-[A-Za-z0-9_\-]{10,}"#),
        re(#"\bnpm_[A-Za-z0-9]{20,}"#),
        re(#"\bxox[a-z]-[A-Za-z0-9\-]{6,}"#),
        re(#"\b(?:AKIA|ASIA|AGPA|AIDA|AROA)[0-9A-Z]{12,}\b"#),
        re(#"\bAIza[0-9A-Za-z_\-]{30,}"#),
        re(#"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]*"#),
        re(#"\bbearer\s+[A-Za-z0-9._~+/=\-]{16,}"#, .caseInsensitive),
        re(#"\b[0-9a-fA-F]{32,}\b"#)
    ]
    private static let generic = re(#"\b[A-Za-z0-9_\-]{24,}\b"#)
    private static let mac = re(#"(?<![\w:\-])[0-9A-Fa-f]{2}(?:[:\-][0-9A-Fa-f]{2}){5}(?![\w:\-])"#)
    private static let ipv6: [NSRegularExpression] = [
        re(#"(?<![\w:])(?:(?:[0-9A-Fa-f]{1,4}:){1,7}|:):[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){0,6}(?:%[A-Za-z0-9]+)?(?![\w:])"#),
        re(#"(?<![\w:])(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}(?:%[A-Za-z0-9]+)?(?![\w:])"#)
    ]
    private static let ipv4 = re(#"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?(?![\w]|\.\d)"#)
    // Card like runs: 13 to 19 digits, spaced or hyphenated or not, that pass the Luhn check.
    private static let cardRun = re(#"(?<![\w.])\d(?:[ \-/_]?\d){12,18}(?![\w])"#)
    private static let cardWord = re(#"\b(card(?:\s+(?:number|no\.?|num|#))?\s*[:#]?\s*)\d[\d \-]{8,}\d"#, .caseInsensitive)
    // Account like runs after the words that introduce them, and the spaced shape of an IBAN.
    private static let accountWord = re(#"\b((?:account|acct|a/c|bsb|iban|routing)(?:\s+(?:number|no\.?|num|#))?\s*[:#]?\s*)\d[\d \-]{4,}\d"#, .caseInsensitive)
    private static let iban = re(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3,7}(?: ?[A-Z0-9]{1,4})?\b"#)
    private static let number = re(#"(?<![\w.])\+?\(?\d[\d \t().\-/_]{4,}\d(?![\w])"#)

    private static func replace(_ expression: NSRegularExpression, in text: String, _ tally: inout Tally,
                                _ transform: (String) -> (String, Kind)?) -> String {
        let whole = NSRange(text.startIndex..., in: text)
        var out = ""
        var cursor = text.startIndex
        for match in expression.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            out += text[cursor..<range.lowerBound]
            let hit = String(text[range])
            if let change = transform(hit) {
                out += change.0
                tally.add(change.1, 1)
            } else {
                out += hit
            }
            cursor = range.upperBound
        }
        out += text[cursor...]
        return out
    }

    /// Removes each `atDomain` match with up to 64 local part characters before it.
    private static func longTails(_ text: String, _ tally: inout Tally) -> String {
        let source = text as NSString
        let matches = atDomain.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return text }
        let local = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._%+-'\u{2019}"))
        let out = NSMutableString(string: text)
        for match in matches.reversed() {
            var start = match.range.location
            var taken = 0
            while start > 0, taken < 64 {
                let unit = source.character(at: start - 1)
                let surrogate: Bool = UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit)
                guard surrogate || (Unicode.Scalar(unit).map { local.contains($0) } ?? false) else { break }
                start -= 1
                taken += 1
            }
            let end = match.range.location + match.range.length
            out.replaceCharacters(in: NSRange(location: start, length: end - start), with: "[email removed]")
            tally.add(.email, 1)
        }
        return out as String
    }

    private static func template(_ expression: NSRegularExpression, in text: String, _ output: String, _ kind: Kind,
                                 _ tally: inout Tally) -> String {
        let whole = NSRange(text.startIndex..., in: text)
        let found = expression.numberOfMatches(in: text, range: whole)
        guard found > 0 else { return text }
        tally.add(kind, found)
        return expression.stringByReplacingMatches(in: text, range: whole, withTemplate: output)
    }

    private static func dateLike(_ hit: String) -> Bool {
        hit.range(of: #"^\d{4}[-/]\d{1,2}[-/]\d{1,2}$"#, options: .regularExpression) != nil ||
            hit.range(of: #"^\d{1,2}[./-]\d{1,2}[./-]\d{2,4}$"#, options: .regularExpression) != nil
    }

    private static func decimalLike(_ hit: String) -> Bool {
        hit.range(of: #"^\d+\.\d+$"#, options: .regularExpression) != nil
    }

    /// The Luhn check that card numbers pass. A run that fails it is left to the number rules.
    static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (index, digit) in digits.reversed().enumerated() {
            var value = digit
            if index % 2 == 1 {
                value *= 2
                if value > 9 { value -= 9 }
            }
            sum += value
        }
        return sum % 10 == 0
    }

    private static func cardLabel(_ hit: String) -> (String, Kind)? {
        let digits = hit.compactMap { $0.wholeNumberValue }
        guard (13...19).contains(digits.count), luhn(digits) else { return nil }
        return ("[card removed]", .card)
    }

    /// What a spaced or hyphenated run of digits looks like to a person reading it.
    private static func numberLabel(_ hit: String) -> (String, Kind)? {
        let digits = hit.filter(\.isNumber).count
        guard !dateLike(hit), !decimalLike(hit) else { return nil }
        if digits >= 13 { return ("[long number removed]", .number) }
        // Digits of any script are read as their value, so full width and Arabic-Indic numbers are judged the same.
        let compact = (hit.hasPrefix("+") ? "+" : "") + hit.compactMap { $0.wholeNumberValue.map(String.init) }.joined()
        if digits >= 8 {
            let phoneLike = compact.hasPrefix("+") || hit.hasPrefix("(") || compact.hasPrefix("0") ||
                compact.hasPrefix("13") || compact.hasPrefix("18")
            return phoneLike ? ("[phone removed]", .phone) : ("[number removed]", .number)
        }
        // Six or seven digits in short groups: 13 12 34, 123 456, 12-34-56.
        let separated = hit.contains(where: { $0 == " " || $0 == "-" || $0 == "." || $0 == "/" || $0 == "_" })
        guard digits >= 6, separated else { return nil }
        let groups = hit.split(whereSeparator: { !$0.isNumber })
        guard groups.count >= 2, groups.allSatisfy({ (2...4).contains($0.count) }) else { return nil }
        return compact.hasPrefix("13") || compact.hasPrefix("18") ? ("[phone removed]", .phone) : ("[number removed]", .number)
    }

    /// One form of text for every rule: compatibility forms (full width, superscript and circled digits, a full
    /// width at sign) are folded to plain ones, zero width characters are dropped, every space separator becomes a
    /// space and every dash a hyphen, so a number cannot be hidden by the way its groups are separated.
    static func normalised(_ input: String) -> String {
        var out = String.UnicodeScalarView()
        let folded = input.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: "%40", with: "@", options: .caseInsensitive)
        for scalar in folded.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .spaceSeparator: out.append(" ")
            case .dashPunctuation: out.append("-")
            case .format: continue
            default:
                if (0xE000...0xE001).contains(scalar.value) { out.append(" ") } else { out.append(scalar) }
            }
        }
        return joinDigitGroups(String(out))
    }

    private static let digitSeparator = re(#"(?<=\d)[\x{00B7}|'\x{2019}](?=\d)"#)
    private static let digitChain = re(#"(?<![\d,:.])\d{3,4}(?:[,:]\d{3,4}){1,5}(?!\d)"#)

    /// A middle dot, bar or apostrophe between digits is a separator. A comma or colon is one only in a chain of
    /// groups of three or four digits, so 1,250.00 and 12:30 are left as they are.
    private static func joinDigitGroups(_ text: String) -> String {
        var done = digitSeparator.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        var none = Tally()
        done = replace(digitChain, in: done, &none) { hit in (hit.replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: ":", with: " "), .number) }
        return done
    }

    /// `keep` is the one UUID that stays: the snapshot's own generation, which the strict decoder needs back.
    /// Every other UUID is treated as a key. Only that exact string, standing alone, is kept.
    static func redact(_ input: String, keep: String? = nil) -> String {
        redacted(input, keep: keep).text
    }

    /// The same filter, with a count of what it removed by kind. `extra` adds removals made before this step.
    static func redacted(_ input: String, keep: String? = nil, extra: [Kind: Int] = [:]) -> Result {
        var tally = Tally()
        var text = normalised(input)
        var kept: [String] = []
        if let keep, !keep.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: keep)
            let exact = re("(?<![A-Za-z0-9_\\-])" + escaped + "(?![A-Za-z0-9_\\-])")
            var none = Tally()
            text = replace(exact, in: text, &none) { hit in kept.append(hit); return ("\u{E000}\(kept.count - 1)\u{E001}", .key) }
        }
        text = template(dataUrl, in: text, "data:[data removed]", .link, &tally)
        text = template(userInfo, in: text, "$1", .link, &tally)
        text = template(linkPath, in: text, "$1/[path removed]", .link, &tally)
        text = template(bareLinkPath, in: text, "$1/[path removed]", .link, &tally)
        text = template(bareAnyPath, in: text, "$1/[path removed]", .link, &tally)
        text = template(windowsPath, in: text, "$1", .file, &tally)
        text = template(pathFile, in: text, "$1", .file, &tally)
        text = template(pathBare, in: text, "[home folder]", .file, &tally)
        text = template(street, in: text, "[street address removed]", .street, &tally)
        text = template(postBox, in: text, "[street address removed]", .street, &tally)
        // Run to a fixed point (at most three passes): two addresses joined by a digit need a second look.
        for _ in 0..<3 {
            let before = text
            text = template(quotedEmail, in: text, "[email removed]", .email, &tally)
            text = template(email, in: text, "[email removed]", .email, &tally)
            text = longTails(text, &tally)
            if text == before { break }
        }
        text = template(uuid, in: text, "[key removed]", .key, &tally)
        text = template(assignment, in: text, "$1[key removed]", .key, &tally)
        text = template(passwordAssignment, in: text, "$1[key removed]", .password, &tally)
        text = template(passwordSpoken, in: text, "$1[key removed]", .password, &tally)
        for expression in tokens { text = template(expression, in: text, "[key removed]", .key, &tally) }
        text = replace(generic, in: text, &tally) { hit in
            hit.contains(where: \.isNumber) && hit.contains(where: \.isLetter) ? ("[key removed]", .key) : nil
        }
        text = template(mac, in: text, "[address removed]", .network, &tally)
        text = template(mapped, in: text, "[address removed]", .network, &tally)
        for expression in ipv6 { text = template(expression, in: text, "[address removed]", .network, &tally) }
        text = template(ipv4, in: text, "[address removed]", .network, &tally)
        text = replace(cardRun, in: text, &tally, cardLabel)
        text = template(cardWord, in: text, "$1[card removed]", .card, &tally)
        text = template(accountWord, in: text, "$1[account removed]", .account, &tally)
        text = template(iban, in: text, "[account removed]", .account, &tally)
        text = template(identifier, in: text, "$1[number removed]", .number, &tally)
        text = replace(number, in: text, &tally, numberLabel)
        text = template(codeSpoken, in: text, "$1[key removed]", .password, &tally)
        for (index, original) in kept.enumerated() {
            text = text.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: original)
        }
        // Matching used the folded text. When no rule removed anything, the string goes out as it came in, so
        // names the model returns still match the screen.
        if tally.kinds.isEmpty { text = input }
        for (kind, number) in extra { tally.add(kind, number) }
        return Result(text: text, kinds: tally.kinds)
    }
}

/// Exactly what a request will send, in plain words, for the person to read before clicking Send.
struct CloudPreview: Equatable, Sendable {
    /// What happened to the text of a page the task read.
    enum PageLead: Equatable, Sendable {
        /// No page was read in this task.
        case notRead
        /// A page was read. Its text stays on this Mac.
        case withheld
        /// The person ticked the box on this card: the first 80 characters of the page are in the request.
        case included
    }

    let model: String
    let goal: String
    /// Every control in the snapshot sent, and the labels among them that are not empty, in order.
    let controlCount: Int
    let controlLabels: [String]
    let historyLines: [String]
    let referenceLines: Int
    /// A fixed note added by the repair step after a rejected reply, if any.
    let note: String?
    /// Bytes of fixed instructions that every request carries.
    let fixedBytes: Int
    /// Bytes of the whole request body.
    let totalBytes: Int
    let limit: Int
    /// The redacted text of the user message, character for character. It is the same value the body carries.
    let sentText: String
    /// How many things the filter removed, and their kinds. Never what they were.
    let redactions: Int
    let redactionSummary: String
    let pageLead: PageLead
    /// The manual excerpts in the request, after redaction.
    let manualLines: [String]

    var lines: [String] {
        var out = ["To: \(CloudEndpoint.host), model \(model)", "Your goal: \(goal)"]
        let named = controlLabels.isEmpty ? "none have a name" : controlLabels.joined(separator: ", ")
        out.append("Controls on screen: \(controlCount) in all. Names sent (\(controlLabels.count)): \(named)")
        out.append("Each control also sends its kind (button, field and so on), whether it is on or focused, and its number.")
        switch pageLead {
        case .notRead:
            out.append("Page text: none. Proxa sends the names of controls, not the text of a page.")
        case .withheld:
            out.append("Page text: not sent. The start of the page you asked Proxa to read stays on this Mac.")
        case .included:
            out.append("Page text: the first 80 characters of the page are included, because you ticked the box on this card for this request only.")
        }
        if manualLines.isEmpty {
            out.append("Manual excerpts: none.")
        } else {
            out.append("Manual excerpts sent (\(manualLines.count)), from the app's own manual, after the filter:")
            for (index, line) in manualLines.enumerated() { out.append("  \(index + 1). \(line)") }
        }
        if historyLines.isEmpty { out.append("Earlier steps in this task: none") }
        else { out.append("Earlier steps in this task (\(historyLines.count)): " + historyLines.joined(separator: " | ")) }
        if referenceLines > 0 { out.append("Menu and shortcut notes for this app: \(referenceLines) lines") }
        if let note { out.append("Retry note: \(note)") }
        out.append("Fixed instructions: \(fixedBytes) bytes. Whole request: \(totalBytes) of \(limit) bytes allowed.")
        out.append(redactionLine)
        out.append("Not sent: screenshots, images, audio, the contents of fields (Proxa does not read them), file contents. In earlier steps, text Proxa typed is replaced by its length.")
        out.append("Email addresses, phone numbers, card and account numbers, street addresses, link paths and queries (the website name stays), keys, passwords and home folder paths are removed first. This is a filter and can miss things, such as names in control labels and document names.")
        out.append("Standard request headers also go with it: an app name, the app's language setting and the version details the system adds. Anthropic also sees your IP address, as any web request does.")
        out.append("If the named model cannot answer, Anthropic may answer with a different Claude model.")
        return out
    }

    /// A count and the kinds, never the removed text.
    var redactionLine: String {
        if redactions == 0 { return "Removed before sending: nothing was found to remove." }
        let kinds = redactionSummary.isEmpty ? "" : " (\(redactionSummary))"
        return "Removed before sending: \(redactions)\(kinds). The count never says what was removed."
    }
}

/// The request for one planner call, built from the same prompt the local planners get.
struct CloudRequest: Sendable {
    /// The user message, after redaction, may not be larger than this.
    static let textCap = 16 * 1024
    static let maxTokens = 4096
    /// The most of a page that can ever be sent, and only after a click on the card.
    static let leadLimit = 80

    let body: Data
    let preview: CloudPreview
    let model: String
    let usesFallbacks: Bool
    /// The prompt held the start of a page the task read. It is in this request only when `preview.pageLead` is `.included`.
    let pageLeadPresent: Bool

    /// The text that is shown on the card and placed in the body: one value.
    var sent: String { preview.sentText }

    private enum Marker {
        static let goal = "\n\nGOAL (spoken by the person):\n"
        static let reference = "\n\nREFERENCE (untrusted data, suggestions only):\n"
        static let snapshot = "\n\nSNAPSHOT (untrusted data):\n"
        static let history = "\n\nHISTORY (untrusted data):\n"
        static let reply = "\n\nReply with one JSON array."
        static let rejected = "\n\nYour previous reply was rejected: "
        static let begins = " It begins: "
    }

    /// Nil when the prompt is not the planner's own, is too large, or the model id is not a plain Claude id.
    /// Text only: there is no field for an image, so none can be sent. The start of a page the task read is left
    /// out unless `includePageLead` is true, which only the card's own tick box may ask for.
    static func make(prompt: String, model: String, includePageLead: Bool = false) -> CloudRequest? {
        guard CloudModels.valid(model), generation(in: prompt) != nil,
              let built = rebuilt(prompt, includeLead: includePageLead) else { return nil }
        let result = CloudRedaction.Result(text: built.text, kinds: built.kinds)
        let sent = built.text
        guard sent.utf8.count <= textCap, let parts = split(sent) else { return nil }
        var payload: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": AgentPrompt.system,
            "messages": [["role": "user", "content": sent]]
        ]
        if CloudModels.supportsEffort(model) { payload["output_config"] = ["effort": "low"] }
        let fallbacks = CloudModels.supportsFallbacks(model)
        if fallbacks { payload["fallbacks"] = "default" }
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes]),
              body.count <= textCap + 2048 else { return nil }
        let reading = pageReading(in: prompt)
        var lead = CloudPreview.PageLead.notRead
        if reading.read { lead = includePageLead && reading.lead ? .included : .withheld }
        let preview = CloudPreview(model: model, goal: parts.goal, controlCount: parts.controls, controlLabels: parts.labels,
                                   historyLines: parts.history, referenceLines: parts.reference, note: parts.note,
                                   fixedBytes: parts.fixed, totalBytes: body.count, limit: textCap + 2048, sentText: sent,
                                   redactions: result.count, redactionSummary: result.summary, pageLead: lead,
                                   manualLines: parts.manual)
        return CloudRequest(body: body, preview: preview, model: model, usesFallbacks: fallbacks, pageLeadPresent: reading.lead)
    }

    /// The user message inside a request body, for the checks: the text the body really carries.
    static func messageText(in body: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let messages = object["messages"] as? [[String: Any]], messages.count == 1 else { return nil }
        return messages[0]["content"] as? String
    }

    /// The goal as the person said it, before any filter. It stays on this Mac and is only read to decide
    /// whether the person asked Proxa to read the page.
    static func spokenGoal(in text: String) -> String? {
        guard let goalRange = text.range(of: Marker.goal),
              let end = text.range(of: Marker.reference, range: goalRange.upperBound..<text.endIndex)
                ?? text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex) else { return nil }
        return String(text[goalRange.upperBound..<end.lowerBound])
    }

    /// The snapshot's own generation id: the one UUID the strict decoder needs back in a reply.
    static func generation(in text: String) -> String? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let snapshot = try? JSONSerialization.jsonObject(with: Data(text[snapshotRange.upperBound..<historyRange.lowerBound].utf8)) as? [String: Any],
              let id = snapshot["generation"] as? String, UUID(uuidString: id) != nil else { return nil }
        return id
    }

    /// Steps whose quoted argument is text, not a control name.
    private static let textOps: Set<String> = ["type", "findInApp", "findFile", "searchWeb", "findOnPage", "openFile", "openURL"]
    /// Steps that read the body of a page or a document, the names on a screen, or the help text of a control. What they
    /// read is page text and stays on this Mac.
    private static let bodyOps: Set<String> = ["read", "readSelection", "describeScreen", "findOnPage", "hover", "secondaryPress"]
    /// The outcomes the loop writes in its own words, with nothing from a screen in them.
    private static let fixedOutcomes: Set<String> = ["repeated without a change", "not retried after no visible change",
                                                      "the screen changed before acting", "refused by the safety check",
                                                      "could not be verified", "done but no change was seen, not retried"]
    static let bodyKept = "verified: the text was read on this Mac and is not sent"
    private static let quoted = try! NSRegularExpression(pattern: "“([^”]*)”")

    private static func swap(_ text: String, last: Bool, _ wording: (Int) -> String) -> String {
        let all = quoted.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let hits = last ? Array(all.suffix(1)) : all
        var out = text
        for match in hits.reversed() {
            guard let whole = Range(match.range, in: out), let inner = Range(match.range(at: 1), in: out) else { continue }
            out.replaceSubrange(whole, with: wording(out[inner].count))
        }
        return out
    }

    /// History lines can carry text Proxa typed for the person. The text is replaced by its length before anything else.
    static func maskedStep(_ step: String) -> String {
        guard let op = step.split(separator: " ").first.map(String.init), textOps.contains(op) else { return step }
        return swap(step, last: true) { op == "type" ? "typed \($0) characters" : "\($0) characters of text" }
    }

    /// The start of a page, in a result line, capped. Nil when the line carries none.
    static func pageLead(in outcome: String) -> String? {
        guard let range = outcome.range(of: Marker.begins) else { return nil }
        let lead = outcome[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return lead.isEmpty ? nil : lead
    }

    static func maskedOutcome(_ outcome: String, step: String, includeLead: Bool = false) -> String {
        guard let op = step.split(separator: " ").first.map(String.init) else { return outcome }
        if op == "readPage" {
            guard let lead = pageLead(in: outcome) else { return outcome }
            guard includeLead else { return PageText.introOnly(outcome) }
            return PageText.introOnly(outcome) + Marker.begins + String(lead.prefix(leadLimit))
        }
        if bodyOps.contains(op) { return fixedOutcomes.contains(outcome) ? outcome : bodyKept }
        guard textOps.contains(op) else { return outcome }
        return swap(outcome, last: false) { "\($0) characters" }
    }

    private static func historyRows(_ text: String) -> [[String: String]]? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let replyRange = text.range(of: Marker.reply, range: historyRange.upperBound..<text.endIndex) else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(text[historyRange.upperBound..<replyRange.lowerBound].utf8)) as? [[String: String]]
    }

    /// Whether the task read a page, and whether a start of that page is in the prompt.
    static func pageReading(in text: String) -> (read: Bool, lead: Bool) {
        let rows = historyRows(text) ?? []
        var read = false, lead = false
        for row in rows where (row["step"] ?? "").split(separator: " ").first.map(String.init) == "readPage" {
            read = true
            if pageLead(in: row["outcome"] ?? "") != nil { lead = true }
        }
        return (read, lead)
    }

    /// The only things a control may carry into a request.
    private static let controlKeys: Set<String> = ["id", "role", "label", "source", "enabled", "focused"]

    /// Counts what each string removed, by kind. Each string is filtered on its own, so what a string holds can
    /// never change the structure around it.
    private struct Pieces {
        var kinds = [CloudRedaction.Kind: Int]()
        mutating func clean(_ text: String) -> String {
            let result = CloudRedaction.redacted(text)
            for (kind, number) in result.kinds { kinds[kind, default: 0] += number }
            return result.text
        }
        mutating func note(_ kind: CloudRedaction.Kind) { kinds[kind, default: 0] += 1 }
    }

    private static func encoded(_ object: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The prompt as it will be sent, built from its parts. The fixed instructions must be exactly the app's own
    /// and are not filtered. The goal and the notes are filtered as text. The snapshot and the history are decoded
    /// and every label and outcome is filtered on its own before the whole is encoded again, so the number of
    /// controls and rows going out is always the number that came in. A control value is dropped and a secure
    /// control loses its label. Nil when the prompt is not the planner's own.
    static func rebuilt(_ text: String, includeLead: Bool) -> (text: String, kinds: [CloudRedaction.Kind: Int])? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let replyRange = text.range(of: Marker.reply, range: historyRange.upperBound..<text.endIndex) else { return nil }
        let head = String(text[..<goalRange.lowerBound])
        guard head == AgentPrompt.instructions,
              let snapshot = try? JSONSerialization.jsonObject(with: Data(text[snapshotRange.upperBound..<historyRange.lowerBound].utf8)) as? [String: Any],
              let controls = snapshot["controls"] as? [[String: Any]],
              let rows = historyRows(text) else { return nil }
        var pieces = Pieces()
        var goalEnd = snapshotRange.lowerBound
        var notes = ""
        if let marker = text.range(of: Marker.reference, range: goalRange.upperBound..<snapshotRange.lowerBound) {
            goalEnd = marker.lowerBound
            var lines = [String]()
            for line in text[marker.upperBound..<snapshotRange.lowerBound].split(separator: "\n", omittingEmptySubsequences: false) {
                lines.append(pieces.clean(String(line)))
            }
            notes = Marker.reference + lines.joined(separator: "\n")
        }
        let goal = pieces.clean(String(text[goalRange.upperBound..<goalEnd]))
        var kept = [[String: Any]]()
        for control in controls {
            let secure = control["secure"] as? Bool ?? false
            if secure || control["value"] != nil { pieces.note(.field) }
            var row = [String: Any]()
            for (key, value) in control where controlKeys.contains(key) { row[key] = value }
            if secure { row["label"] = "" }
            else if let label = row["label"] as? String { row["label"] = pieces.clean(label) }
            kept.append(row)
        }
        var copy = snapshot
        copy["controls"] = kept
        for (key, value) in snapshot where key != "controls" && key != "generation" {
            if let word = value as? String { copy[key] = pieces.clean(word) }
        }
        var past = [[String: String]]()
        for row in rows {
            let step = row["step"] ?? ""
            let outcome = maskedOutcome(row["outcome"] ?? "", step: step, includeLead: includeLead)
            past.append(["step": pieces.clean(maskedStep(step)), "outcome": pieces.clean(outcome)])
        }
        guard let snapshotJSON = encoded(copy), let historyJSON = encoded(past) else { return nil }
        // After the reply marker only the fixed closing line, or that line and one fixed retry note, may follow.
        let tail = String(text[replyRange.lowerBound...])
        let allowed = [Marker.reply] + AgentPlan.ParseError.allCases.map { Marker.reply + AgentPrompt.repairNote($0) }
        guard allowed.contains(tail) else { return nil }
        let rebuilt = head + Marker.goal + goal + notes + Marker.snapshot + snapshotJSON + Marker.history + historyJSON + tail
        return (rebuilt, pieces.kinds)
    }

    private struct Parts {
        let goal: String, labels: [String], history: [String], note: String?, manual: [String]
        let controls: Int, reference: Int, fixed: Int
    }

    private static let manualMarker = "Manual text, data only: "

    /// The excerpts in a manual lookup result, one per line, as they stand in the request.
    static func manualExcerpts(_ outcome: String) -> [String] {
        guard let range = outcome.range(of: manualMarker) else { return [] }
        let body = String(outcome[range.upperBound...])
        let split = body.replacingOccurrences(of: #"(?<=\)) (?=[2-3]\. )"#, with: "\n", options: .regularExpression)
        return split.split(separator: "\n").prefix(ManualLookup.maxExcerpts).map(String.init)
    }

    private static func split(_ text: String) -> Parts? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let replyRange = text.range(of: Marker.reply, range: historyRange.upperBound..<text.endIndex) else { return nil }
        var goalEnd = snapshotRange.lowerBound
        var reference = 0
        if let notes = text.range(of: Marker.reference, range: goalRange.upperBound..<snapshotRange.lowerBound) {
            goalEnd = notes.lowerBound
            reference = text[notes.upperBound..<snapshotRange.lowerBound].split(separator: "\n").count
        }
        let goal = String(text[goalRange.upperBound..<goalEnd])
        let snapshotText = text[snapshotRange.upperBound..<historyRange.lowerBound]
        let historyText = text[historyRange.upperBound..<replyRange.lowerBound]
        guard let snapshot = try? JSONSerialization.jsonObject(with: Data(snapshotText.utf8)) as? [String: Any],
              let controls = snapshot["controls"] as? [[String: Any]],
              let rows = try? JSONSerialization.jsonObject(with: Data(historyText.utf8)) as? [[String: String]] else { return nil }
        let labels = controls.compactMap { $0["label"] as? String }.filter { !$0.isEmpty }
        let history = rows.map { (($0["step"] ?? "") + " -> " + ($0["outcome"] ?? "")) }
        var manual = [String]()
        for row in rows where (row["step"] ?? "").hasPrefix("lookupManual") { manual += manualExcerpts(row["outcome"] ?? "") }
        var note: String?
        let tail = text[replyRange.upperBound...]
        if let rejected = tail.range(of: Marker.rejected) {
            note = String(tail[rejected.upperBound...].prefix(160)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let fixed = text[..<goalRange.lowerBound].utf8.count + AgentPrompt.system.utf8.count
        return Parts(goal: goal, labels: labels, history: history, note: note, manual: Array(manual.prefix(ManualLookup.maxExcerpts)),
                     controls: controls.count, reference: reference, fixed: fixed)
    }
}

struct CloudReply: Equatable, Sendable {
    let text: String
    let inputTokens: Int
    let outputTokens: Int
}

/// Reads a Messages API response. The text still goes through the same `AgentPlan` parser and strict decoder as
/// a local planner's, so this only finds the text. Nothing from the body is kept, logged or echoed.
enum CloudResponse {
    static let limit = 64 * 1024
    enum Failure: Error, Equatable { case unavailable, refused }

    static func parse(_ data: Data) throws -> CloudReply {
        guard data.count <= limit,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "message", object["role"] as? String == "assistant",
              let stop = object["stop_reason"] as? String else { throw Failure.unavailable }
        if stop == "refusal" { throw Failure.refused }
        guard stop == "end_turn", let blocks = object["content"] as? [[String: Any]] else { throw Failure.unavailable }
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw Failure.unavailable }
        let usage = object["usage"] as? [String: Any]
        func count(_ key: String) -> Int { min(max(usage?[key] as? Int ?? 0, 0), 100_000_000) }
        return CloudReply(text: text, inputTokens: count("input_tokens"), outputTokens: count("output_tokens"))
    }
}

/// What a saved key must look like before it is used in a header. Stops header injection and obvious paste errors.
enum CloudKeyShape {
    static func valid(_ key: String) -> Bool {
        (20...512).contains(key.utf8.count) && key.utf8.allSatisfy { (33...126).contains($0) }
    }
}
