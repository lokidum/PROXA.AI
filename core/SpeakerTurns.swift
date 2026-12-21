import Foundation

/// One recognised line with the times it was first heard and last revised, in seconds on one clock.
/// `id` is the caller's own number for the line (the excerpt number in a record).
struct TimedLine: Equatable, Sendable {
    var id: Int
    var channel: MeetingChannel
    var start: TimeInterval
    var end: TimeInterval
    var text: String
    /// The same words reached both inputs at nearly the same moment, so who said them is not known.
    var unsure = false
}

/// One stretch of one side talking. The speaker is the capture channel and nothing finer: the microphone is
/// the person at the Mac, and app audio is everyone else on the call mixed together.
struct SpeakerTurn: Equatable, Codable, Sendable {
    var speaker: MeetingChannel
    var start: TimeInterval
    var end: TimeInterval
    /// The lines joined into this turn, in order.
    var lineIDs: [Int]
    var text: String
    /// The other side was talking during part of this turn.
    var overlapped: Bool
}

struct SpeakerTurnOptions: Equatable, Sendable {
    /// A silence on one side longer than this starts a new turn for that side.
    var pause: TimeInterval = 2.5
    /// The same words on both channels this close together are one utterance heard twice.
    var echoWindow: TimeInterval = 1.5
    /// A turn is closed before it would pass this many characters. A single longer line is never cut.
    var maxTurnCharacters = 400
    /// Shorter runs ("yes", "thank you") are never treated as an echo. Two people can say them together.
    var minEchoWords = 3
    /// An echo is only given to You when the microphone line began at least this long before the app audio
    /// line. Call audio played through speakers reaches the microphone almost at once, and the recogniser's
    /// stamps are coarse, so a smaller lead (or a tie) is marked unsure, never You.
    var youLead: TimeInterval = 0.7
    static let standard = SpeakerTurnOptions()
}

