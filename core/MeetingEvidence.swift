import Foundation

/// Rolling source snapshots allow partial speech revisions without inventing speakers.
struct MeetingChannels {
    enum Source { case mic, call }
    private struct Line { let source:Source; var text:String }
    private var lines:[Line] = []

    mutating func update(_ text:String, from source:Source) -> String {
        let updated = MeetingEvidence.lines(text)
        let previous = lines.indices.filter { lines[$0].source == source }
        let shared = min(previous.count,updated.count)
        for i in 0..<shared { lines[previous[i]].text = updated[i] }
        for i in previous.dropFirst(shared).reversed() { lines.remove(at:i) }
        for part in updated.dropFirst(shared) { lines.append(.init(source:source,text:part)) }
        return lines.map(\.text).joined(separator:"\n")
    }
}

struct MeetingEvidence: Equatable, Sendable {
    let question:String
    let candidates:[String]

    static func lines(_ text:String) -> [String] {
        var result = [String]()
        for line in text.split(whereSeparator: \.isNewline) {
            let value = String(line)
            value.enumerateSubstrings(in:value.startIndex..<value.endIndex, options:.bySentences) { part,_,_,_ in
                if let clean = part?.trimmingCharacters(in:.whitespacesAndNewlines), !clean.isEmpty {
                    result.append(clean)
                }
            }
        }
        return result
    }

    private static func words(_ text:String) -> Set<String> {
        let excluded:Set<String> = ["and","but","that","you","for","the","from","was","can","are","will","could","what","who","when","where","why","how","which","should","our","this","does","would","any","has","have","with","please","about","your"]
        return Set(text.lowercased().split(whereSeparator:{ !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { $0.count > 2 && !excluded.contains($0) })
    }

    init?(captions:String,context:String) {
        let spoken = Self.lines(captions)
        let prompts = ["who ","how ","when ","what ","why ","where ","which ","can we ","could we ","do we "]
        func isQuestion(_ s:String) -> Bool {
            s.hasSuffix("?") || prompts.contains(where:s.lowercased().hasPrefix)
        }
        guard let q = spoken.suffix(12).last(where:isQuestion) else { return nil }
        question = String(q.prefix(400))
        let keys = Self.words(q)
        var results = [String]()
        let facts = Self.lines(context) + Array(spoken.suffix(30))
        for fact in facts.reversed() where !isQuestion(fact) && fact.count <= 450 {
            let related = !Self.words(fact).isDisjoint(with:keys)
            let typed = (q.lowercased().hasPrefix("when ") && MeetingBrief.deadline(fact) != nil) ||
                (q.lowercased().hasPrefix("who ") && MeetingBrief.owner(fact) != nil)
            guard related || (typed && keys.isEmpty) else { continue }
            if !results.contains(fact) { results.append(fact) }
            if results.count == 4 { break }
        }
        candidates = results
    }
}
