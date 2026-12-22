import Foundation

/// Corrections apply to dictation payloads only, after command recognition.
struct Vocabulary {
    struct Entry: Equatable, Codable, Identifiable {
        let heard: String
        let spelling: String
        let saved: Bool
        var id: String { Self.key(heard) }

        fileprivate static func key(_ text: String) -> String {
            text.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
                .precomposedStringWithCanonicalMapping
        }

        fileprivate static func source(_ text: String) -> String? {
            guard text.utf16.count <= 80 else { return nil }
            let words = text.split(separator: " ")
            guard !words.isEmpty, words.allSatisfy({ $0.allSatisfy(isLetter) }) else { return nil }
            return words.joined(separator: " ").precomposedStringWithCanonicalMapping
        }

        // A letter may contain combining marks, but no hidden format characters.
        fileprivate static func isLetter(_ character: Character) -> Bool {
            character.isLetter && character.unicodeScalars.allSatisfy {
                guard !$0.properties.isDefaultIgnorableCodePoint else { return false }
                switch $0.properties.generalCategory {
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter,
                     .otherLetter, .nonspacingMark, .spacingMark: return true
                default: return false
                }
            }
        }

        init?(heard: String, spelling: String, saved: Bool) {
            guard let source = Self.source(heard), spelling.utf16.count <= 80 else { return nil }
            let target = spelling.trimmingCharacters(in: CharacterSet(charactersIn: " "))
            guard target.contains(where: Self.isLetter),
                  target.allSatisfy({ Self.isLetter($0) || " 0123456789.'’&+-_".contains($0) }) else { return nil }
            self.heard = source
            self.spelling = target
            self.saved = saved
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            guard let entry = try Self(heard: fields.decode(String.self, forKey: .heard),
                                       spelling: fields.decode(String.self, forKey: .spelling),
                                       saved: fields.decode(Bool.self, forKey: .saved)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "Invalid vocabulary entry"))
            }
            self = entry
        }
    }

    private(set) var entries: [Entry] = []

    func lookup(_ heard: String) -> Entry? {
        guard let source = Entry.source(heard) else { return nil }
        let id = Entry.key(source)
        return entries.first { $0.id == id }
    }

    /// Saves a pair. With `checked`, a pair that would make a second application change the text again is
    /// refused (`conflicts(adding:)`), so the caller says so.
    @discardableResult mutating func put(_ entry: Entry, checked: Bool = false) -> Bool {
        if checked, conflicts(adding: entry) { return false }
        let id = entry.id
        if let index = entries.firstIndex(where: { $0.id == id }) {
            entries[index] = entry
        } else {
            guard entries.count < 100 else { return false }
            entries.append(entry)
        }
        compiledBox = CompiledBox()
        return true
    }

    mutating func remove(_ heard: String) {
        guard let source = Entry.source(heard) else { return }
        let id = Entry.key(source)
        entries.removeAll { $0.id == id }
        compiledBox = CompiledBox()
    }

    /// Keep an entire non-space token opaque if it contains a URL, identifier,
    /// apostrophe, number or other non-letter outside normal sentence punctuation.
    private static func word(_ token: Substring) -> Substring? {
        var body = token
        while let first = body.first, "“‘\"'([{«".contains(first) { body.removeFirst() }
        while let last = body.last, "”’\"')]}».,!?:;…。，！？".contains(last) { body.removeLast() }
        guard !body.isEmpty, body.allSatisfy(Entry.isLetter) else { return nil }
        return body
    }

    /// A token without its opening quotes or brackets and closing punctuation.
    fileprivate static func bare(_ token: Substring) -> Substring {
        var body = token
        while let first = body.first, "“‘\"'([{«".contains(first) { body.removeFirst() }
        while let last = body.last, "”’\"')]}».,!?:;…".contains(last) { body.removeLast() }
        return body
    }

    static func validReplacementWords(_ text:String) -> Bool {
        guard !text.isEmpty, text.utf16.count <= 80, text.first != " ", text.last != " " else { return false }
        return text.split(separator:" ").allSatisfy { token in
            token.split(omittingEmptySubsequences:false,whereSeparator:{ "'’‐-".contains($0) })
                .allSatisfy { !$0.isEmpty && $0.allSatisfy(Entry.isLetter) }
        }
    }

    /// Count backwards from the last token. Do not skip protected tokens or
    /// cross a sentence boundary, even if an earlier word would be editable.
    static func replacingLastWords(_ count:Int, with replacement:String, in text:String) -> String? {
        guard (1...3).contains(count), validReplacementWords(replacement), text.utf16.count <= 10_000,
              text.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
              !text.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint })
        else { return nil }
        let tail = text.split(whereSeparator:\.isWhitespace).suffix(count)
        guard tail.count == count, let last = tail.last.flatMap(word) else { return nil }
        var start = last.startIndex
        for token in tail.dropLast().reversed() {
            guard let previous = word(token), text[previous.endIndex..<start].allSatisfy({ $0 == " " })
            else { return nil }
            start = previous.startIndex
        }
        let target = start..<last.endIndex
        guard text[target] != replacement else { return nil }
        let corrected = text.replacingCharacters(in:target,with:replacement)
        return corrected.utf16.count <= 10_000 ? corrected : nil
    }

    /// Check every possible start, including overlapping matches. Only the
    /// matching words change. Keep surrounding punctuation and spacing intact.
    static func uniqueCorrection(_ entry: Entry, in text: String) -> String? {
        guard text.utf16.count <= 10_000,
              text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !text.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint })
        else { return nil }
        let words = entry.id.split(separator: " ")
        let tokens = text.split(whereSeparator: \.isWhitespace).map(Self.word)
        guard tokens.count >= words.count else { return nil }
        var match: Range<String.Index>?
        candidates: for start in 0...(tokens.count - words.count) {
            guard let first = tokens[start] else { continue }
            var end = first.startIndex
            for offset in words.indices {
                guard let token = tokens[start + offset],
                      text[end..<token.startIndex].allSatisfy({ $0 == " " }),
                      Entry.key(String(token)) == words[offset] else { continue candidates }
                end = token.endIndex
            }
            guard match == nil else { return nil }
            match = first.startIndex..<end
        }
        guard let match, text[match] != entry.spelling else { return nil }
        let result = text.replacingCharacters(in: match, with: entry.spelling)
        return result.utf16.count <= 10_000 ? result : nil
    }

    /// The saved pairs compiled once for every phrase: heard key to spelling, the spellings as words, and the
    /// longest heard form. Rebuilt only after `put` or `remove`.
    private final class Compiled {
        let spellings: [String: String]
        let written: [[Substring]]
        let longest: Int
        init(_ entries: [Entry]) {
            spellings = Dictionary(entries.map { ($0.id, $0.spelling) }, uniquingKeysWith: { _, last in last })
            longest = spellings.keys.map { $0.split(separator: " ").count }.max() ?? 1
            written = Set(entries.map(\.spelling)).map { spelling in
                spelling.split(separator: " ").map { Vocabulary.bare($0) }
            }.filter { parts in !parts.isEmpty && parts.allSatisfy { !$0.isEmpty } }.sorted { $0.count > $1.count }
        }
    }
    /// Holds the compiled table for these entries. A copy that changes gets a new box, so copies never share a
    /// stale table. The lock makes a read from another thread safe.
    private final class CompiledBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Compiled?
        func get(_ entries: [Entry]) -> Compiled {
            lock.lock(); defer { lock.unlock() }
            if let value { return value }
            let made = Compiled(entries)
            value = made
            return made
        }
    }
    private var compiledBox = CompiledBox()
    private var compiled: Compiled { compiledBox.get(entries) }

    /// Saved spellings in one pass over the words of `text`. At each word the longest heard form is tried
    /// first. Where the words there already are that pair's full spelling (in any case, with closing
    /// punctuation or a possessive after it), only the case is fixed and nothing is inserted, so "nunik co",
    /// "NUNIK CO" and "Nunik Co's" stay one "Nunik Co" for the pair "nunik" to "Nunik Co". Otherwise the heard
    /// words are replaced, keeping a possessive ("nunik's" to "Nunik Co's").
    /// One step over the words as they were said: a pair's output is never fed to another pair, so "jon" to
    /// "John" with "john" to "Jonathan" turns a spoken "jon" into "John". Applying twice equals applying once,
    /// because every spelling that goes in is written exactly and an exactly written spelling is kept.
    func applying(to text: String, limit: Int = 1000) -> String? { pass(text, limit: limit) }

    /// True when saving `entry` beside these entries would let a second application change the text again.
    /// The check runs over every heard form and spelling, alone and in pairs, so a conflicting pair is refused at
    /// save time with a reason instead of chaining.
    func conflicts(adding entry: Entry) -> Bool {
        var next = self
        guard next.put(entry, checked: false) else { return false }
        let phrases = next.entries.flatMap { [$0.heard, $0.spelling, $0.heard.capitalized, $0.spelling.lowercased()] }
        var samples = phrases
        for a in phrases.prefix(40) { for b in phrases.prefix(40) { samples.append(a + " " + b) } }
        for sample in samples {
            guard let once = next.applying(to: sample) else { continue }
            if next.applying(to: once) != once { return true }
        }
        return false
    }

    private func pass(_ text: String, limit: Int) -> String? {
        guard !entries.isEmpty else { return text.utf16.count <= limit ? text : nil }
        let table = compiled
        let rawTokens = text.split(whereSeparator: \.isWhitespace)
        /// A token as a word: its letters, and the possessive after them if any ("nunik's").
        let words: [(core: Substring, possessive: Bool)?] = rawTokens.map { token in
            if let core = Self.word(token) { return (core, false) }
            let body = Self.bare(token)
            for suffix in ["'s", "’s"] where body.hasSuffix(suffix) {
                let stem = body.dropLast(suffix.count)
                if !stem.isEmpty, stem.allSatisfy(Entry.isLetter) { return (stem, true) }
            }
            return nil
        }
        func same(_ a: Substring, _ b: Substring) -> Bool {
            Entry.key(String(a).replacingOccurrences(of: "’", with: "'")) == Entry.key(String(b).replacingOccurrences(of: "’", with: "'"))
        }
        func spaced(_ index: Int) -> Bool {
            index == 0 || text[rawTokens[index - 1].endIndex..<rawTokens[index].startIndex].allSatisfy { $0 == " " }
        }
        /// The part of a token that a spelling word matches: the token without opening quotes and closing
        /// punctuation, or that less a possessive. Nil when it does not match.
        func match(_ token: Substring, _ part: Substring) -> Range<String.Index>? {
            let body = Self.bare(token)
            guard !body.isEmpty else { return nil }
            if same(body, part) { return body.startIndex..<body.endIndex }
            for suffix in ["'s", "’s", "'", "’"] where body.hasSuffix(suffix) {
                let stem = body.dropLast(suffix.count)
                if !stem.isEmpty, same(stem, part) { return stem.startIndex..<stem.endIndex }
            }
            return nil
        }
        /// `parts` already written from `index`, separated by single spaces only: the ranges they match.
        func written(_ parts: [Substring], at index: Int) -> [(part: Substring, range: Range<String.Index>)]? {
            guard index + parts.count <= rawTokens.count else { return nil }
            var found: [(part: Substring, range: Range<String.Index>)] = []
            for offset in parts.indices {
                if offset > 0, !spaced(index + offset) { return nil }
                guard let range = match(rawTokens[index + offset], parts[offset]) else { return nil }
                found.append((parts[offset], range))
            }
            return found
        }
        var output = ""
        var cursor = text.startIndex
        func fixCase(_ found: [(part: Substring, range: Range<String.Index>)]) -> Bool {
            for item in found where String(text[item.range]) != String(item.part) {
                output += text[cursor..<item.range.lowerBound]
                output += item.part
                guard output.utf16.count <= limit else { return false }
                cursor = item.range.upperBound
            }
            return true
        }
        var i = 0
        while i < rawTokens.count {
            // The longest heard form first.
            var best: (spelling: String, count: Int, end: String.Index)?
            if let first = words[i] {
                var key = ""
                for j in i..<min(rawTokens.count, i + table.longest) {
                    guard let word = words[j], j == i || spaced(j) else { break }
                    // A heard form never runs across punctuation: "New, Nick" is two phrases.
                    if j != i, let before = words[j - 1],
                       before.core.endIndex != rawTokens[j - 1].endIndex || word.core.startIndex != rawTokens[j].startIndex { break }
                    if j != i { key.append(" ") }
                    key += Entry.key(String(word.core))
                    guard text[first.core.startIndex..<word.core.endIndex].utf16.count <= 80 else { break }
                    if let replacement = table.spellings[key] { best = (replacement, j - i + 1, word.core.endIndex) }
                    // Only the last word of a heard form may carry a possessive.
                    if word.possessive { break }
                }
            }
            // A saved spelling already written here (case ignored) is kept and only has its case fixed when it is
            // longer than the heard form here, or written exactly, or there is no heard form. So a written "Nunik"
            // stays, a spoken "nunik" with its own pair becomes "Nunik Co", and "nunik co" is never doubled.
            if let kept = table.written.lazy.compactMap({ parts -> [(part: Substring, range: Range<String.Index>)]? in
                guard let found = written(parts, at: i) else { return nil }
                let exact = found.allSatisfy { String(text[$0.range]) == String($0.part) }
                return best == nil || found.count > best!.count || exact ? found : nil
            }).first {
                guard fixCase(kept) else { return nil }
                i += kept.count
                continue
            }
            if let best {
                let parts = best.spelling.split(separator: " ").map { Self.bare($0) }
                if let found = written(parts, at: i) {
                    // That pair's spelling is already written here: fix its case, insert nothing.
                    guard fixCase(found) else { return nil }
                    i += found.count
                } else {
                    output += text[cursor..<words[i]!.core.startIndex]
                    output += best.spelling
                    guard output.utf16.count <= limit else { return nil }
                    cursor = best.end
                    i += best.count
                }
                continue
            }
            i += 1
        }
        output += text[cursor...]
        return output.utf16.count <= limit ? output : nil
    }
}
