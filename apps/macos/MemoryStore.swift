import CryptoKit
import Darwin
import Foundation
import Security

/// Supplies the AES key. The real one lives in the Keychain. Tests inject their own, so no test ever
/// touches the real Keychain.
protocol MemoryKeyProvider {
    /// The key, or nil when none exists and `create` is false. Throws when the Keychain cannot be used.
    func key(create: Bool) throws -> SymmetricKey?
    /// Removes the key. Missing is not an error.
    func deleteKey() throws
}

enum MemoryKeyFailure: Error { case unavailable(OSStatus), malformed }

/// One generic-password item holding 32 random bytes. It is never written to disk, never logged and
/// never exported. This device only, readable while the Mac is unlocked.
struct KeychainMemoryKey: MemoryKeyProvider {
    var service = "co.nunik.proxa.local.memory"
    var account = "memory-key-v1"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    func key(create: Bool) throws -> SymmetricKey? {
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &item)
        if status == errSecSuccess {
            guard let data = item as? Data, data.count == 32 else { throw MemoryKeyFailure.malformed }
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else { throw MemoryKeyFailure.unavailable(status) }
        guard create else { return nil }
        let fresh = SymmetricKey(size: .bits256)
        var add = query
        add[kSecValueData as String] = fresh.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        add[kSecAttrLabel as String] = "Proxa memory key"
        let result = SecItemAdd(add as CFDictionary, nil)
        guard result == errSecSuccess else { throw MemoryKeyFailure.unavailable(result) }
        return fresh
    }

    func deleteKey() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw MemoryKeyFailure.unavailable(status) }
    }
}

/// One encrypted local file for what the person asked Proxa to remember. No plain text fallback:
/// when the Keychain is unavailable the store is empty and says so.
final class MemoryStore: @unchecked Sendable {
    enum Status: Equatable {
        /// Usable. `exists` says whether a file is present.
        case available(exists: Bool)
        /// The Keychain could not be used. The store is empty and refuses to save.
        case unavailable
        /// A file exists but cannot be read with this key, or is damaged. Nothing is overwritten.
        case unreadable
        /// The file was written by a newer Proxa. It is left alone.
        case newer(Int)
    }

    enum Failure: Error, Equatable { case unavailable, unreadable, newer, invalid, io }

    let directory: URL
    private let keys: MemoryKeyProvider
    private let lock = NSLock()
    static let filename = "memory.bin"
    /// Bound into every record so a file cannot be swapped for another kind of record.
    private static let context = Data("co.nunik.proxa.memory.v1".utf8)

    init(directory: URL, keys: MemoryKeyProvider) {
        self.directory = directory
        self.keys = keys
    }

    private var file: URL { directory.appendingPathComponent(Self.filename) }

    private enum Read { case none, memory(MemorySnapshot), failed(Failure) }

