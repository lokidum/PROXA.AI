import Foundation

/// Local, extractive search. Fold only the index, never the text shown to the learner.
struct LessonReference:Sendable {
    struct Passage:Sendable,Equatable {
        let location:String
        let text:String
    }
    let passages:[Passage]
    let truncated:Bool
    private let terms:[Set<String>]
    private let frequency:[String:Int]

    init?(pages:[String],pdf:Bool) {
        var output = [Passage]()
        var remaining = 120_000
        var clipped = false
        var line = 0
        func append(_ source:Substring,at location:String) {
            var rest = source
            while !rest.isEmpty {
                rest = rest.drop(while: \.isWhitespace)
                guard !rest.isEmpty else { return }
                guard output.count < 512 else { clipped = true; return }
                let start = rest.startIndex
                var end = rest.index(start,offsetBy:450,limitedBy:rest.endIndex) ?? rest.endIndex
                if end != rest.endIndex, !rest[end].isWhitespace,
                   let boundary = rest[..<end].lastIndex(where: \.isWhitespace), boundary != start {
                    end = boundary
                }
                let text = rest[..<end].trimmingCharacters(in:.whitespacesAndNewlines)
                if !text.isEmpty { output.append(Passage(location:location,text:text)) }
                rest = rest[end...]
            }
        }

        // Bound both the number of empty pages and pathological combining-character input.
        for (offset,page) in pages.enumerated() {
            guard offset < 4096, remaining > 0 else { clipped = true; break }
            let bytes = page.utf8.prefix(remaining*4 + 4)
            let bounded = String(decoding:bytes,as:UTF8.self)
            let overBytes = bytes.endIndex != page.endIndex
            // The slice may end in a partial scalar or grapheme. Exclude the
            // trailing clusters so repaired Unicode never appears in a quote.
            let safe = overBytes ? bounded.dropLast(2) : bounded[...]
            let part = safe.prefix(remaining)
            let overflow = overBytes || part.endIndex != safe.endIndex
            remaining -= part.count
            if pdf {
                append(part,at:"Page \(offset+1)")
            } else {
                for row in part.split(omittingEmptySubsequences:false,whereSeparator: \.isNewline) {
                    line += 1
                    append(row,at:"Line \(line)")
                    if clipped { break }
                }
            }
            if overflow || clipped { clipped = true; break }
        }
        guard !output.isEmpty else { return nil }
        passages = output
        truncated = clipped
        terms = output.map { Self.tokens($0.text) }
        var counts = [String:Int]()
        for set in terms { for word in set { counts[word,default:0] += 1 } }
        frequency = counts
    }

    private static let ignored:Set<String> = [
        "a","an","and","any","are","as","at","be","been","but","by","can","could","did","do","does",
        "for","from","get","had","has","have","he","her","here","his","how","i","if","in","into","is",
        "it","its","me","more","my","of","on","or","our","out","she","should","so","some","than","that",
        "the","their","them","then","there","these","they","this","those","to","up","us","was","we","were",
        "what","when","where","which","who","why","will","with","would","you","your","about","please",
        "explain","show","tell","teach","learn","help","understand","want","need","lesson","reference",
        "document","page","file","pdf","notes","say","says","according","again","give","example","question"
    ]

    private static func tokens(_ value:String) -> Set<String> {
        let folded = value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_AU"))
        let pieces:[Substring] = folded.split { !$0.isLetter && !$0.isNumber }
        return Set(pieces.map(String.init).filter { $0.count >= 2 && $0.count <= 64 && !ignored.contains($0) })
    }

    func matches(_ question:String) -> [Passage] {
        let query = Self.tokens(String(question.prefix(500)))
        guard !query.isEmpty else { return [] }
        var ranked = [(index:Int,hits:Int,score:Double)]()
        for i in terms.indices {
            let hits = terms[i].intersection(query)
            guard !hits.isEmpty else { continue }
            let score = hits.sorted().reduce(0.0) { $0 + 1.0 / Double(frequency[$1] ?? 1) }
            ranked.append((i,hits.count,score))
        }
        ranked.sort {
            if $0.hits != $1.hits { return $0.hits > $1.hits }
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.index < $1.index
        }
        var seen = Set<String>()
        var results:[Passage] = []
        for match in ranked where seen.insert(passages[match.index].text).inserted {
            results.append(passages[match.index])
            if results.count == 4 { break }
        }
        return results
    }
}

extension LessonReference {
    /// Require more than incidental overlap. Preserve nearby definitions and split headings.
    func supportingPassages(_ question:String) -> [Passage] {
        let generic:Set<String> = ["open","create","make","use","start","using","change","app","work","learn","guide","software","new","please","does","find","set"]
        let terms = Self.tokens(question).subtracting(generic)
        guard !terms.isEmpty else { return [] }
        let ranked = matches(question)
        var result = [Passage]()
        for hit in ranked {
            guard let offset = passages.firstIndex(of:hit) else { continue }
            var text = hit.text
            var location = hit.location
            if text.count < 100, passages.indices.contains(offset+1), passages[offset+1].text.count + text.count < 445 {
                text += "\n" + passages[offset+1].text
                location += " + " + passages[offset+1].location
            }
            let shared = terms.intersection(Self.tokens(text))
            guard text.count >= 24, shared.count >= 2 || (terms.count == 1 && (shared.first?.count ?? 0) >= 5) else { continue }
            result.append(Passage(location:location,text:text))
        }
        return result
    }
}
