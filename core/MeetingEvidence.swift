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
    /// that steps back never reorders speech. Each new line is matched to the old line it revises by its text
    /// (see `match`), never by its position, so a re-split caption keeps every line's first-heard time.
    @discardableResult
    mutating func update(_ text: String, from input: Source, at time: TimeInterval? = nil) -> String {
        let source: MeetingChannel = input == .mic ? .microphone : .appAudio
        if let time, time.isFinite { clock = max(clock, time) }
        let updated = MeetingEvidence.lines(text)
        let previous = lines.indices.filter { lines[$0].source == source }
        let found = Self.match(previous.map { lines[$0].text }, updated)
        var kept = Set<Int>()
        var fresh: [Line] = []
        for (index, part) in updated.enumerated() {
            if let old = found[index] {
                let at = previous[old]
                kept.insert(at)
                if lines[at].text != part { lines[at].text = part; lines[at].end = clock }
            } else {
                serial += 1
                fresh.append(Line(source: source, text: part, serial: serial, start: clock, end: clock))
            }
        }
        for at in previous.reversed() where !kept.contains(at) { lines.remove(at: at) }
        lines += fresh
        return shown.map(\.text).joined(separator: "\n")
    }

    /// Two wordings of one line: one is the start of the other (a partial that grew), or at least half the words
    /// of the shorter one appear in the longer one (a revised word or two).
    static func similar(_ a: String, _ b: String) -> Bool {
        let x = SpeakerTurns.words(a), y = SpeakerTurns.words(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        let (short, long) = x.count <= y.count ? (x, y) : (y, x)
        if Array(long.prefix(short.count)) == short { return true }
        let pool = Set(long)
        return short.filter { pool.contains($0) }.count * 2 >= short.count
    }

    /// For each new line, the index of the old line it revises, or nil when it is new. Equal text is matched
    /// first, in order. Then each unmatched new line may take an unmatched old line with similar words that sits
    /// between the same equal neighbours. Order is always kept, so no line can take another line's start time.
    static func match(_ old: [String], _ new: [String]) -> [Int?] {
        var found = [Int?](repeating: nil, count: new.count)
        var used = [Bool](repeating: false, count: old.count)
        var from = 0
        for index in new.indices where from < old.count {
            guard let at = (from..<old.count).first(where: { old[$0] == new[index] }) else { continue }
            found[index] = at
            used[at] = true
            from = at + 1
        }
        // The next equal match after each new line bounds where a similar line may come from.
        var ceiling = [Int](repeating: old.count, count: new.count)
        var next = old.count
        for index in new.indices.reversed() {
            ceiling[index] = next
            if let at = found[index] { next = at }
        }
        var floor = 0
        for index in new.indices {
            if let at = found[index] { floor = at + 1; continue }
            guard floor < ceiling[index] else { continue }
            guard let at = (floor..<ceiling[index]).first(where: { !used[$0] && similar(old[$0], new[index]) }) else { continue }
            found[index] = at
            used[at] = true
            floor = at + 1
        }
        return found
    }

    /// The lines as shown, after echoes are resolved, numbered from 1 in the order shown.
    var shown: [TimedLine] {
        let raw = lines.map { TimedLine(id: $0.serial, channel: $0.source, start: $0.start, end: $0.end, text: $0.text) }
        let resolved = SpeakerTurns.resolveEchoes(raw)
        return resolved.enumerated().map { TimedLine(id: $0.offset + 1, channel: $0.element.channel, start: $0.element.start,
                                                     end: $0.element.end, text: $0.element.text, unsure: $0.element.unsure) }
    }

    /// Which input heard each line, in the same order as the joined text. Used to number a record.
    var channelsInOrder: [MeetingChannel] { shown.map(\.channel) }

    /// Which lines were heard on both inputs at nearly the same moment, in the same order.
    var unsureInOrder: [Bool] { shown.map(\.unsure) }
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
