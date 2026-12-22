import Foundation

/// Where a learned correction is stored. The app adapts the encrypted memory store to this; tests inject a
/// plain array, so no test ever touches the Keychain or the disk.
protocol CorrectionSink {
    /// The corrections already stored, or nil when the store cannot be used (which is not the same as none).
    func corrections() -> [MemorySnapshot.Correction]?
    /// True only when the correction was stored.
    func save(app: String, heard: String, spelling: String) -> Bool
    /// True only when a stored pair was removed. A sink that cannot remove says false.
    func remove(app: String, heard: String, spelling: String) -> Bool
}

extension CorrectionSink {
    func remove(app: String, heard: String, spelling: String) -> Bool { false }
}

/// Learning from the person's own corrections of a dictated word. Pure decisions and record shaping.
/// What may be kept is exactly three short strings: the wrong form, the right form and the app's bundle
/// identifier. The sentence the correction was made in never reaches this type.
enum CorrectionLearning {
    static let key = "proxa.memory.learn"
    /// How many corrections one app may hold, so a single app cannot fill the whole record.
    static let perAppLimit = 40
    static let maxWords = 3
    static let ownBundle = "co.nunik.proxa.local"

    struct Record: Equatable {
        let app: String
        let heard: String
        let spelling: String
    }

    enum Outcome: Equatable { case saved, refused, full, unavailable }

    /// The wrong and right forms from a phrase before and after a correction, when exactly one short run of
    /// words changed. Everything outside that run is dropped here and goes no further. Nil when more than one
    /// place changed, the run is longer than three words, or the change is punctuation only.
    static func pair(original: String, revised: String) -> (heard: String, spelling: String)? {
        guard original.utf16.count <= 10_000, revised.utf16.count <= 10_000 else { return nil }
        let before = original.split(whereSeparator: \.isWhitespace).map(String.init)
        let after = revised.split(whereSeparator: \.isWhitespace).map(String.init)
        var head = 0
        while head < before.count, head < after.count, before[head] == after[head] { head += 1 }
        var tail = 0
        while tail < before.count - head, tail < after.count - head,
              before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
        let wrong = Array(before[head..<(before.count - tail)])
        let right = Array(after[head..<(after.count - tail)])
        guard (1...maxWords).contains(wrong.count), (1...maxWords).contains(right.count) else { return nil }
        let edge = CharacterSet.punctuationCharacters.union(.symbols)
        func clean(_ words: [String]) -> String {
            words.joined(separator: " ").trimmingCharacters(in: edge)
        }
        let heard = clean(wrong), spelling = clean(right)
        guard !heard.isEmpty, !spelling.isEmpty, heard != spelling else { return nil }
        return (heard, spelling)
    }

    /// The record that may be stored, or nil when nothing may be. The key must be on, the app must be a real
    /// bundle identifier other than Proxa itself, and both forms must be valid vocabulary spellings.
    static func record(enabled: Bool, app: String?, heard: String, spelling: String) -> Record? {
        guard enabled, let app, app != ownBundle, MemorySnapshot.validBundle(app),
              let entry = Vocabulary.Entry(heard: heard, spelling: spelling, saved: true),
              entry.heard.split(separator: " ").count <= maxWords,
              entry.heard != entry.spelling else { return nil }
        return Record(app: app, heard: entry.heard, spelling: entry.spelling)
    }

    /// Stores a record and says whether this save created the pair: no pair for the same app and heard words
    /// was stored before it. Only a created pair is taken back by an undo.
    static func learnNew(_ record: Record, into sink: CorrectionSink?) -> (outcome: Outcome, created: Bool) {
        guard let sink, let stored = sink.corrections() else { return (.unavailable, false) }
        let id = Vocabulary.Entry(heard: record.heard, spelling: "x", saved: true)?.id
        let existed = stored.contains {
            $0.app == record.app && Vocabulary.Entry(heard: $0.heard, spelling: "x", saved: true)?.id == id
        }
        let outcome = learn(record, into: sink)
        return (outcome, outcome == .saved && !existed)
    }

    /// Takes back a record the person undid. True only when the pair was stored and is now gone.
    static func unlearn(_ record: Record, from sink: CorrectionSink?) -> Bool {
        guard let sink, sink.corrections() != nil else { return false }
        return sink.remove(app: record.app, heard: record.heard, spelling: record.spelling)
    }

