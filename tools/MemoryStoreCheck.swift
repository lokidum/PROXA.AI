import CryptoKit
import Foundation

/// Fake key holder. Never touches the real Keychain.
final class FakeKeys: MemoryKeyProvider {
    var stored: SymmetricKey?
    var broken = false
    var creates = 0
    var location: String? { stored == nil ? nil : "test key" }
    func key(create: Bool) throws -> SymmetricKey? {
        if broken { throw MemoryKeyFailure.unavailable(-1) }
        if stored == nil && create { stored = SymmetricKey(size: .bits256); creates += 1 }
        return stored
    }
    func deleteKey() throws { if broken { throw MemoryKeyFailure.unavailable(-1) }; stored = nil }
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
        login()
        print("\(checks) memory and login item checks passed")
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
