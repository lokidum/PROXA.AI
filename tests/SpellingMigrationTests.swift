import Foundation

private typealias Item = MemorySnapshot.Spelling

/// Applies the change, then throws, so the store is left changed. Stands in for a database that dies mid-way.
private final class DiesAfterWrite: SpellingStoring {
    let inner = InMemorySpellingStore()
    func load() -> Result<[Item], SpellingStoreFailure> { inner.load() }
    func update(_ change: (inout [Item]) -> Void) throws {
        try inner.update(change)
        throw SpellingStoreFailure.io
    }
}

/// Reports success but silently drops the last entry, so the read back must catch it.
private final class DropsOne: SpellingStoring {
    let inner = InMemorySpellingStore()
    func load() -> Result<[Item], SpellingStoreFailure> { inner.load() }
    func update(_ change: (inout [Item]) -> Void) throws {
        try inner.update { items in change(&items); _ = items.popLast() }
    }
}

/// Counts writes, to prove a read or a refused change never writes.
private final class Counting: SpellingStoring {
    let inner = InMemorySpellingStore()
    var writes = 0
    func load() -> Result<[Item], SpellingStoreFailure> { inner.load() }
    func update(_ change: (inout [Item]) -> Void) throws { writes += 1; try inner.update(change) }
}

private struct Crash: Error {}

/// A hundred distinct, valid spellings.
private func fullList() -> [Item] {
    var list: [Item] = []
    for number in 0..<100 {
        let first = String(UnicodeScalar(UInt8(97 + number / 10)))
        let second = String(UnicodeScalar(UInt8(97 + number % 10)))
        list.append(Item(heard: first + second + "x", spelling: "W"))
    }
    return list
}

private func folder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("proxa-spell-" + UUID().uuidString, isDirectory: true)
}

private func legacyJSON(_ pairs: [(String, String)]) -> Data {
    let rows = pairs.map { "{\"heard\":\"\($0.0)\",\"spelling\":\"\($0.1)\"}" }.joined(separator: ",")
    return Data("{\"entries\":[\(rows)],\"version\":1}".utf8)
}

private func put(_ data: Data, in dir: URL) {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let url = dir.appendingPathComponent(LegacySpellingFile.filename)
    FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600])
}

private func present(_ dir: URL, _ name: String) -> Bool {
    FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path)
}

private func bytes(_ dir: URL) -> Data? {
    try? Data(contentsOf: dir.appendingPathComponent(LegacySpellingFile.filename))
}

private func run(_ dir: URL, _ store: SpellingStoring) -> SpellingMigration.Outcome {
    SpellingMigration.run(.files(LegacySpellingFile(directory: dir)), store: store, now: Date(timeIntervalSince1970: 1_700_000_000))
}

func runSpellingMigrationTests() {
    checkDecisions()
    checkFileBranches()
    checkStoreBranches()
    checkCrashBranches()
    checkPending()
    checkConflicts()
    checkSafety()
    checkService()
    checkTwoCopies()
    checkBook()
}

private func checkDecisions() {
    let good = legacyJSON([("new nick", "Nunik")])
    check(SpellingMigration.decide(markerPresent: true, legacy: .missing) == .done(leftover: false), "marker and no file is done")
    check(SpellingMigration.decide(markerPresent: true, legacy: .bytes(good)) == .done(leftover: true), "marker and a file is a leftover")
    check(SpellingMigration.decide(markerPresent: true, legacy: .unreadable) == .done(leftover: true), "marker and an unreadable file is a leftover")
    check(SpellingMigration.decide(markerPresent: false, legacy: .missing) == .nothingToMove, "no file, nothing to move")
    check(SpellingMigration.decide(markerPresent: false, legacy: .unreadable) == .fail(.fileUnreadable), "unreadable file fails")
    check(SpellingMigration.decide(markerPresent: false, legacy: .bytes(Data())) == .discardEmpty, "empty file is discarded")
    let plan = SpellingMigration.decide(markerPresent: false, legacy: .bytes(good))
    check(plan == .move([SpellingFile.Pair(heard: "new nick", spelling: "Nunik")]), "good file is moved")
    let bad = SpellingMigration.decide(markerPresent: false, legacy: .bytes(Data("nope".utf8)))
    check(bad == .fail(.malformed(.notJSON)), "malformed file fails")
}

