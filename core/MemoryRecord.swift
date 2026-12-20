import Foundation

/// The only things Proxa remembers between runs, all of them put there by the person.
/// There is deliberately no field for drafts, dictation, transcripts, screen text or audio.
struct MemorySnapshot: Codable, Equatable {
    struct Spelling: Codable, Equatable {
        var heard: String
        var spelling: String
    }
    struct Snippet: Codable, Equatable {
        var name: String
        var text: String
    }
    /// A spelling that applies in one app only, named by bundle identifier.
    struct Correction: Codable, Equatable {
        var app: String
        var heard: String
        var spelling: String
    }

    var preferences: [String: String] = [:]
    var vocabulary: [Spelling] = []
    var snippets: [Snippet] = []
    var routines: [StoredRoutine] = []
    var corrections: [Correction] = []

    static let empty = MemorySnapshot()
    var isEmpty: Bool { self == Self.empty }

    // MARK: Limits

    static let maxPreferences = 100
    static let maxVocabulary = 100
    static let maxSnippets = 100
    static let maxRoutines = RoutineBook.maxRoutines
    static let maxCorrections = 200
    static let maxKey = 60
    static let maxPreferenceValue = 200
    static let maxSnippetName = 60
    static let maxSnippetText = 2000
    static let maxBundle = 255
    /// The whole encoded record, before encryption.
    static let maxBytes = 1024 * 1024

    // MARK: Validation

    private static func normalised(_ text: String) -> String { PackText.normalised(text) }

    static func validPreferenceKey(_ key: String) -> Bool {
        (1...maxKey).contains(key.utf8.count) &&
            key.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) || $0 == 46 || $0 == 45 || $0 == 95 }
    }

    static func validPreferenceValue(_ value: String) -> Bool {
        value.utf8.count <= maxPreferenceValue && PackText.plain(value, limit: maxPreferenceValue)
    }

    static func validSnippetName(_ name: String) -> Bool {
        (1...maxSnippetName).contains(name.utf8.count) && PackText.plain(name, limit: maxSnippetName) &&
            name == name.trimmingCharacters(in: .whitespaces) && !normalised(name).isEmpty
    }

    /// Text the person saved on purpose. Line breaks and tabs are allowed, hidden and bidirectional
    /// controls are not.
    static func validSnippetText(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= maxSnippetText else { return false }
        return text.unicodeScalars.allSatisfy { scalar in
            if scalar == "\n" || scalar == "\t" { return true }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: return false
            default: return true
            }
        }
    }

    static func validBundle(_ app: String) -> Bool {
        (1...maxBundle).contains(app.utf8.count) && PackText.plain(app, limit: maxBundle) && !app.contains(" ")
    }

    private static func vocabularyKey(_ heard: String) -> String? {
        Vocabulary.Entry(heard: heard, spelling: "x", saved: true).map { $0.id }
    }

    /// Every record valid, within its limit, and no duplicate keys.
    var isValid: Bool {
        guard preferences.count <= Self.maxPreferences,
              preferences.allSatisfy({ Self.validPreferenceKey($0.key) && Self.validPreferenceValue($0.value) }),
              vocabulary.count <= Self.maxVocabulary, snippets.count <= Self.maxSnippets,
              routines.count <= Self.maxRoutines, corrections.count <= Self.maxCorrections else { return false }
        var seen = Set<String>()
        for item in vocabulary {
            guard let entry = Vocabulary.Entry(heard: item.heard, spelling: item.spelling, saved: true),
                  entry.heard == item.heard, entry.spelling == item.spelling, seen.insert(entry.id).inserted else { return false }
        }
        seen = []
        for item in snippets {
            guard Self.validSnippetName(item.name), Self.validSnippetText(item.text),
                  seen.insert(Self.normalised(item.name)).inserted else { return false }
        }
        seen = []
        for item in routines {
            guard item.isValid, seen.insert(Self.normalised(item.routine.name)).inserted else { return false }
        }
        seen = []
        for item in corrections {
            guard Self.validBundle(item.app),
                  let entry = Vocabulary.Entry(heard: item.heard, spelling: item.spelling, saved: true),
                  entry.heard == item.heard, entry.spelling == item.spelling,
                  seen.insert(item.app + "\u{1}" + entry.id).inserted else { return false }
        }
        return true
    }

    // MARK: Edits (each returns false and changes nothing when the record would be invalid)

    @discardableResult mutating func setPreference(_ key: String, _ value: String) -> Bool {
        guard Self.validPreferenceKey(key), Self.validPreferenceValue(value),
              preferences[key] != nil || preferences.count < Self.maxPreferences else { return false }
        preferences[key] = value
        return true
    }

    @discardableResult mutating func saveSpelling(heard: String, spelling: String) -> Bool {
        guard let entry = Vocabulary.Entry(heard: heard, spelling: spelling, saved: true) else { return false }
        let item = Spelling(heard: entry.heard, spelling: entry.spelling)
        if let at = vocabulary.firstIndex(where: { Vocabulary.Entry(heard: $0.heard, spelling: "x", saved: true)?.id == entry.id }) {
            vocabulary[at] = item
            return true
        }
        guard vocabulary.count < Self.maxVocabulary else { return false }
        vocabulary.append(item)
        return true
    }

    @discardableResult mutating func saveSnippet(name: String, text: String) -> Bool {
        guard Self.validSnippetName(name), Self.validSnippetText(text) else { return false }
        let key = Self.normalised(name)
        if let at = snippets.firstIndex(where: { Self.normalised($0.name) == key }) {
            snippets[at] = Snippet(name: name, text: text)
            return true
        }
        guard snippets.count < Self.maxSnippets else { return false }
        snippets.append(Snippet(name: name, text: text))
        return true
    }

    @discardableResult mutating func saveCorrection(app: String, heard: String, spelling: String) -> Bool {
        guard Self.validBundle(app), let entry = Vocabulary.Entry(heard: heard, spelling: spelling, saved: true) else { return false }
        let item = Correction(app: app, heard: entry.heard, spelling: entry.spelling)
        if let at = corrections.firstIndex(where: {
            $0.app == app && Vocabulary.Entry(heard: $0.heard, spelling: "x", saved: true)?.id == entry.id
        }) {
            corrections[at] = item
            return true
        }
        guard corrections.count < Self.maxCorrections else { return false }
        corrections.append(item)
        return true
    }

    /// A new routine is stored unreviewed. Replacing a routine of the same name resets the review flag too,
    /// so changed steps are always seen once before they run.
    @discardableResult mutating func saveRoutine(_ routine: Routine) -> Bool {
        guard routine.isValid else { return false }
        let key = Self.normalised(routine.name)
        if let at = routines.firstIndex(where: { Self.normalised($0.routine.name) == key }) {
            routines[at] = StoredRoutine(routine: routine)
            return true
        }
        guard routines.count < Self.maxRoutines else { return false }
        routines.append(StoredRoutine(routine: routine))
        return true
    }

    @discardableResult mutating func removeRoutine(named name: String) -> Bool {
        let key = Self.normalised(name)
        guard let at = routines.firstIndex(where: { Self.normalised($0.routine.name) == key }) else { return false }
        routines.remove(at: at)
        return true
    }

    /// Counts a completed, reviewed replay.
    @discardableResult mutating func markReplayed(_ name: String) -> Bool {
        let key = Self.normalised(name)
        guard let at = routines.firstIndex(where: { Self.normalised($0.routine.name) == key }) else { return false }
        routines[at].markReplayed()
        return true
    }

    /// The routines as the book the executor already understands.
    var routineBook: RoutineBook { RoutineBook(routines: routines.map(\.routine)) }

    // MARK: Merge

    struct MergeReport: Equatable {
        var added = 0, replaced = 0, dropped = 0
    }

    /// Folds another snapshot in. The incoming value wins for a clashing key, anything over a limit is
    /// dropped and counted, and a replaced routine returns to needing review. Nothing is ever removed.
    @discardableResult mutating func merge(_ other: MemorySnapshot) -> MergeReport {
        var report = MergeReport()
        func note(_ existed: Bool, _ ok: Bool) {
            if !ok { report.dropped += 1 } else if existed { report.replaced += 1 } else { report.added += 1 }
        }
        for (key, value) in other.preferences.sorted(by: { $0.key < $1.key }) {
            note(preferences[key] != nil, setPreference(key, value))
        }
        for item in other.vocabulary {
            let existed = vocabulary.contains { Vocabulary.Entry(heard: $0.heard, spelling: "x", saved: true)?.id == Vocabulary.Entry(heard: item.heard, spelling: "x", saved: true)?.id }
            note(existed, saveSpelling(heard: item.heard, spelling: item.spelling))
        }
        for item in other.snippets {
            let existed = snippets.contains { Self.normalised($0.name) == Self.normalised(item.name) }
            note(existed, saveSnippet(name: item.name, text: item.text))
        }
        for item in other.routines {
            let existed = routines.contains { Self.normalised($0.routine.name) == Self.normalised(item.routine.name) }
            note(existed, saveRoutine(item.routine))
        }
        for item in other.corrections {
            let existed = corrections.contains {
                $0.app == item.app && Vocabulary.Entry(heard: $0.heard, spelling: "x", saved: true)?.id == Vocabulary.Entry(heard: item.heard, spelling: "x", saved: true)?.id
            }
            note(existed, saveCorrection(app: item.app, heard: item.heard, spelling: item.spelling))
        }
        return report
    }

    /// "Forget everything": an empty snapshot. The store also deletes the file and the key.
    mutating func forgetEverything() { self = .empty }
}

