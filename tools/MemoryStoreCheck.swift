import CryptoKit
import Foundation

/// Fake key holder. Never touches the real Keychain.
final class FakeKeys: MemoryKeyProvider {
    var stored: SymmetricKey?
    var next: SymmetricKey?
    var broken = false
    var failCreateNext = false
    var failPromote = false
    var creates = 0
    var location: String? { stored == nil ? nil : "test key" }
    func key(create: Bool) throws -> SymmetricKey? {
        if broken { throw MemoryKeyFailure.unavailable(-1) }
        if stored == nil && next == nil && create { stored = SymmetricKey(size: .bits256); creates += 1 }
        return stored ?? next
    }
    func candidates() throws -> [SymmetricKey] {
        if broken { throw MemoryKeyFailure.unavailable(-1) }
        return [stored, next].compactMap { $0 }
    }
    func createNext() throws -> SymmetricKey {
        if broken || failCreateNext { throw MemoryKeyFailure.unavailable(-2) }
        let fresh = SymmetricKey(size: .bits256)
        next = fresh
        creates += 1
        return fresh
    }
    func promoteNext() throws {
        if broken || failPromote { throw MemoryKeyFailure.unavailable(-3) }
        if let next { stored = next }
        next = nil
    }
    func deleteKey() throws { if broken { throw MemoryKeyFailure.unavailable(-1) }; stored = nil; next = nil }
}

struct FakeLogin: LoginItemService {
    final class Box { var state = LoginItemState.off; var registers = 0; var unregisters = 0; var approval = false; var fail = false; var opened = 0 }
    let box = Box()
    var state: LoginItemState { box.state }
    func register() throws {
        if box.fail { throw LoginItem.Failure.system }
        box.registers += 1
        box.state = box.approval ? .requiresApproval : .on
    }
    func unregister() throws { box.unregisters += 1; box.state = .off }
    func openSettings() { box.opened += 1 }
}

@main enum MemoryStoreCheck {
    static var checks = 0
    static func check(_ ok: Bool, _ name: String) {
        guard ok else { FileHandle.standardError.write(Data("FAILED: \(name)\n".utf8)); exit(1) }
        checks += 1
    }

