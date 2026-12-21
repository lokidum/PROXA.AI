import Foundation

/// How the saved spellings can be used in this session.
enum SpellingMode: Equatable {
    /// The one-time move and the first read are still running. Nothing is available yet.
    case loading
    /// Read from and saved to the encrypted store.
    case ready
    /// The move into the encrypted store did not finish, so the old plain file is read and nothing is written.
    case readOnly
    /// No saved spellings this session. Temporary ones still work.
    case unavailable
}

/// Why a change to the saved spellings was refused. `words` is what the person is told.
enum SpellingRefusal: Error, Equatable {
    case readOnly, unavailable, notSaved, loading, busy
    var words: String {
        switch self {
        case .readOnly: return "Saved spellings can be read but not changed until they are moved into Proxa's encrypted store. See the note in Settings."
        case .unavailable: return "Saved spellings are unavailable in this session. Nothing was changed."
        case .notSaved: return "Couldn’t update the encrypted store. No changes made."
        case .loading: return "Saved spellings are still loading. Try again in a moment. Nothing was changed."
        case .busy: return "Another copy of Proxa is using the saved spellings. Try again in a moment. Nothing was changed."
        }
    }
}

/// Owns the saved spellings for one run of the app: runs the one-time move, then serves every read and write
/// through the store. There is no plain text fallback. If the store cannot be used the spellings are
/// unavailable (or, when the move has not finished, read only from the old file).
///
/// Writes are sent as changes (put, remove, mark used) and applied inside the store's own transaction against
/// the list read there, never as a copy of this session's list, so a second running Proxa cannot have its
/// additions dropped or its forgotten spellings brought back by this one.
final class SpellingService: @unchecked Sendable {
    static let unavailableWords = "Saved spellings are unavailable in this session because Proxa's encrypted store cannot be opened. The Keychain may be locked or access was denied. Temporary spellings still work and nothing is saved as plain text."

    private let store: SpellingStoring?
    private let legacy: LegacySpellingFile
    private let state = NSLock()
    private let usage = DispatchQueue(label: "co.nunik.proxa.spellings.usage", qos: .utility)
    private var currentMode: SpellingMode = .loading
    private var currentNotice: String?
    private var currentOutcome: SpellingMigration.Outcome?
    private var baseline: [String: String] = [:]
    private var noted: [String: Date] = [:]

    var mode: SpellingMode { state.lock(); defer { state.unlock() }; return currentMode }
    /// The one plain line for Settings, or nil. Set when the service starts and when the person forgets.
    var notice: String? { state.lock(); defer { state.unlock() }; return currentNotice }
    var outcome: SpellingMigration.Outcome? { state.lock(); defer { state.unlock() }; return currentOutcome }

    init(directory: URL, store: SpellingStoring?) {
        self.legacy = LegacySpellingFile(directory: directory)
        self.store = store
    }

    private func settle(_ mode: SpellingMode, notice: String?, baseline items: [MemorySnapshot.Spelling]? = nil) {
        state.lock(); defer { state.unlock() }
        currentMode = mode
        currentNotice = notice
        if let items { baseline = SpellingBook.map(items) }
    }

    /// Runs the move if it is due and returns the entries to use. Call once, at launch, and not on the main
    /// thread: it may wait on the Keychain.
    func start(now: Date = Date()) -> [Vocabulary.Entry] {
        guard let store else {
            settle(.unavailable, notice: Self.unavailableWords)
            return []
        }
        let result = SpellingMigration.run(.files(legacy), store: store, now: now)
        state.lock(); currentOutcome = result; state.unlock()
        let words = SpellingMigration.words(result)
        if case .failed(let failure) = result, let held = readOnlyEntries(for: failure) {
            settle(.readOnly, notice: words)
            return held
        }
        switch store.load() {
        case .success(let items):
            var entries = SpellingBook.entries(items)
            var line = words
            if case .failed(.malformed) = result, let extra = lenientEntries(skippingKeys: Set(items.compactMap { SpellingFile.key($0.heard) })) {
                entries += extra.entries
                line = extra.words
            }
            settle(.ready, notice: line, baseline: items)
            return entries
        case .failure:
            settle(.unavailable, notice: Self.unavailableWords)
            return []
        }
    }

