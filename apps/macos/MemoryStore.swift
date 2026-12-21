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
    /// Where the key lives now, in plain words, or nil before one exists or has been read.
    var location: String? { get }
}

enum MemoryKeyFailure: Error { case unavailable(OSStatus), malformed }

/// One generic-password item holding 32 random bytes. It is never written to disk, never logged and
/// never exported.
///
/// The data protection keychain is tried first, because it enforces the accessibility class (this device
/// only, readable while unlocked). A build without a keychain access group, such as an ad hoc signed one,
/// gets errSecMissingEntitlement from it. Only then does the key fall back to the legacy login keychain,
/// where kSecAttrAccessible is not enforced and access follows the login keychain and the app's identity.
/// `location` says which one is in use. There is no disk fallback and the item is never synchronizable.
final class KeychainMemoryKey: MemoryKeyProvider, @unchecked Sendable {
    static let dataProtectionName = "data protection keychain"
    static let loginName = "login keychain (this build cannot use the data protection keychain)"

    private let service = "co.nunik.proxa.local.memory"
    private let account = "memory-key-v1"
    private let lock = NSLock()
    private var used: String?
    private var protectionUnavailable = false

    var location: String? { lock.lock(); defer { lock.unlock() }; return used }

    private func query(protected: Bool) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
        if protected { q[kSecUseDataProtectionKeychain as String] = true }
        return q
    }

    private func read(protected: Bool) throws -> SymmetricKey? {
        var q = query(protected: protected)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecSuccess {
            guard let data = item as? Data, data.count == 32 else { throw MemoryKeyFailure.malformed }
            used = protected ? Self.dataProtectionName : Self.loginName
            return SymmetricKey(data: data)
        }
        if status == errSecItemNotFound { return nil }
        if protected && status == errSecMissingEntitlement { protectionUnavailable = true; return nil }
        throw MemoryKeyFailure.unavailable(status)
    }

    func key(create: Bool) throws -> SymmetricKey? {
        lock.lock(); defer { lock.unlock() }
        if !protectionUnavailable, let found = try read(protected: true) { return found }
        if let found = try read(protected: false) { return found }
        guard create else { return nil }
        let fresh = SymmetricKey(size: .bits256)
        let bytes = fresh.withUnsafeBytes { Data($0) }
        if !protectionUnavailable {
            var add = query(protected: true)
            add[kSecValueData as String] = bytes
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            add[kSecAttrLabel as String] = "Proxa memory key"
            let result = SecItemAdd(add as CFDictionary, nil)
            if result == errSecSuccess { used = Self.dataProtectionName; return fresh }
            guard result == errSecMissingEntitlement else { throw MemoryKeyFailure.unavailable(result) }
            protectionUnavailable = true
        }
        var add = query(protected: false)
        add[kSecValueData as String] = bytes
        add[kSecAttrLabel as String] = "Proxa memory key"
        let result = SecItemAdd(add as CFDictionary, nil)
        guard result == errSecSuccess else { throw MemoryKeyFailure.unavailable(result) }
        used = Self.loginName
        return fresh
    }

    func deleteKey() throws {
        lock.lock(); defer { lock.unlock() }
        for protected in [true, false] {
            let status = SecItemDelete(query(protected: protected) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound || (protected && status == errSecMissingEntitlement)
            else { throw MemoryKeyFailure.unavailable(status) }
        }
        used = nil
    }
}

/// One encrypted local file for what the person asked Proxa to remember. No plain text fallback:
/// when the Keychain is unavailable the store is empty and says so.
///
/// File layout: a plain header (magic and format version, see `MemoryFileHeader`) then an AES.GCM sealed box.
/// The header is authenticated data, so it cannot be changed without failing decryption.
final class MemoryStore: @unchecked Sendable {
    enum Status: Equatable {
        /// Usable. `exists` says whether a file is present.
        case available(exists: Bool)
        /// The Keychain or the folder cannot be used. The store is empty and refuses to save.
        case unavailable(reason: String)
        /// A file exists but cannot be read with this key, or is damaged. Nothing is overwritten.
        case unreadable
        /// The file was written by a newer Proxa, format version given. It is left alone.
        case newer(Int)
    }

