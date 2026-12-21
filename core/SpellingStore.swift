import Foundation

/// Why the saved spellings cannot be read or changed right now.
enum SpellingStoreFailure: Error, Equatable {
    case unavailable, unreadable, newer, invalid, io
    /// Another copy of Proxa held the store's lock for too long.
    case busy
}

/// Where the person's saved spellings live. The real one is the encrypted memory store. Tests use
/// `InMemorySpellingStore` or a temporary folder, never the real Keychain or the real data folder.
protocol SpellingStoring {
    /// Every saved spelling, or why they cannot be read. A failure is never an empty list.
    func load() -> Result<[MemorySnapshot.Spelling], SpellingStoreFailure>
    /// Read, change and write in one transaction. All or nothing: a thrown error leaves the stored spellings as they were.
    func update(_ change: (inout [MemorySnapshot.Spelling]) -> Void) throws
}

/// A store that keeps its spellings in memory. For tests and previews only.
final class InMemorySpellingStore: SpellingStoring {
    var items: [MemorySnapshot.Spelling]
    var loadFailure: SpellingStoreFailure?
    var updateFailure: SpellingStoreFailure?

    init(_ items: [MemorySnapshot.Spelling] = []) { self.items = items }

    func load() -> Result<[MemorySnapshot.Spelling], SpellingStoreFailure> {
        if let loadFailure { return .failure(loadFailure) }
        return .success(items)
    }

    func update(_ change: (inout [MemorySnapshot.Spelling]) -> Void) throws {
        if let updateFailure { throw updateFailure }
        var copy = items
        change(&copy)
        var snapshot = MemorySnapshot()
        snapshot.vocabulary = copy
        guard snapshot.isValid else { throw SpellingStoreFailure.invalid }
        items = copy
    }
}

/// The plain JSON that carries spellings between files: the old `vocabulary.json` and the file the person
/// exports or imports. Parsing is strict about each entry and says why when it refuses.
enum SpellingFile {
    static let byteLimit = 256 * 1024

    struct Pair: Equatable {
        var heard: String
        var spelling: String
    }

    enum Problem: Equatable {
        case tooLarge, notJSON, wrongVersion
        /// How many entries cannot be used, for example text over 80 characters or with a line break.
        case badEntries(Int)
        case conflictingDuplicates
        case tooMany
    }

    enum Parsed: Equatable {
        case empty
        case entries([Pair])
        case malformed(Problem)
    }

    private struct Record: Codable { var heard: String; var spelling: String }
    private struct Contents: Codable { var version: Int; var entries: [Record] }

    static func key(_ heard: String) -> String? {
        Vocabulary.Entry(heard: heard, spelling: "x", saved: true)?.id
    }

    /// An empty file, one holding only spaces or line breaks, and one overwritten with zero bytes (what is
    /// left if a crash came between the overwrite and the remove) all mean there is nothing to move.
    static func parse(_ data: Data) -> Parsed {
        guard data.count <= byteLimit else { return .malformed(.tooLarge) }
        let blank: Set<UInt8> = [0, 9, 10, 13, 32]
        if data.allSatisfy({ blank.contains($0) }) { return .empty }
        guard let contents = try? JSONDecoder().decode(Contents.self, from: data) else { return .malformed(.notJSON) }
        guard contents.version == 1 else { return .malformed(.wrongVersion) }
        var seen: [String: String] = [:]
        var pairs: [Pair] = []
        var bad = 0
        for record in contents.entries {
            guard let entry = Vocabulary.Entry(heard: record.heard, spelling: record.spelling, saved: true) else {
                bad += 1
                continue
            }
            if let earlier = seen[entry.id] {
                if earlier != entry.spelling { return .malformed(.conflictingDuplicates) }
                continue
            }
            seen[entry.id] = entry.spelling
            pairs.append(Pair(heard: entry.heard, spelling: entry.spelling))
        }
        if bad > 0 { return .malformed(.badEntries(bad)) }
        if pairs.isEmpty { return .empty }
        if pairs.count > MemorySnapshot.maxVocabulary { return .malformed(.tooMany) }
        return .entries(pairs)
    }

    /// What can still be used from a file `parse` refuses for bad or clashing entries. Nil when the file is not
    /// a version 1 spellings file at all. A clash keeps the first spelling and skips the later one.
    struct Lenient: Equatable {
        var pairs: [Pair]
        var skipped: Int
        var problems: [Problem]
    }

    static func lenient(_ data: Data) -> Lenient? {
        guard data.count <= byteLimit, let contents = try? JSONDecoder().decode(Contents.self, from: data),
              contents.version == 1 else { return nil }
        var seen: [String: String] = [:]
        var found = Lenient(pairs: [], skipped: 0, problems: [])
        var bad = 0
        var clashes = false
        var over = false
        for record in contents.entries {
            guard let entry = Vocabulary.Entry(heard: record.heard, spelling: record.spelling, saved: true) else {
                bad += 1
                found.skipped += 1
                continue
            }
            if let earlier = seen[entry.id] {
                if earlier != entry.spelling { clashes = true; found.skipped += 1 }
                continue
            }
            guard found.pairs.count < MemorySnapshot.maxVocabulary else { over = true; found.skipped += 1; continue }
            seen[entry.id] = entry.spelling
            found.pairs.append(Pair(heard: entry.heard, spelling: entry.spelling))
        }
        if bad > 0 { found.problems.append(.badEntries(bad)) }
        if clashes { found.problems.append(.conflictingDuplicates) }
        if over { found.problems.append(.tooMany) }
        return found
    }