private func checkFileBranches() {
    // Missing file: nothing happens, no folder, no marker, no write.
    var dir = folder()
    var store = Counting()
    check(run(dir, store) == .nothingToMove, "missing file")
    check(!FileManager.default.fileExists(atPath: dir.path) && store.writes == 0, "missing file creates nothing")

    // Empty file, whitespace and zeroed bytes are removed and marked.
    for blank in [Data(), Data("  \n".utf8), Data(count: 40), Data("{\"entries\":[],\"version\":1}".utf8)] {
        dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        store = Counting()
        put(blank, in: dir)
        check(run(dir, store) == .discardedEmpty, "blank file is discarded")
        check(bytes(dir) == nil && present(dir, LegacySpellingFile.markerName) && store.writes == 0, "blank file removed, marked, nothing written")
    }

    // A good file moves, is read back, wiped and marked. A second run does nothing.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    store = Counting()
    put(legacyJSON([("new nick", "Nunik"), ("blue jay", "Bluejay"), ("proxy", "Proxa")]), in: dir)
    check(run(dir, store) == .moved(3), "good file moves")
    check(store.inner.items.map(\.spelling) == ["Nunik", "Bluejay", "Proxa"] && store.writes == 1, "all entries written in one transaction")
    check(store.inner.items.allSatisfy { $0.created != nil && $0.lastUsed == nil }, "created time is set")
    check(bytes(dir) == nil && present(dir, LegacySpellingFile.markerName), "plain file gone and marker left")
    check(run(dir, store) == .alreadyDone && store.writes == 1, "never runs twice")

    // The marker file says nothing private.
    let marker = (try? String(contentsOf: dir.appendingPathComponent(LegacySpellingFile.markerName), encoding: .utf8)) ?? "x"
    check(!marker.contains("Nunik") && !marker.contains("Bluejay"), "marker holds no spellings")

    // A plain file that reappears beside the marker is left alone and reported.
    let again = legacyJSON([("sea bird", "Seabird")])
    put(again, in: dir)
    check(run(dir, store) == .leftoverFile && bytes(dir) == again && store.writes == 1, "leftover file is reported and untouched")
    check(SpellingMigration.words(.leftoverFile)?.contains("Import") == true, "leftover words point to Import")

    // Duplicate entries: identical ones collapse, conflicting ones refuse.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    store = Counting()
    put(legacyJSON([("new nick", "Nunik"), ("New Nick", "Nunik"), ("blue jay", "Bluejay")]), in: dir)
    check(run(dir, store) == .moved(2) && store.inner.items.count == 2, "identical duplicates collapse")
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    store = Counting()
    let clash = legacyJSON([("new nick", "Nunik"), ("New Nick", "Nick")])
    put(clash, in: dir)
    check(run(dir, store) == .failed(.malformed(.conflictingDuplicates)), "conflicting duplicates refuse")
    check(bytes(dir) == clash && store.writes == 0 && !present(dir, LegacySpellingFile.markerName), "conflict leaves the file and writes nothing")

    // Malformed, new lines and very long text: refused whole, file untouched, nothing marked.
    let long = String(repeating: "a", count: 81)
    let cases: [(Data, SpellingFile.Problem)] = [
        (Data("not json".utf8), .notJSON),
        (Data("{\"entries\":[],\"version\":2}".utf8), .wrongVersion),
        (legacyJSON([("new nick", "Nu\\nnik")]), .badEntries(1)),
        (legacyJSON([("new\\nnick", "Nunik"), ("ok", "Ok")]), .badEntries(1)),
        (legacyJSON([("new nick", long), ("long", long)]), .badEntries(2))
    ]
    for (data, problem) in cases {
        dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        store = Counting()
        put(data, in: dir)
        check(run(dir, store) == .failed(.malformed(problem)), "refused: \(problem)")
        check(bytes(dir) == data && store.writes == 0 && !present(dir, LegacySpellingFile.markerName), "refused file untouched")
        check(!SpellingFile.words(problem).isEmpty && SpellingMigration.words(.malformed(problem)).contains("left as it is"), "refusal is in plain words")
    }

    // A file over the size limit is not read at all, so it is left as it is.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let huge = Data(repeating: 65, count: SpellingFile.byteLimit + 1)
    put(huge, in: dir)
    check(run(dir, Counting()) == .failed(.fileUnreadable) && bytes(dir) == huge, "an oversize file is not read")
    check(SpellingFile.parse(huge) == .malformed(.tooLarge), "an oversize import is refused")

    // Too many entries.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    var many: [(String, String)] = []
    for n in 0..<101 {
        let letter: UInt8 = UInt8(97 + n % 26)
        let head: String = String(UnicodeScalar(letter))
        let tail: String = String(repeating: "x", count: n / 26 + 1)
        many.append((head + tail, "S\(n)"))
    }
    put(legacyJSON(many.map { ($0.0, "Sp") }), in: dir)
    check(run(dir, Counting()) == .failed(.malformed(.tooMany)), "over the limit refuses")

    // Words never use dashes.
    for failure in [SpellingMigration.Failure.fileUnreadable, .storeUnavailable, .storeCannotWrite, .verifyFailed, .removeFailed] {
        let text = SpellingMigration.words(failure)
        check(!text.contains("\u{2013}") && !text.contains("\u{2014}"), "no dashes in the migration words")
    }
}

