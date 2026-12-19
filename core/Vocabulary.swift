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

    @discardableResult mutating func put(_ entry: Entry) -> Bool {
        let id = entry.id
        if let index = entries.firstIndex(where: { $0.id == id }) {
            entries[index] = entry
        } else {
            guard entries.count < 100 else { return false }
            entries.append(entry)
        }
        return true
    }

    mutating func remove(_ heard: String) {
        guard let source = Entry.source(heard) else { return }
        let id = Entry.key(source)
        entries.removeAll { $0.id == id }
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

    func applying(to text: String, limit: Int = 1000) -> String? {
        guard !entries.isEmpty else { return text.utf16.count <= limit ? text : nil }
        let spellings = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.spelling) })
        let longest = spellings.keys.map { $0.split(separator: " ").count }.max() ?? 1
        let tokens = text.split(whereSeparator: \.isWhitespace).map(Self.word)
        var output = ""
        var cursor = text.startIndex
        var i = 0
        while i < tokens.count {
            guard let first = tokens[i] else { i += 1; continue }
            var best: (spelling: String, end: String.Index, next: Int)?
            var key = ""
            var end = first.startIndex
            for j in i..<min(tokens.count, i + longest) {
                guard let word = tokens[j], text[end..<word.startIndex].allSatisfy({ $0 == " " }) else { break }
                end = word.endIndex
                guard text[first.startIndex..<end].utf16.count <= 80 else { break }
                if j != i { key.append(" ") }
                key += Entry.key(String(word))
                if let replacement = spellings[key] { best = (replacement, end, j + 1) }
            }
            guard let best else { i += 1; continue }
            output += text[cursor..<first.startIndex]
            output += best.spelling
            guard output.utf16.count <= limit else { return nil }
            cursor = best.end
            i = best.next
        }
        output += text[cursor...]
        return output.utf16.count <= limit ? output : nil
    }
}
