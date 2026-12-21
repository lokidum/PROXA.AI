import Foundation

/// Spoken style overrides that are done without a model: "more formal", "shorter" and "Australian spelling".
/// Each one is a fixed, small rule set that works on the shaped text. Anything a rule cannot do is left for the
/// optional local rewrite (`proxa.dictation.rewrite`, off by default), whose answer still has to pass the
/// protected-token gate in `DictationPipeline.accept` or is discarded. Pure Foundation, no logging.
enum DictationTransform: String, CaseIterable, Equatable {
    case shorter, moreFormal, australianSpelling

    /// Longest phrase first, so "make it shorter" is not read as "shorter" with a leftover.
    private static let phrases: [(String, DictationTransform)] = [
        ("make it more formal", .moreFormal), ("more formal", .moreFormal),
        ("make it shorter", .shorter), ("shorter", .shorter),
        ("australian spelling", .australianSpelling)
    ]

    /// Fixed order: trim first, then formalise, then spell.
    private static let order: [DictationTransform] = [.shorter, .moreFormal, .australianSpelling]

    private static func hasContent(_ text:String) -> Bool { text.contains(where:{ $0.isLetter || $0.isNumber }) }

    /// A spoken style phrase counts only at the very start or end and only when a comma or colon sets it apart,
    /// the same rule as "as an email". Without that, "make the days shorter" keeps its words. Up to three phrases
    /// may be stacked. Returns nil when there is none, or when nothing else would be left.
    static func extract(from text:String) -> ([DictationTransform], String)? {
        var rest = text.trimmingCharacters(in:.whitespacesAndNewlines)
        var found: [DictationTransform] = []
        scan: while found.count < 3 {
            for (phrase, transform) in phrases {
                let lower = rest.lowercased()
                if lower.hasPrefix(phrase) {
                    let after = rest.dropFirst(phrase.count).drop(while:{ $0 == " " })
                    if let mark = after.first, ",:".contains(mark) {
                        let next = String(after.dropFirst()).trimmingCharacters(in:.whitespacesAndNewlines)
                        if hasContent(next) { rest = next; found.append(transform); continue scan }
                    }
                }
                var tail = rest
                while let last = tail.last, " ,:;.!?".contains(last) { tail.removeLast() }
                if tail.lowercased().hasSuffix(phrase) {
                    var before = String(tail.dropLast(phrase.count))
                    while let last = before.last, last == " " { before.removeLast() }
                    if let mark = before.last, ",:".contains(mark) {
                        before.removeLast()
                        let next = before.trimmingCharacters(in:.whitespacesAndNewlines)
                        if hasContent(next) { rest = next; found.append(transform); continue scan }
                    }
                }
            }
            break
        }
        return found.isEmpty ? nil : (found, rest)
    }

    /// The text with each requested transform applied in a fixed order. A step that would change a link, address,
    /// handle, tag, number, number word, quote or the count of negations is dropped, and the text before it kept.
    /// Quotes, links and addresses are hidden from every rule. `keep` holds lowercase words, such as the person's
    /// saved spellings, that no rule may change.
    static func apply(_ transforms:[DictationTransform], to text:String, keep:Set<String> = []) -> String {
        var current = text
        for transform in order where transforms.contains(transform) {
            let (masked, spans) = ProtectedTokens.mask(current)
            let changed: String
            switch transform {
            case .shorter: changed = Shorter.apply(masked)
            case .moreFormal: changed = Formal.apply(masked)
            case .australianSpelling: changed = AustralianSpelling.apply(masked, keep:keep)
            }
            let restored = ProtectedTokens.unmask(changed, spans)
            if hasContent(restored), ProtectedTokens.sameFacts(current, restored) { current = restored }
        }
        return current
    }

    // MARK: Shared helpers

    fileprivate static func regex(_ pattern:String, _ options:NSRegularExpression.Options = [.caseInsensitive])
        -> NSRegularExpression { try! NSRegularExpression(pattern:pattern, options:options) }

