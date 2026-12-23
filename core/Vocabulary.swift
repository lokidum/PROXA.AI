import Foundation

/// Corrections apply to dictation payloads only, after command recognition.
struct Vocabulary {
    struct Entry: Equatable, Codable, Identifiable {
        let heard: String
        let spelling: String
        let saved: Bool
        var id: String { Self.key(heard) }

        fileprivate static func key(_ text: String) -> String {
            // The same answer for plain letters, without the cost of a locale.
            if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
            return text.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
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
    /// refused (`conflicts(adding:)`), so the caller says so. A pair that is fine but may surprise has a line to
    /// say first (`warning(adding:)`).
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

    /// The key of a spelling word, with a curly apostrophe read as a straight one.
    fileprivate static func plainKey(_ word: Substring) -> String {
        Entry.key(String(word).replacingOccurrences(of: "’", with: "'"))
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
        /// The spellings as words with the key of each, by the keys of their first two words ("st kilda"), or of
        /// the only one. The longest first.
        let written: [String: [[Part]]]
        let longest: Int
        init(_ entries: [Entry]) {
            spellings = Dictionary(entries.map { ($0.id, $0.spelling) }, uniquingKeysWith: { _, last in last })
            longest = spellings.keys.map { $0.split(separator: " ").count }.max() ?? 1
            var seen = Set<String>()
            var index: [String: [[Part]]] = [:]
            for entry in entries where seen.insert(entry.spelling).inserted {
                let parts = Vocabulary.parts(of: entry.spelling)
                guard let head = parts.first, !parts.contains(where: { $0.text.isEmpty }) else { continue }
                var key: String = head.key
                if parts.count > 1 { key += " " + parts[1].key }
                index[key, default: []].append(parts)
            }
            for key in Array(index.keys) { index[key]?.sort { $0.count > $1.count } }
            written = index
        }
    }
    /// The words of a spelling without their quotes and closing punctuation, each with its key.
    private static func parts(of spelling: String) -> [Part] {
        var list: [Part] = []
        for word in spelling.split(separator: " ") {
            let text = bare(word)
            list.append(Part(text: text, key: plainKey(text)))
        }
        return list
    }
    private struct Part { let text: Substring; let key: String }
    /// A token of the text as a spelling word may match it: whole without its quotes and closing punctuation, or
    /// that less a possessive. The keys are worked out once for each token.
    private struct Token {
        let forms: [(text: Substring, key: String)]
        init(_ token: Substring) {
            let body = Vocabulary.bare(token)
            var list: [(text: Substring, key: String)] = []
            if !body.isEmpty { list.append((body, Vocabulary.plainKey(body))) }
            for suffix in ["'s", "’s", "'", "’"] where body.hasSuffix(suffix) && body.count > suffix.count {
                let stem = body.dropLast(suffix.count)
                list.append((stem, Vocabulary.plainKey(stem)))
            }
            forms = list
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
    /// "John" with "john" to "Jonathan" turns a spoken "jon" into "John". A spelling that goes in is written
    /// exactly, and an exactly written spelling is kept, so it would be kept again. The one exception is a new
    /// spelling that, with the ordinary word beside it, happens to make another pair's heard form or spelling. A
    /// phrase is therefore only ever sent through once.
    func applying(to text: String, limit: Int = 1000) -> String? { pass(text, limit: limit) }

    /// True when saving `entry` beside these entries would make a phrase it was saved for change again if it went
    /// through the spellings a second time: each heard form and spelling alone, and the new pair's forms next to
    /// every other pair's. The caller refuses such a pair with a reason. Ordinary
    /// neighbouring words are not checked: "nick" to "Nunik" beside "nunik co" to "Nunik Co" is fine to save,
    /// though a spoken "nick co" gives "Nunik co". Every phrase goes through the spellings once only.
    func conflicts(adding entry: Entry) -> Bool {
        var next = self
        guard next.put(entry, checked: false) else { return false }
        func forms(_ item: Entry) -> [String] {
            let all: Set<String> = [item.heard, item.spelling, item.heard.capitalized, item.spelling.lowercased()]
            return Array(all)
        }
        // Two phrases side by side can only make a new match where some heard form or spelling has the last word of
        // one next to the first word of the other, so only those pairs are tried. This runs on the main thread.
        var ends: [(first: Set<String>, last: Set<String>)] = []
        var joins = Set<String>()
        for item in next.entries {
            var first = Set<String>(), last = Set<String>()
            for text in [item.heard, item.spelling] {
                let keys = text.split(separator: " ").map { Self.plainKey(Self.bare($0)) }
                guard let start = keys.first, let end = keys.last else { continue }
                first.insert(start)
                last.insert(end)
                for (left, right) in zip(keys, keys.dropFirst()) { joins.insert(left + " " + right) }
            }
            ends.append((first, last))
        }
        func meet(_ left: Set<String>, _ right: Set<String>) -> Bool {
            for a in left {
                for b in right where joins.contains(a + " " + b) { return true }
            }
            return false
        }
        func changesAgain(_ sample: String) -> Bool {
            guard let once = next.applying(to: sample) else { return false }
            return next.applying(to: once) != once
        }
        guard let own = next.entries.firstIndex(where: { $0.id == entry.id }) else { return false }
        let mine = forms(entry)
        for (index, item) in next.entries.enumerated() {
            let theirs = forms(item)
            for form in theirs where changesAgain(form) { return true }
            if meet(ends[own].last, ends[index].first) {
                for a in mine { for b in theirs where changesAgain(a + " " + b) { return true } }
            }
            if meet(ends[index].last, ends[own].first) {
                for a in mine { for b in theirs where changesAgain(b + " " + a) { return true } }
            }
        }
        return false
    }

    /// What to say before saving a pair whose heard form is another pair's written spelling, such as "jon" to
    /// "John" beside "john" to "Jonathan". Both are fine to keep, but a "John" written with that spelling stays as
    /// it is and never becomes "Jonathan". Nil when no two pairs meet that way.
    func warning(adding entry: Entry) -> String? {
        func meets(_ first: Entry, _ second: Entry) -> Bool {
            let written = Entry.key(first.spelling)
            return written == second.id && Entry.key(second.spelling) != written
        }
        func line(_ first: Entry, _ second: Entry) -> String {
            "Note: “\(first.spelling)” is also what Proxa writes for “\(first.heard)”. A written “\(first.spelling)” stays as it is and never becomes “\(second.spelling)”. You can keep both."
        }
        for other in entries where other.id != entry.id {
            if meets(other, entry) { return line(other, entry) }
            if meets(entry, other) { return line(entry, other) }
        }
        return nil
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
        func spaced(_ index: Int) -> Bool {
            index == 0 || text[rawTokens[index - 1].endIndex..<rawTokens[index].startIndex].allSatisfy { $0 == " " }
        }
        let tokens = table.written.isEmpty ? [] : rawTokens.map(Token.init)
        /// The part of a token that a spelling word matches, or nil.
        func match(_ index: Int, _ part: Part) -> Range<String.Index>? {
            for form in tokens[index].forms where form.key == part.key {
                return form.text.startIndex..<form.text.endIndex
            }
            return nil
        }
        /// The spellings that may be written from here, the longest first.
        func candidates(at index: Int) -> [[Part]] {
            var found: [[Part]] = []
            for first in tokens[index].forms {
                if let single = table.written[first.key] { found += single }
                guard index + 1 < tokens.count else { continue }
                for second in tokens[index + 1].forms {
                    let key: String = first.key + " " + second.key
                    if let double = table.written[key] { found += double }
                }
            }
            if found.count > 1 { found.sort { $0.count > $1.count } }
            return found
        }
        /// `parts` already written from `index`, separated by single spaces only: the ranges they match.
        func written(_ parts: [Part], at index: Int) -> [(part: Substring, range: Range<String.Index>)]? {
            guard index + parts.count <= rawTokens.count else { return nil }
            var found: [(part: Substring, range: Range<String.Index>)] = []
            for offset in parts.indices {
                if offset > 0, !spaced(index + offset) { return nil }
                guard let range = match(index + offset, parts[offset]) else { return nil }
                found.append((parts[offset].text, range))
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
            // The longest one wins, and of two that differ only in case the one written exactly ("AI" and "ai").
            var kept: [(part: Substring, range: Range<String.Index>)]?
            var keptExactly = false
            for parts in candidates(at: i) {
                if let kept, keptExactly || parts.count < kept.count { break }
                guard let found = written(parts, at: i) else { continue }
                var exact = true
                for item in found where text[item.range] != item.part { exact = false }
                if !exact {
                    if kept != nil { continue }
                    if let best, found.count <= best.count { continue }
                }
                kept = found
                keptExactly = exact
            }
            if let kept {
                guard fixCase(kept) else { return nil }
                i += kept.count
                continue
            }
            if let best {
                if let found = written(Self.parts(of: best.spelling), at: i) {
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
