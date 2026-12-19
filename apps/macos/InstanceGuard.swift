import AppKit
import Darwin

/// One interactive owner per user. Only the kernel owns the lock lifetime.
/// The zero-byte file stays in place so contenders always lock the same inode.
@MainActor
enum InstanceGuard {
    private static var owner: Int32?
    private static let identifier = "co.nunik.proxa.local"

    static func acquire() -> Bool {
        guard reserve() else { return false }
        // Earlier builds do not take the lock. Check live processes rather
        // than the installed bundle version, which may already have changed.
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        guard !copies.contains(where: {
            $0.processIdentifier != getpid() && !$0.isTerminated
        }) else { return false }

        return true
    }

    // Only the lock holder can wait for copies from before the guard existed.
    static func reserve() -> Bool {
        if owner != nil { return true }
        let files = FileManager.default
        guard let support = try? files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true) else { return false }
        let folder = support.appendingPathComponent(identifier, isDirectory: true)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
        } catch { return false }

        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { return false }
        defer { close(directory) }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & 0o022 == 0 else { return false }

        let fd = openat(directory, "interactive.lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard fd >= 0 else { return false }
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return false
        }
        owner = fd
        return true
    }
}