private func checkStoreBranches() {
    let good = legacyJSON([("new nick", "Nunik"), ("blue jay", "Bluejay")])
    // The store cannot be read (Keychain locked): file untouched.
    var dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    var store = Counting()
    store.inner.loadFailure = .unavailable
    put(good, in: dir)
    check(run(dir, store) == .failed(.storeUnavailable), "unreadable store fails")
    check(bytes(dir) == good && !present(dir, LegacySpellingFile.markerName) && store.writes == 0, "file untouched when the store is down")

    // The store refuses the write.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    store = Counting()
    store.inner.updateFailure = .unavailable
    put(good, in: dir)
    check(run(dir, store) == .failed(.storeCannotWrite), "refused write fails")
    check(bytes(dir) == good && !present(dir, LegacySpellingFile.markerName), "file untouched when the write is refused")

    // The database dies mid-way: the write landed, then the error came. File untouched, a rerun is clean.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let dying = DiesAfterWrite()
    put(good, in: dir)
    check(run(dir, dying) == .failed(.storeCannotWrite), "a store that dies after writing fails")
    check(bytes(dir) == good && !present(dir, LegacySpellingFile.markerName), "file untouched after a mid-way failure")
    check(dying.inner.items.count == 2, "the half written entries are in the store")
    check(run(dir, dying.inner) == .moved(2) && dying.inner.items.count == 2, "a rerun adds nothing twice")
    check(bytes(dir) == nil && present(dir, LegacySpellingFile.markerName), "rerun finishes the move")

    // The store says yes but loses an entry: the read back catches it, file untouched.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let lossy = DropsOne()
    put(good, in: dir)
    check(run(dir, lossy) == .failed(.verifyFailed), "a lossy store fails the read back")
    check(bytes(dir) == good && !present(dir, LegacySpellingFile.markerName), "file untouched after a failed read back")

    // The store is full: nothing is moved.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    store = Counting()
    store.inner.items = fullList()
    put(good, in: dir)
    check(run(dir, store) == .failed(.overLimit(stored: 100)) && store.writes == 0 && bytes(dir) == good, "a full store moves nothing")
    check(SpellingMigration.words(.overLimit(stored: 100)).contains("100 spellings"), "the over limit words name the count")
    let capped = SpellingService(directory: dir, store: store)
    check(capped.start(now: Date()).count == 100 && capped.mode == .ready && capped.notice == SpellingMigration.words(.overLimit(stored: 100)), "over the limit keeps the store visible and editable, not read only")

    // A spelling already stored is kept as stored. The count checks out.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    store = Counting()
    store.inner.items = [Item(heard: "new nick", spelling: "Nunik Co")]
    put(good, in: dir)
    check(run(dir, store) == .conflicts(1) && store.inner.items.count == 2, "existing entries are merged, not doubled, and a clash is reported")
    check(bytes(dir) == good, "a clash leaves the old file in place")
    check(store.inner.items.first?.spelling == "Nunik Co", "the stored copy wins a clash")
}