    fileprivate static func replace(_ expression:NSRegularExpression, in text:String, with template:String) -> String {
        expression.stringByReplacingMatches(in:text, range:NSRange(location:0, length:(text as NSString).length),
                                            withTemplate:template)
    }

    /// Replaces each match with the first capture group and raises the next letter, for a phrase removed from the
    /// start of a sentence.
    fileprivate static func removeAtSentenceStart(_ expression:NSRegularExpression, in text:String) -> String {
        var result = text as NSString
        let matches = expression.matches(in:text, range:NSRange(location:0, length:result.length))
        for match in matches.reversed() {
            let keep = match.numberOfRanges > 1 && match.range(at:1).location != NSNotFound
                ? result.substring(with:match.range(at:1)) : ""
            result = result.replacingCharacters(in:match.range, with:keep) as NSString
            let at = match.range.location + (keep as NSString).length
            if at < result.length, let letter = Unicode.Scalar(result.character(at:at)), letter.properties.isLowercase {
                let upper = result.substring(with:NSRange(location:at, length:1)).uppercased()
                result = result.replacingCharacters(in:NSRange(location:at, length:1), with:upper) as NSString
            }
        }
        return result as String
    }

    /// One space between words, none before punctuation, no doubled commas, no leading comma.
    fileprivate static func tidySpacing(_ text:String) -> String {
        var value = text
        value = replace(regex("[ \\t]{2,}"), in:value, with:" ")
        value = replace(regex("[ \\t]+([,.;:!?])(?![\\p{L}\\p{N}])"), in:value, with:"$1")
        value = replace(regex(",[ \\t]*,"), in:value, with:",")
        value = replace(regex("^[ \\t]*,[ \\t]*", [.anchorsMatchLines]), in:value, with:"")
        value = replace(regex(",[ \\t]*([.!?])"), in:value, with:"$1")
        return value.trimmingCharacters(in:.whitespaces)
    }

    fileprivate static func matchCase(_ source:String, _ target:String) -> String {
        if source.count > 1, source == source.uppercased(), source != source.lowercased() { return target.uppercased() }
        if let first = source.first, first.isUppercase, let head = target.first {
            return head.uppercased() + target.dropFirst()
        }
        return target
    }

