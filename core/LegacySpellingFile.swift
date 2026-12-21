import Darwin
import Foundation

/// Flushes a file to the disk itself, not just to the drive's cache, where macOS allows it.
func durableSync(_ fd: Int32) {
    if fcntl(fd, F_FULLFSYNC) != 0 { fsync(fd) }
}

/// The old plain `vocabulary.json` and the small marker that says it has been moved. The app only reads
/// this file, overwrites it and removes it. It never writes spellings here (see `VocabularyStore`, which
/// older builds used to save them).
struct LegacySpellingFile {
    let directory: URL
    static let filename = "vocabulary.json"
    static let markerName = "vocabulary.migrated"
    /// Written, with a hash of the old file, after the move has been read back and before the file is wiped.
    static let pendingName = "vocabulary.removing"
    private static let markerText = "Saved spellings were moved into Proxa's encrypted store on this Mac.\n"

    private func folder() -> Int32? {
        guard directory.isFileURL, !directory.path.utf8.contains(0) else { return nil }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid() else { close(fd); return nil }
        return fd
    }

    private func folderState() -> (fd: Int32?, missing: Bool) {
        var info = stat()
        if lstat(directory.path, &info) != 0 { return (nil, errno == ENOENT) }
        return (folder(), false)
    }

    /// What is in the old file. A link, a file with other names, one owned by someone else, or one that is
    /// not an ordinary file is reported as unreadable and never touched.
    func read() -> SpellingMigration.Legacy {
        let state = folderState()
        if state.missing { return .missing }
        guard let dir = state.fd else { return .unreadable }
        defer { close(dir) }
        let fd = openat(dir, Self.filename, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 { return errno == ENOENT ? .missing : .unreadable }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
              info.st_nlink == 1, info.st_size <= SpellingFile.byteLimit else { return .unreadable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let bytes: Data
        // A read at the end of an empty file gives no data at all, which is an empty file, not an error.
        do { bytes = try handle.read(upToCount: Int(info.st_size) + 1) ?? Data() } catch { return .unreadable }
        return bytes.count == Int(info.st_size) ? .bytes(bytes) : .unreadable
    }

    func markerPresent() -> Bool {
        guard let dir = folderState().fd else { return false }
        defer { close(dir) }
        var info = stat()
        return fstatat(dir, Self.markerName, &info, AT_SYMLINK_NOFOLLOW) == 0
    }

    /// Leaves the marker. Creates the folder (owner only) if it is not there. Already present is fine.
    func writeMarker() throws {
        if mkdir(directory.path, 0o700) != 0 && errno != EEXIST { throw SpellingStoreFailure.io }
        guard let dir = folder() else { throw SpellingStoreFailure.io }
        defer { close(dir) }
        let fd = openat(dir, Self.markerName, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        if fd < 0 { if errno == EEXIST { return }; throw SpellingStoreFailure.io }
        defer { close(fd) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        do { try handle.write(contentsOf: Data(Self.markerText.utf8)) } catch { throw SpellingStoreFailure.io }
        durableSync(fd)
        durableSync(dir)
    }

    /// The hash recorded before a wipe began, or nil when no wipe is pending.
    func pendingHash() -> String? {
        let state = folderState()
        guard let dir = state.fd else { return nil }
        defer { close(dir) }
        let fd = openat(dir, Self.pendingName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: 256) else { return "" }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Records that the old file, with this hash, is about to be wiped. Flushed fully, folder included.
    func writePending(_ hash: String) throws {
        guard let dir = folder() else { throw SpellingStoreFailure.io }
        defer { close(dir) }
        let fd = openat(dir, Self.pendingName, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw SpellingStoreFailure.io }
        defer { close(fd) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        do { try handle.write(contentsOf: Data((hash + "\n").utf8)) } catch { throw SpellingStoreFailure.io }
        durableSync(fd)
        durableSync(dir)
    }

    func clearPending() throws {
        guard let dir = folder() else { return }
        defer { close(dir) }
        if unlinkat(dir, Self.pendingName, 0) != 0 && errno != ENOENT { throw SpellingStoreFailure.io }
        durableSync(dir)
    }

    /// Overwrites the old file with zero bytes, flushes that to disk, then removes it. Missing is fine.
    /// This is best effort on a modern Mac: APFS and Time Machine snapshots can keep older copies of blocks.
    func removeSecurely() throws {
        let state = folderState()
        if state.missing { return }
        guard let dir = state.fd else { throw SpellingStoreFailure.io }
        defer { close(dir) }
        let fd = openat(dir, Self.filename, O_WRONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 {
            if errno == ENOENT { return }
            throw SpellingStoreFailure.io
        }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1 else {
            close(fd)
            throw SpellingStoreFailure.io
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        defer { close(fd) }
        do {
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: Data(count: Int(info.st_size)))
        } catch { throw SpellingStoreFailure.io }
        durableSync(fd)
        guard unlinkat(dir, Self.filename, 0) == 0 else { throw SpellingStoreFailure.io }
        durableSync(dir)
    }
}