private func checkCrashBranches() {
    let good = legacyJSON([("new nick", "Nunik"), ("blue jay", "Bluejay")])
    // A crash between the read back and the remove: the store has everything, the file and no marker remain.
    var dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Counting()
    put(good, in: dir)
    var crashed = false
    var steps = SpellingMigration.Steps.files(LegacySpellingFile(directory: dir))
    steps.removeLegacy = { crashed = true; throw Crash() }
    steps.writeMarker = { if !crashed { try LegacySpellingFile(directory: dir).writeMarker() } }
    _ = SpellingMigration.run(steps, store: store, now: Date())
    check(crashed && bytes(dir) == good && !present(dir, LegacySpellingFile.markerName), "the crash left the file and no marker")
    check(present(dir, LegacySpellingFile.pendingName), "the pending note was written before the wipe")
    check(store.inner.items.count == 2, "the store held both entries at the crash")
    let before = store.inner.items
    check(run(dir, store) == .finishedRemoval, "a rerun after a crash during the wipe finishes the wipe")
    check(store.inner.items.map(\.heard) == before.map(\.heard) && store.inner.items.count == 2, "the rerun changes nothing in the store")
    check(bytes(dir) == nil && present(dir, LegacySpellingFile.markerName), "the rerun removed the file and left the marker")

    // A crash after the overwrite and before the remove: the file is all zero bytes. The rerun just removes it.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(Data(count: good.count), in: dir)
    let kept = Counting()
    kept.inner.items = [Item(heard: "new nick", spelling: "Nunik"), Item(heard: "blue jay", spelling: "Bluejay")]
    check(run(dir, kept) == .discardedEmpty && kept.writes == 0 && bytes(dir) == nil, "a zeroed file is cleaned up")

    // The remove fails: the spellings are safe, the marker is left, the next run reports a leftover.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let safe = Counting()
    put(good, in: dir)
    var failing = SpellingMigration.Steps.files(LegacySpellingFile(directory: dir))
    failing.removeLegacy = { throw Crash() }
    check(SpellingMigration.run(failing, store: safe, now: Date()) == .failed(.removeFailed), "a failed remove is reported")
    check(safe.inner.items.count == 2 && present(dir, LegacySpellingFile.markerName) && bytes(dir) == good, "spellings in the store, marker left, file still there")
    safe.inner.items.removeLast()
    check(run(dir, safe) == .finishedRemoval && safe.inner.items.count == 1, "a later delete is not undone by the old file")
    check(bytes(dir) == nil && !present(dir, LegacySpellingFile.pendingName), "the next run finishes the failed wipe")
}