    enum Failure: Error, Equatable { case unavailable, unreadable, newer, invalid, io }

    let directory: URL
    private let keys: MemoryKeyProvider
    private let lock = NSLock()
    static let filename = "memory.bin"
    /// Saved meetings are their own kind of record in the same store: a separate sealed file, the same key, its
    /// own header and its own bound context, so neither file can be swapped for the other.
    static let meetingsFilename = "meetings.bin"
    private static let temporaryPrefix = ".memory-"
    /// Bound into every record, with the header, so a file cannot be swapped for another kind of record.
    private static let context = Data("co.nunik.proxa.memory".utf8)
    private static let meetingsContext = Data("co.nunik.proxa.meetings".utf8)

    init(directory: URL, keys: MemoryKeyProvider) {
        self.directory = directory
        self.keys = keys
    }

    /// Where the key lives now, for Settings.
    var keyLocation: String? { keys.location }

    private var file: URL { directory.appendingPathComponent(Self.filename) }
    private var meetingsFile: URL { directory.appendingPathComponent(Self.meetingsFilename) }

    private enum Read { case none, memory(MemorySnapshot), failed(Failure), newer(Int) }

    /// Why the folder cannot be used, or nil. A folder owned by this person with loose permissions is fine:
    /// it is tightened when saving.
    private func folderProblem() -> String? {
        var info = stat()
        guard lstat(directory.path, &info) == 0 else { return errno == ENOENT ? nil : "The memory folder cannot be read." }
        guard info.st_mode & S_IFMT == S_IFDIR else { return "The memory folder is not a plain folder." }
        guard info.st_uid == geteuid() else { return "The memory folder belongs to another user." }
        return nil
    }

    private func read() -> Read {
        var info = stat()
        guard lstat(file.path, &info) == 0 else { return errno == ENOENT ? .none : .failed(.io) }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_size <= MemoryFileHeader.maxFileBytes,
              let data = try? Data(contentsOf: file) else { return .failed(.io) }
        let body: Data
        switch MemoryFileHeader.parse(data) {
        case .invalid: return .failed(.unreadable)
        case .newer(let version): return .newer(version)
        case .supported(let found): body = found
        }
        let key: SymmetricKey
        do {
            guard let found = try keys.key(create: false) else { return .failed(.unreadable) }
            key = found
        } catch { return .failed(.unavailable) }
        guard let box = try? AES.GCM.SealedBox(combined: body),
              let plain = try? AES.GCM.open(box, using: key, authenticating: MemoryFileHeader.current + Self.context)
        else { return .failed(.unreadable) }
        switch MemoryCodec.decode(plain) {
        case .memory(let snapshot): return .memory(snapshot)
        case .newerVersion(let version): return .newer(version)
        case .invalid: return .failed(.unreadable)
        }
    }

    var status: Status {
        lock.lock(); defer { lock.unlock() }
        if let problem = folderProblem() { return .unavailable(reason: problem) }
        switch read() {
        case .none:
            // No file yet. Probe the Keychain without creating anything.
            do { _ = try keys.key(create: false); return .available(exists: false) }
            catch { return .unavailable(reason: "The Keychain cannot be used.") }
        case .memory: return .available(exists: true)
        case .newer(let version): return .newer(version)
        case .failed(.unavailable): return .unavailable(reason: "The Keychain cannot be used.")
        case .failed: return .unreadable
        }
    }

    /// What is remembered. Empty when nothing is saved or the store cannot be read. Check `status`
    /// to tell those apart.
    func load() -> MemorySnapshot {
        lock.lock(); defer { lock.unlock() }
        if folderProblem() == nil, case .memory(let snapshot) = read() { return snapshot }
        return .empty
    }

    /// Replaces the stored memory. Refuses rather than overwrite a file it cannot read.
    func save(_ snapshot: MemorySnapshot) throws {
        lock.lock(); defer { lock.unlock() }
        try writeLocked(snapshot)
    }

