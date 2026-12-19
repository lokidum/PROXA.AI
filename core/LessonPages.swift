/// Retain punctuation, whitespace and grapheme clusters across page boundaries.
struct LessonPages {
    private let parts: [String]
    private(set) var index = 0
    var count: Int { parts.count }
    var current: String { parts.isEmpty ? "" : parts[index] }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index + 1 < count }

    init(_ text: String = "") {
        let words = text.split(whereSeparator: \.isWhitespace)
        var result = [String]()
        var first = 0
        var start = text.startIndex
        while first + 45 < words.count {
            let limit = first + 45
            let breakAfter = words[first..<limit].lastIndex { word in
                if ["mr.", "mrs.", "dr.", "ms.", "e.g.", "i.e.", "prof."].contains(word.lowercased()) { return false }
                let stripped = word.reversed().drop { "”’\"')]}".contains($0) }
                return stripped.first.map { ".!?。！？".contains($0) } == true
            }
            first = breakAfter.map { $0 + 1 } ?? limit
            let end = words[first].startIndex
            result.append(String(text[start..<end]))
            start = end
        }
        if start < text.endIndex { result.append(String(text[start...])) }
        // Long unspaced passages also need breathing room. Keep each displayed
        // part inside the 450 character follow-up context budget.
        let split = result.flatMap { part -> [String] in
            var rest = part[...]
            var chunks = [String]()
            while rest.count > 450 {
                let prefix = rest.prefix(450)
                let boundary = prefix.lastIndex { $0.isWhitespace || "。！？".contains($0) }
                let end = boundary.map { rest.index(after:$0) } ?? prefix.endIndex
                chunks.append(String(rest[..<end]))
                rest = rest[end...]
            }
            if !rest.isEmpty { chunks.append(String(rest)) }
            return chunks
        }
        var visible = [String]()
        var spaces = ""
        for section in split {
            if section.allSatisfy(\.isWhitespace) {
                spaces += section
            } else {
                visible.append(spaces + section)
                spaces = ""
            }
        }
        if !visible.isEmpty { visible[visible.count - 1] += spaces }
        parts = visible
    }

    /// A recognised request at either end stays here instead of starting a new question.
    mutating func handle(_ key: String) -> Bool {
        guard count > 1 else { return false }
        switch key {
        case "more", "keep reading", "next part", "next":
            if canGoForward { index += 1 }
        case "previous part", "back":
            if canGoBack { index -= 1 }
        default: return false
        }
        return true
    }
}