    /// While the move is unfinished because the store failed, the old file is the truth and is read only.
    private func readOnlyEntries(for failure: SpellingMigration.Failure) -> [Vocabulary.Entry]? {
        switch failure {
        case .storeUnavailable, .storeCannotWrite, .verifyFailed: break
        default: return nil
        }
        guard case .bytes(let data) = legacy.read(), case .entries(let pairs) = SpellingFile.parse(data) else { return nil }
        return pairs.compactMap { Vocabulary.Entry(heard: $0.heard, spelling: $0.spelling, saved: true) }
    }

    /// A refused old file still has usable entries. They are offered for this session only (not saved, so
    /// nothing can write them anywhere), with how many were skipped and why.
    private func lenientEntries(skippingKeys held: Set<String>) -> (entries: [Vocabulary.Entry], words: String)? {
        guard case .bytes(let data) = legacy.read(), let found = SpellingFile.lenient(data), !found.pairs.isEmpty else { return nil }
        let usable = found.pairs.filter { pair in SpellingFile.key(pair.heard).map { !held.contains($0) } ?? false }
        let entries = usable.compactMap { Vocabulary.Entry(heard: $0.heard, spelling: $0.spelling, saved: false) }
        let reasons = found.problems.map { SpellingFile.words($0) }.joined(separator: " ")
        let many = found.skipped == 1 ? "One spelling" : "\(found.skipped) spellings"
        let tail = " The others are available until you quit and are not saved. Your old file was left as it is."
        return (entries, "\(many) in your old spellings file could not be used. \(reasons)" + tail)
    }

    private func writable() throws -> SpellingStoring {
        guard let store else { throw SpellingRefusal.unavailable }
        switch mode {
        case .ready: return store
        case .loading: throw SpellingRefusal.loading
        case .readOnly: throw SpellingRefusal.readOnly
        case .unavailable: throw SpellingRefusal.unavailable
        }
    }

    private func refusal(_ failure: Error) -> SpellingRefusal {
        (failure as? SpellingStoreFailure) == .busy ? .busy : .notSaved
    }

    /// Sends the difference between what this session last saw and what the person now has (the temporary
    /// entries are not stored) in one transaction. Returns the stored entries afterwards, which can include
    /// other copies' changes.
    @discardableResult
    func save(_ vocabulary: Vocabulary, now: Date = Date()) throws -> [Vocabulary.Entry] {
        let target = try writable()
        let saved = vocabulary.entries.filter(\.saved)
        state.lock()
        let seen = baseline
        state.unlock()
        let wanted = Dictionary(saved.map { ($0.id, $0.spelling) }, uniquingKeysWith: { _, last in last })
        let puts = saved.filter { seen[$0.id] != $0.spelling }
        let removes = seen.keys.filter { wanted[$0] == nil }
        var result: [MemorySnapshot.Spelling] = []
        do {
            try target.update { items in
                items = SpellingBook.applying(puts: puts, removes: Array(removes), to: items, now: now)
                result = items
            }
        } catch { throw refusal(error) }
        state.lock(); baseline = SpellingBook.map(result); state.unlock()
        return SpellingBook.entries(result)
    }

    /// The stored spellings as entries, or nil when they cannot be read. Brings this session's view up to date,
    /// so a change made by another copy of Proxa shows after the app becomes active.
    func reload() -> [Vocabulary.Entry]? {
        guard mode == .ready, let store, case .success(let items) = store.load() else { return nil }
        state.lock(); baseline = SpellingBook.map(items); state.unlock()
        return SpellingBook.entries(items)
    }

