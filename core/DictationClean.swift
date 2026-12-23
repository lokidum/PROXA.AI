import Foundation

/// Deterministic clean-up of dictated text. When in doubt it leaves the text alone.
/// Digits, URLs, email addresses and quoted text are never touched.
enum DictationClean {
    private static let fillers = try! NSRegularExpression(
        pattern:"(?<![\\p{L}\\p{N}'’\\-])([Uu]m+|[Ee]rm?|(?<![Mm]m )(?<![Uu]h )(?<![Uu]h, )[Hh]mm+|(?<![Uu]h )(?<![Uu]h, )(?:[Uu]h+|[Aa]h)(?![ ,]+(?i:huh|oh|ha|uh)(?![\\p{L}\\p{N}])))(?![\\p{L}\\p{N}'’\\-])(?![!?]) *(,?)")
    /// Short words that are a false start when said twice with a filler between ("the uh the", "I um I"). Said
    /// twice with nothing between, only lower-case "the the" and "an an" are removed, because "Henry V I I" and
    /// "The The Beatles" are real words. "to", "of", "for", "with", "and", "or" and "but" are never removed, with or
    /// without a filler: "the person I spoke to um to confirm the booking", "what do you think of um of course not"
    /// and "what is it for um for example" need both copies. Only an exact repeat, same case, is removed, and never a
    /// capitalised copy in the middle of a sentence. "in", "on", "you", "my", "it", "a", "that", "had", "no", names
    /// and digits are left out. A filler stays when it comes straight before a capitalised word other than "I", a
    /// day or a month ("Um Kalthoum was a singer", "the um The Hague"), and interjections ("uh huh", "uh oh",
    /// "uh uh", "uh-uh", "ah ha", "mm hmm") are words. The rewrite check uses the same rules.
    static let stutters: Set<String> = ["the", "an", "i"]
    /// Before "I um I", the only words after which the first "I" is surely a false start. After any other word it may
    /// belong to what came before ("so do I um I mean it", "World War I um I believe", "Sam and I um I think").
    private static let beforeI: Set<String> = ["but", "because", "if", "when", "that", "well", "so", "yeah", "yes", "no", "okay", "ok",
                                               "since", "while", "how", "why", "where", "what", "i"]
    /// True when `word`, said twice the same way, is a false start whose first copy can go. `before` is the word
    /// before the first copy, nil when a mark or nothing stands there.
    static func falseStart(_ word:String, filler:Bool, before:String?) -> Bool {
        let lower = word.lowercased()
        guard stutters.contains(lower) else { return false }
        if word == "the" || word == "an" { return true }
        guard filler else { return false }
        if lower == "i", let before, !beforeI.contains(before.lowercased()) { return false }
        return true
    }

