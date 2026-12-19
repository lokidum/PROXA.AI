import Foundation

struct SearchPreview {
    let before, text, after: String
    let line: Int
}

struct SearchMatch {
    let range: NSRange
    let preview: SearchPreview
}

struct SearchSnapshot {
    let id: UUID
    let pid: pid_t
    let deadline: TimeInterval
    let matches: [SearchPreview]
}

enum DocumentSearch {
    static func query(_ input: String) -> String? {
        guard input.utf16.prefix(256).count < 256,
              input.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil else { return nil }
        var command = input.trimmingCharacters(in:.whitespaces)
        if let last = command.last, ".!?".contains(last) { command.removeLast() }
        let lower = command.lowercased()
        guard lower.hasPrefix("find "),
              let suffix = [" in textedit"," in text edit"," in the text editor"].first(where:lower.hasSuffix)
        else { return nil }
        let phrase = String(command.dropFirst(5).dropLast(suffix.count)).trimmingCharacters(in:.whitespaces)
        return valid(phrase) ? phrase : nil
    }

    private static func valid(_ text:String) -> Bool {
        !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
        text.utf16.count <= 160 && text.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil &&
        !text.unicodeScalars.contains { $0.properties.isDefaultIgnorableCodePoint }
    }

    /// Literal, non-overlapping matches. Return only whole graphemes and bounded context.
    static func matches(in document:String,query:String) -> [SearchMatch] {
        guard valid(query), document.utf16.count <= 50_000 else { return [] }
        let source = document as NSString
        var boundaries = Set<Int>([0])
        var offset = 0
        for character in document {
            offset += character.utf16.count
            boundaries.insert(offset)
        }
        var matches = [SearchMatch]()
        var start = 0
        var line = 1
        var counted = document.startIndex
        while start < source.length && matches.count < 20 {
            let span = source.range(of:query,options:[.caseInsensitive,.literal],
                                    range:NSRange(location:start,length:source.length-start))
            guard span.location != NSNotFound, span.length > 0 else { break }
            guard boundaries.contains(span.location), boundaries.contains(NSMaxRange(span)),
                  let range = Range(span,in:document), valid(String(document[range])) else {
                // A rejected partial grapheme may overlap the next real match.
                start = span.location + 1
                while start < source.length && !boundaries.contains(start) { start += 1 }
                continue
            }
            start = NSMaxRange(span)
            let literal = String(document[range])
            for character in document[counted..<range.lowerBound] where character.isNewline { line += 1 }
            counted = range.lowerBound
            let left = document[..<range.lowerBound].suffix(24)
            let right = document[range.upperBound...].prefix(24)
            func context(_ part:Substring) -> String {
                guard part.utf16.count <= 96, !part.unicodeScalars.contains(where:{
                    $0.properties.isDefaultIgnorableCodePoint || $0.properties.generalCategory == .control
                }) else { return "" }
                return String(part)
            }
            let before = left.lastIndex(where: \.isNewline).map { left[left.index(after:$0)...] } ?? left
            let after = right.prefix(while:{ !$0.isNewline })
            matches.append(SearchMatch(range:span,preview:SearchPreview(before:context(before),text:literal,
                                                                         after:context(after),line:line)))
        }
        return matches
    }
}