    private func read() -> Read {
        guard let data = try? Data(contentsOf: file) else {
            return FileManager.default.fileExists(atPath: file.path) ? .failed(.io) : .none
        }
        let key: SymmetricKey
        do {
            guard let found = try keys.key(create: false) else { return .failed(.unreadable) }
            key = found
        } catch { return .failed(.unavailable) }
        guard let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key, authenticating: Self.context) else { return .failed(.unreadable) }
        switch MemoryCodec.decode(plain) {
        case .memory(let snapshot): return .memory(snapshot)
        case .newerVersion: return .failed(.newer)
        case .invalid: return .failed(.unreadable)
        }
    }

    var status: Status {
        lock.lock(); defer { lock.unlock() }
        switch read() {
        case .none:
            // No file yet. Probe the Keychain without creating anything.
            do { _ = try keys.key(create: false); return .available(exists: false) } catch { return .unavailable }
        case .memory: return .available(exists: true)
        case .failed(.unavailable): return .unavailable
        case .failed(.newer): return .newer(MemoryCodec.version + 1)
        case .failed: return .unreadable
        }
    }

    /// What is remembered. Empty when nothing is saved or the store cannot be read. Check `status`
    /// to tell those apart.
    func load() -> MemorySnapshot {
        lock.lock(); defer { lock.unlock() }
        if case .memory(let snapshot) = read() { return snapshot }
        return .empty
    }

    /// Replaces the stored memory. Refuses rather than overwrite a file it cannot read.
    func save(_ snapshot: MemorySnapshot) throws {
        lock.lock(); defer { lock.unlock() }
        try writeLocked(snapshot)
    }

    private func writeLocked(_ snapshot: MemorySnapshot) throws {
        switch read() {
        case .none, .memory: break
        case .failed(let failure): throw failure
        }
        guard let plain = MemoryCodec.encode(snapshot) else { throw Failure.invalid }
        let key: SymmetricKey
        do {
            guard let made = try keys.key(create: true) else { throw Failure.unavailable }
            key = made
        } catch { throw Failure.unavailable }
        guard let sealed = try? AES.GCM.seal(plain, using: key, authenticating: Self.context).combined else { throw Failure.io }
        try write(sealed)
    }

    /// Read, change, write. The change is discarded if it leaves an invalid record.
    @discardableResult
    func update(_ change: (inout MemorySnapshot) -> Void) throws -> MemorySnapshot {
        lock.lock(); defer { lock.unlock() }
        var snapshot: MemorySnapshot
        switch read() {
        case .none: snapshot = .empty
        case .memory(let found): snapshot = found
        case .failed(let failure): throw failure
        }
        change(&snapshot)
        try writeLocked(snapshot)
        return snapshot
    }

    /// Readable JSON of everything remembered. Never contains the key.
    func exportJSON() throws -> Data {
        lock.lock(); defer { lock.unlock() }
        switch read() {
        case .none: guard let data = MemoryCodec.exportJSON(.empty) else { throw Failure.invalid }; return data
        case .memory(let snapshot): guard let data = MemoryCodec.exportJSON(snapshot) else { throw Failure.invalid }; return data
        case .failed(let failure): throw failure
        }
    }

    /// Forget everything: deletes the file, then the key. Works even when the file cannot be read.
    func forgetAll() throws {
        lock.lock(); defer { lock.unlock() }
        if FileManager.default.fileExists(atPath: file.path) {
            do { try FileManager.default.removeItem(at: file) } catch { throw Failure.io }
        }
        do { try keys.deleteKey() } catch { throw Failure.unavailable }
    }

    private func write(_ bytes: Data) throws {
        let files = FileManager.default
        guard directory.isFileURL, !directory.path.utf8.contains(0) else { throw Failure.io }
        if mkdir(directory.path, 0o700) != 0 && errno != EEXIST {
            // Intermediate folders may be missing. Create them privately.
            do { try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            catch { throw Failure.io }
        }
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw Failure.io }
        let temporary = directory.appendingPathComponent(".memory-" + UUID().uuidString)
        let out = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard out >= 0 else { throw Failure.io }
        defer { close(out); unlink(temporary.path) }
        let handle = FileHandle(fileDescriptor: out, closeOnDealloc: false)
        do { try handle.write(contentsOf: bytes); try handle.synchronize() } catch { throw Failure.io }
        guard rename(temporary.path, file.path) == 0 else { throw Failure.io }
    }
}

/// The app's one memory store, in Application Support beside the saved spellings. Created on first
/// use and never in a diagnostic or command-line check launch.
enum Memory {
    static let shared: MemoryStore? = {
        guard !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return MemoryStore(directory: support.appendingPathComponent("co.nunik.proxa.local", isDirectory: true)
            .appendingPathComponent("memory", isDirectory: true), keys: KeychainMemoryKey())
    }()
}

/// Routines through the memory store. Saving is always the person's choice (see `RoutineSaveOffer`).
struct RoutineStore {
    let memory: MemoryStore

    func book() -> RoutineBook { memory.load().routineBook }
    func stored() -> [StoredRoutine] { memory.load().routines }

    @discardableResult func save(_ routine: Routine) throws -> Bool {
        var saved = false
        try memory.update { saved = $0.saveRoutine(routine) }
        return saved
    }

    @discardableResult func remove(named name: String) throws -> Bool {
        var removed = false
        try memory.update { removed = $0.removeRoutine(named: name) }
        return removed
    }

    /// Whether the next replay of this routine must be reviewed first. Unknown routines count as needing it.
    func needsReview(_ name: String) -> Bool {
        let key = PackText.normalised(name)
        return stored().first { PackText.normalised($0.routine.name) == key }?.needsReview ?? true
    }

    /// Call once a reviewed replay has completed.
    @discardableResult func markReplayed(_ name: String) throws -> Bool {
        var marked = false
        try memory.update { marked = $0.markReplayed(name) }
        return marked
    }
}
