import Foundation

/// The one-time move of saved spellings from the plain `vocabulary.json` into the encrypted store.
///
/// `decide` is pure: marker and file in, plan out. `run` follows the plan with the file and store work
/// injected, in a fixed order: write all entries in one transaction, read them back and check them, only then
/// write a "removal pending" note holding the old file's hash, overwrite and remove the plain file, then leave
/// the marker and clear the note. Any failure before the overwrite leaves the plain file exactly as it was.
/// Every step can be run again: a crash between two steps is safe, and a pending note makes the next run
/// finish the removal whether the file is whole, partly overwritten, zeroed or already gone.
enum SpellingMigration {
    /// What the injected reader found.
    enum Legacy: Equatable {
        case missing
        case unreadable
        case bytes(Data)
    }

    enum Failure: Equatable {
        case fileUnreadable
        case malformed(SpellingFile.Problem)
        case storeUnavailable
        case storeCannotWrite
        case verifyFailed
        case removeFailed
        /// The store plus the old file would pass the limit. Nothing is moved. `stored` is what the store holds.
        case overLimit(stored: Int)
    }

    enum Plan: Equatable {
        /// The marker is there. `leftover` is true when a plain file has appeared again beside it.
        case done(leftover: Bool)
        /// A wipe was started and not finished. `stray` is a valid, different file that is not the one noted.
        case finishRemoval(stray: Bool)
        case nothingToMove
        case discardEmpty
        case move([SpellingFile.Pair])
        case fail(Failure)
    }

    enum Outcome: Equatable {
        case alreadyDone
        case leftoverFile
        case finishedRemoval
        /// Moved what did not clash. This many heard forms hold a different spelling in the store, which was
        /// kept. The old file is left in place.
        case conflicts(Int)
        case nothingToMove
        case discardedEmpty
        case moved(Int)
        case failed(Failure)
    }

    static func decide(markerPresent: Bool, legacy: Legacy) -> Plan {
        decide(markerPresent: markerPresent, pending: nil, legacy: legacy)
    }

    /// `pending` is the hash noted before a wipe began, or nil when none is pending.
    static func decide(markerPresent: Bool, pending: String?, legacy: Legacy) -> Plan {
        if let pending {
            switch legacy {
            case .missing: return .finishRemoval(stray: false)
            case .unreadable: return .fail(.removeFailed)
            case .bytes(let data):
                if Sha256.hex(data) == pending { return .finishRemoval(stray: false) }
                if case .entries = SpellingFile.parse(data) { return .finishRemoval(stray: true) }
                return .finishRemoval(stray: false)
            }
        }
        if markerPresent { return .done(leftover: legacy != .missing) }
        switch legacy {
        case .missing: return .nothingToMove
        case .unreadable: return .fail(.fileUnreadable)
        case .bytes(let data):
            switch SpellingFile.parse(data) {
            case .empty: return .discardEmpty
            case .entries(let pairs): return .move(pairs)
            case .malformed(let problem): return .fail(.malformed(problem))
            }
        }
    }

    /// The file and marker work, injected.
    struct Steps {
        var markerPresent: () -> Bool
        var readLegacy: () -> Legacy
        var removeLegacy: () throws -> Void
        var writeMarker: () throws -> Void
        var pendingHash: () -> String? = { nil }
        var writePending: (String) throws -> Void = { _ in }
        var clearPending: () throws -> Void = {}

        static func files(_ file: LegacySpellingFile) -> Steps {
            Steps(markerPresent: { file.markerPresent() }, readLegacy: { file.read() },
                  removeLegacy: { try file.removeSecurely() }, writeMarker: { try file.writeMarker() },
                  pendingHash: { file.pendingHash() }, writePending: { try file.writePending($0) },
                  clearPending: { try file.clearPending() })
        }
    }

    static func run(_ steps: Steps, store: SpellingStoring, now: Date) -> Outcome {
        let legacy = steps.readLegacy()
        let plan = decide(markerPresent: steps.markerPresent(), pending: steps.pendingHash(), legacy: legacy)
        switch plan {
        case .done(let leftover): return leftover ? .leftoverFile : .alreadyDone
        case .nothingToMove: return .nothingToMove
        case .finishRemoval(let stray):
            if !stray { do { try steps.removeLegacy() } catch { return .failed(.removeFailed) } }
            try? steps.writeMarker()
            try? steps.clearPending()
            return stray ? .leftoverFile : .finishedRemoval
        case .discardEmpty:
            do { try steps.removeLegacy() } catch { return .failed(.removeFailed) }
            try? steps.writeMarker()
            return .discardedEmpty
        case .fail(let failure): return .failed(failure)
        case .move(let pairs):
            var bytes = Data()
            if case .bytes(let found) = legacy { bytes = found }
            return move(pairs, bytes: bytes, steps: steps, store: store, now: now)
        }
    }

