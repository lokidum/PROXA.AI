import Foundation

/// Spoken style overrides that are done without a model: "more formal", "shorter" and "Australian spelling".
/// Each one is a fixed, small rule set that works on the shaped text. Anything a rule cannot do is left for the
/// optional local rewrite (`proxa.dictation.rewrite`, off by default), whose answer is never inserted: it is only
/// offered as another wording when `DictationPipeline.alternative` finds it faithful. Pure Foundation, no logging.
enum DictationTransform: String, CaseIterable, Equatable {
    case shorter, moreFormal, australianSpelling

    /// Longest phrase first, so "make it shorter" is not read as "shorter" with a leftover.
    private static let phrases: [(String, DictationTransform)] = [
        ("make it more formal", .moreFormal), ("more formal", .moreFormal),
        ("make it shorter", .shorter), ("shorter", .shorter),
        ("australian spelling", .australianSpelling)
    ]

    /// The steps that go into the draft. "Shorter" and "more formal" can drop or change real words, so they are
    /// only offered as a wording the person hears and chooses (`DictationResult.styled`).
    static let applied: Set<DictationTransform> = [.australianSpelling]

    /// Fixed order: trim first, then formalise, then spell.
    private static let order: [DictationTransform] = [.shorter, .moreFormal, .australianSpelling]

    private static func hasContent(_ text:String) -> Bool { text.contains(where:{ $0.isLetter || $0.isNumber }) }