    /// The stored spellings as entries, or nil when they cannot be read.
    func savedEntries() -> [Vocabulary.Entry]? { reload() }

    /// The stored spellings with their times, for tests and the export.
    func savedItems() -> [MemorySnapshot.Spelling]? {
        guard mode == .ready, let store, case .success(let items) = store.load() else { return nil }
        return items
    }

    // MARK: Export and import

    /// What "Export my spellings" writes. Plain text, so it says nothing about being private. Nil when there
    /// is nothing readable to export.
    func exportData() -> Data? {
        guard let items = savedItems() else { return nil }
        return SpellingFile.encode(items)
    }

    enum ImportResult: Equatable {
        case imported(SpellingBook.Merge)
        case refused(String)
    }

    /// Adds the spellings in a file the person chose. A clash takes the imported spelling. All or nothing.
    func importData(_ data: Data, now: Date = Date()) -> ImportResult {
        let target: SpellingStoring
        do { target = try writable() } catch { return .refused((error as? SpellingRefusal)?.words ?? "Nothing was imported.") }
        switch SpellingFile.parse(data) {
        case .empty: return .refused("The file has no spellings in it.")
        case .malformed(let problem): return .refused(SpellingFile.words(problem) + " Nothing was imported.")
        case .entries(let pairs):
            var report = SpellingBook.Merge()
            var result: [MemorySnapshot.Spelling] = []
            do {
                try target.update { items in
                    let merged = SpellingBook.merging(pairs, into: items, overwrite: true, now: now)
                    items = merged.items
                    report = merged.report
                    result = items
                }
            } catch { return .refused(refusal(error) == .busy ? SpellingRefusal.busy.words : "Couldn’t update the encrypted store. Nothing was imported.") }
            state.lock(); baseline = SpellingBook.map(result); state.unlock()
            return .imported(report)
        }
    }

    static func importWords(_ report: SpellingBook.Merge) -> String {
        var text = "Imported \(report.added) new"
        if report.replaced > 0 { text += ", changed \(report.replaced)" }
        text += report.skipped > 0 ? ". \(report.skipped) did not fit." : "."
        return text
    }

    // MARK: Use and forgetting

    /// Records that these spellings corrected a phrase, at most once a day each. Best effort and silent, and
    /// done off the calling thread so a Keychain prompt never holds up the person.
    func noteUsed(_ entries: [Vocabulary.Entry], now: Date = Date()) {
        guard mode == .ready, store != nil, !entries.isEmpty else { return }
        var keys = Set(entries.filter(\.saved).map(\.id))
        state.lock()
        keys = keys.filter { key in noted[key].map { now.timeIntervalSince($0) >= 86_400 } ?? true }
        for key in keys { noted[key] = now }
        state.unlock()
        guard !keys.isEmpty, let store else { return }
        usage.async {
            try? store.update { items in
                if let marked = SpellingBook.marking(items, used: keys, now: now) { items = marked }
            }
        }
    }

    /// Waits for queued use records. For tests.
    func settleUsage() { usage.sync {} }

    /// "Forget everything" with the spellings box ticked: no saved spelling in the store and no plain file.
    /// True only when both are gone. The store is cleared by deleting the memory file, so this also covers
    /// a store that could not be read.
    func forgetSaved() -> Bool {
        var cleared = true
        if let store, mode == .ready {
            // Nothing stored means nothing to write, so forgetting never recreates an empty memory file.
            var stored = true
            if case .success(let items) = store.load() { stored = !items.isEmpty }
            if stored {
                do { try store.update { $0 = [] } } catch { cleared = false }
            }
        }
        do { try legacy.removeSecurely() } catch { cleared = false }
        try? legacy.clearPending()
        if cleared {
            state.lock(); baseline = [:]; currentNotice = nil; state.unlock()
        }
        return cleared
    }
}