    /// Capitalised words that are never part of a name with the filler before them, so "so um Monday works" loses
    /// its filler.
    private static let calendar: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
                                                "january", "february", "march", "april", "may", "june", "july", "august",
                                                "september", "october", "november", "december"]
    static func dayOrMonth(_ word:String) -> Bool {
        var lower = word.lowercased().replacingOccurrences(of:"’", with:"'")
        if calendar.contains(lower) { return true }
        if lower.hasSuffix("'s") { lower.removeLast(2) } else if lower.hasSuffix("s") { lower.removeLast() }
        return calendar.contains(lower)
    }

    /// `text` without the fillers at its end, so a filler after another filler is judged by the words before both.
    private static let endFillers = try! NSRegularExpression(pattern:"(?:(?:^|(?<=[ \\t]))(?:[Uu]m+|[Uu]h+|[Ee]rm?|[Aa]h|[Hh]mm+),?[ \\t]*)+$")
    /// Stands for a removed filler inside one line, so punctuation it leaves joins the word before.
    private static let fillerMark = "\u{1}"
    private static let titles: Set<String> = ["mr", "mrs", "ms", "mx", "miss", "dr", "prof", "sir", "madam", "mister", "doctor",
                                               "professor", "saint", "st"]
    private static let spaces = try! NSRegularExpression(pattern:"[ \\t]+")
    private static let strayStop = try! NSRegularExpression(pattern:",\\s*([.?!])(?![\\p{L}\\p{N}])")
    private static let spaceBefore = try! NSRegularExpression(pattern:"(?<!\\d) +([,.;:!?])(?![\\p{L}\\p{N}])")

    static func tidy(_ raw:String, english:Bool = true) -> String { run(raw, capitalise:true, english:english) }

    /// For a field the app could not classify: remove fillers and stray spacing, but leave capitals alone.
    static func plain(_ raw:String, english:Bool = true) -> String { run(raw, capitalise:false, english:english) }

    private static func run(_ raw:String, capitalise:Bool, english:Bool) -> String {
        let (masked, spans) = ProtectedTokens.mask(raw)
        var text = masked.components(separatedBy:"\n").map { tidyLine($0, english:english) }.joined(separator:"\n")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.contains(where:{ $0.isLetter || $0.isNumber }) else { return "" }
        if capitalise, let first = text.first, first.isLowercase {
            let word = text.prefix(while:{ !$0.isWhitespace })
            if !word.dropFirst().contains(where:{ $0.isUppercase }) { text = first.uppercased() + text.dropFirst() }
        }
        return ProtectedTokens.unmask(text, spans)
    }

    private static func removeFillers(_ line:String) -> String {
        let ns = line as NSString
        var result = ns
        for match in fillers.matches(in:line, range:NSRange(location:0, length:ns.length)).reversed() {
            let word = ns.substring(with:match.range(at:1))
            // A capitalised word in the middle of a sentence, or one after a title, is a name, not a filler.
            let before = ns.substring(to:match.range.location).trimmingCharacters(in:.whitespaces)
            if let previous = before.split(separator:" ").last?.lowercased().trimmingCharacters(in:.punctuationCharacters),
               titles.contains(previous) { continue }
            if word.first?.isUppercase == true, let last = before.last, !".!?:\n".contains(last) { continue }
            if (word == "Er" || word == "Ah") && match.range(at:2).length == 0 { continue }
            // A filler said straight before a capitalised word other than "I" may be part of a name: kept in the
            // middle of a sentence ("the um The Hague") and when written with a capital itself ("Um Kalthoum").
            if match.range(at:2).length == 0 {
                let after = ns.substring(from:match.range.location + match.range.length)
                let next = after.drop(while:{ $0 == " " }).prefix(while:{ $0.isLetter || $0 == "'" || $0 == "’" })
                let pronoun = next == "I" || next.hasPrefix("I'") || next.hasPrefix("I’")
                if let initial = next.first, initial.isUppercase, !pronoun, !dayOrMonth(String(next)) {
                    let said = replace(endFillers, in:before, with:"").trimmingCharacters(in:.whitespaces)
                    let lower = said.lowercased()
                    let opening = said.isEmpty || ".!?:\n".contains(said.last!) || lower.hasSuffix("look up") || lower.hasSuffix("search for")
                    if word.first?.isUppercase == true || !opening { continue }
                }
            }
            if word.lowercased().hasPrefix("um") {
                let after = ns.substring(from:match.range.location + match.range.length)
                if let next = after.first(where:{ !$0.isWhitespace }), next.isNumber { continue }
            }
            result = result.replacingCharacters(in:match.range, with:" " + fillerMark + " ") as NSString
        }
        return result as String
    }

    private static func tidyLine(_ line:String, english:Bool) -> String {
        var text = english ? removeFillers(line) : line
        text = replace(spaces, in:text, with:" ")
        text = replace(strayStop, in:text, with:"$1")
        text = replace(spaceBefore, in:text, with:"$1")
        var words: [String] = []
        var afterFiller = false
        for piece in text.split(separator:" ") {
            var word = String(piece)
            if word.contains(fillerMark) {
                word = word.replacingOccurrences(of:fillerMark, with:"")
                if word.isEmpty { afterFiller = true; continue }
                // Punctuation left by a removed filler joins the word before it.
                if !word.contains(where:{ $0.isLetter || $0.isNumber }) {
                    if !words.isEmpty { words[words.count - 1] += word }
                    afterFiller = true
                    continue
                }
            }
            // A stutter repeats exactly, same case, a word on the safe list ("The the" and "Will will" stay). A
            // capitalised copy in the middle of a sentence may be a name and is never removed. A filler between the
            // two changes nothing about this.
            if repeats(word, after:words, filler:afterFiller), let last = words.last, let b = core(word),
               let end = word.range(of:b, options:.backwards) {
                words[words.count - 1] = last + String(word[end.upperBound...])
                afterFiller = false
                continue
            }
            words.append(word)
            afterFiller = false
        }
        return words.joined(separator:" ").trimmingCharacters(in:.whitespaces)
    }

    /// True when `word` says the last of `words` again as a false start.
    private static func repeats(_ word:String, after words:[String], filler:Bool) -> Bool {
        guard let last = words.last, let end = last.last, end.isLetter, let a = core(last), a == core(word) else { return false }
        if a != "I", let initial = a.first, initial.isUppercase, midSentence(words) { return false }
        var before: String? = nil
        if words.count > 1 {
            let previous = words[words.count - 2]
            if let mark = previous.last, mark.isLetter { before = core(previous) }
        }
        return falseStart(a, filler:filler, before:before)
    }

    /// True when the last word in `words` is not the first of a sentence.
    private static func midSentence(_ words:[String]) -> Bool {
        guard words.count >= 2, let end = words[words.count - 2].last else { return false }
        return !".!?".contains(end)
    }

    /// The letters of a word with surrounding punctuation removed, or nil when it holds anything else.
    private static func core(_ word:String) -> String? {
        let edge = CharacterSet.punctuationCharacters.union(.symbols)
        let value = word.trimmingCharacters(in:edge)
        guard !value.isEmpty, value.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" || $0 == "-" }) else { return nil }
        return value
    }

    private static func replace(_ expression:NSRegularExpression, in text:String, with template:String) -> String {
        expression.stringByReplacingMatches(in:text, range:NSRange(location:0, length:(text as NSString).length),
                                            withTemplate:template)
    }

    private static let leadingSearch = try! NSRegularExpression(
        pattern:"^(?:search for|look up)\\b[ ,:]*", options:[.caseInsensitive])

    /// For search and address fields: no capital, no sentence punctuation, no spoken "search for".
    static func query(_ raw:String, english:Bool = true) -> String {
        var text = run(raw, capitalise:false, english:english)
        let stripped = replace(leadingSearch, in:text, with:"")
        if stripped.contains(where:{ $0.isLetter || $0.isNumber }) { text = stripped }
        while let last = text.last, ".!?,;:".contains(last) { text.removeLast() }
        return text.trimmingCharacters(in:.whitespaces)
    }

    /// Short on-canvas copy: no closing full stop, but ? and ! stay, and so do abbreviations such as "a.m.".
    static func designCopy(_ raw:String, english:Bool = true) -> String {
        var text = tidy(raw, english:english)
        if text.hasSuffix("."), !text.hasSuffix("..") {
            let lastToken = text.split(whereSeparator:{ $0.isWhitespace }).last.map { String($0.dropLast()) } ?? ""
            if !lastToken.contains(".") { text.removeLast() }
        }
        return text
    }

    static func shape(_ raw:String, as format:WritingFormat, english:Bool = true) -> String {
        switch format {
        case .literal: return raw
        case .query: return query(raw, english:english)
        case .designCopy: return designCopy(raw, english:english)
        default: return tidy(raw, english:english)
        }
    }
}