    static func main() {
        // Everything is injected. Under --check the shared store is off and the login item refuses to register,
        // so this binary cannot reach the real Keychain, Application Support or Login Items by accident.
        guard CommandLine.arguments.contains("--check") else {
            FileHandle.standardError.write(Data("Run with --check\n".utf8))
            exit(2)
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("proxa-memory-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        store(root)
        meetings(root)
        spellings(root)
        rotation(root)
        twoCopies(root)
        login()
        print("\(checks) memory and login item checks passed")
    }

    static func sampleMeeting(_ title: String) -> SavedMeeting? {
        guard let record = MeetingRecord(lines: [(.microphone, nil, "We agreed to ship on TUESDAYWORD."), (.appAudio, nil, "Mia will send the invoice by Monday.")]) else { return nil }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return SavedMeeting(record: record, title: title, start: now, end: now, saved: now, informed: nil)
    }

    static func meetings(_ root: URL) {
        let folder = root.appendingPathComponent("meetings-kind", isDirectory: true)
        let keys = FakeKeys()
        let store = MemoryStore(directory: folder, keys: keys)
        check(!store.hasSavedMeetings && store.loadMeetings().isEmpty, "no saved meetings at first")
        check(store.meetingStatus == .available(exists: false) && keys.creates == 0 && !FileManager.default.fileExists(atPath: folder.path), "reading saved meetings creates nothing")
        guard let one = sampleMeeting("Friday sync"), let two = sampleMeeting("Second") else { check(false, "sample"); return }
        // Key unavailable: refused, and nothing at all is written.
        keys.broken = true
        do { try store.updateMeetings { _ = $0.add(one) }; check(false, "saved without a key") } catch { check(error as? MemoryStore.Failure == .unavailable, "no key refuses the save") }
        check(!FileManager.default.fileExists(atPath: folder.path) && !store.hasSavedMeetings, "no key writes no folder and no file")
        keys.broken = false
        // Save.
        do { try store.updateMeetings { _ = $0.add(one) } } catch { check(false, "save failed \(error)") }
        let file = folder.appendingPathComponent(MemoryStore.meetingsFilename)
        let bytes = (try? Data(contentsOf: file)) ?? Data()
        check(!bytes.isEmpty && bytes.range(of: Data("TUESDAYWORD".utf8)) == nil && bytes.range(of: Data("Friday sync".utf8)) == nil && bytes.range(of: Data("excerpts".utf8)) == nil, "the meetings file holds no plain text")
        check(bytes.prefix(6) == MeetingFileHeader.current, "the meetings file has its own header")
        check(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) == [MemoryStore.meetingsFilename], "only the meetings file is there, no memory file and no temporary file")
        var info = stat()
        check(stat(file.path, &info) == 0 && info.st_mode & 0o777 == 0o600, "meetings file mode 600")
        check(store.hasSavedMeetings && store.meetingStatus == .available(exists: true) && store.loadMeetings().meetings.count == 1, "reads back")
        check(store.load().isEmpty, "the memory snapshot never holds a transcript")
        check(!((try? store.exportJSON()).flatMap { String(data: $0, encoding: .utf8) } ?? "").contains("TUESDAYWORD"), "the memory export never holds a meeting")
        do { try store.updateMeetings { _ = $0.add(two) } } catch { check(false, "second save failed") }
        check(store.loadMeetings().meetings.count == 2, "a second meeting is added to the same file")
        // The memory file and the meetings file are separate kinds under one key.
        do { try store.update { _ = $0.setPreference(.speechPace, "gentle") } } catch { check(false, "memory update failed") }
        check(store.loadMeetings().meetings.count == 2 && store.load().preferences == ["speech.pace": "gentle"] && keys.creates == 1, "both kinds share one key and do not disturb each other")
        let swapped = folder.appendingPathComponent("swap", isDirectory: true)
        try? FileManager.default.createDirectory(at: swapped, withIntermediateDirectories: false)
        try? Data(contentsOf: file).write(to: swapped.appendingPathComponent(MemoryStore.filename))
        check(MemoryStore(directory: swapped, keys: keys).status != .available(exists: true), "a meetings file cannot stand in for the memory file")
        // Tamper, wrong key, newer, junk.
        var tampered = bytes
        tampered[tampered.count - 3] ^= 0xFF
        try? tampered.write(to: file)
        check(store.meetingStatus == .unreadable && store.loadMeetings().isEmpty, "a tampered file is unreadable")
        do { try store.updateMeetings { _ = $0.add(two) }; check(false, "overwrote a tampered file") } catch { check(error as? MemoryStore.Failure == .unreadable, "a save never overwrites an unreadable file") }
        check((try? Data(contentsOf: file)) == tampered, "the unreadable file was left alone")
        let other = FakeKeys(); other.stored = SymmetricKey(size: .bits256)
        try? bytes.write(to: file)
        check(MemoryStore(directory: folder, keys: other).meetingStatus == .unreadable, "the wrong key is unreadable")
        var newer = Data(MeetingFileHeader.magic); newer.append(9); newer.append(Data(count: 40))
        try? newer.write(to: file)
        check(store.meetingStatus == .newer(9), "a newer format is recognised")
        do { try store.updateMeetings { _ = $0.add(two) }; check(false, "overwrote a newer file") } catch { check(error as? MemoryStore.Failure == .newer, "a save never overwrites a newer file") }
        try? Data("junk".utf8).write(to: file)
        check(store.meetingStatus == .unreadable, "junk is unreadable")
        try? bytes.write(to: file)
        // A change that throws writes nothing.
        struct Stop: Error {}
        let before = (try? Data(contentsOf: file)) ?? Data()
        do { try store.updateMeetings { _ in throw Stop() } } catch {}
        check((try? Data(contentsOf: file)) == before, "a refused change writes nothing")
        // Key lost while the file exists: read fails closed, nothing is rewritten.
        keys.broken = true
        check(store.meetingStatus != .available(exists: true) && store.loadMeetings().isEmpty, "with the key unavailable the list reads as empty")
        do { try store.updateMeetings { $0.removeAll() }; check(false, "changed without a key") } catch { check(true, "no key refuses a delete too") }
        keys.broken = false
        // Delete paths.
        do { try store.updateMeetings { _ = $0.add(two) } } catch { check(false, "add before delete failed") }
        check(store.loadMeetings().meetings.count == 2, "two meetings before delete")
        do { try store.updateMeetings { archive in if let id = archive.meetings.first?.id { archive.remove(id) } } } catch { check(false, "delete one failed") }
        check(store.loadMeetings().meetings.count == 1, "delete one")
        do { try store.updateMeetings { $0.removeAll() } } catch { check(false, "delete all failed") }
        check(store.loadMeetings().isEmpty && store.hasSavedMeetings, "delete all leaves an empty encrypted file")
        // Forget everything covers both kinds and the key.
        do { try store.updateMeetings { _ = $0.add(one) } } catch { check(false, "resave failed") }
        do { try store.forgetAll() } catch { check(false, "forget failed") }
        check(!store.hasSavedMeetings && store.loadMeetings().isEmpty && !FileManager.default.fileExists(atPath: file.path), "forget everything removes the saved meetings")
        check(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(MemoryStore.filename).path) && keys.stored == nil, "and the memory file and the key")
        // Meetings only, with no memory file: forget still removes them.
        do { try store.updateMeetings { _ = $0.add(one) } } catch { check(false, "save again failed") }
        check(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(MemoryStore.filename).path), "saving a meeting makes no memory file")
        do { try store.forgetAll() } catch { check(false, "forget meetings only failed") }
        check(!store.hasSavedMeetings && keys.stored == nil, "forget removes a meetings only store")
        // A symlink in place of the file is refused.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let target = root.appendingPathComponent("elsewhere")
        try? Data("x".utf8).write(to: target)
        try? FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        check(store.meetingStatus == .unreadable || store.meetingStatus != .available(exists: true), "a symlink is not read")
        try? FileManager.default.removeItem(at: file)
    }

    static func store(_ root: URL) {
        let folder = root.appendingPathComponent("memory", isDirectory: true)
        let keys = FakeKeys()
        let store = MemoryStore(directory: folder, keys: keys)
        check(store.status == .available(exists: false) && store.load().isEmpty, "fresh store is empty and available")
        check(keys.creates == 0 && keys.stored == nil, "reading never creates a key")
        check(!FileManager.default.fileExists(atPath: folder.path), "reading never creates the folder")
        do {
            let saved = try store.update { $0.saveSnippet(name: "Sign off", text: "Kind regards, Alex SECRETWORD"); _ = $0.setPreference(.speechPace, "gentle") }
            check(saved.snippets.count == 1 && keys.creates == 1, "first save generates the key once")
        } catch { check(false, "update failed \(error)") }
        let file = folder.appendingPathComponent(MemoryStore.filename)
        let bytes = (try? Data(contentsOf: file)) ?? Data()
        check(!bytes.isEmpty && bytes.range(of: Data("SECRETWORD".utf8)) == nil && bytes.range(of: Data("snippets".utf8)) == nil, "file holds no plain text")
        var info = stat()
        check(stat(file.path, &info) == 0 && info.st_mode & 0o777 == 0o600, "file mode 600")
        check(stat(folder.path, &info) == 0 && info.st_mode & 0o777 == 0o700, "folder mode 700")
        check(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) == [MemoryStore.filename], "no temporary files left")
        check(store.load().snippets.first?.text == "Kind regards, Alex SECRETWORD" && store.status == .available(exists: true), "reads back")
        let again = MemoryStore(directory: folder, keys: keys)
        check(again.load().preferences == ["speech.pace": "gentle"], "a second store with the same key reads it")

        // Tamper and wrong key
        check(bytes.prefix(6) == MemoryFileHeader.current, "file starts with the plain header")
        var tampered = bytes
        tampered[tampered.count / 2] ^= 0xFF
        try? tampered.write(to: file)
        check(store.status == .unreadable && store.load().isEmpty, "tampered file is unreadable and loads empty")
        do { try store.save(.empty); check(false, "overwrote an unreadable file") } catch { check(error as? MemoryStore.Failure == .unreadable, "refuses to overwrite unreadable file") }
        check((try? Data(contentsOf: file)) == tampered, "unreadable file left untouched")
        var headerSwap = bytes
        headerSwap[5] = 1 // same version byte, but flip a magic byte
        headerSwap[0] ^= 0x01
        try? headerSwap.write(to: file)
        check(store.status == .unreadable, "damaged magic is unreadable")
        try? bytes.write(to: file)
        let other = FakeKeys(); other.stored = SymmetricKey(size: .bits256)
        check(MemoryStore(directory: folder, keys: other).status == .unreadable, "wrong key is unreadable")
        check(store.load().snippets.count == 1, "original key still reads after restore")

        // Export and forget
        let export = (try? store.exportJSON()) ?? Data()
        let exportText = String(decoding: export, as: UTF8.self)
        check(exportText.contains("Sign off") && !exportText.contains("memory-key") && MemoryCodec.decode(export) != .invalid, "export is readable and has no key")
        do { try store.forgetAll() } catch { check(false, "forget failed") }
        check(!FileManager.default.fileExists(atPath: file.path) && keys.stored == nil, "forget deletes the file and the key")
        check(store.load().isEmpty && store.status == .available(exists: false), "empty after forgetting")
        do { try store.update { _ = $0.saveSnippet(name: "New", text: "x") } } catch { check(false, "save after forget") }
        check(keys.creates == 2, "a new key is made after forgetting")
        // Forget also works on an unreadable file
        try? Data("junk".utf8).write(to: file)
        check(store.status == .unreadable, "junk file unreadable")
        do { try store.forgetAll() } catch { check(false, "forget of junk") }
        check(!FileManager.default.fileExists(atPath: file.path), "forget clears a damaged file")

        // A newer format is recognised from the plain header, even with no key at all, and left alone
        do {
            keys.stored = nil
            let future = MemoryFileHeader.magic + Data([7]) + Data("whatever a future version holds".utf8)
            try future.write(to: file)
            check(store.status == .newer(7), "newer header reports newer, not unreadable")
            check(store.load().isEmpty, "newer file loads empty")
            do { try store.save(.empty); check(false, "overwrote newer file") } catch { check(error as? MemoryStore.Failure == .newer, "newer file is not overwritten") }
            do { try store.update { _ = $0.saveSnippet(name: "x", text: "y") }; check(false, "updated newer file") } catch { check(error as? MemoryStore.Failure == .newer, "newer file is not updated") }
            check((try? Data(contentsOf: file)) == future, "newer file untouched")
            check(keys.creates == 2, "newer file never creates a key")
            try store.forgetAll()
        } catch { check(false, "newer test setup \(error)") }

        // Header is authenticated: a file moved to another version byte fails to open
        do {
            try store.update { _ = $0.saveSnippet(name: "A", text: "b") }
            var edited = (try? Data(contentsOf: file)) ?? Data()
            edited[5] = 0
            try edited.write(to: file)
            check(store.status == .unreadable, "version byte zero is unreadable")
            try store.forgetAll()
        } catch { check(false, "header authentication \(error)") }

        // Size cap: nothing over 2 MB is read
        do {
            try Data(count: MemoryFileHeader.maxFileBytes + 1).write(to: file)
            check(store.status == .unreadable, "oversize file is not accepted")
            check(store.load().isEmpty, "oversize file loads empty")
            try store.forgetAll()
        } catch { check(false, "oversize setup") }

        // Keychain unavailable: empty, unavailable, never plain text
        let down = FakeKeys(); down.broken = true
        let blocked = MemoryStore(directory: root.appendingPathComponent("blocked", isDirectory: true), keys: down)
        check(blocked.status == .unavailable(reason: "The Keychain cannot be used.") && blocked.load().isEmpty, "unavailable Keychain reports unavailable and stays empty")
        do { try blocked.update { _ = $0.saveSnippet(name: "x", text: "y") }; check(false, "saved without a key") }
        catch { check(error as? MemoryStore.Failure == .unavailable, "save refused without a key") }
        check(!FileManager.default.fileExists(atPath: root.appendingPathComponent("blocked").path), "nothing written when unavailable")
        do { try blocked.forgetAll(); check(false, "forget claimed success") } catch { check(error as? MemoryStore.Failure == .unavailable, "forget reports a Keychain failure") }
        // An invalid update is discarded
        let guarded = MemoryStore(directory: root.appendingPathComponent("guarded"), keys: FakeKeys())
        do { try guarded.update { $0.snippets.append(.init(name: "Bad", text: "a\u{202E}b")) }; check(false, "saved invalid record") }
        catch { check(error as? MemoryStore.Failure == .invalid, "invalid record refused") }

        // Loose folder owned by this person is tightened, not a reason to fail every save
        let loose = root.appendingPathComponent("loose", isDirectory: true)
        try? FileManager.default.createDirectory(at: loose, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        let looseStore = MemoryStore(directory: loose, keys: FakeKeys())
        check(looseStore.status == .available(exists: false), "loose folder still reports available")
        do { try looseStore.update { _ = $0.saveSnippet(name: "L", text: "x") } } catch { check(false, "save into a loose folder failed \(error)") }
        check(stat(loose.path, &info) == 0 && info.st_mode & 0o777 == 0o700, "loose folder tightened to 700")
        check(looseStore.load().snippets.count == 1, "saved into the tightened folder")
        // A folder that is really a link is unavailable with a reason, and nothing is written through it
        let target = root.appendingPathComponent("elsewhere", isDirectory: true)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        let link = root.appendingPathComponent("linked")
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let linked = MemoryStore(directory: link, keys: FakeKeys())
        if case .unavailable(let reason) = linked.status { check(reason.contains("not a plain folder"), "reason names the folder problem") } else { check(false, "linked folder reported available") }
        do { try linked.update { _ = $0.saveSnippet(name: "L", text: "x") }; check(false, "saved through a link") } catch { check(error as? MemoryStore.Failure == .unavailable, "save refused through a link") }
        check(((try? FileManager.default.contentsOfDirectory(atPath: target.path)) ?? ["x"]).isEmpty, "nothing written through the link")

        // Stale temporary files are removed by forget
        let stale = folder.appendingPathComponent(".memory-STALE")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? Data("x".utf8).write(to: stale)
        do { try store.forgetAll() } catch { check(false, "forget with stale file") }
        check(!FileManager.default.fileExists(atPath: stale.path), "forget removes stale temporary files")

        // Export is written readable by the person alone, even over a looser file
        let exported = root.appendingPathComponent("export.json")
        FileManager.default.createFile(atPath: exported.path, contents: Data("old".utf8), attributes: [.posixPermissions: 0o644])
        do { try MemoryStore.writeExport(Data("{}".utf8), to: exported) } catch { check(false, "export write") }
        check(stat(exported.path, &info) == 0 && info.st_mode & 0o777 == 0o600 && ((try? Data(contentsOf: exported)) == Data("{}".utf8)), "export is mode 600 and replaces the old contents")
        let fresh = root.appendingPathComponent("fresh.json")
        do { try MemoryStore.writeExport(Data("{}".utf8), to: fresh) } catch { check(false, "export write new") }
        check(stat(fresh.path, &info) == 0 && info.st_mode & 0o777 == 0o600, "new export is mode 600")

        // Routines
        let routines = RoutineStore(memory: guarded)
        let routine = Routine.record(name: "Format", bundle: nil, host: nil,
                                     turns: [(.press, "button:Bold", nil, []), (.press, "button:Italic", nil, [])])!
        check((try? routines.save(routine)) == true && routines.book().find("format") != nil, "routine persisted")
        check(routines.needsReview("Format") && routines.needsReview("unknown"), "first replay is reviewed")
        check((try? routines.markReplayed(routine)) == true && !routines.needsReview("Format"), "reviewed once, then not")
        let changed = Routine.record(name: "Format", bundle: nil, host: nil,
                                     turns: [(.press, "button:Underline", nil, []), (.press, "button:Italic", nil, [])])!
        check((try? routines.save(changed)) == true && routines.needsReview("Format"), "saving a changed routine resets review")
        check((try? routines.markReplayed(routine)) == false && routines.needsReview("Format"), "a replay of the old version never reviews the new one")
        check((try? routines.save(routine)) == true && routines.needsReview("Format"), "re-saving resets review")
        check((try? routines.remove(named: "FORMAT")) == true && routines.book().routines.isEmpty, "routine removed")
        check(MemoryStore(directory: root.appendingPathComponent("guarded"), keys: FakeKeys()).status == .unreadable, "a different key cannot read it")
        check(keys.location == nil && other.location == "test key", "key location is reported by the provider")
    }

    static func spellings(_ root: URL) {
        let folder = root.appendingPathComponent("spellings", isDirectory: true)
        let keys = FakeKeys()
        let memory = MemoryStore(directory: folder, keys: keys)
        let store = MemorySpellingStore(memory: memory)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        if case .success(let none) = store.load() { check(none.isEmpty && keys.creates == 0, "no spellings and no key before the first save") }
        else { check(false, "fresh spelling store unreadable") }
        do {
            try store.update { $0 = [MemorySnapshot.Spelling(heard: "new nick", spelling: "Nunik SPELLWORD", created: now, lastUsed: nil)] }
            _ = try memory.update { _ = $0.saveSnippet(name: "Sign off", text: "Regards") }
        } catch { check(false, "spelling save \(error)") }
        let file = folder.appendingPathComponent(MemoryStore.filename)
        let bytes = (try? Data(contentsOf: file)) ?? Data()
        check(!bytes.isEmpty && bytes.range(of: Data("SPELLWORD".utf8)) == nil && bytes.range(of: Data("vocabulary".utf8)) == nil, "spellings are not plain text on disk")
        check(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) == [MemoryStore.filename], "spellings leave no plain file")
        if case .success(let found) = store.load() { check(found.first?.created == now && found.count == 1, "spellings read back with their time") }
        else { check(false, "spellings unreadable") }
        check(memory.load().snippets.count == 1, "snippets share the file")
        check((try? memory.exportJSON()).map { String(decoding: $0, as: UTF8.self).contains("Nunik SPELLWORD") } == true, "the memory export includes spellings")

        // Saving a snippet later does not lose the spellings
        do { _ = try memory.update { _ = $0.saveSnippet(name: "Other", text: "x") } } catch { check(false, "second update") }
        if case .success(let found) = store.load() { check(found.count == 1, "other updates keep the spellings") }

        // Forget everything, spellings unticked: everything else goes, the spellings come back under a new key
        let firstKey = keys.stored
        do { try memory.forgetAll(keepingSpellings: true) } catch { check(false, "forget keeping spellings \(error)") }
        check(memory.load().snippets.isEmpty && memory.load().vocabulary.count == 1, "forget keeps only the spellings")
        check(keys.stored != nil && keys.stored != firstKey && keys.creates == 2, "the spellings are sealed under a new key")
        check(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) == [MemoryStore.filename], "no stale files after keeping spellings")

        // Spellings ticked: nothing is left, no file and no key
        do { try memory.forgetAll(keepingSpellings: false) } catch { check(false, "forget with spellings") }
        check(!FileManager.default.fileExists(atPath: file.path) && keys.stored == nil, "forget with spellings leaves no file and no key")
        check(memory.status == .available(exists: false), "empty after forgetting everything")

        // An unreadable file cannot honour "keep my spellings", so nothing is deleted
        do { try store.update { $0 = [MemorySnapshot.Spelling(heard: "blue jay", spelling: "Bluejay")] } } catch { check(false, "resave") }
        var damaged = (try? Data(contentsOf: file)) ?? Data()
        damaged[damaged.count / 2] ^= 0xFF
        try? damaged.write(to: file)
        do { try memory.forgetAll(keepingSpellings: true); check(false, "deleted a file whose spellings it could not keep") }
        catch { check(error as? MemoryStore.Failure == .unreadable, "keeping spellings refuses an unreadable file") }
        check((try? Data(contentsOf: file)) == damaged, "the unreadable file was left alone")
        do { try memory.forgetAll(keepingSpellings: false) } catch { check(false, "forget of damaged file") }
        check(!FileManager.default.fileExists(atPath: file.path), "forget with spellings still clears a damaged file")

        // Keychain unavailable: spellings are unavailable, never written as plain text
        let down = FakeKeys(); down.broken = true
        let blockedFolder = root.appendingPathComponent("spellings-blocked", isDirectory: true)
        let blocked = MemorySpellingStore(memory: MemoryStore(directory: blockedFolder, keys: down))
        if case .failure(let why) = blocked.load() { check(why == .unavailable, "a locked Keychain makes spellings unavailable") } else { check(false, "locked store loaded") }
        do { try blocked.update { $0 = [MemorySnapshot.Spelling(heard: "a b", spelling: "AB")] }; check(false, "saved with no key") }
        catch { check(error as? SpellingStoreFailure == .unavailable, "a locked Keychain refuses the save") }
        check(!FileManager.default.fileExists(atPath: blockedFolder.path), "a locked Keychain writes nothing")

        // The whole service over the real store type and a temporary legacy folder
        let legacyFolder = root.appendingPathComponent("legacy", isDirectory: true)
        try? FileManager.default.createDirectory(at: legacyFolder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let old = legacyFolder.appendingPathComponent(LegacySpellingFile.filename)
        FileManager.default.createFile(atPath: old.path, contents: Data("{\"entries\":[{\"heard\":\"new nick\",\"spelling\":\"Nunik\"}],\"version\":1}".utf8), attributes: [.posixPermissions: 0o600])
        let migrated = MemoryStore(directory: root.appendingPathComponent("spellings-moved", isDirectory: true), keys: FakeKeys())
        let service = SpellingService(directory: legacyFolder, store: MemorySpellingStore(memory: migrated))
        check(service.start(now: now).map(\.spelling) == ["Nunik"] && service.mode == .ready, "the service moves spellings into the encrypted store")
        check(!FileManager.default.fileExists(atPath: old.path) && migrated.load().vocabulary.count == 1, "the plain file is gone and the store holds the spelling")
        check(((try? Data(contentsOf: root.appendingPathComponent("spellings-moved/\(MemoryStore.filename)"))) ?? Data()).range(of: Data("Nunik".utf8)) == nil, "the moved spelling is not plain text on disk")
    }

    struct Crash: Error {}

    static func seeded(_ name: String, _ root: URL) -> (store: MemoryStore, keys: FakeKeys, folder: URL) {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        let keys = FakeKeys()
        let store = MemoryStore(directory: folder, keys: keys)
        do {
            try store.update { snapshot in
                _ = snapshot.saveSnippet(name: "Sign off", text: "Regards")
                _ = snapshot.saveSpelling(heard: "new nick", spelling: "Nunik")
            }
            if let meeting = sampleMeeting("Seed " + name) { try store.updateMeetings { _ = $0.add(meeting) } }
        } catch { check(false, "seed \(name) \(error)") }
        return (store, keys, folder)
    }

    /// Forget everything with the spellings kept must never lose them, whatever fails or stops part way.
    static func rotation(_ root: URL) {
        func reopened(_ folder: URL, _ keys: FakeKeys) -> MemoryStore { MemoryStore(directory: folder, keys: keys) }
        let fileName = MemoryStore.filename

        // The new key cannot be stored: nothing was destroyed and the call says so.
        var seed = seeded("rot-key", root)
        let before = (try? Data(contentsOf: seed.folder.appendingPathComponent(fileName))) ?? Data()
        seed.keys.failCreateNext = true
        do { try seed.store.forgetAll(keepingSpellings: true); check(false, "rotation succeeded without a new key") }
        catch { check(error as? MemoryStore.Failure == .unavailable, "a refused new key fails plainly") }
        check((try? Data(contentsOf: seed.folder.appendingPathComponent(fileName))) == before, "a refused new key leaves the file untouched")
        check(seed.store.load().vocabulary.count == 1 && seed.store.load().snippets.count == 1 && seed.keys.stored != nil, "a refused new key loses nothing")
        check(seed.store.loadMeetings().meetings.count == 1, "a refused new key leaves the saved meetings alone")

        // A crash or failure at each step: nothing is lost, and a reopened store still reads the spellings.
        let steps: [(String, MemoryStore.Step)] = [("new key stored", .nextKeyCreated), ("meetings removed", .meetingsRemoved), ("file written", .staged),
                                                    ("file renamed", .committed), ("key promoted", .promoted)]
        for (name, step) in steps {
            seed = seeded("rot-" + name.replacingOccurrences(of: " ", with: "-"), root)
            seed.store.stepHook = { if $0 == step { throw Crash() } }
            do { try seed.store.forgetAll(keepingSpellings: true); check(false, "no stop at \(name)") } catch { check(error is Crash, "stopped at \(name)") }
            let again = reopened(seed.folder, seed.keys)
            check(again.status == .available(exists: true), "readable after a stop with the \(name)")
            check(again.load().vocabulary.map(\.spelling) == ["Nunik"], "spellings survive a stop with the \(name)")
            let renamed = step == .committed || step == .promoted
            check(again.load().snippets.isEmpty == renamed, "the old content is gone only once the file was renamed (\(name))")
            // Saved meetings are always forgotten. They go before the swap, so no stop leaves a meetings file that no key opens.
            let meetingsStay = step == .nextKeyCreated
            check(again.hasSavedMeetings == meetingsStay, "meetings are removed before the swap (\(name))")
            check(again.meetingStatus != .unreadable, "no meetings file is left unreadable (\(name))")
            check(again.loadMeetings().meetings.count == (meetingsStay ? 1 : 0), "meetings readable or gone, never half (\(name))")
            check(((try? FileManager.default.contentsOfDirectory(atPath: seed.folder.path)) ?? []).filter { $0 != fileName && $0 != MemoryStore.meetingsFilename }.isEmpty, "no stray files after a stop with the \(name)")
            do { try again.update { _ = $0.saveSnippet(name: "After", text: "x") } } catch { check(false, "update after a stop at \(name)") }
            check(again.load().vocabulary.count == 1 && again.load().snippets.contains { $0.name == "After" }, "still works after a stop with the \(name)")
        }

        // The promotion cannot finish: the file is already the new one and opens through the second name.
        seed = seeded("rot-promote", root)
        seed.keys.failPromote = true
        do { try seed.store.forgetAll(keepingSpellings: true) } catch { check(false, "a failed tidy-up failed the forget \(error)") }
        check(seed.keys.next != nil && reopened(seed.folder, seed.keys).load().vocabulary.count == 1, "spellings open through the second key")
        check(reopened(seed.folder, seed.keys).load().snippets.isEmpty, "everything else was forgotten")
        // A leftover second key: the next rotation settles it first rather than replacing the key the file needs.
        seed.keys.failPromote = false
        do { try reopened(seed.folder, seed.keys).forgetAll(keepingSpellings: true) } catch { check(false, "second rotation \(error)") }
        check(seed.keys.next == nil && reopened(seed.folder, seed.keys).load().vocabulary.map(\.spelling) == ["Nunik"], "a leftover second key is settled and the spellings survive another rotation")

        // Saved meetings are read with either key, like the memory file.
        seed = seeded("rot-meetings-next", root)
        seed.keys.next = seed.keys.stored
        seed.keys.stored = nil
        check(reopened(seed.folder, seed.keys).loadMeetings().meetings.count == 1 && reopened(seed.folder, seed.keys).meetingStatus == .available(exists: true), "saved meetings open with the second key")

        // The end state of a clean run
        seed = seeded("rot-clean", root)
        let oldKey = seed.keys.stored
        do { try seed.store.forgetAll(keepingSpellings: true) } catch { check(false, "clean rotation") }
        check(seed.keys.next == nil && seed.keys.stored != nil && seed.keys.stored != oldKey, "the new key is the primary and the old one is gone")
        check(seed.store.load().vocabulary.count == 1 && seed.store.load().snippets.isEmpty, "only the spellings remain")
        check(!seed.store.hasSavedMeetings && seed.store.meetingStatus == .available(exists: false), "saved meetings were forgotten with the rotation")
        do { try seed.store.updateMeetings { _ = $0.add(sampleMeeting("After rotation")!) } } catch { check(false, "meetings save after rotation") }
        check(seed.store.loadMeetings().meetings.count == 1 && seed.store.load().vocabulary.count == 1, "both files work under the new key")
        // A leftover second key from an earlier failure is replaced, never trusted
        seed.keys.next = SymmetricKey(size: .bits256)
        check(seed.store.load().vocabulary.count == 1, "a stray second key does not stop the file opening")

        // Forgetting with the spellings ticked removes both keys
        seed = seeded("rot-all", root)
        seed.keys.next = SymmetricKey(size: .bits256)
        do { try seed.store.forgetAll(keepingSpellings: false) } catch { check(false, "forget all") }
        check(seed.keys.stored == nil && seed.keys.next == nil && !FileManager.default.fileExists(atPath: seed.folder.appendingPathComponent(fileName).path), "forget all leaves no file and no key")
    }

    /// Two copies of the app over one data folder, with the real file lock.
    static func twoCopies(_ root: URL) {
        let folder = root.appendingPathComponent("two", isDirectory: true)
        let keys = FakeKeys()
        let one = MemoryStore(directory: folder, keys: keys)
        let two = MemoryStore(directory: folder, keys: keys)
        let legacy = root.appendingPathComponent("two-legacy", isDirectory: true)
        let first = SpellingService(directory: legacy, store: MemorySpellingStore(memory: one))
        let second = SpellingService(directory: legacy, store: MemorySpellingStore(memory: two))
        var a = Vocabulary()
        for entry in first.start() { a.put(entry) }
        var b = Vocabulary()
        for entry in second.start() { b.put(entry) }
        a.put(Vocabulary.Entry(heard: "new nick", spelling: "Nunik", saved: true)!)
        b.put(Vocabulary.Entry(heard: "blue jay", spelling: "Bluejay", saved: true)!)
        do { try first.save(a); try second.save(b) } catch { check(false, "two copies save \(error)") }
        check(Set(one.load().vocabulary.map(\.heard)) == ["new nick", "blue jay"], "a save in one copy keeps the other's addition")
        check(first.forgetSaved(), "one copy forgets")
        b.put(Vocabulary.Entry(heard: "proxy", spelling: "Proxa", saved: true)!)
        do { try second.save(b) } catch { check(false, "save after forget \(error)") }
        check(two.load().vocabulary.map(\.heard) == ["proxy"], "forgotten spellings stay forgotten")
        check(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) == [MemoryStore.filename], "the lock file is not in the memory folder")

        // A copy that holds the lock for too long gives a plain refusal, not a hang or a lost write.
        let fd = open(root.appendingPathComponent(".memory.lock").path, O_RDWR | O_CREAT, 0o600)
        check(fd >= 0 && flock(fd, LOCK_EX) == 0, "test holds the lock")
        let started = Date()
        do { try one.update { _ = $0.saveSnippet(name: "x", text: "y") }; check(false, "wrote while locked") }
        catch { check(error as? MemoryStore.Failure == .busy, "a held lock is a busy refusal") }
        check(Date().timeIntervalSince(started) < 10, "the wait is bounded")
        do { try one.updateMeetings { _ = $0.add(sampleMeeting("Locked")!) }; check(false, "meeting saved while locked") }
        catch { check(error as? MemoryStore.Failure == .busy, "the meetings file takes the same lock") }
        b.put(Vocabulary.Entry(heard: "star fish", spelling: "Starfish", saved: true)!)
        do { try second.save(b); check(false, "saved while locked") } catch { check(error as? SpellingRefusal == .busy, "the person is told another copy is busy") }
        flock(fd, LOCK_UN)
        close(fd)
        do { try second.save(b) } catch { check(false, "save after release \(error)") }
    }

    static func login() {
        let fake = FakeLogin()
        var item = LoginItem(service: fake, checkMode: false)
        check(item.state == .off && fake.box.registers == 0, "off by default, nothing registered by reading")
        check((try? item.set(true)) == .on && fake.box.registers == 1, "register on request")
        check((try? item.set(true)) == .on && fake.box.registers == 1, "no double register")
        check((try? item.set(false)) == .off && fake.box.unregisters == 1, "unregister on request")
        check((try? item.set(false)) == .off && fake.box.unregisters == 1, "no double unregister")
        fake.box.approval = true
        check((try? item.set(true)) == .requiresApproval, "approval state is read back, not assumed on")
        // The UI toggles with set(!state.switchIsOn). Waiting for approval shows on, so a flip withdraws it.
        check(item.state == .requiresApproval && item.state.switchIsOn && item.state.offersSettingsButton, "pending approval shows on with a settings button")
        let unregistersBefore = fake.box.unregisters
        check((try? item.set(!item.state.switchIsOn)) == .off && fake.box.unregisters == unregistersBefore + 1, "flipping a pending item off unregisters it")
        item.openSettings()
        check(fake.box.opened == 1, "settings button opens Login Items")
        // Not found before the first registration still allows an attempt and shows the real result
        fake.box.state = .notFound
        check(item.state.canChange && (try? item.set(true)) == .requiresApproval && fake.box.registers >= 2, "an attempt from not found registers and reads the result back")
        fake.box.state = .off; fake.box.approval = false
        fake.box.fail = true
        do { _ = try item.set(true); check(false, "failure hidden") } catch { check(error as? LoginItem.Failure == .system, "failure surfaced") }
        item = LoginItem(service: fake, checkMode: true)
        let before = fake.box.registers
        do { _ = try item.set(true); check(false, "registered in check mode") } catch { check(error as? LoginItem.Failure == .blockedInCheckMode, "check mode refuses") }
        check(fake.box.registers == before, "check mode never registers")
        check(LoginItem(service: FakeLogin()).checkMode, "under --check a login item refuses to register by default")
        check(Memory.shared == nil, "the shared real-path store is off under --check")
    }
}