    private func writeLocked(_ snapshot: MemorySnapshot) throws {
        guard folderProblem() == nil else { throw Failure.unavailable }
        switch read() {
        case .none, .memory: break
        case .newer: throw Failure.newer
        case .failed(let failure): throw failure
        }
        guard let plain = MemoryCodec.encode(snapshot) else { throw Failure.invalid }
        let key: SymmetricKey
        do {
            guard let made = try keys.key(create: true) else { throw Failure.unavailable }
            key = made
        } catch { throw Failure.unavailable }
        guard let sealed = try? AES.GCM.seal(plain, using: key, authenticating: MemoryFileHeader.current + Self.context).combined
        else { throw Failure.io }
        try write(MemoryFileHeader.current + sealed)
    }

    /// Read, change, write. The change is discarded if it leaves an invalid record.
    @discardableResult
    func update(_ change: (inout MemorySnapshot) -> Void) throws -> MemorySnapshot {
        lock.lock(); defer { lock.unlock() }
        guard folderProblem() == nil else { throw Failure.unavailable }
        var snapshot: MemorySnapshot
        switch read() {
        case .none: snapshot = .empty
        case .memory(let found): snapshot = found
        case .newer: throw Failure.newer
        case .failed(let failure): throw failure
        }
        change(&snapshot)
        try writeLocked(snapshot)
        return snapshot
    }

    // MARK: Saved meetings (their own kind, never plain files)

    private enum MeetingsRead { case none, archive(MeetingArchive), failed(Failure), newer(Int) }

    private func readMeetings() -> MeetingsRead {
        var info = stat()
        guard lstat(meetingsFile.path, &info) == 0 else { return errno == ENOENT ? .none : .failed(.io) }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_size <= MeetingFileHeader.maxFileBytes,
              let data = try? Data(contentsOf: meetingsFile) else { return .failed(.io) }
        let body: Data
        switch MeetingFileHeader.parse(data) {
        case .invalid: return .failed(.unreadable)
        case .newer(let version): return .newer(version)
        case .supported(let found): body = found
        }
        let key: SymmetricKey
        do {
            guard let found = try keys.key(create: false) else { return .failed(.unreadable) }
            key = found
        } catch { return .failed(.unavailable) }
        guard let box = try? AES.GCM.SealedBox(combined: body),
              let plain = try? AES.GCM.open(box, using: key, authenticating: MeetingFileHeader.current + Self.meetingsContext)
        else { return .failed(.unreadable) }
        switch MeetingArchiveCodec.decode(plain) {
        case .archive(let archive): return .archive(archive)
        case .newerVersion(let version): return .newer(version)
        case .invalid: return .failed(.unreadable)
        }
    }

    /// True when a saved meetings file is on disk. Looks at the folder only, so it never asks the Keychain.
    var hasSavedMeetings: Bool {
        lock.lock(); defer { lock.unlock() }
        var info = stat()
        return lstat(meetingsFile.path, &info) == 0
    }

    var meetingStatus: Status {
        lock.lock(); defer { lock.unlock() }
        if let problem = folderProblem() { return .unavailable(reason: problem) }
        switch readMeetings() {
        case .none:
            do { _ = try keys.key(create: false); return .available(exists: false) }
            catch { return .unavailable(reason: "The Keychain cannot be used.") }
        case .archive: return .available(exists: true)
        case .newer(let version): return .newer(version)
        case .failed(.unavailable): return .unavailable(reason: "The Keychain cannot be used.")
        case .failed: return .unreadable
        }
    }

    /// The saved meetings. Empty when there are none or they cannot be read. Check `meetingStatus` to tell
    /// those apart.
    func loadMeetings() -> MeetingArchive {
        lock.lock(); defer { lock.unlock() }
        if folderProblem() == nil, case .archive(let archive) = readMeetings() { return archive }
        return .empty
    }