    private static func move(_ pairs: [SpellingFile.Pair], bytes: Data, steps: Steps, store: SpellingStoring, now: Date) -> Outcome {
        guard case .success(let before) = store.load() else { return .failed(.storeUnavailable) }
        let planned = SpellingBook.merging(pairs, into: before, overwrite: false, now: now)
        guard planned.report.skipped == 0 else { return .failed(.overLimit(stored: before.count)) }
        let held = SpellingBook.map(before)
        let clashes = pairs.filter { pair in
            guard let key = SpellingFile.key(pair.heard), let stored = held[key] else { return false }
            return stored != pair.spelling
        }.count
        do {
            try store.update { items in items = SpellingBook.merging(pairs, into: items, overwrite: false, now: now).items }
        } catch { return .failed(.storeCannotWrite) }
        guard verified(pairs, before: before, store: store) else { return .failed(.verifyFailed) }
        // A different value for the same heard form is the person's to settle. The store's copy stays and the
        // old file stays where it is, so nothing they typed is thrown away.
        if clashes > 0 { return .conflicts(clashes) }
        // The store has been written and flushed. Note what is about to be wiped, so a crash part way through
        // the wipe is finished on the next run.
        do { try steps.writePending(Sha256.hex(bytes)) } catch { return .failed(.removeFailed) }
        do { try steps.removeLegacy() } catch {
            // The spellings are safe in the store. Mark it moved so a later launch does not bring back
            // anything the person deletes in the meantime. The pending note stays, so the wipe is retried.
            try? steps.writeMarker()
            return .failed(.removeFailed)
        }
        try? steps.writeMarker()
        try? steps.clearPending()
        return .moved(pairs.count)
    }

    /// Reads the store back. Every moved entry must be there, the ones that were new must match exactly, and
    /// the count must be what it was before plus the new ones.
    private static func verified(_ pairs: [SpellingFile.Pair], before: [MemorySnapshot.Spelling], store: SpellingStoring) -> Bool {
        guard case .success(let after) = store.load() else { return false }
        var found: [String: MemorySnapshot.Spelling] = [:]
        for item in after { if let key = SpellingFile.key(item.heard) { found[key] = item } }
        let old = Set(before.compactMap { SpellingFile.key($0.heard) })
        var added = 0
        for pair in pairs {
            guard let key = SpellingFile.key(pair.heard), let item = found[key] else { return false }
            if old.contains(key) { continue }
            added += 1
            guard item.heard == pair.heard, item.spelling == pair.spelling else { return false }
        }
        return after.count == before.count + added
    }

    /// What the person is told, in plain words, when the move did not finish. Nil when there is nothing to say.
    static func words(_ outcome: Outcome) -> String? {
        switch outcome {
        case .alreadyDone, .nothingToMove, .discardedEmpty, .moved, .finishedRemoval: return nil
        case .conflicts(let count):
            let forms = count == 1 ? "One heard form" : "\(count) heard forms"
            return "\(forms) in your old spellings file already had a different spelling in Proxa's encrypted store. The store's spellings were kept, the rest of the file was added, and the old file was left in place so you can compare. Use Import in the Dictionary to take the old file's spellings, or delete the old file yourself."
        case .leftoverFile:
            return "A plain spellings file has appeared again in Proxa's folder, probably from an older copy of Proxa. It was left alone. Use Import in the Dictionary to bring it in, then delete it."
        case .failed(let failure): return words(failure)
        }
    }

    static func words(_ failure: Failure) -> String {
        switch failure {
        case .fileUnreadable:
            return "Your old spellings file could not be read, so it was left as it is. New spellings are saved in Proxa's encrypted store."
        case .malformed(let problem):
            return "Your old spellings file was left as it is. " + SpellingFile.words(problem) + " New spellings are saved in Proxa's encrypted store."
        case .storeUnavailable:
            return "Proxa's encrypted store is not available, perhaps because the Keychain is locked or access was denied. Your spellings were not moved. The old file is left as it is and used read only until this works."
        case .storeCannotWrite:
            return "Your spellings could not be saved into Proxa's encrypted store, so they were not moved. The old file is left as it is and used read only until this works."
        case .verifyFailed:
            return "Your spellings did not read back correctly from Proxa's encrypted store, so the old file was left as it is and is used read only until this works."
        case .overLimit(let stored):
            return "Your old spellings file would take the encrypted store past \(MemorySnapshot.maxVocabulary) spellings, so nothing was moved and the old file was left as it is. The \(stored) spellings already in the store are showing and can be changed. Remove some, then restart Proxa."
        case .removeFailed:
            return "Your spellings are now in Proxa's encrypted store, but the old plain file could not be removed. Delete vocabulary.json from the co.nunik.proxa.local folder in Application Support yourself."
        }
    }
}