/// Pure merge of two timestamped caption streams into ordered turns. There is no per-person diarisation:
/// everyone on the call is "Others". Nothing here reads, routes or decides a command.
enum SpeakerTurns {
    /// Words for comparison: lower case letters and numbers only.
    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Blank lines are dropped. A time that is not a number takes the last good time on its own channel
    /// (or zero), so a bad stamp never drops speech. An end before its start is raised to the start.
    /// The order is by start time, then id, so input order and arrival order do not matter.
    static func normalised(_ lines: [TimedLine]) -> [TimedLine] {
        var lastGood: [MeetingChannel: TimeInterval] = [:]
        var cleaned: [TimedLine] = []
        for var line in lines {
            guard !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if !line.start.isFinite { line.start = lastGood[line.channel] ?? 0 }
            if !line.end.isFinite || line.end < line.start { line.end = line.start }
            lastGood[line.channel] = line.start
            cleaned.append(line)
        }
        return cleaned.sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            if a.id != b.id { return a.id < b.id }
            return a.channel == .microphone && b.channel != .microphone
        }
    }

    /// True when the shorter run of words sits whole inside the longer one and is long enough to mean something.
    /// A revised partial of the same sentence ("we agreed on") also counts.
    static func isEcho(_ a: [String], _ b: [String], minWords: Int) -> Bool {
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        guard short.count >= minWords, long.count >= short.count else { return false }
        if short == long { return true }
        for from in 0...(long.count - short.count) where Array(long[from..<(from + short.count)]) == short { return true }
        return false
    }

    /// Decide who said words that reached both channels. If the app audio line began strictly before the
    /// microphone line, the words came down the call and the microphone only heard the speakers, so the one
    /// kept line belongs to Others. Only when the microphone began at least `youLead` earlier does the line
    /// belong to You. A tie or a smaller lead is the speakers heard by the microphone as often as it is the
    /// person, so the kept line stays on the app audio side and is marked unsure. The longer wording is kept,
    /// with the earlier start and later end.
    static func resolveEchoes(_ lines: [TimedLine], options: SpeakerTurnOptions = .standard) -> [TimedLine] {
        let all = normalised(lines)
        var dropped = Set<Int>()
        var kept: [Int: TimedLine] = [:]
        let mics = all.indices.filter { all[$0].channel == .microphone }
        let apps = all.indices.filter { all[$0].channel == .appAudio }
        var used = Set<Int>()
        for m in mics {
            let heard = words(all[m].text)
            var best: Int?
            var bestGap = TimeInterval.infinity
            for a in apps where !used.contains(a) {
                let gap = abs(all[a].start - all[m].start)
                guard gap <= options.echoWindow, gap < bestGap,
                      isEcho(heard, words(all[a].text), minWords: options.minEchoWords) else { continue }
                best = a
                bestGap = gap
            }
            guard let a = best else { continue }
            used.insert(a)
            let micLead = all[a].start - all[m].start
            let mine = micLead >= options.youLead
            let winner = mine ? m : a
            let loser = mine ? a : m
            var line = all[winner]
            if words(all[loser].text).count > words(all[winner].text).count { line.text = all[loser].text }
            line.start = min(all[a].start, all[m].start)
            line.end = max(all[a].end, all[m].end)
            line.unsure = !mine && micLead >= 0
            kept[winner] = line
            dropped.insert(loser)
        }
        var result: [TimedLine] = []
        for index in all.indices where !dropped.contains(index) { result.append(kept[index] ?? all[index]) }
        return result
    }

    /// Group already resolved lines into turns. Lines of one side join while the silence between them is within
    /// `pause` and the turn stays within the cap. A turn of the other side in between always ends the run, and
    /// an unsure line is never joined with a sure one.
    static func turns(_ lines: [TimedLine], options: SpeakerTurnOptions = .standard) -> [SpeakerTurn] {
        var built: [SpeakerTurn] = []
        var lastUnsure = false
        for line in normalised(lines) {
            let text = line.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            defer { lastUnsure = line.unsure }
            if var last = built.last, last.speaker == line.channel, lastUnsure == line.unsure,
               line.start - last.end <= options.pause,
               last.text.count + 1 + text.count <= options.maxTurnCharacters {
                last.text += " " + text
                last.end = max(last.end, line.end)
                last.lineIDs.append(line.id)
                built[built.count - 1] = last
            } else {
                built.append(SpeakerTurn(speaker: line.channel, start: line.start, end: line.end,
                                         lineIDs: [line.id], text: text, overlapped: false))
            }
        }
        for i in built.indices {
            for j in built.indices where j > i && built[i].speaker != built[j].speaker {
                if built[i].start < built[j].end && built[j].start < built[i].end {
                    built[i].overlapped = true
                    built[j].overlapped = true
                }
            }
        }
        return built
    }

    /// Echo resolution, then turns.
    static func merge(_ lines: [TimedLine], options: SpeakerTurnOptions = .standard) -> [SpeakerTurn] {
        turns(resolveEchoes(lines, options: options), options: options)
    }

    /// Turns from numbered excerpts alone, when no times were kept. Consecutive lines of one channel join,
    /// within the cap. Used for a record that has no timings, so the review still groups by side.
    static func channelTurns(_ excerpts: [MeetingExcerpt], options: SpeakerTurnOptions = .standard) -> [SpeakerTurn] {
        var built: [SpeakerTurn] = []
        var lastSpeaker: String?
        for excerpt in excerpts {
            let text = excerpt.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            defer { lastSpeaker = excerpt.speaker }
            if var last = built.last, last.speaker == excerpt.channel, lastSpeaker == excerpt.speaker,
               last.text.count + 1 + text.count <= options.maxTurnCharacters {
                last.text += " " + text
                last.lineIDs.append(excerpt.number)
                built[built.count - 1] = last
            } else {
                built.append(SpeakerTurn(speaker: excerpt.channel, start: 0, end: 0, lineIDs: [excerpt.number],
                                         text: text, overlapped: false))
            }
        }
        return built
    }
}

/// Names for the two sides of one meeting. Stored with the meeting only. There is no label for a single person
/// on the call, because the recogniser cannot tell them apart.
struct SpeakerLabels: Equatable, Codable, Sendable {
    static let defaultYou = "You"
    static let defaultOthers = "Others"
    static let maxLength = 40
    static let presets = ["Others", "Client", "Team", "Caller", "Guest"]
    /// The label for a line whose words reached both inputs at nearly the same moment. Stored as the line's
    /// speaker. Neither side can be given this name.
    static let unsure = "Unsure"
    /// Names that mean the person at the Mac. Others can never take them, ignoring case.
    static let microphoneOnly: Set<String> = ["you", "me", "myself"]

    /// True only when app audio was captured too, so the two sides can be told apart. A microphone only
    /// meeting is one unlabelled stream.
    var labelled = false
    private(set) var you = SpeakerLabels.defaultYou
    private(set) var others = SpeakerLabels.defaultOthers

    enum Change: Equatable, Sendable {
        case renamed, reset
        case refused(String)
    }

    init(labelled: Bool = false) { self.labelled = labelled }

    /// The name in the person's own words, tidied, or nil when it cannot be a label.
    static func clean(_ raw: String) -> String? {
        let one = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (1...maxLength).contains(one.count), MeetingFollowUp.isSafe(one) else { return nil }
        return one
    }

    func name(for channel: MeetingChannel) -> String { channel == .microphone ? you : others }

    /// The label to show before a turn or against evidence, or nil when the meeting is one unlabelled stream.
    func label(for channel: MeetingChannel) -> String? { labelled ? name(for: channel) : nil }