    /// A spoken style phrase counts only at the very start followed by a comma or colon, or at the very end after
    /// a comma, the same rule as "as an email". Without that, "make the days shorter" keeps its words. Up to three phrases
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
                while let last = tail.last, " .!".contains(last) { tail.removeLast() }
                if tail.lowercased().hasSuffix(phrase) {
                    var before = String(tail.dropLast(phrase.count))
                    while let last = before.last, last == " " { before.removeLast() }
                    if let mark = before.last, mark == "," {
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

    /// True when Australian spelling leaves a word it knows in this text because the word is part of code.
    static func leavesCode(_ text:String, keep:Set<String> = []) -> Bool {
        AustralianSpelling.respell(ProtectedTokens.mask(text).0, keep:keep).leftCode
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
            // Never inside a code word ("color_utils", "color.js", "#color"). A hyphenated compound is matched here
            // and judged in `apply`.
            return regex("(?<![\\p{L}\\p{N}_@#./\\\\'’])(" + words.joined(separator:"|") + ")(?![\\p{L}\\p{N}_/\\\\]|\\.[\\p{L}\\p{N}])")
        }()

        /// US spellings that are also names (Gray, Center, Flavor Flav). At the start of a sentence, with a capital,
        /// such a word is left alone when a name is likely: another capitalised word follows, or a comma, or a verb
        /// a person does ("Gray will call", "Center called"). Elsewhere a capital in the middle of a sentence marks
        /// a name at that position only, so "The Color Run" keeps its spelling and "the color red" is respelt.
        private static let names: Set<String> = ["gray", "center", "labor", "harbor", "honor", "flavor", "color", "valor", "armor"]
        private static let personVerbs: Set<String> = ["will", "would", "can", "could", "should", "said", "says", "called", "calls",
                                                       "told", "asked", "wrote", "sent", "replied", "wants", "needs", "came",
                                                       "went", "and", "just", "also", "thinks", "rang", "emailed", "texted"]

        private static func likelyName(_ ns:NSString, after end:Int) -> Bool {
            let rest = ns.substring(from:end)
            guard let first = rest.first else { return false }
            if first == "," { return true }
            guard first == " " else { return false }
            let next = rest.dropFirst().prefix(while:{ $0.isLetter || $0 == "'" || $0 == "’" })
            guard let initial = next.first else { return false }
            if initial.isUppercase || personVerbs.contains(next.lowercased()) { return true }
            // "Center for Disease Control", "Harbor of Sydney": a joining word, then a capital.
            if ["for", "of", "on"].contains(next.lowercased()) {
                let after = rest.dropFirst().dropFirst(next.count).drop(while:{ $0 == " " })
                return after.first?.isUppercase == true
            }
            return false
        }

        /// Text inside backticks, or inside single quotes that open at the start of a word and close at the end of
        /// one in the same sentence. An apostrophe ("Sam's", "kids'", "'80s", "don't") opens nothing.
        private static let quoted = regex("`[^`\\n]*`|(?<![\\p{L}\\p{N}])['‘](?=\\p{L})(?:[^'’\\n.!?]|(?<=\\p{L})['’](?=\\p{L}))*?(?<=[\\p{L}\\p{N}])['’](?![\\p{L}\\p{N}])", [])
        /// Properties that hold a colour or an alignment, and the other common ones that can stand beside them.
        private static let sheetNames = "(?:[a-z]+-)*(?:color|background|border|outline|fill|stroke|text-align|vertical-align|align-items|"
            + "align-content|align-self|justify-content|justify-items|justify-self|place-items|place-content)|"
            + "margin|padding|width|height|display|opacity|font|gap|flex|grid|cursor|overflow|visibility|transform|transition|animation"
        /// A property written with a hyphen is never prose: "border-color", "text-align", "box-shadow".
        private static let sheetHyphenated = "(?:background|border|outline|text|font|line|letter|word|box|caret|accent|column|fill|stroke|"
            + "margin|padding|max|min|flex|grid|align|justify|place|vertical|object|list|z|stop|flood|lighting)-[a-z]+(?:-[a-z]+)*"
        /// One part of a value, with its brackets: "gray", "1px", "!important", "url(x.png)", "linear-gradient(gray, white)".
        /// A hidden link or quote counts as part of it.
        private static let sheetToken = "[#\\p{L}\\p{N}.%!/\\x{E000}\\x{E001}-]+(?:\\((?:[^()\\n]|\\([^()\\n]*\\))*\\))?"
        /// A style sheet pair, "color: gray;" or "border: 1px solid gray;". The property is lower case and starts
        /// the text, a line or a declaration (after "{" or ";"). The value is one part, or several when one of them is
        /// a length, a border style, "!important" or a function such as url(), or when a hyphenated property's value
        /// ends in ";" or "}". Group 1 is the pair, group 2 what ends it. Whether it is really code is decided in
        /// `sheetRanges`.
        private static let styleSheet: NSRegularExpression = {
            let telling = "(?=[^;{}\\n]*(?:\\d(?:px|em|rem|pt|%|ms|s|vh|vw|fr|deg)(?![\\p{L}\\p{N}])|#[0-9a-fA-F]{3}|\\b(?:solid|dashed|dotted|no-repeat)\\b|!important|[a-z]\\())"
            let several = sheetToken + "(?:,?[ \\t]+" + sheetToken + "){1,9}"
            let colon = "[ \\t]*:[ \\t]*"
            let usual = "(?:" + sheetNames + "|" + sheetHyphenated + ")" + colon + "(?:" + sheetToken + "|" + telling + several + ")"
            let ended = sheetHyphenated + colon + several + "(?=[ \\t]*[;}])"
            let pattern = "(?:^|[{;])[ \\t]*(" + usual + "|" + ended + ")[ \\t]*(?=(;|\\}|\\{|$))"
            return try! NSRegularExpression(pattern:pattern, options:[.anchorsMatchLines])
        }()
        private static let hyphenatedStart = regex("^" + sheetHyphenated + "[ \\t]*:", [])
        /// A custom property with its value: "--main-color: gray;".
        private static let customProperty = regex("(?<![\\p{L}\\p{N}-])--[A-Za-z][A-Za-z0-9_-]*[ \\t]*:[ \\t]*(?:[^;{}\\n]*(?=[;}])|" + sheetToken + ")", [])
        /// What stands between two braces, when it has a pair in it: "{ color: gray }".
        private static let braced = regex("\\{[^{}]*:[^{}]*\\}", [])

        /// The code to leave alone: style sheet pairs, custom properties and pairs in braces. "color: gray" by itself
        /// is prose. It is code when a semicolon or a brace ends it, when a second pair stands beside it, when the
        /// property has a hyphen, or when the value has "!important" or "url(".
        private static func sheetRanges(_ text:String) -> [NSRange] {
            // The clean-up gives the first word a capital, so the first property is read without it.
            var plain = text
            var capital = false
            if let first = text.first, first.isASCII, first.isUppercase {
                plain = first.lowercased() + text.dropFirst()
                capital = true
            }
            let ns = plain as NSString
            let whole = NSRange(location:0, length:ns.length)
            var ranges: [NSRange] = []
            for match in customProperty.matches(in:plain, range:whole) { ranges.append(match.range) }
            for match in braced.matches(in:plain, range:whole) { ranges.append(match.range) }
            let pairs = styleSheet.matches(in:plain, range:whole)
            var code = pairs.count > 1 || !ranges.isEmpty || plain.contains("{") || plain.contains("}")
            for pair in pairs where !code {
                let said = ns.substring(with:pair.range(at:1))
                if said.contains("!important") || said.contains("url(") { code = true }
                let start = NSRange(location:0, length:(said as NSString).length)
                if hyphenatedStart.firstMatch(in:said, range:start) != nil { code = true }
                let ending = pair.range(at:2)
                if ending.length > 0 {
                    // "Color: gray; size large" opens a sentence, so there the semicolon must also end the text.
                    let rest = ns.substring(from:ending.location + ending.length)
                    let more = rest.contains(where:{ $0.isLetter || $0.isNumber })
                    if !(capital && more && pair.range(at:1).location == 0) { code = true }
                }
            }
            if code { for pair in pairs { ranges.append(pair.range(at:1)) } }
            return ranges
        }
        /// A package command: only the package name after it is left alone ("npm install color").
        private static let packageCommand = regex("\\b(?:npm|npx|yarn|pnpm|pip3?|brew|cargo|gem)\\s+(?:install|add|i|remove|uninstall|rm)\\s+([^\\s,;]+)")
        /// Signs that the text is about code (a semicolon or "and/or" is not one), so a hyphenated compound such as "text-color" is an identifier.
        private static let codeContext = regex("`|[\\p{L}\\p{N}]_[\\p{L}\\p{N}]|\\w\\.(?:js|ts|jsx|tsx|css|scss|swift|py|json|html|md|rb|go)\\b|[{}=]|\\(\\)|(?:^|\\s)[~.]{0,2}/\\w|//")

        /// Where each kept phrase (a saved spelling, in lower case) is written in the text, case ignored.
        private static func keptRanges(_ text:String, keep:Set<String>) -> [NSRange] {
            let ns = text as NSString
            var ranges: [NSRange] = []
            for phrase in keep where !phrase.isEmpty {
                let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for:phrase) + "(?![\\p{L}\\p{N}])"
                guard let expression = try? NSRegularExpression(pattern:pattern, options:[.caseInsensitive]) else { continue }
                ranges += expression.matches(in:text, range:NSRange(location:0, length:ns.length)).map(\.range)
            }
            return ranges
        }

        /// `keep` holds lowercase saved spellings. A word is left alone where it is part of one of them, where it
        /// is capitalised in the middle of a sentence, or where a name is likely at the start of a sentence.
        static func apply(_ text:String, keep:Set<String> = []) -> String { respell(text, keep:keep).text }

        /// The text respelt, and whether a word on the list was left because it is part of code.
        static func respell(_ text:String, keep:Set<String>) -> (text:String, leftCode:Bool) {
            let ns = text as NSString
            var result = ns
            var leftCode = false
            let whole = NSRange(location:0, length:ns.length)
            let sheet = sheetRanges(text)
            let packages = packageCommand.matches(in:text, range:whole).map { $0.range(at:1) }
            var kept = keptRanges(text, keep:keep)
            var codeRanges = sheet + packages
            for match in quoted.matches(in:text, range:whole) {
                if ns.character(at:match.range.location) == 0x60 { codeRanges.append(match.range) } else { kept.append(match.range) }
            }
            func inside(_ ranges:[NSRange], _ range:NSRange) -> Bool {
                for item in ranges where NSIntersectionRange(item, range).length > 0 { return true }
                return false
            }
            let code = !sheet.isEmpty || codeContext.firstMatch(in:text, range:whole) != nil
            for match in expression.matches(in:text, range:NSRange(location:0, length:ns.length)).reversed() {
                let range = match.range(at:1)
                let word = ns.substring(with:range)
                let lower = word.lowercased()
                guard let au = table[lower] else { continue }
                if inside(kept, range) { continue }
                if inside(codeRanges, range) { leftCode = true; continue }
                // A hyphenated compound of plain words is respelt ("gray-blue", "color-blind"); in text about code
                // it is an identifier ("text-color", "color-picker") and stays.
                let hyphenBefore = range.location > 0 && ns.character(at:range.location - 1) == 0x2D
                let hyphenAfter = range.location + range.length < ns.length && ns.character(at:range.location + range.length) == 0x2D
                if code, hyphenBefore || hyphenAfter { leftCode = true; continue }
                if let first = word.first, first.isUppercase, word != word.uppercased() || word.count == 1 {
                    // A capitalised word in the middle of a sentence is a name, such as "Center Parcs".
                    if !startsSentence(ns, at:range.location) { continue }
                    if names.contains(lower), likelyName(ns, after:range.location + range.length) { continue }
                }
                result = result.replacingCharacters(in:range, with:matchCase(word, au)) as NSString
            }
            return (result as String, leftCode)
        }
    }
}