    /// Stores a record. A correction that replaces an existing one is always allowed. A new one is refused
    /// once the app or the whole record is at its cap. Nothing is ever evicted to make room.
    static func learn(_ record: Record, into sink: CorrectionSink?) -> Outcome {
        guard let sink, let stored = sink.corrections() else { return .unavailable }
        let id = Vocabulary.Entry(heard: record.heard, spelling: "x", saved: true)?.id
        let exists = stored.contains {
            $0.app == record.app && Vocabulary.Entry(heard: $0.heard, spelling: "x", saved: true)?.id == id
        }
        if !exists {
            guard stored.count < MemorySnapshot.maxCorrections,
                  stored.filter({ $0.app == record.app }).count < perAppLimit else { return .full }
        }
        return sink.save(app: record.app, heard: record.heard, spelling: record.spelling) ? .saved : .refused
    }
}

/// "Proxa, forget everything". The exact wake name, then exactly those two words, nothing else. It only ever
/// proposes the confirmation card. The card is clicked, and Cancel is the default.
enum ForgetEverything {
    enum Source { case microphone, meeting, screen }

    /// True only for the exact phrase.
    static func matches(_ spoken: String) -> Bool {
        guard AgentPlan.startsGoal(spoken), spoken.utf16.count <= 60 else { return false }
        let words = spoken.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return words == ["proxa", "forget", "everything"]
    }

    /// Whether to show the card. Meeting audio and screen text can never ask for it, whatever they say.
    static func shouldAsk(_ spoken: String, enabled: Bool, source: Source, meetingLive: Bool) -> Bool {
        enabled && source == .microphone && !meetingLive && matches(spoken)
    }

    static let title = "Forget everything Proxa remembers?"
    /// Shown while the memory file is being removed off the main thread. Plain words, nothing is claimed yet.
    static let workingNotice = "Working. Forgetting what Proxa remembers."
    static let confirm = "Forget"
    static let spellingsLabel = "Also delete my saved spellings"
    static let historyLabel = "Also delete the seven-day activity history"

    /// The two extra things the card can also delete. Both are ticked when the card opens, and the person can untick either.
    struct Options: Equatable {
        var spellings = true
        var history = true
    }

    /// What one confirmation deletes. The memory file is always first and always included.
    enum Target: Equatable { case memoryFile, spellings, history }

    static func targets(_ options: Options) -> [Target] {
        var found: [Target] = [.memoryFile]
        if options.spellings { found.append(.spellings) }
        if options.history { found.append(.history) }
        return found
    }

    /// What the card says it will delete, matching `targets` exactly.
    static func detail(_ options: Options) -> String {
        var text = "The encrypted memory file, the encrypted saved meetings and their key are deleted: snippets, routines, app corrections, preferences and every saved meeting transcript and summary."
        let gone = " Your saved spellings, which are kept in the memory file, are deleted too, along with any old plain spellings file."
        let kept = " Your saved spellings are kept: they are sealed again in a new encrypted file with a new key. Saved meetings are still deleted."
        switch (options.spellings, options.history) {
        case (true, true): text += gone + " The activity history is deleted too."
        case (true, false): text += gone + " The activity history is kept."
        case (false, true): text += kept + " The activity history is deleted too."
        case (false, false): text += kept + " The activity history is kept."
        }
        return text + " This cannot be undone."
    }

    static func name(_ target: Target) -> String {
        switch target {
        case .memoryFile: return "the memory file (with saved meetings)"
        case .spellings: return "saved spellings"
        case .history: return "the activity history"
        }
    }

    private static func list(_ targets: [Target]) -> String {
        let names = targets.map(name)
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The plain sentence after the click. `results` is each attempted target and whether it was removed.
    static func notice(_ results: [(target: Target, removed: Bool)]) -> String {
        let failed = results.filter { !$0.removed }.map(\.target)
        if failed.isEmpty {
            let kept = results.contains { $0.target == .spellings } ? "" : " Your saved spellings were kept."
            if results.count == 1 { return "Everything in the memory file except your saved spellings, and every saved meeting, was forgotten. Your saved spellings were kept." }
            return "Forgot " + list(results.map(\.target)) + "." + kept
        }
        let retry = failed.contains(.memoryFile) ? MeetingSaveWording.forgetRetry : ""
        return "Some could not be removed: " + list(failed) + "." + retry
    }
}