    fileprivate static func startsSentence(_ text:NSString, at location:Int) -> Bool {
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

    // MARK: Shorter

    /// Removes fillers, hedges and repeated phrases, and nothing else.
    enum Shorter {
        private static let edge = "(?<![\\p{L}\\p{N}'’\\-])"
        private static let after = "(?![\\p{L}\\p{N}'’\\-])"
        private static func phrase(_ words:String) -> String {
            edge + words.split(separator:" ").joined(separator:"[ ]+") + after
        }
        /// Adverbs that read the same without them, anywhere in a sentence.
        private static let adverbs = ["actually", "basically", "literally", "honestly", "obviously", "frankly"]
        /// "I think" and friends, anywhere, unless the next word makes them a real verb.
        private static let thinking = ["i think", "i guess", "i reckon"]
        private static let verbFollowers = "so|not|about|of|in|on|back|again|through|hard|carefully|ahead|differently"
        /// Clause-level hedges, only when commas or a sentence edge set them apart.
        private static let setApart = ["you know", "i mean", "to be honest", "to be fair", "i believe", "i suppose",
                                       "if that makes sense", "or something like that", "or something", "or whatever"]

        private static let adverbPattern = (adverbs + thinking).map(phrase).joined(separator:"|")
        private static let setApartPattern = setApart.map(phrase).joined(separator:"|")
        private static let adverbOnly = adverbs.map(phrase).joined(separator:"|")
        private static let thinkingPattern = thinking.map(phrase).joined(separator:"|")

        // Between two commas: an adverb or "I think" goes with both commas, a clause hedge keeps one.
        private static let boundedAdverb = regex(",[ ]*(?:\(adverbPattern))[ ]*,")
        private static let boundedClause = regex(",[ ]*(?:\(setApartPattern))[ ]*,")
        // At a sentence start, with or without a comma after it.
        private static let leadingWithComma = regex("(^|[.!?][ ]+)(?:\(adverbPattern)|\(setApartPattern))[ ]*,[ ]*",
                                                    [.caseInsensitive, .anchorsMatchLines])
        private static let leadingBare = regex(
            "(^|[.!?][ ]+)(?:\(adverbOnly)|(?:\(thinkingPattern))(?![ ]+(?:\(verbFollowers))\(after)))[ ]+(?=[\\p{L}\\p{N}\u{E000}])",
            [.caseInsensitive, .anchorsMatchLines])
        // At the end. A clause hedge or "I think" needs its comma, an adverb does not.
        private static let trailingComma = regex(",[ ]*(?:\(adverbPattern)|\(setApartPattern))(?=[ ]*(?:[.!?]|$))",
                                                 [.caseInsensitive, .anchorsMatchLines])
        private static let trailingBare = regex("[ ]+(?:\(adverbOnly))(?=[ ]*(?:[.!?]|$))",
                                                [.caseInsensitive, .anchorsMatchLines])
        // Inside a sentence.
        private static let inline = regex(
            "[ ]+(?:\(adverbOnly)|(?:\(thinkingPattern))(?![ ]+(?:\(verbFollowers))\(after)))(?=[ ]+[\\p{L}\\p{N}\u{E000}])")

        static func apply(_ text:String) -> String {
            let lines = text.components(separatedBy:"\n").map { line -> String in
                var value = line
                for _ in 0..<3 {
                    let before = value
                    value = replace(boundedAdverb, in:value, with:" ")
                    value = replace(boundedClause, in:value, with:",")
                    value = removeAtSentenceStart(leadingWithComma, in:value)
                    value = removeAtSentenceStart(leadingBare, in:value)
                    value = replace(trailingComma, in:value, with:"")
                    value = replace(trailingBare, in:value, with:"")
                    value = replace(inline, in:value, with:"")
                    if value == before { break }
                }
                return tidySpacing(repeats(value))
            }
            return lines.joined(separator:"\n")
        }

        /// A run of two to six words said twice in a row keeps one copy. Single repeated words, such as "so so",
        /// are left alone, and so is any run with a digit, a hidden quote or link, or a name.
        private static func repeats(_ line:String) -> String {
            var words = line.split(separator:" ", omittingEmptySubsequences:true).map(String.init)
            let marks = CharacterSet(charactersIn:".,;:!?")
            func bare(_ word:String) -> String { word.trimmingCharacters(in:marks).lowercased() }
            func keepable(_ run:ArraySlice<String>, at start:Int) -> Bool {
                for (offset, word) in run.enumerated() {
                    if word.contains(where:{ $0.isNumber }) || word.unicodeScalars.contains(where:{ $0.value == 0xE000 }) { return false }
                    // A capital in mid-sentence is a name, except "I".
                    let at = start + offset
                    if let first = word.first, first.isUppercase, at > 0, bare(word) != "i",
                       !(words[at - 1].last.map { ".!?".contains($0) } ?? false) { return false }
                }
                return true
            }
            var length = 6
            while length >= 2 {
                var index = 0
                while index + 2 * length <= words.count {
                    let first = words[index..<index + length], second = words[index + length..<index + 2 * length]
                    if zip(first, second).allSatisfy({ bare($0) == bare($1) }), keepable(first, at:index) {
                        // Keep the closing mark of the copy that is removed.
                        let ending = String((second.last ?? "").reversed().prefix(while:{ ".,;:!?".contains($0) }).reversed())
                        words.removeSubrange(index + length..<index + 2 * length)
                        if !ending.isEmpty, words[index + length - 1].trimmingCharacters(in:marks) == words[index + length - 1] {
                            words[index + length - 1] += ending
                        }
                    } else {
                        index += 1
                    }
                }
                length -= 1
            }
            return words.joined(separator:" ")
        }
    }

    // MARK: More formal

    /// Expands contractions and removes casual openers, and nothing else.
    enum Formal {
        private static let contractions: [String: String] = [
            "can't": "cannot", "won't": "will not", "don't": "do not", "doesn't": "does not", "didn't": "did not",
            "isn't": "is not", "aren't": "are not", "wasn't": "was not", "weren't": "were not", "hasn't": "has not",
            "haven't": "have not", "hadn't": "had not", "wouldn't": "would not", "shouldn't": "should not",
            "couldn't": "could not", "mustn't": "must not", "needn't": "need not", "shan't": "shall not",
            "i'm": "I am", "you're": "you are", "we're": "we are", "they're": "they are", "i've": "I have",
            "you've": "you have", "we've": "we have", "they've": "they have", "i'll": "I will", "you'll": "you will",
            "we'll": "we will", "they'll": "they will", "he'll": "he will", "she'll": "she will", "it'll": "it will",
            "let's": "let us", "gonna": "going to", "wanna": "want to", "gotta": "have to"
        ]
        private static let contractionPattern = regex(
            "(?<![\\p{L}\\p{N}'’\\-])(" + contractions.keys.map {
                NSRegularExpression.escapedPattern(for:$0).replacingOccurrences(of:"'", with:"['’]")
            }.joined(separator:"|") + ")(?![\\p{L}\\p{N}'’\\-])")

        /// Openers that are safe to drop on their own, and ones that need a comma after them to be sure.
        private static let openers = "hey there|hey|hiya|heya|yo|g['’]day|(?:ok|okay|right)[ ]+so|anyway"
        private static let commaOpeners = "well|look|yeah|yep|so|okay|ok"
        private static let opener = regex(
            "^[ \\t]*(?:(?:\(openers))(?![\\p{L}\\p{N}'’])[ ]*,?|(?:\(commaOpeners))(?![\\p{L}\\p{N}'’])[ ]*,)[ ]*(?=[\\p{L}\\p{N}\u{E000}])")

        static func apply(_ text:String) -> String {
            var result = text as NSString
            let source = text
            for match in contractionPattern.matches(in:source, range:NSRange(location:0, length:(source as NSString).length)).reversed() {
                let word = (source as NSString).substring(with:match.range(at:1))
                let key = word.lowercased().replacingOccurrences(of:"’", with:"'")
                guard let expansion = contractions[key] else { continue }
                result = result.replacingCharacters(in:match.range(at:1), with:matchCase(word, expansion)) as NSString
            }
            var value = result as String
            // Only the start of the text can open with a casual word.
            let removed = removeAtSentenceStart(opener, in:value)
            if removed != value, !removed.isEmpty { value = removed }
            return value
        }
    }

    // MARK: Australian spelling

    /// A fixed word list of United States spellings and their Australian forms. Whole words only, case kept.
    /// A capitalised word in the middle of a sentence is a name and stays. So does anything touching a path,
    /// a dot-extension, a hyphenated code word, a handle or a tag, and anything in `keep`.
    enum AustralianSpelling {
        private static let stems: [(String, String, [String])] = [
            ("color", "colour", ["", "s", "ed", "ing", "ful", "fully", "less"]),
            ("honor", "honour", ["", "s", "ed", "ing", "able"]),
            ("favor", "favour", ["", "s", "ed", "ing", "able"]),
            ("favorite", "favourite", ["", "s"]),
            ("labor", "labour", ["", "s", "ed", "ing"]),
            ("neighbor", "neighbour", ["", "s", "ed", "ing", "hood", "hoods"]),
            ("behavior", "behaviour", ["", "s", "al"]),
            ("flavor", "flavour", ["", "s", "ed", "ing", "ful"]),
            ("humor", "humour", ["", "s", "ed", "ing"]),
            ("rumor", "rumour", ["", "s", "ed"]),
            ("vapor", "vapour", ["", "s"]),
            ("harbor", "harbour", ["", "s", "ed", "ing"]),
            ("odor", "odour", ["", "s"]),
            ("armor", "armour", ["", "s", "ed"]),
            ("candor", "candour", [""]),
            ("clamor", "clamour", ["", "s", "ed", "ing"]),
            ("endeavor", "endeavour", ["", "s", "ed", "ing"]),
            ("fervor", "fervour", [""]),
            ("valor", "valour", [""]),
            ("tumor", "tumour", ["", "s"]),
            ("parlor", "parlour", ["", "s"]),
            ("splendor", "splendour", [""]),
            ("savior", "saviour", ["", "s"]),
            ("demeanor", "demeanour", [""]),
            ("glamor", "glamour", [""]),
            ("ardor", "ardour", [""]),
            ("vigor", "vigour", [""]),
            ("mold", "mould", ["", "s", "ed", "ing", "y"]),
            ("center", "centre", ["", "s"]),
            ("centered", "centred", [""]),
            ("theater", "theatre", ["", "s"]),
            ("fiber", "fibre", ["", "s"]),
            ("liter", "litre", ["", "s"]),
            ("caliber", "calibre", ["", "s"]),
            ("somber", "sombre", [""]),
            ("meager", "meagre", [""]),
            ("specter", "spectre", ["", "s"]),
            ("luster", "lustre", [""]),
            ("defense", "defence", ["", "s"]),
            ("offense", "offence", ["", "s"]),
            ("pretense", "pretence", [""]),
            ("gray", "grey", ["", "s", "ish"]),
            ("catalog", "catalogue", ["", "s"]),
            ("cataloged", "catalogued", [""]),
            ("cataloging", "cataloguing", [""]),
            ("aluminum", "aluminium", [""]),
            ("jewelry", "jewellery", [""]),
            ("jeweler", "jeweller", ["", "s"]),
            ("airplane", "aeroplane", ["", "s"]),
            ("pajamas", "pyjamas", [""]),
            ("mustache", "moustache", ["", "s"]),
            ("cozy", "cosy", [""]),
            ("plow", "plough", ["", "s", "ed", "ing"]),
            ("skeptic", "sceptic", ["", "s", "al"]),
            ("skepticism", "scepticism", [""]),
            ("sulfur", "sulphur", [""]),
            ("artifact", "artefact", ["", "s"]),
            ("aging", "ageing", [""]),
            ("enroll", "enrol", ["", "s"]),
            ("fulfill", "fulfil", ["", "s"]),
            ("skillful", "skilful", [""]),
            ("willful", "wilful", [""]),
            ("installment", "instalment", ["", "s"]),
            ("maneuver", "manoeuvre", ["", "s"]),
            ("maneuvered", "manoeuvred", [""]),
            ("maneuvering", "manoeuvring", [""]),
            ("pediatric", "paediatric", ["", "s"]),
            ("anesthesia", "anaesthesia", [""]),
            ("anesthetic", "anaesthetic", ["", "s"]),
            ("leukemia", "leukaemia", [""]),
            ("anemia", "anaemia", [""]),
            ("diarrhea", "diarrhoea", [""]),
            ("hemorrhage", "haemorrhage", ["", "s"]),
            ("estrogen", "oestrogen", [""]),
            ("encyclopedia", "encyclopaedia", ["", "s"]),
            ("orthopedic", "orthopaedic", ["", "s"]),
            ("esophagus", "oesophagus", [""]),
            ("gynecology", "gynaecology", [""]),
            ("archeology", "archaeology", [""]),
            ("archeological", "archaeological", [""]),
            ("paleontology", "palaeontology", [""]),
            // Doubled consonant before a suffix.
            ("traveled", "travelled", [""]), ("traveling", "travelling", [""]), ("traveler", "traveller", ["", "s"]),
            ("canceled", "cancelled", [""]), ("canceling", "cancelling", [""]),
            ("labeled", "labelled", [""]), ("labeling", "labelling", [""]),
            ("modeled", "modelled", [""]), ("modeling", "modelling", [""]),
            ("fueled", "fuelled", [""]), ("fueling", "fuelling", [""]),
            ("signaled", "signalled", [""]), ("signaling", "signalling", [""]),
            ("counselor", "counsellor", ["", "s"]), ("counseling", "counselling", [""]), ("counseled", "counselled", [""]),
            ("totaled", "totalled", [""]), ("totaling", "totalling", [""]),
            ("leveled", "levelled", [""]), ("leveling", "levelling", [""]),
            ("tunneled", "tunnelled", [""]), ("tunneling", "tunnelling", [""]),
            ("channeled", "channelled", [""]), ("channeling", "channelling", [""]),
            ("dialed", "dialled", [""]), ("dialing", "dialling", [""]),
            ("paneled", "panelled", [""]), ("paneling", "panelling", [""]),
            ("equaled", "equalled", [""]), ("equaling", "equalling", [""]),
            ("unraveled", "unravelled", [""]), ("swiveled", "swivelled", [""]), ("shoveled", "shovelled", [""]),
            ("woolen", "woollen", [""])
        ]
        /// Words ending in -ize, -yze and their forms. Each stem takes the endings that are real words.
        private static let izeStems = [
            "organiz", "recogniz", "realiz", "apologiz", "authoriz", "summariz", "customiz", "optimiz", "prioritiz",
            "finaliz", "minimiz", "maximiz", "specializ", "utiliz", "categoriz", "emphasiz", "standardiz",
            "synchroniz", "civiliz", "criticiz", "memoriz", "normaliz", "personaliz", "visualiz", "capitaliz",
            "characteriz", "legaliz", "moderniz", "monetiz", "penaliz", "publiciz", "socializ", "stabiliz",
            "sympathiz", "symboliz", "familiariz", "fertiliz", "generaliz", "harmoniz", "idealiz", "immuniz",
            "initializ", "jeopardiz", "localiz", "materializ", "mobiliz", "neutraliz", "scrutiniz", "subsidiz",
            "terroriz", "vandaliz", "verbaliz", "analyz", "paralyz", "catalyz"
        ]
        private static let izeEndings = ["e", "ed", "es", "ing"]
        private static let izeNouns = ["ation", "ations"]

        /// Every United States word and its Australian form, lowercase.
        static let pairs: [(us:String, au:String)] = {
            var list: [(us:String, au:String)] = []
            for (us, au, endings) in stems { for ending in endings { list.append((us + ending, au + ending)) } }
            for stem in izeStems where stem != "moderniz" {
                let au = String(stem.dropLast()) + "s"
                for ending in izeEndings { list.append((stem + ending, au + ending)) }
                if !stem.hasSuffix("yz") { for ending in izeNouns { list.append((stem + ending, au + ending)) } }
            }
            return list
        }()

        private static let table: [String: String] = Dictionary(pairs.map { ($0.us, $0.au) }, uniquingKeysWith:{ first, _ in first })
        private static let expression: NSRegularExpression = {
            let words = table.keys.sorted { ($0.count, $0) > ($1.count, $1) }
            return regex("(?<![\\p{L}\\p{N}_@#./\\\\\\-'’])(" + words.joined(separator:"|") + ")(?![\\p{L}\\p{N}_/\\\\]|\\.[\\p{L}\\p{N}])")
        }()

        static func apply(_ text:String, keep:Set<String> = []) -> String {
            let ns = text as NSString
            var result = ns
            for match in expression.matches(in:text, range:NSRange(location:0, length:ns.length)).reversed() {
                let word = ns.substring(with:match.range(at:1))
                let lower = word.lowercased()
                guard let au = table[lower], !keep.contains(lower) else { continue }
                // A capitalised word in the middle of a sentence is a name, such as "Center Parcs".
                if let first = word.first, first.isUppercase, word != word.uppercased() || word.count == 1,
                   !startsSentence(ns, at:match.range(at:1).location) { continue }
                result = result.replacingCharacters(in:match.range(at:1), with:matchCase(word, au)) as NSString
            }
            return result as String
        }
    }
}
