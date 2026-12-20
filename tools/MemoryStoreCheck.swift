import CryptoKit
import Foundation

/// Fake key holder. Never touches the real Keychain.
final class FakeKeys: MemoryKeyProvider {
    var stored: SymmetricKey?
    var broken = false
    var creates = 0
    func key(create: Bool) throws -> SymmetricKey? {
        if broken { throw MemoryKeyFailure.unavailable(-1) }
        if stored == nil && create { stored = SymmetricKey(size: .bits256); creates += 1 }
        return stored
    }
    func deleteKey() throws { if broken { throw MemoryKeyFailure.unavailable(-1) }; stored = nil }
}

struct FakeLogin: LoginItemService {
    final class Box { var state = LoginItemState.off; var registers = 0; var unregisters = 0; var approval = false; var fail = false }
    let box = Box()
    var state: LoginItemState { box.state }
    func register() throws {
        if box.fail { throw LoginItem.Failure.system }
        box.registers += 1
        box.state = box.approval ? .requiresApproval : .on
    }
    func unregister() throws { box.unregisters += 1; box.state = .off }
}

@main enum MemoryStoreCheck {
    static var checks = 0
    static func check(_ ok: Bool, _ name: String) {
        guard ok else { FileHandle.standardError.write(Data("FAILED: \(name)\n".utf8)); exit(1) }
        checks += 1
    }

    static func main() {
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
            let saved = try store.update { $0.saveSnippet(name: "Sign off", text: "Kind regards, Alex SECRETWORD"); _ = $0.setPreference("rate", "slow") }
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
        check(again.load().preferences == ["rate": "slow"], "a second store with the same key reads it")

        // Tamper and wrong key
        var tampered = bytes
        tampered[tampered.count / 2] ^= 0xFF
        try? tampered.write(to: file)
        check(store.status == .unreadable && store.load().isEmpty, "tampered file is unreadable and loads empty")
        do { try store.save(.empty); check(false, "overwrote an unreadable file") } catch { check(error as? MemoryStore.Failure == .unreadable, "refuses to overwrite unreadable file") }
        check((try? Data(contentsOf: file)) == tampered, "unreadable file left untouched")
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

        // Newer version is left alone
        do {
            let key = SymmetricKey(size: .bits256); keys.stored = key
            let future = Data("{\"version\":9,\"memory\":{}}".utf8)
            let sealed = try AES.GCM.seal(future, using: key, authenticating: Data("co.nunik.proxa.memory.v1".utf8)).combined!
            try sealed.write(to: file)
            check({ if case .newer = store.status { return true } else { return false } }(), "newer file reported")
            do { try store.save(.empty); check(false, "overwrote newer file") } catch { check(error as? MemoryStore.Failure == .newer, "newer file is not overwritten") }
            try store.forgetAll()
        } catch { check(false, "newer test setup \(error)") }

        // Keychain unavailable: empty, unavailable, never plain text
        let down = FakeKeys(); down.broken = true
        let blocked = MemoryStore(directory: root.appendingPathComponent("blocked", isDirectory: true), keys: down)
        check(blocked.status == .unavailable && blocked.load().isEmpty, "unavailable Keychain reports unavailable and stays empty")
        do { try blocked.update { _ = $0.saveSnippet(name: "x", text: "y") }; check(false, "saved without a key") }
        catch { check(error as? MemoryStore.Failure == .unavailable, "save refused without a key") }
        check(!FileManager.default.fileExists(atPath: root.appendingPathComponent("blocked").path), "nothing written when unavailable")
        do { try blocked.forgetAll(); check(false, "forget claimed success") } catch { check(true, "forget reports a Keychain failure") }
        // An invalid update is discarded
        let guarded = MemoryStore(directory: root.appendingPathComponent("guarded"), keys: FakeKeys())
        do { try guarded.update { $0.snippets.append(.init(name: "Bad", text: "a\u{202E}b")) }; check(false, "saved invalid record") }
        catch { check(error as? MemoryStore.Failure == .invalid, "invalid record refused") }

        // Routines
        let routines = RoutineStore(memory: guarded)
        let routine = Routine.record(name: "Format", bundle: nil, host: nil,
                                     turns: [(.press, "button:Bold", nil, []), (.press, "button:Italic", nil, [])])!
        check((try? routines.save(routine)) == true && routines.book().find("format") != nil, "routine persisted")
        check(routines.needsReview("Format") && routines.needsReview("unknown"), "first replay is reviewed")
        check((try? routines.markReplayed("format")) == true && !routines.needsReview("Format"), "reviewed once, then not")
        check((try? routines.save(routine)) == true && routines.needsReview("Format"), "re-saving resets review")
        check((try? routines.remove(named: "FORMAT")) == true && routines.book().routines.isEmpty, "routine removed")
        check(MemoryStore(directory: root.appendingPathComponent("guarded"), keys: FakeKeys()).status == .unreadable, "a different key cannot read it")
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
        check(!LoginItemState.requiresApproval.switchIsOn, "pending approval shows off")
        check((try? item.set(false)) == .off, "can withdraw a pending item")
        fake.box.fail = true
        do { _ = try item.set(true); check(false, "failure hidden") } catch { check(error as? LoginItem.Failure == .system, "failure surfaced") }
        item = LoginItem(service: fake, checkMode: true)
        let before = fake.box.registers
        do { _ = try item.set(true); check(false, "registered in check mode") } catch { check(error as? LoginItem.Failure == .blockedInCheckMode, "check mode refuses") }
        check(fake.box.registers == before, "check mode never registers")
        check(LoginItem().checkMode == CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") }, "real wrapper follows the launch arguments")
        check(Memory.shared != nil || CommandLine.arguments.count > 1, "shared store exists only outside check launches")
    }
}