/// The versioned wire format. The version is outside the payload so a newer file is recognised and
/// left alone instead of being misread or overwritten.
enum MemoryCodec {
    static let version = 1

    private struct Envelope: Codable {
        var version: Int
        var memory: MemorySnapshot
    }

    private struct VersionOnly: Codable { var version: Int }

    enum Decoded: Equatable {
        case memory(MemorySnapshot)
        case newerVersion(Int)
        case invalid
    }

    private static func encoder(pretty: Bool) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// Nil when the snapshot is invalid or over the size limit.
    static func encode(_ snapshot: MemorySnapshot) -> Data? {
        guard snapshot.isValid,
              let data = try? encoder(pretty: false).encode(Envelope(version: version, memory: snapshot)),
              data.count <= MemorySnapshot.maxBytes else { return nil }
        return data
    }

    static func decode(_ data: Data) -> Decoded {
        guard !data.isEmpty, data.count <= MemorySnapshot.maxBytes + 4096 else { return .invalid }
        guard let head = try? JSONDecoder().decode(VersionOnly.self, from: data) else { return .invalid }
        if head.version > version { return .newerVersion(head.version) }
        guard head.version == version else { return .invalid }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(Envelope.self, from: data), envelope.memory.isValid,
              encode(envelope.memory) != nil else { return .invalid }
        return .memory(envelope.memory)
    }

    /// Readable JSON for "export what you remember". Same content as the store, never the key.
    static func exportJSON(_ snapshot: MemorySnapshot) -> Data? {
        guard snapshot.isValid else { return nil }
        return try? encoder(pretty: true).encode(Envelope(version: version, memory: snapshot))
    }
}