/// Facts a rewrite must not lose or invent.
struct ProtectedTokens {
    enum Kind: Int { case quote, url, email, handle, tag, number, numberWord, proper }

    private static func expression(_ pattern:String, _ options:NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern:pattern, options:options)
    }

    private static let tail = "[^\\s.,;:!?)\\]'\"”’]"
    private static let numberWords = "zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|"
        + "fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|"
        + "thousand|million|billion|half|halves|quarter|dozen|first|second|third|fourth|fifth|sixth|seventh|eighth|"
        + "ninth|tenth|once|twice"
    private static let fractions = "\\x{00BC}-\\x{00BE}\\x{2150}-\\x{215E}\\x{2189}"
    private static let patterns: [(Kind, NSRegularExpression)] = [
        (.quote, expression("\"[^\"]++\"|“[^”]++”")),
        (.url, expression("\\bhttps?://[^\\s]*\(tail)|\\bwww\\.[^\\s]*\(tail)|(?<![@\\w./-])(?:[a-z0-9-]++\\.(?=[a-z0-9-]))++[a-z]{2,}(?![\\w-])"
                          + "(?:/[^\\s]*\(tail))?", .caseInsensitive)),
        (.email, expression("(?<![A-Za-z0-9._%+-])[A-Za-z0-9._%+-]++@[A-Za-z0-9-]++(?:\\.[A-Za-z0-9-]++)+")),
        (.handle, expression("(?<![\\w@])@[A-Za-z0-9_]{2,}")),
        (.tag, expression("(?<![\\w#&])#[\\p{L}\\p{N}_]+")),
        (.number, expression("(?:(?<![\\p{L}\\p{N}])[-+\\x{2212}])?\\p{Sc}?\\d+(?:[,.:/]\\d+)*[A-Za-z%]*")),
        (.numberWord, expression("[\(fractions)]|(?<![\\p{L}\\p{N}_])(?:\(numberWords))s?(?![\\p{L}\\p{N}_])", .caseInsensitive)),
        (.proper, properExpression)
    ]
    private static let properExpression = expression(
        "(?<![\\p{L}\\p{N}_@#'’/.])\\p{Lu}[\\p{L}\\p{N}]*(?:['’\\-][\\p{L}\\p{N}]+)*")
    private static let wordExpression = expression("[\\p{L}\\p{N}]+(?:['’\\-][\\p{L}\\p{N}]+)*")

    private static func collect(_ text:String, kinds:Set<Kind>, quotesExclusive:Bool = false,
                                sentenceStarts:Bool = false) -> [(Kind, NSRange)] {
        let ns = text as NSString
        var taken: [NSRange] = []
        var found: [(Kind, NSRange)] = []
        for (kind, expression) in patterns where kinds.contains(kind) {
            for match in expression.matches(in:text, range:NSRange(location:0, length:ns.length)) {
                let range = match.range
                if kind == .quote {
                    found.append((kind, range))
                    if quotesExclusive { taken.append(range) }
                    continue
                }
                guard !taken.contains(where:{ NSIntersectionRange($0, range).length > 0 }) else { continue }
                if kind == .proper {
                    let word = ns.substring(with:range)
                    if isFirstPerson(word) { continue }
                    if !sentenceStarts && startsSentence(ns, at:range.location) { continue }
                }
                taken.append(range)
                found.append((kind, range))
            }
        }
        return found.enumerated().sorted { ($0.element.1.location, $0.offset) < ($1.element.1.location, $1.offset) }
            .map { $0.element }
    }

    private static func isFirstPerson(_ word:String) -> Bool { word == "I" || word.hasPrefix("I'") || word.hasPrefix("I’") }

    private static func startsSentence(_ text:NSString, at location:Int) -> Bool {
        var index = location - 1
        while index >= 0 {
            guard let scalar = Unicode.Scalar(text.character(at:index)) else { return false }
            switch scalar {
            case " ", "\t", "\"", "“", "‘", "(", "[": index -= 1
            case ".", "!", "?", "\n": return true
            default: return false
            }
        }
        return true
    }

    static func extract(_ text:String) -> [String] {
        let ns = text as NSString
        let all = Set([Kind.quote, .url, .email, .handle, .tag, .number, .numberWord, .proper])
        return collect(text, kinds:all).map { ns.substring(with:$0.1) }
    }

    /// Swaps quotes, URLs and email addresses for placeholders so clean-up cannot touch them.
    static func mask(_ text:String) -> (String, [String]) {
        let ns = text as NSString
        var result = text as NSString
        var originals: [String] = []
        let found = collect(text, kinds:[.quote, .url, .email], quotesExclusive:true)
        for (index, item) in found.enumerated().reversed() {
            originals.insert(ns.substring(with:item.1), at:0)
            result = result.replacingCharacters(in:item.1, with:"\u{E000}\(index)\u{E001}") as NSString
        }
        return (result as String, originals)
    }

    static func unmask(_ text:String, _ originals:[String]) -> String {
        var result = text
        for (index, original) in originals.enumerated() {
            result = result.replacingOccurrences(of:"\u{E000}\(index)\u{E001}", with:original)
        }
        return result
    }

    private static let factKinds: [Kind] = [.url, .email, .handle, .tag, .number, .numberWord]

    /// Every fact in text order, per kind. Number words are compared without case. Quotes are sorted.
    private static func facts(_ text:String) -> [Kind: [String]] {
        let ns = text as NSString
        var result: [Kind: [String]] = [:]
        for (kind, range) in collect(text, kinds:Set(factKinds + [.quote])) {
            let value = ns.substring(with:range)
            result[kind, default:[]].append(kind == .numberWord ? value.lowercased() : value)
        }
        result[.quote] = (result[.quote] ?? []).sorted()
        return result
    }

    private static func capitalised(_ text:String) -> [(word:String, atStart:Bool)] {
        let ns = text as NSString
        let blocked = collect(text, kinds:[.url, .email, .handle, .tag]).map { $0.1 }
        return properExpression.matches(in:text, range:NSRange(location:0, length:ns.length)).compactMap { match in
            let word = ns.substring(with:match.range)
            guard !isFirstPerson(word),
                  !blocked.contains(where:{ NSIntersectionRange($0, match.range).length > 0 }) else { return nil }
            return (word, startsSentence(ns, at:match.range.location))
        }
    }

    private static func words(_ text:String) -> [String] {
        let ns = text as NSString
        return wordExpression.matches(in:text, range:NSRange(location:0, length:ns.length)).map {
            ns.substring(with:$0.range).lowercased()
        }
    }

    private static let allowed: Set<String> = ["hi", "hello", "hey", "dear", "thanks", "thank", "kind", "regards", "cheers",
                                               "best", "sincerely", "please", "could", "can", "would", "let", "also", "and",
                                               "but", "so", "the", "this", "that", "it", "we", "you", "i", "my", "our",
                                               "here", "there", "if", "when", "what", "how", "just", "sorry", "yes", "no"]

    private static func negations(_ text:String) -> Int {
        let plain: Set<String> = ["not", "no", "never", "cannot", "without"]
        return words(text).filter { plain.contains($0) || $0.hasSuffix("n't") || $0.hasSuffix("n’t") }.count
    }

    /// True when the hard facts match exactly: links, addresses, handles, tags, numbers, number words, quoted text
    /// and the count of negations. Names are not compared, so a spelling or style change may use it.
    static func sameFacts(_ a:String, _ b:String) -> Bool {
        let before = facts(a)
        let after = facts(b)
        for kind in factKinds + [.quote] where (before[kind] ?? []) != (after[kind] ?? []) { return false }
        return negations(a) == negations(b)
    }

    /// True only when every fact survived exactly. Any doubt returns false so the caller keeps the tidy text.
    static func preserved(raw:String, shaped:String) -> Bool {
        let before = facts(raw)
        let after = facts(shaped)
        for kind in factKinds + [.quote] where (before[kind] ?? []) != (after[kind] ?? []) { return false }
        guard negations(raw) == negations(shaped) else { return false }

        var total: [String: Int] = [:]
        var midSentence = Set<String>()
        for (word, atStart) in capitalised(raw) {
            total[word, default:0] += 1
            if !atStart { midSentence.insert(word) }
        }
        let shapedNames = capitalised(shaped).map { $0.word }
        var exact: [String: Int] = [:]
        for word in shapedNames { exact[word, default:0] += 1 }
        var lower: [String: Int] = [:]
        for word in words(shaped) { lower[word, default:0] += 1 }
        for (word, count) in total {
            let have = midSentence.contains(word) ? exact[word, default:0] : lower[word.lowercased(), default:0]
            if have < count { return false }
        }
        let known = Set(words(raw))
        for word in shapedNames {
            let key = word.lowercased()
            if !known.contains(key) && !allowed.contains(key) && !isFirstPerson(word) { return false }
        }
        return true
    }
}
