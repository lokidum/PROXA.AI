import AppKit
import CryptoKit
import Darwin
import Foundation
import Security

/// Supplies the AES key. The real one lives in the Keychain. Tests inject their own, so no test ever
/// touches the real Keychain.
protocol MemoryKeyProvider {
    /// The key, or nil when none exists and `create` is false. Throws when the Keychain cannot be used.
    func key(create: Bool) throws -> SymmetricKey?
    /// Every key that may open the file, the primary first, then the one being rotated in. A crash during a
    /// rotation can leave the file sealed with either, so a read tries both.
    func candidates() throws -> [SymmetricKey]
    /// Makes a new key under a second name, replacing any left by an earlier failed rotation. The old key and
    /// the file are not touched. Throws if it cannot be stored.
    func createNext() throws -> SymmetricKey
    /// Makes the rotated-in key the primary and removes the old one. Safe to repeat or to cut short.
    func promoteNext() throws
    /// Removes both keys. Missing is not an error.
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
    private let nextAccount = "memory-key-v1.next"
    private let lock = NSLock()
    private var used: String?
    private var protectionUnavailable = false

    var location: String? { lock.lock(); defer { lock.unlock() }; return used }

    private func query(protected: Bool, account: String) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
        if protected { q[kSecUseDataProtectionKeychain as String] = true }
        return q
    }

    private func readData(protected: Bool, account: String) throws -> Data? {
        var q = query(protected: protected, account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecSuccess {
            guard let data = item as? Data, data.count == 32 else { throw MemoryKeyFailure.malformed }
            if account == self.account { used = protected ? Self.dataProtectionName : Self.loginName }
            return data
        }
        if status == errSecItemNotFound { return nil }
        if protected && status == errSecMissingEntitlement { protectionUnavailable = true; return nil }
        throw MemoryKeyFailure.unavailable(status)
    }

    private func readAny(account: String) throws -> Data? {
        if !protectionUnavailable, let found = try readData(protected: true, account: account) { return found }
        return try readData(protected: false, account: account)
    }

    private func add(_ bytes: Data, account: String) throws {
        if !protectionUnavailable {
            var add = query(protected: true, account: account)
            add[kSecValueData as String] = bytes
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            add[kSecAttrLabel as String] = "Proxa memory key"
            let result = SecItemAdd(add as CFDictionary, nil)
            if result == errSecSuccess { if account == self.account { used = Self.dataProtectionName }; return }
            guard result == errSecMissingEntitlement else { throw MemoryKeyFailure.unavailable(result) }
            protectionUnavailable = true
        }
        var add = query(protected: false, account: account)
        add[kSecValueData as String] = bytes
        add[kSecAttrLabel as String] = "Proxa memory key"
        let result = SecItemAdd(add as CFDictionary, nil)
        guard result == errSecSuccess else { throw MemoryKeyFailure.unavailable(result) }
        if account == self.account { used = Self.loginName }
    }

    private func remove(account: String) throws {
        for protected in [true, false] {
            let status = SecItemDelete(query(protected: protected, account: account) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound || (protected && status == errSecMissingEntitlement)
            else { throw MemoryKeyFailure.unavailable(status) }
        }
    }

    func key(create: Bool) throws -> SymmetricKey? {
        lock.lock(); defer { lock.unlock() }
        if let found = try readAny(account: account) ?? readAny(account: nextAccount) { return SymmetricKey(data: found) }
        guard create else { return nil }
        let fresh = SymmetricKey(size: .bits256)
        try add(fresh.withUnsafeBytes { Data($0) }, account: account)
        return fresh
    }

    func candidates() throws -> [SymmetricKey] {
        lock.lock(); defer { lock.unlock() }
        var found: [SymmetricKey] = []
        for name in [account, nextAccount] {
            if let data = try readAny(account: name) { found.append(SymmetricKey(data: data)) }
        }
        return found
    }

    func createNext() throws -> SymmetricKey {
        lock.lock(); defer { lock.unlock() }
        try remove(account: nextAccount)
        let fresh = SymmetricKey(size: .bits256)
        try add(fresh.withUnsafeBytes { Data($0) }, account: nextAccount)
        return fresh
    }

    func promoteNext() throws {
        lock.lock(); defer { lock.unlock() }
        guard let data = try readAny(account: nextAccount) else { return }
        try remove(account: account)
        try add(data, account: account)
        try remove(account: nextAccount)
    }

    func deleteKey() throws {
        lock.lock(); defer { lock.unlock() }
        try remove(account: account)
        try remove(account: nextAccount)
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

    enum Failure: Error, Equatable { case unavailable, unreadable, newer, invalid, io, busy, tooLarge }

    /// Test seam: called between the steps of a key rotation. Throwing stands in for a crash or a failure at that point.
    enum Step { case nextKeyCreated, meetingsRemoved, staged, committed, promoted }
    var stepHook: ((Step) throws -> Void)?

    let directory: URL
    private let keys: MemoryKeyProvider
    private let lock = NSLock()
    /// Counts Forget everything in this launch. Its own lock, so the main thread can read it without waiting for
    /// a Keychain or file operation.
    private let generationLock = NSLock()
    private var forgets = 0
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
        let candidates: [SymmetricKey]
        do { candidates = try keys.candidates() } catch { return .failed(.unavailable) }
        for key in candidates {
            guard let box = try? AES.GCM.SealedBox(combined: body),
                  let plain = try? AES.GCM.open(box, using: key, authenticating: MemoryFileHeader.current + Self.context)
            else { continue }
            switch MemoryCodec.decode(plain) {
            case .memory(let snapshot): return .memory(snapshot)
            case .newerVersion(let version): return .newer(version)
            case .invalid: return .failed(.unreadable)
            }
        }
        return .failed(.unreadable)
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

    /// The status and the content from one read and one decryption. For callers that need both.
    func inspect() -> (status: Status, snapshot: MemorySnapshot) {
        lock.lock(); defer { lock.unlock() }
        if let problem = folderProblem() { return (.unavailable(reason: problem), .empty) }
        switch read() {
        case .none:
            do { _ = try keys.key(create: false); return (.available(exists: false), .empty) }
            catch { return (.unavailable(reason: "The Keychain cannot be used."), .empty) }
        case .memory(let snapshot): return (.available(exists: true), snapshot)
        case .newer(let version): return (.newer(version), .empty)
        case .failed(.unavailable): return (.unavailable(reason: "The Keychain cannot be used."), .empty)
        case .failed: return (.unreadable, .empty)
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
        try withFileLock { try writeLocked(snapshot) }
    }

    /// The lock that keeps two running copies of Proxa from writing at once. A file next to the memory folder,
    /// held with `flock` around every read, change and write. Waits a few seconds, then gives up with `busy`.
    private var lockPath: String { directory.deletingLastPathComponent().appendingPathComponent(".memory.lock").path }

    private func withFileLock<T>(_ body: () throws -> T) throws -> T {
        let parent = directory.deletingLastPathComponent()
        var info = stat()
        if lstat(parent.path, &info) != 0 {
            do { try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            catch { throw Failure.io }
        }
        let fd = open(lockPath, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.io }
        defer { close(fd) }
        var waited = 0
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, waited < 60 else { throw Failure.busy }
            usleep(50_000)
            waited += 1
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    private func writeLocked(_ snapshot: MemorySnapshot) throws {
        guard folderProblem() == nil else { throw Failure.unavailable }
        switch read() {
        case .none, .memory: break
        case .newer: throw Failure.newer
        case .failed(let failure): throw failure
        }
        guard let plain = MemoryCodec.encode(snapshot) else { throw Failure.invalid }
        let key = try sealingKey(prefer: .meetings)
        guard let sealed = try? AES.GCM.seal(plain, using: key, authenticating: MemoryFileHeader.current + Self.context).combined
        else { throw Failure.io }
        try write(MemoryFileHeader.current + sealed)
    }

    private enum Kind { case memory, meetings }

    private func url(_ kind: Kind) -> URL { kind == .memory ? file : meetingsFile }

    /// True when a plain file (not a link, not a folder) of this kind is on disk.
    private func sealedFileExists(_ kind: Kind) -> Bool {
        var info = stat()
        return lstat(url(kind).path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// The candidate key that opens the file of this kind, or nil when none does or the file is absent.
    private func opener(_ kind: Kind, among found: [SymmetricKey]) -> SymmetricKey? {
        guard !found.isEmpty, sealedFileExists(kind), let data = try? Data(contentsOf: url(kind)) else { return nil }
        let parsed = kind == .memory ? MemoryFileHeader.parse(data) : MeetingFileHeader.parse(data)
        guard case .supported(let body) = parsed, let box = try? AES.GCM.SealedBox(combined: body) else { return nil }
        let aad = kind == .memory ? MemoryFileHeader.current + Self.context : MeetingFileHeader.current + Self.meetingsContext
        return found.first { (try? AES.GCM.open(box, using: $0, authenticating: aad)) != nil }
    }

    /// The key every write is sealed with. Both files share one key, so a write prefers the key that opens the
    /// other file (`prefer`), then the one that opens its own, then the primary. If no key can be read while
    /// either sealed file exists, the write is refused as unreadable and no key is made, because a new key would
    /// leave that file sealed with a key that has gone. A new key is made only when neither file exists.
    /// Works with the rotation in `forgetAll`: reads try the primary and then the second name, so a file sealed
    /// with either keeps opening.
    private func sealingKey(prefer other: Kind) throws -> SymmetricKey {
        let found: [SymmetricKey]
        do { found = try keys.candidates() } catch { throw Failure.unavailable }
        let own: Kind = other == .memory ? .meetings : .memory
        // With one key there is nothing to choose, and no file needs opening to choose it.
        if found.count == 1 { return found[0] }
        if let key = opener(other, among: found) ?? opener(own, among: found) ?? found.first { return key }
        guard !sealedFileExists(.memory) && !sealedFileExists(.meetings) else { throw Failure.unreadable }
        do {
            guard let made = try keys.key(create: true) else { throw Failure.unavailable }
            return made
        } catch { throw Failure.unavailable }
    }

    /// The Forget everything count now. A caller that starts work which writes later (a replay that counts itself
    /// when it ends) takes this first and passes it to `update(since:)`.
    var generation: Int {
        generationLock.lock(); defer { generationLock.unlock() }
        return forgets
    }

    /// Read, change, write. The change is discarded if it leaves an invalid record. `since` is the `generation`
    /// the caller's work began in: when a Forget everything came after it, the write is dropped, so work that ends
    /// after a Forget never makes a new memory file or key.
    @discardableResult
    func update(since: Int? = nil, _ change: (inout MemorySnapshot) -> Void) throws -> MemorySnapshot {
        lock.lock(); defer { lock.unlock() }
        if let since, since < generation { throw Failure.busy }
        guard folderProblem() == nil else { throw Failure.unavailable }
        return try withFileLock {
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
        let candidates: [SymmetricKey]
        do { candidates = try keys.candidates() } catch { return .failed(.unavailable) }
        guard let box = try? AES.GCM.SealedBox(combined: body) else { return .failed(.unreadable) }
        var opened: Data?
        for key in candidates {
            if let plain = try? AES.GCM.open(box, using: key, authenticating: MeetingFileHeader.current + Self.meetingsContext) { opened = plain; break }
        }
        guard let plain = opened else { return .failed(.unreadable) }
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
    /// With `onlyIfPresent` nothing is created: if there is no meetings file when the lock is held, no file, folder
    /// or key is made and the change is not run. That check is made under the lock, so a Forget everything that
    /// ran just before cannot be undone by a removal, a rename or an expiry pass.
    @discardableResult
    func updateMeetings(onlyIfPresent: Bool = false, _ change: (inout MeetingArchive) throws -> Void) throws -> MeetingArchive {
        lock.lock(); defer { lock.unlock() }
        if onlyIfPresent, !FileManager.default.fileExists(atPath: meetingsFile.path) { return .empty }
        guard folderProblem() == nil else { throw Failure.unavailable }
        // The same cross-process lock as the memory file, so two copies cannot interleave on either.
        return try withFileLock {
            if onlyIfPresent, !FileManager.default.fileExists(atPath: meetingsFile.path) { return .empty }
            var archive: MeetingArchive
            switch readMeetings() {
            case .none: archive = .empty
            case .archive(let found): archive = found
            case .newer: throw Failure.newer
            case .failed(let failure): throw failure
            }
            try change(&archive)
            let plain: Data
            switch MeetingArchiveCodec.encodeChecked(archive) {
            case .data(let data): plain = data
            case .invalid: throw Failure.invalid
            case .tooLarge: throw Failure.tooLarge
            }
            let key = try sealingKey(prefer: .memory)
            let header = MeetingFileHeader.current
            guard let sealed = try? AES.GCM.seal(plain, using: key, authenticating: header + Self.meetingsContext).combined
            else { throw Failure.io }
            try write(header + sealed, to: meetingsFile)
            return archive
        }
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

    /// Forget everything in this store: deletes the memory file, the saved meetings file, any stale temporary files, then the key. Works even
    /// when the file cannot be read. Saved spellings live in this file too. With `keepingSpellings` they are
    /// read first and the file is replaced by one holding only them, sealed with a new key. The order makes it
    /// safe to fail or crash at any point: the new key is stored under a second name first, the new file is
    /// written, flushed and renamed over the old one in one atomic step, and only then is the old key removed
    /// and the new one made the primary. Reads try both keys. Before the rename nothing has been destroyed, and
    /// after it the file is the new one. If the spellings cannot be read, nothing is deleted and the call
    /// fails. Saved meetings are always forgotten with the memory file, never kept: with `keepingSpellings` the meetings file is deleted after the new key exists and before the new memory file is swapped in, so no file is ever left sealed with a key that has gone. Activity history is not in this file.
    func forgetAll(keepingSpellings keep: Bool = false) throws {
        lock.lock(); defer { lock.unlock() }
        generationLock.lock()
        forgets += 1
        generationLock.unlock()
        var kept: [MemorySnapshot.Spelling] = []
        let present = FileManager.default.fileExists(atPath: file.path)
        if keep && present {
            switch read() {
            case .none: break
            case .memory(let snapshot): kept = snapshot.vocabulary
            case .newer: throw Failure.newer
            case .failed(let failure): throw failure
            }
        }
        if folderProblem() == nil, FileManager.default.fileExists(atPath: directory.path) {
            try withFileLock { try forgetLocked(keeping: kept) }
        } else {
            try forgetLocked(keeping: kept)
        }
    }

    /// After a copy that was being written during a Forget everything has been removed, leaves nothing behind.
    /// `LateForget` decides. With no other memory stored this is exactly `forgetAll`: the files and the key go
    /// by the same path. With other memory stored (learned after the Forget) only the empty meetings file goes,
    /// and the key stays because that memory needs it. Saved meetings that remain, or cannot be read, are left alone.
    /// Throws when it could not finish; the caller then keeps a note to try again at the next launch.
    func settleAfterLateForget() throws {
        lock.lock(); defer { lock.unlock() }
        let files = FileManager.default
        guard folderProblem() == nil else { throw Failure.unavailable }
        let settle = { () throws -> Void in
            let present = files.fileExists(atPath: self.meetingsFile.path)
            var empty: Bool?
            if present {
                switch self.readMeetings() {
                case .archive(let found): empty = found.isEmpty
                default: empty = nil
                }
            }
            switch LateForget.decide(meetingsFileExists: present, meetingsEmpty: empty, memoryFileExists: files.fileExists(atPath: self.file.path)) {
            case .nothing: return
            case .removeMeetingsFile:
                do { try files.removeItem(at: self.meetingsFile) } catch { throw Failure.io }
            case .forgetAll:
                try self.forgetLocked(keeping: [])
            }
        }
        if files.fileExists(atPath: directory.path) { try withFileLock(settle) } else { try settle() }
    }

    // MARK: Pending removals

    private var pendingFile: URL { directory.appendingPathComponent("pending-removal.json") }

    /// A note that could not be read at launch. Nothing was deleted because of it and the file is kept.
    private(set) var pendingUnreadable = false
    /// What finished but could not be taken out of the note. Retried before the next pending step, so later saves in
    /// this session are never treated as covered by a note that is still on disk.
    private var uncleared: PendingRemoval?

    /// True when a note of an unfinished deletion is on disk. Looks at the folder only: no Keychain.
    var hasPendingRemoval: Bool {
        var info = stat()
        return lstat(pendingFile.path, &info) == 0
    }

    private enum PendingRead { case none, note(PendingRemoval), unreadable }

    /// Reads the note with no links followed and a small size cap. Anything else is unreadable, never "delete all".
    private func readPendingLocked() -> PendingRead {
        let fd = open(pendingFile.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 { return errno == ENOENT ? .none : .unreadable }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0,
              info.st_size <= off_t(PendingRemoval.byteLimit) else { return .unreadable }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 { return .unreadable }
            if count == 0 { break }
            data.append(buffer, count: count)
            if data.count > PendingRemoval.byteLimit { return .unreadable }
        }
        guard let note = PendingRemoval.decode(data) else { return .unreadable }
        return .note(note)
    }

    private func writePendingLocked(_ note: PendingRemoval) throws {
        if note.isEmpty { unlink(pendingFile.path); return }
        guard let bytes = note.encoded else { throw Failure.invalid }
        try write(bytes, to: pendingFile)
    }

    /// Takes what an earlier clear could not remove out of the note. Under the lock.
    private func retryUnclearedLocked() {
        guard let done = uncleared else { return }
        switch readPendingLocked() {
        case .none: uncleared = nil
        case .unreadable: break
        case .note(let note):
            if (try? writePendingLocked(note.removing(completed: done))) != nil { uncleared = nil }
        }
    }

    /// Writes the note of a deletion that is about to start, before it starts and before anyone is told it is done.
    /// Ids and flags only, mode 0600. `add.requestedAt` is the time of the click. A note on disk that cannot be read
    /// is left alone and the new deletion is refused.
    func recordPending(_ add: PendingRemoval) throws {
        lock.lock(); defer { lock.unlock() }
        guard folderProblem() == nil else { throw Failure.unavailable }
        try withFileLock {
            retryUnclearedLocked()
            var stamped = add
            if stamped.requestedAt == .distantPast { stamped.requestedAt = Date() }
            switch readPendingLocked() {
            case .none: try writePendingLocked(stamped)
            case .note(let held): try writePendingLocked(held.merged(with: stamped))
            case .unreadable: throw Failure.unreadable
            }
        }
    }

    /// The deletion in `done` finished (or was given up on). Takes it out of the note and removes the note when
    /// nothing is left. A failure is retried, then remembered for this session and tried again before the next step.
    func clearPending(_ done: PendingRemoval) throws {
        lock.lock(); defer { lock.unlock() }
        guard hasPendingRemoval || uncleared != nil, folderProblem() == nil else { return }
        var lastError: Error = Failure.io
        for _ in 0..<3 {
            do {
                try withFileLock {
                    switch readPendingLocked() {
                    case .none: break
                    case .unreadable: throw Failure.unreadable
                    case .note(let note): try writePendingLocked(note.removing(completed: done))
                    }
                }
                return
            } catch { lastError = error; usleep(50_000) }
        }
        uncleared = uncleared.map { $0.merged(with: done) } ?? done
        throw lastError
    }

    /// True when a finished step could not be taken out of the note in this session.
    var pendingClearFailed: Bool { lock.lock(); defer { lock.unlock() }; return uncleared != nil }

    func pendingRemoval() -> PendingRemoval {
        lock.lock(); defer { lock.unlock() }
        guard hasPendingRemoval, case .note(let note) = readPendingLocked() else { return PendingRemoval() }
        return note
    }

    /// Forget everything with a note on disk first, so a quit or crash before it ends is finished at the next launch.
    /// Returns true when the store was emptied. Nothing is created when there is no store folder. The note is kept
    /// when the Forget fails: that retry is what the person wants.
    func forgetAllRecorded(keepingSpellings keep: Bool, requestedAt: Date = Date()) -> Bool {
        let note = PendingRemoval(forgetAll: true, keepSpellings: keep, requestedAt: requestedAt)
        let noted = FileManager.default.fileExists(atPath: directory.path) && (try? recordPending(note)) != nil
        guard (try? forgetAll(keepingSpellings: keep)) != nil else { return false }
        if noted { try? clearPending(note) }
        return true
    }

    enum Applied: Equatable { case nothing, done, retryLater, unreadable }

    /// At launch, run as the first job on the memory queue: carries out what an earlier run did not finish, and
    /// clears it. Does nothing, and never asks the Keychain, when there is no note. A note that cannot be read
    /// changes nothing and is kept. A step that fails leaves its note for the next launch. Only meetings saved at or
    /// before the request time are removed.
    @discardableResult
    func applyPending() -> Applied {
        lock.lock()
        retryUnclearedLocked()
        lock.unlock()
        guard hasPendingRemoval else { return .nothing }
        let note: PendingRemoval
        lock.lock()
        let read = readPendingLocked()
        lock.unlock()
        switch read {
        case .none: return .nothing
        case .unreadable: pendingUnreadable = true; return .unreadable
        case .note(let found): note = found
        }
        var finished = PendingRemoval(requestedAt: note.requestedAt)
        var failed = false
        for step in note.steps {
            do {
                switch step {
                case .forgetAll(let keep, let before):
                    try forgetBefore(before, keepingSpellings: keep)
                    finished.forgetAll = true; finished.keepSpellings = keep
                case .removeAllMeetings(let before):
                    try updateMeetings(onlyIfPresent: true) { archive in archive.removeSaved(upTo: before) }
                    finished.allMeetings = true
                case .removeMeetings(let ids, let before):
                    try updateMeetings(onlyIfPresent: true) { archive in archive.removeSaved(upTo: before, only: ids) }
                    finished.ids = ids
                case .tidy:
                    try settleAfterLateForget()
                    finished.tidy = true
                }
            } catch { failed = true; break }
        }
        try? clearPending(finished)
        return failed || hasPendingRemoval ? .retryLater : .done
    }

    /// A Forget at launch. When every saved meeting is from before the request this is the full Forget. When one was
    /// saved after the request, only what was saved before it goes, and the rest of the memory is cleared in place.
    private func forgetBefore(_ cutoff: Date, keepingSpellings keep: Bool) throws {
        let newer = hasSavedMeetings && loadMeetings().hasSaved(after: cutoff)
        guard newer else { try forgetAll(keepingSpellings: keep); return }
        try updateMeetings(onlyIfPresent: true) { archive in archive.removeSaved(upTo: cutoff) }
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try update { snapshot in
            let spellings = snapshot.vocabulary
            snapshot = .empty
            if keep { snapshot.vocabulary = spellings }
        }
    }

    /// A forget that stopped after the swap but before the key was promoted leaves the file sealed with the
    /// second key. Promote it before starting another rotation, which would replace it. Does nothing when the
    /// primary key opens the file.
    private func settleLeftoverKey() throws {
        guard let all = try? keys.candidates(), all.count == 2,
              let data = try? Data(contentsOf: file), case .supported(let body) = MemoryFileHeader.parse(data),
              let box = try? AES.GCM.SealedBox(combined: body) else { return }
        let aad = MemoryFileHeader.current + Self.context
        if (try? AES.GCM.open(box, using: all[0], authenticating: aad)) != nil { return }
        guard (try? AES.GCM.open(box, using: all[1], authenticating: aad)) != nil else { return }
        do { try keys.promoteNext() } catch { throw Failure.unavailable }
    }

    private func forgetLocked(keeping kept: [MemorySnapshot.Spelling]) throws {
        let files = FileManager.default
        if !kept.isEmpty {
            var snapshot = MemorySnapshot()
            snapshot.vocabulary = kept
            guard let plain = MemoryCodec.encode(snapshot) else { throw Failure.invalid }
            try settleLeftoverKey()
            let fresh: SymmetricKey
            do { fresh = try keys.createNext() } catch { throw Failure.unavailable }
            try stepHook?(.nextKeyCreated)
            // The saved meetings are always forgotten, and they are sealed with the old key, which is about to
            // go. Remove them now, before the swap, so a stop at any later step cannot leave a meetings file
            // that nothing can open. If this fails nothing else has been touched.
            if files.fileExists(atPath: meetingsFile.path) {
                do { try files.removeItem(at: meetingsFile) } catch { throw Failure.io }
            }
            try stepHook?(.meetingsRemoved)
            guard let sealed = try? AES.GCM.seal(plain, using: fresh, authenticating: MemoryFileHeader.current + Self.context).combined
            else { throw Failure.io }
            let staged = try stage(MemoryFileHeader.current + sealed)
            do {
                try stepHook?(.staged)
                try commit(staged)
            } catch { unlink(staged.path); throw error }
            try stepHook?(.committed)
            // The file is now the new one and opens with the new key. Moving the key to its usual name is
            // tidiness: if it fails the file is still readable through the second name.
            try? keys.promoteNext()
            try stepHook?(.promoted)
            for name in (try? files.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasPrefix(Self.temporaryPrefix) {
                try? files.removeItem(at: directory.appendingPathComponent(name))
            }
            return
        }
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
        let temporary = try stage(bytes)
        do { try commit(temporary, to: target) } catch { unlink(temporary.path); throw error }
    }

    /// Writes the bytes to a new private temporary file in the memory folder and flushes it fully to disk.
    private func stage(_ bytes: Data) throws -> URL {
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
        excludeFromBackup()
        removeStaleTemporaries()
        let temporary = directory.appendingPathComponent(Self.temporaryPrefix + UUID().uuidString)
        let out = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard out >= 0 else { throw Failure.io }
        defer { close(out) }
        let handle = FileHandle(fileDescriptor: out, closeOnDealloc: false)
        do { try handle.write(contentsOf: bytes) } catch { unlink(temporary.path); throw Failure.io }
        durableSync(out)
        return temporary
    }

    /// Keeps the data folder out of Time Machine and other backups that honour the flag, so a deleted meeting or
    /// spelling does not live on in a new backup. Backups made before this, or by tools that ignore the flag,
    /// may still hold an older sealed file, which only the key opens.
    private func excludeFromBackup() {
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    /// True for a name this store gives its own temporary files: the prefix and a UUID, nothing else.
    static func isTemporaryName(_ name: String) -> Bool {
        guard name.hasPrefix(temporaryPrefix) else { return false }
        return UUID(uuidString: String(name.dropFirst(temporaryPrefix.count))) != nil
    }

    /// Removes temporary files left by a write that stopped part way (a crash or power cut), so no stale sealed
    /// copy lingers. Runs at the start of every write, under the cross-process lock, so it never removes another
    /// copy's write in progress. Only this store's own name pattern is touched. Links are removed as links and
    /// never followed, and folders are left alone.
    private func removeStaleTemporaries() {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where Self.isTemporaryName(name) {
            let path = directory.appendingPathComponent(name).path
            var info = stat()
            guard lstat(path, &info) == 0 else { continue }
            let type = info.st_mode & S_IFMT
            if type == S_IFREG || type == S_IFLNK { unlink(path) }
        }
    }

    /// One atomic rename over the memory file, then a flush of the folder so the rename itself survives a power cut.
    private func commit(_ temporary: URL, to target: URL? = nil) throws {
        guard rename(temporary.path, (target ?? file).path) == 0 else { throw Failure.io }
        let dir = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if dir >= 0 { durableSync(dir); close(dir) }
    }
}

/// The app's one memory store, in Application Support beside the saved spellings. Created on first
/// use and never in a diagnostic or command-line check launch.
enum Memory {
    static let shared: MemoryStore? = {
        guard !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let store = MemoryStore(directory: support.appendingPathComponent("co.nunik.proxa.local", isDirectory: true)
            .appendingPathComponent("memory", isDirectory: true), keys: KeychainMemoryKey())
        // A deletion the person asked for that an earlier run did not finish is finished first, as the first job on the
        // memory queue (nothing here waits on the Keychain or the lock). Every other job is queued behind it.
        if store.hasPendingRemoval {
            MemoryWork.shared.run(always: true, { store.applyPending() }) { result in
                if result == .unreadable { (NSApp.delegate as? MeetingAlertTarget)?.alertMeeting(MeetingSaveWording.pendingUnreadable) }
            }
        }
        return store
    }()
}

/// The saved spellings, kept in the memory store's `vocabulary` list. Reads and writes are one transaction
/// each through `MemoryStore.update`, so a failed write leaves the stored spellings as they were. Nothing here
/// ever writes plain text: when the Keychain or the file cannot be used the spellings are unavailable.
struct MemorySpellingStore: SpellingStoring {
    let memory: MemoryStore

    func load() -> Result<[MemorySnapshot.Spelling], SpellingStoreFailure> {
        let read = memory.inspect()
        switch read.status {
        case .available: return .success(read.snapshot.vocabulary)
        case .unavailable: return .failure(.unavailable)
        case .unreadable: return .failure(.unreadable)
        case .newer: return .failure(.newer)
        }
    }

    func update(_ change: (inout [MemorySnapshot.Spelling]) -> Void) throws {
        do { try memory.update { snapshot in change(&snapshot.vocabulary) } }
        catch let failure as MemoryStore.Failure {
            switch failure {
            case .unavailable: throw SpellingStoreFailure.unavailable
            case .unreadable: throw SpellingStoreFailure.unreadable
            case .newer: throw SpellingStoreFailure.newer
            case .invalid: throw SpellingStoreFailure.invalid
            case .io: throw SpellingStoreFailure.io
            case .busy: throw SpellingStoreFailure.busy
            case .tooLarge: throw SpellingStoreFailure.invalid
            }
        }
    }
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
    /// `since` is `memory.generation` taken when the replay began: a replay that ends after Forget everything
    /// writes nothing.
    @discardableResult func markReplayed(_ routine: Routine, since: Int? = nil) throws -> Bool {
        var marked = false
        try memory.update(since: since) { marked = $0.markReplayed(routine) }
        return marked
    }
}

/// The encrypted memory store seen as a correction sink. Used only when the person corrects a dictated word
/// with the learning key on. Says "unavailable" (nil) when memory is off in this launch or cannot be used.
/// `since` is the Forget everything count when the work began: a removal after a Forget writes nothing.
struct MemoryCorrectionSink: CorrectionSink {
    let store: MemoryStore?
    var since: Int? = nil

    static var shared: MemoryCorrectionSink { MemoryCorrectionSink(store: Memory.shared) }

    func corrections() -> [MemorySnapshot.Correction]? {
        guard let store, case .available = store.status else { return nil }
        return store.load().corrections
    }

    func save(app: String, heard: String, spelling: String) -> Bool {
        guard let store, case .available = store.status else { return false }
        var saved = false
        guard (try? store.update { saved = $0.saveCorrection(app: app, heard: heard, spelling: spelling) }) != nil else { return false }
        return saved
    }

    /// Never makes a memory file or a key: with no file there is nothing to remove.
    func remove(app: String, heard: String, spelling: String) -> Bool {
        guard let store, case .available(exists: true) = store.status else { return false }
        var removed = false
        guard (try? store.update(since: since) { removed = $0.removeCorrection(app: app, heard: heard, spelling: spelling) }) != nil else { return false }
        return removed
    }
}

/// One correction queued from a draft edit. `created` is set on the memory queue by the save, which runs before
/// any undo of it on the same serial queue, and read only there.
final class LearnedEntry: @unchecked Sendable {
    let record: CorrectionLearning.Record
    let generation: Int?
    var created = false

    init(record: CorrectionLearning.Record, generation: Int?) {
        self.record = record
        self.generation = generation
    }

    /// Takes the pair back out only if this edit created it. True when it was removed.
    func undo(into sink: CorrectionSink) -> Bool {
        guard created else { return false }
        return CorrectionLearning.unlearn(record, from: sink)
    }
}
