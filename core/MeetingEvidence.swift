import Foundation

/// Rolling source snapshots allow partial speech revisions without inventing speakers.
/// Each line remembers when it was first heard and last revised, so the two sides can be merged into turns.
/// The same words heard on both inputs close together are shown once (see `SpeakerTurns.resolveEchoes`).
struct MeetingChannels {
    enum Source { case mic, call }
    private struct Line { let source: MeetingChannel; var text: String; let serial: Int; let start: TimeInterval; var end: TimeInterval }
    private var lines: [Line] = []
    private var serial = 0
    private var clock: TimeInterval = 0

    /// `time` is any steady clock in seconds. A time before the last one seen is raised to it, so a clock
    /// that steps back never reorders speech.
    @discardableResult
    mutating func update(_ text: String, from input: Source, at time: TimeInterval? = nil) -> String {
        let source: MeetingChannel = input == .mic ? .microphone : .appAudio
        if let time, time.isFinite { clock = max(clock, time) }
        let updated = MeetingEvidence.lines(text)
        let previous = lines.indices.filter { lines[$0].source == source }
        let shared = min(previous.count, updated.count)
        for i in 0..<shared where lines[previous[i]].text != updated[i] {
            lines[previous[i]].text = updated[i]
            lines[previous[i]].end = clock
        }
        for i in previous.dropFirst(shared).reversed() { lines.remove(at: i) }
        for part in updated.dropFirst(shared) {
            serial += 1
            lines.append(Line(source: source, text: part, serial: serial, start: clock, end: clock))
        }
        return shown.map(\.text).joined(separator: "\n")
    }

    /// The lines as shown, after echoes are resolved, numbered from 1 in the order shown.
    var shown: [TimedLine] {
        let raw = lines.map { TimedLine(id: $0.serial, channel: $0.source, start: $0.start, end: $0.end, text: $0.text) }
        let resolved = SpeakerTurns.resolveEchoes(raw)
        return resolved.enumerated().map { TimedLine(id: $0.offset + 1, channel: $0.element.channel, start: $0.element.start,
                                                     end: $0.element.end, text: $0.element.text) }
    }

    /// Which input heard each line, in the same order as the joined text. Used to number a record.
    var channelsInOrder: [MeetingChannel] { shown.map(\.channel) }
}

struct MeetingEvidence: Equatable, Sendable {
    let question:String
    let candidates:[String]
    let requiresDirectAnswer:Bool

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
            s.hasSuffix("?") || MeetingAnswer.isDirect(s) || prompts.contains(where:s.lowercased().hasPrefix)
        }
        guard let q = spoken.suffix(12).last(where:isQuestion) else { return nil }
        question = String(q.prefix(400))
        requiresDirectAnswer = MeetingAnswer.isDirect(q)
        if requiresDirectAnswer {
            // Do not let a display limit hide contradictory facts from the resolver.
            let facts = Self.lines(context) + spoken
            let answer = MeetingAnswer.resolve(q, facts: facts.filter { !isQuestion($0) })
            candidates = answer.map { [$0] } ?? []
            return
        }
        let keys = Self.words(q)
        var results = [String]()
        let facts = Self.lines(context) + Array(spoken.suffix(30))
        for fact in facts.reversed() where !isQuestion(fact) && fact.count <= 450 {
            let related = !Self.words(fact).isDisjoint(with:keys)
            guard related else { continue }
            if !results.contains(fact) { results.append(fact) }
            if results.count == 4 { break }
        }
        candidates = results
    }
}