    /// Read, change, write. The change may throw to stop without writing. Refuses rather than overwrite a
    /// file it cannot read or one from a newer Proxa, and writes nothing at all when there is no key.
    @discardableResult
    func updateMeetings(_ change: (inout MeetingArchive) throws -> Void) throws -> MeetingArchive {
        lock.lock(); defer { lock.unlock() }
        guard folderProblem() == nil else { throw Failure.unavailable }
        var archive: MeetingArchive
        switch readMeetings() {
        case .none: archive = .empty
        case .archive(let found): archive = found
        case .newer: throw Failure.newer
        case .failed(let failure): throw failure
        }
        try change(&archive)
        guard let plain = MeetingArchiveCodec.encode(archive) else { throw Failure.invalid }
        let key: SymmetricKey
        do {
            guard let made = try keys.key(create: true) else { throw Failure.unavailable }
            key = made
        } catch { throw Failure.unavailable }
        let header = MeetingFileHeader.current
        guard let sealed = try? AES.GCM.seal(plain, using: key, authenticating: header + Self.meetingsContext).combined
        else { throw Failure.io }
        try write(header + sealed, to: meetingsFile)
        return archive
    }

    /// Readable JSON of everything remembered. Not encrypted. Never contains the key.
    func exportJSON() throws -> Data {
        lock.lock(); defer { lock.unlock() }
        switch read() {
        case .none: guard let data = MemoryCodec.exportJSON(.empty) else { throw Failure.invalid }; return data
        case .memory(let snapshot): guard let data = MemoryCodec.exportJSON(snapshot) else { throw Failure.invalid }; return data
        case .newer: throw Failure.newer
        case .failed(let failure): throw failure
        }
    }

    /// Writes an export the person chose to save, readable by them alone (mode 600), replacing any older
    /// file at that path including its looser permissions.
    static func writeExport(_ data: Data, to url: URL) throws {
        let fd = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw Failure.io }
        defer { close(fd) }
        guard fchmod(fd, 0o600) == 0 else { throw Failure.io }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        do { try handle.write(contentsOf: data); try handle.synchronize() } catch { throw Failure.io }
    }

    /// Forget everything in this store: deletes the memory file and the saved meetings file, any stale temporary files, then the key. Works even
    /// when the file cannot be read. It does not touch saved spellings or activity history.
    func forgetAll() throws {
        lock.lock(); defer { lock.unlock() }
        let files = FileManager.default
        for target in [file, meetingsFile] where files.fileExists(atPath: target.path) {
            do { try files.removeItem(at: target) } catch { throw Failure.io }
        }
        for name in (try? files.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasPrefix(Self.temporaryPrefix) {
            try? files.removeItem(at: directory.appendingPathComponent(name))
        }
        do { try keys.deleteKey() } catch { throw Failure.unavailable }
    }

    private func write(_ bytes: Data) throws { try write(bytes, to: file) }

    private func write(_ bytes: Data, to target: URL) throws {
        let files = FileManager.default
        guard directory.isFileURL, !directory.path.utf8.contains(0) else { throw Failure.io }
        var probe = stat()
        if lstat(directory.path, &probe) != 0 {
            do { try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            catch { throw Failure.io }
        }
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid() else { throw Failure.unavailable }
        // A folder this person owns but left loose is tightened rather than leaving every save to fail.
        if info.st_mode & 0o077 != 0, chmod(directory.path, 0o700) != 0 { throw Failure.unavailable }
        let temporary = directory.appendingPathComponent(Self.temporaryPrefix + UUID().uuidString)
        let out = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard out >= 0 else { throw Failure.io }
        defer { close(out); unlink(temporary.path) }
        let handle = FileHandle(fileDescriptor: out, closeOnDealloc: false)
        do { try handle.write(contentsOf: bytes); try handle.synchronize() } catch { throw Failure.io }
        guard rename(temporary.path, target.path) == 0 else { throw Failure.io }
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

    /// Call once a reviewed replay of exactly this routine has completed. If the routine was replaced while
    /// it ran, nothing is marked and the new version still needs review.
    @discardableResult func markReplayed(_ routine: Routine) throws -> Bool {
        var marked = false
        try memory.update { marked = $0.markReplayed(routine) }
        return marked
    }
}