    /// The same layout the old file used, so an export can be read by `parse` and by the older app.
    static func encode(_ items: [MemorySnapshot.Spelling]) -> Data {
        let records = items.map { Record(heard: $0.heard, spelling: $0.spelling) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return (try? encoder.encode(Contents(version: 1, entries: records))) ?? Data()
    }

    /// One plain sentence for each reason a file is refused.
    static func words(_ problem: Problem) -> String {
        switch problem {
        case .tooLarge: return "The file is too large to be a spellings file."
        case .notJSON: return "The file is not a spellings file."
        case .wrongVersion: return "The file is from a version of Proxa this one does not know."
        case .badEntries(let count):
            let some = count == 1 ? "One spelling" : "\(count) spellings"
            return "\(some) cannot be used, for example text over 80 characters or with a line break."
        case .conflictingDuplicates: return "The same heard words appear twice with different spellings."
        case .tooMany: return "The file has more than \(MemorySnapshot.maxVocabulary) spellings."
        }
    }
}

/// Pure list arithmetic for the saved spellings. No clock, no files.
enum SpellingBook {
    static func whole(_ date: Date) -> Date { Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)) }

    /// The saved entries as the matcher uses them. Anything that is not a valid entry is skipped.
    static func entries(_ items: [MemorySnapshot.Spelling]) -> [Vocabulary.Entry] {
        items.compactMap { Vocabulary.Entry(heard: $0.heard, spelling: $0.spelling, saved: true) }
    }

    /// The stored list after the person's saved entries replace it. A spelling that was already stored keeps
    /// its times. A new one gets its created time.
    static func replacing(_ existing: [MemorySnapshot.Spelling], with saved: [Vocabulary.Entry], now: Date) -> [MemorySnapshot.Spelling] {
        var byKey: [String: MemorySnapshot.Spelling] = [:]
        for item in existing { if let key = SpellingFile.key(item.heard) { byKey[key] = item } }
        return saved.filter(\.saved).map { entry in
            var item = MemorySnapshot.Spelling(heard: entry.heard, spelling: entry.spelling)
            if let old = byKey[entry.id] {
                item.created = old.created
                item.lastUsed = old.lastUsed
            } else {
                item.created = whole(now)
            }
            return item
        }
    }

    /// One person's change to the list, applied inside the store's own transaction against whatever the list
    /// holds then. Never a whole-list replacement, so another copy's changes are not undone.
    static func applying(puts: [Vocabulary.Entry], removes: [String], to existing: [MemorySnapshot.Spelling], now: Date)
        -> [MemorySnapshot.Spelling] {
        var items = existing.filter { item in
            guard let key = SpellingFile.key(item.heard) else { return true }
            return !removes.contains(key)
        }
        for entry in puts {
            if let at = items.firstIndex(where: { SpellingFile.key($0.heard) == entry.id }) {
                items[at].heard = entry.heard
                items[at].spelling = entry.spelling
            } else {
                items.append(MemorySnapshot.Spelling(heard: entry.heard, spelling: entry.spelling, created: whole(now), lastUsed: nil))
            }
        }
        return items
    }

    /// Key to spelling, for comparing what this session last saw with what it now holds.
    static func map(_ items: [MemorySnapshot.Spelling]) -> [String: String] {
        var found: [String: String] = [:]
        for item in items { if let key = SpellingFile.key(item.heard) { found[key] = item.spelling } }
        return found
    }

    struct Merge: Equatable {
        var added = 0, replaced = 0, skipped = 0
    }

    /// Folds pairs in. With `overwrite` a clash takes the incoming spelling, otherwise the stored one stays.
    /// Anything that would pass the limit is skipped and counted.
    static func merging(_ pairs: [SpellingFile.Pair], into existing: [MemorySnapshot.Spelling], overwrite: Bool, now: Date)
        -> (items: [MemorySnapshot.Spelling], report: Merge) {
        var items = existing
        var report = Merge()
        for pair in pairs {
            guard let key = SpellingFile.key(pair.heard) else { report.skipped += 1; continue }
            if let at = items.firstIndex(where: { SpellingFile.key($0.heard) == key }) {
                if overwrite, items[at].spelling != pair.spelling {
                    items[at].spelling = pair.spelling
                    report.replaced += 1
                }
                continue
            }
            guard items.count < MemorySnapshot.maxVocabulary else { report.skipped += 1; continue }
            items.append(MemorySnapshot.Spelling(heard: pair.heard, spelling: pair.spelling, created: whole(now), lastUsed: nil))
            report.added += 1
        }
        return (items, report)
    }

    /// Marks spellings as used, at most once a day each, so a busy dictation day writes the store once a day
    /// and not once a phrase. Returns nil when nothing needs writing.
    static func marking(_ items: [MemorySnapshot.Spelling], used keys: Set<String>, now: Date) -> [MemorySnapshot.Spelling]? {
        var copy = items
        var changed = false
        for at in copy.indices {
            guard let key = SpellingFile.key(copy[at].heard), keys.contains(key) else { continue }
            if let last = copy[at].lastUsed, now.timeIntervalSince(last) < 86_400 { continue }
            copy[at].lastUsed = whole(now)
            changed = true
        }
        return changed ? copy : nil
    }
}