    /// Empty text puts the plain name back. The two names must differ, ignoring case, so a reader and a
    /// screen reader can always tell the sides apart. Nothing about the channel changes.
    @discardableResult
    mutating func rename(_ channel: MeetingChannel, to raw: String) -> Change {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = channel == .microphone ? Self.defaultYou : Self.defaultOthers
        let other = name(for: channel == .microphone ? .appAudio : .microphone)
        guard !trimmed.isEmpty else {
            guard fallback.lowercased() != other.lowercased() else { return .refused("That name is already used for the other side.") }
            set(channel, fallback)
            return .reset
        }
        guard let clean = Self.clean(trimmed) else {
            return .refused("Use 1 to \(Self.maxLength) plain characters, with no line breaks or angle brackets.")
        }
        guard clean.lowercased() != other.lowercased() else { return .refused("That name is already used for the other side.") }
        if channel == .appAudio && Self.microphoneOnly.contains(clean.lowercased()) {
            return .refused("You, Me and Myself name the microphone side. Choose another name for Others.")
        }
        guard clean.lowercased() != Self.unsure.lowercased() else {
            return .refused("Unsure marks lines Proxa cannot attribute. Choose another name.")
        }
        set(channel, clean)
        return .renamed
    }

    private mutating func set(_ channel: MeetingChannel, _ value: String) {
        if channel == .microphone { you = value } else { others = value }
    }

    /// Valid after decoding: both names clean and different.
    var isValid: Bool {
        Self.clean(you) == you && Self.clean(others) == others && you.lowercased() != others.lowercased()
    }

    /// Names the person can choose for Others: the presets, then confirmed owners already in the summary.
    static func suggestions(owners: [String], current: SpeakerLabels) -> [String] {
        var seen = Set<String>([current.you.lowercased()])
        var found: [String] = []
        for name in presets + owners {
            guard let clean = Self.clean(name), !microphoneOnly.contains(clean.lowercased()),
                  clean.lowercased() != unsure.lowercased(), seen.insert(clean.lowercased()).inserted else { continue }
            found.append(clean)
            if found.count == 8 { break }
        }
        return found
    }
}

/// One turn as shown to the person: the label, a shape, the words and the lines they came from.
struct LabelledTurn: Equatable, Sendable {
    let label: String?
    let channel: MeetingChannel
    /// A symbol name. The shape differs per side, and the label is always text too, never colour alone.
    let symbol: String
    let text: String
    let numbers: [Int]
    let overlapped: Bool

    /// What VoiceOver reads: the label and a colon first, then the words. Unlabelled text is read as it is.
    var spoken: String {
        let lead = label.map { $0 + ": " } ?? ""
        return lead + text + (overlapped ? " (the other side was also talking)" : "")
    }
}

enum MeetingTurnPresentation {
    static func symbol(for channel: MeetingChannel) -> String {
        channel == .microphone ? "mic.fill" : "person.2.wave.2.fill"
    }

    /// A third shape for unsure lines, so they differ from both sides by shape as well as by the word Unsure.
    static let unsureSymbol = "questionmark.circle"

    private static func shown(_ turn: SpeakerTurn, labels: SpeakerLabels, unsure: Bool) -> LabelledTurn {
        let label = labels.labelled ? (unsure ? SpeakerLabels.unsure : labels.name(for: turn.speaker)) : nil
        return LabelledTurn(label: label, channel: turn.speaker, symbol: unsure ? unsureSymbol : symbol(for: turn.speaker),
                            text: turn.text, numbers: turn.lineIDs, overlapped: turn.overlapped)
    }

    /// The turns of a record, grouped by side. Uses the stored timings when present, and groups by channel alone
    /// otherwise. Unlabelled when the meeting captured the microphone only.
    static func turns(_ record: MeetingRecord) -> [LabelledTurn] {
        let source = record.turns.isEmpty ? SpeakerTurns.channelTurns(record.excerpts) : record.turns
        return source.map { turn in
            let unsure = !turn.lineIDs.isEmpty && turn.lineIDs.allSatisfy { record.excerpt($0)?.speaker == SpeakerLabels.unsure }
            return shown(turn, labels: record.labels, unsure: unsure)
        }
    }

    /// The turns shown while the meeting is live, from the capture timings. Empty when unlabelled.
    static func live(_ timings: [TimedLine], labels: SpeakerLabels) -> [LabelledTurn] {
        guard labels.labelled else { return [] }
        var unsureIDs = Set<Int>()
        for line in timings where line.unsure { unsureIDs.insert(line.id) }
        return SpeakerTurns.turns(timings).map { turn in
            shown(turn, labels: labels, unsure: turn.lineIDs.allSatisfy { unsureIDs.contains($0) })
        }
    }

    /// The caption line for the floating panel: the latest turn only, with its label.
    static func latest(label: String?, channel: MeetingChannel, text: String) -> LabelledTurn {
        LabelledTurn(label: label, channel: channel, symbol: symbol(for: channel), text: text, numbers: [], overlapped: false)
    }
}