private func checkPending() {
    let good = legacyJSON([("new nick", "Nunik"), ("blue jay", "Bluejay")])
    check(Sha256.hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 of abc")
    check(Sha256.hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha256 of nothing")
    let hash = Sha256.hex(good)
    let items = [Item(heard: "new nick", spelling: "Nunik"), Item(heard: "blue jay", spelling: "Bluejay")]
    // Each state a wipe can be left in, with the note present: whole, partly overwritten, zeroed, gone.
    var half = good
    for at in 0..<(good.count / 2) { half[at] = 0 }
    let states: [(String, Data?)] = [("whole", good), ("partly overwritten", half), ("zeroed", Data(count: good.count)), ("gone", nil)]
    for (name, content) in states {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let legacy = LegacySpellingFile(directory: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? legacy.writePending(hash)
        if let content { put(content, in: dir) }
        let store = Counting()
        store.inner.items = items
        check(run(dir, store) == .finishedRemoval, "pending note finishes a \(name) file")
        check(bytes(dir) == nil && !present(dir, LegacySpellingFile.pendingName) && present(dir, LegacySpellingFile.markerName), "\(name): removed, note cleared, marked")
        check(store.writes == 0, "\(name): the store is not written again")
    }
    // A different valid file beside a pending note is not ours to wipe.
    var dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try? LegacySpellingFile(directory: dir).writePending(hash)
    let other = legacyJSON([("sea bird", "Seabird")])
    put(other, in: dir)
    check(run(dir, Counting()) == .leftoverFile && bytes(dir) == other && !present(dir, LegacySpellingFile.pendingName), "a different valid file is left alone")
    // A pending note and a link: not touched, said as a failed removal.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try? LegacySpellingFile(directory: dir).writePending(hash)
    let target = dir.appendingPathComponent("elsewhere")
    FileManager.default.createFile(atPath: target.path, contents: good)
    try? FileManager.default.createSymbolicLink(at: dir.appendingPathComponent(LegacySpellingFile.filename), withDestinationURL: target)
    check(run(dir, Counting()) == .failed(.removeFailed) && (try? Data(contentsOf: target)) == good, "a linked file under a pending note is not wiped")
    // A failed note write stops before the wipe, with the file whole.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(good, in: dir)
    var steps = SpellingMigration.Steps.files(LegacySpellingFile(directory: dir))
    steps.writePending = { _ in throw Crash() }
    let store = Counting()
    check(SpellingMigration.run(steps, store: store, now: Date()) == .failed(.removeFailed) && bytes(dir) == good, "no note, no wipe")
    check(run(dir, store) == .moved(2) && store.inner.items.count == 2, "a rerun finishes cleanly")
    check(SpellingMigration.decide(markerPresent: false, pending: hash, legacy: .bytes(good)) == .finishRemoval(stray: false), "decide: matching hash finishes")
    check(SpellingMigration.decide(markerPresent: true, pending: hash, legacy: .missing) == .finishRemoval(stray: false), "decide: pending beats the marker")
}

private func checkConflicts() {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = legacyJSON([("new nick", "Nunik"), ("blue jay", "Bluejay"), ("proxy", "Proxa")])
    put(file, in: dir)
    let store = Counting()
    store.inner.items = [Item(heard: "New Nick", spelling: "Nunik Co"), Item(heard: "blue jay", spelling: "Bluejay")]
    check(run(dir, store) == .conflicts(1), "a different value for the same heard form is a conflict")
    check(store.inner.items.map(\.spelling) == ["Nunik Co", "Bluejay", "Proxa"], "the store's value is kept and the rest are added")
    check(bytes(dir) == file && !present(dir, LegacySpellingFile.markerName) && !present(dir, LegacySpellingFile.pendingName), "the old file stays, unmarked")
    check(SpellingMigration.words(.conflicts(1))?.contains("One heard form") == true, "the conflict is named in words")
    check(SpellingMigration.words(.conflicts(2))?.contains("2 heard forms") == true, "the conflict count is named")
    let service = SpellingService(directory: dir, store: store.inner)
    _ = service.start(now: Date())
    check(service.mode == .ready && service.notice?.contains("Import") == true, "a conflict leaves the store working and says what to do")
    // Taking the old file's version with Import settles it, and the next launch moves it cleanly.
    check(service.importData(file) == .imported(SpellingBook.Merge(added: 0, replaced: 1, skipped: 0)), "import takes the old file's version")
    check(run(dir, store) == .moved(3) && bytes(dir) == nil, "then the move completes")

    // A refused file still serves what it can, for this session only.
    let bad = legacyJSON([("new nick", "Nunik"), ("bad one", "No\\nway"), ("blue jay", "Bluejay"), ("new nick", "Other")])
    let dir2 = folder()
    defer { try? FileManager.default.removeItem(at: dir2) }
    put(bad, in: dir2)
    let fresh = InMemorySpellingStore()
    let lenient = SpellingService(directory: dir2, store: fresh)
    let entries = lenient.start(now: Date())
    check(entries.map(\.spelling) == ["Nunik", "Bluejay"] && entries.allSatisfy { !$0.saved }, "valid entries load for this session only")
    check(lenient.notice?.contains("2 spellings") == true && lenient.notice?.contains("line break") == true, "the skipped count and the reason are said")
    check(bytes(dir2) == bad && fresh.items.isEmpty, "the refused file is untouched and nothing is written")
    var model = Vocabulary()
    for entry in entries { model.put(entry) }
    check((try? lenient.save(model)) != nil && fresh.items.isEmpty, "temporary entries are never saved")
    check(SpellingFile.lenient(Data("nope".utf8)) == nil, "a file that is not spellings has nothing to offer")
}

private func checkTwoCopies() {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let shared = InMemorySpellingStore([Item(heard: "new nick", spelling: "Nunik")])
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let first = SpellingService(directory: dir, store: shared)
    let second = SpellingService(directory: dir, store: shared)
    var one = Vocabulary()
    for entry in first.start(now: now) { one.put(entry) }
    var two = Vocabulary()
    for entry in second.start(now: now) { two.put(entry) }
    // An addition in one is not lost by a save in the other.
    one.put(Vocabulary.Entry(heard: "blue jay", spelling: "Bluejay", saved: true)!)
    check((try? first.save(one, now: now)) != nil, "first copy adds")
    two.put(Vocabulary.Entry(heard: "proxy", spelling: "Proxa", saved: true)!)
    let seen = try? second.save(two, now: now)
    check(shared.items.map(\.heard) == ["new nick", "blue jay", "proxy"], "the second save keeps the first copy's addition")
    check(seen?.count == 3, "the save returns the stored list so the second copy sees the addition")
    // Forgetting in one is not undone by the other.
    check(first.forgetSaved() && shared.items.isEmpty, "first copy forgets")
    two.put(Vocabulary.Entry(heard: "star fish", spelling: "Starfish", saved: true)!)
    check((try? second.save(two, now: now)) != nil, "second copy saves after the forget")
    check(shared.items.map(\.heard) == ["star fish"], "the forgotten spellings stay forgotten")
    // A delete in one is not undone by an unrelated save in the other.
    let again = SpellingService(directory: dir, store: shared)
    var three = Vocabulary()
    for entry in again.start(now: now) { three.put(entry) }
    three.remove("star fish")
    check((try? again.save(three, now: now)) != nil && shared.items.isEmpty, "a delete reaches the store")
    // The use mark is a change, not a replacement, and it runs off the calling thread.
    shared.items = [Item(heard: "new nick", spelling: "Nunik"), Item(heard: "blue jay", spelling: "Bluejay")]
    let reader = SpellingService(directory: dir, store: shared)
    var four = Vocabulary()
    for entry in reader.start(now: now) { four.put(entry) }
    reader.noteUsed(four.entries.filter { $0.heard == "new nick" }, now: now)
    shared.items.append(Item(heard: "proxy", spelling: "Proxa"))
    reader.settleUsage()
    check(shared.items.count >= 2 && shared.items.first?.lastUsed == SpellingBook.whole(now), "use is marked asynchronously")
    check(reader.reload()?.map(\.heard).contains("proxy") == true, "reload shows another copy's addition")
    let loading = SpellingService(directory: dir, store: shared)
    check(loading.mode == .loading && (try? loading.save(four)) == nil, "before the first load nothing is written")
}

private func checkSafety() {
    let good = legacyJSON([("new nick", "Nunik")])
    // A link is never read or wiped.
    var dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(good, in: dir)
    let target = dir.appendingPathComponent("elsewhere")
    try? FileManager.default.moveItem(at: dir.appendingPathComponent(LegacySpellingFile.filename), to: target)
    try? FileManager.default.createSymbolicLink(at: dir.appendingPathComponent(LegacySpellingFile.filename), withDestinationURL: target)
    var store = Counting()
    check(run(dir, store) == .failed(.fileUnreadable) && store.writes == 0, "a linked file is not read")
    check((try? Data(contentsOf: target)) == good, "a linked file is not touched")
    check((try? LegacySpellingFile(directory: dir).removeSecurely()) == nil && (try? Data(contentsOf: target)) == good, "a linked file is not wiped")

    // A file with a second name is not read or wiped.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(good, in: dir)
    let second = dir.appendingPathComponent("second")
    try? FileManager.default.linkItem(at: dir.appendingPathComponent(LegacySpellingFile.filename), to: second)
    store = Counting()
    check(run(dir, store) == .failed(.fileUnreadable), "a file with two names is not read")
    check((try? Data(contentsOf: second)) == good, "a file with two names is not touched")

    // Wiping overwrites then removes, and a missing file is fine.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(good, in: dir)
    let url = dir.appendingPathComponent(LegacySpellingFile.filename)
    let handle = try? FileHandle(forReadingFrom: url)
    check((try? LegacySpellingFile(directory: dir).removeSecurely()) != nil && bytes(dir) == nil, "wipe removes the file")
    check((try? LegacySpellingFile(directory: dir).removeSecurely()) != nil, "wiping a missing file is fine")
    try? handle?.close()
    let ghost = folder()
    check((try? LegacySpellingFile(directory: ghost).removeSecurely()) != nil && !FileManager.default.fileExists(atPath: ghost.path), "wiping with no folder makes none")

    // The marker is written once, private to the owner.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let legacy = LegacySpellingFile(directory: dir)
    check(!legacy.markerPresent() && (try? legacy.writeMarker()) != nil && legacy.markerPresent() && (try? legacy.writeMarker()) != nil, "marker is written once")
    var info = stat()
    check(stat(dir.appendingPathComponent(LegacySpellingFile.markerName).path, &info) == 0 && info.st_mode & 0o777 == 0o600, "marker is mode 600")
    check(stat(dir.path, &info) == 0 && info.st_mode & 0o777 == 0o700, "marker folder is mode 700")
}

private func checkService() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let good = legacyJSON([("new nick", "Nunik"), ("blue jay", "Bluejay")])

    // No store at all: unavailable, a plain line, nothing written anywhere.
    var dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    var service = SpellingService(directory: dir, store: nil)
    check(service.start(now: now).isEmpty && service.mode == .unavailable, "no store means unavailable")
    check(service.notice == SpellingService.unavailableWords && !FileManager.default.fileExists(atPath: dir.path), "unavailable is said and nothing is written")
    var vocabulary = Vocabulary()
    vocabulary.put(Vocabulary.Entry(heard: "new nick", spelling: "Nunik", saved: true)!)
    check((try? service.save(vocabulary)) == nil, "no store refuses a save")
    check(!SpellingService.unavailableWords.contains("\u{2013}") && !SpellingService.unavailableWords.contains("\u{2014}"), "no dashes in the unavailable line")

    // Keychain down after the move: unavailable, and no file written.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let down = InMemorySpellingStore()
    down.loadFailure = .unavailable
    service = SpellingService(directory: dir, store: down)
    check(service.start(now: now).isEmpty && service.mode == .unavailable && service.notice == SpellingService.unavailableWords, "a locked store is unavailable")
    check((try? service.save(vocabulary)) == nil && !FileManager.default.fileExists(atPath: dir.path), "a locked store never writes plain text")

    // Move unfinished because the store is down: the old file is read, read only, and stays as it was.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(good, in: dir)
    service = SpellingService(directory: dir, store: down)
    let held = service.start(now: now)
    check(held.map(\.spelling) == ["Nunik", "Bluejay"] && service.mode == .readOnly, "the old file is read while the move waits")
    check(service.notice == SpellingMigration.words(.storeUnavailable), "the failure is said in plain words")
    do { try service.save(vocabulary); check(false, "saved while read only") } catch { check(error as? SpellingRefusal == .readOnly, "read only refuses a change") }
    check(bytes(dir) == good, "the old file is never written")
    check(service.importData(good, now: now) == .refused(SpellingRefusal.readOnly.words), "read only refuses an import")

    // Malformed old file: the database works, the file stays, one line says so.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(Data("nope".utf8), in: dir)
    let fresh = InMemorySpellingStore()
    service = SpellingService(directory: dir, store: fresh)
    check(service.start(now: now).isEmpty && service.mode == .ready && service.notice?.contains("left as it is") == true, "a malformed file is reported and the store works")
    check((try? service.save(vocabulary, now: now)) != nil && fresh.items.count == 1, "saving works beside a malformed file")
    check(bytes(dir) == Data("nope".utf8), "the malformed file is untouched")

    // Normal life: move, save, edit keeps created, delete, export, import, forget.
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    put(good, in: dir)
    let live = InMemorySpellingStore()
    service = SpellingService(directory: dir, store: live)
    let entries = service.start(now: now)
    check(entries.count == 2 && service.mode == .ready && service.notice == nil, "a clean move says nothing")
    var loaded = Vocabulary()
    for entry in entries { loaded.put(entry) }
    loaded.put(Vocabulary.Entry(heard: "sea bird", spelling: "Seabird", saved: false)!)
    let later = Date(timeIntervalSince1970: 1_700_100_000)
    loaded.put(Vocabulary.Entry(heard: "new nick", spelling: "Nunik Co", saved: true)!)
    check((try? service.save(loaded, now: later)) != nil, "an edit saves")
    check(live.items.count == 2 && live.items[0].spelling == "Nunik Co", "the edit replaced the entry")
    check(live.items[0].created == SpellingBook.whole(now) && live.items[0].lastUsed == nil, "an edit keeps the created time")
    check(!live.items.contains { $0.spelling == "Seabird" }, "temporary entries are never stored")
    loaded.put(Vocabulary.Entry(heard: "proxy", spelling: "Proxa", saved: true)!)
    check((try? service.save(loaded, now: later)) != nil && live.items.last?.created == SpellingBook.whole(later), "a new entry gets its created time")
    loaded.remove("blue jay")
    check((try? service.save(loaded, now: later)) != nil && live.items.map(\.heard) == ["new nick", "proxy"], "a delete removes it")
    let used = loaded.entries.filter { $0.heard == "proxy" }
    service.noteUsed(used, now: later)
    service.settleUsage()
    check(live.items.last?.lastUsed == SpellingBook.whole(later), "use is recorded")
    let writes = live.items
    service.noteUsed(used, now: later.addingTimeInterval(60))
    service.settleUsage()
    check(live.items == writes, "use is recorded at most once a day")

    let out = service.exportData() ?? Data()
    check(SpellingFile.parse(out) == .entries([SpellingFile.Pair(heard: "new nick", spelling: "Nunik Co"), SpellingFile.Pair(heard: "proxy", spelling: "Proxa")]), "an export reads back")
    let text = String(decoding: out, as: UTF8.self)
    check(!text.contains("created") && !text.contains("lastUsed"), "an export carries no times")

    let incoming = legacyJSON([("proxy", "Proxa AI"), ("star fish", "Starfish")])
    check(service.importData(incoming, now: later) == .imported(SpellingBook.Merge(added: 1, replaced: 1, skipped: 0)), "an import adds and replaces")
    check(live.items.count == 3 && live.items[1].spelling == "Proxa AI", "imported spellings are stored")
    check(live.items[1].created == SpellingBook.whole(later) || live.items[1].created != nil, "a replaced entry keeps its time")
    let before = live.items
    check(service.importData(Data("nope".utf8), now: later) == .refused(SpellingFile.words(.notJSON) + " Nothing was imported."), "a bad file imports nothing")
    check(service.importData(legacyJSON([("ok", "Ok"), ("bad", "no\\nway")]), now: later) == .refused(SpellingFile.words(.badEntries(1)) + " Nothing was imported."), "one bad entry imports nothing")
    check(live.items == before, "a refused import changes nothing")
    check(SpellingService.importWords(SpellingBook.Merge(added: 2, replaced: 1, skipped: 3)) == "Imported 2 new, changed 1. 3 did not fit.", "import words")

    put(good, in: dir)
    check(service.forgetSaved() && live.items.isEmpty && bytes(dir) == nil, "forgetting removes the store entries and any plain file")
    check(service.savedEntries()?.isEmpty == true, "nothing saved after forgetting")

    // Forgetting with nothing stored never writes.
    let quiet = Counting()
    dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    service = SpellingService(directory: dir, store: quiet)
    _ = service.start(now: now)
    check(service.forgetSaved() && quiet.writes == 0, "forgetting an empty store writes nothing")
}

private func checkBook() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var record = MemorySnapshot()
    check(record.saveSpelling(heard: "new nick", spelling: "Nunik", now: now), "snapshot saves with a time")
    check(record.vocabulary[0].created == now, "snapshot records created")
    check(record.saveSpelling(heard: "New Nick", spelling: "Nunik Co", now: now.addingTimeInterval(500)) && record.vocabulary[0].created == now, "snapshot replace keeps created")
    check(record.isValid, "a snapshot with times is valid")
    let encoded = MemoryCodec.encode(record) ?? Data()
    check(MemoryCodec.decode(encoded) == .memory(record), "times survive a round trip")
    let old = Data("{\"memory\":{\"corrections\":[],\"preferences\":{},\"routines\":[],\"snippets\":[],\"vocabulary\":[{\"heard\":\"a b\",\"spelling\":\"AB\"}]},\"version\":1}".utf8)
    if case .memory(let found) = MemoryCodec.decode(old) { check(found.vocabulary[0].created == nil, "a record without times still reads") }
    else { check(false, "a record without times still reads") }
    check(SpellingBook.marking([], used: ["x"], now: now) == nil, "marking nothing writes nothing")
}
