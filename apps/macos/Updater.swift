import Foundation
import Security
import Darwin
import CryptoKit

/// The native half of in-app updates. Every decision is in `core/UpdateCheck.swift`; this file fetches,
/// verifies the signed manifest with the pinned key, mounts, gathers facts and moves files. It never logs,
/// never runs anything from the download, never asks for administrator rights and never reads or writes a
/// quarantine attribute.

enum UpdateTransportError: Error, Equatable { case refused, notFound, tooLarge, status }

/// The network, behind a protocol so `tools/UpdaterCheck.swift` can drive the engine without one.
protocol UpdateTransport: Sendable {
    /// The release JSON, at most `UpdateSource.jsonLimit` bytes.
    func release(beta: Bool) async throws -> Data
    /// A small release asset (the manifest or its signature) from an allowed download host, at most `limit` bytes.
    func fetch(_ url: URL, limit: Int) async throws -> Data
    /// Downloads the asset into `folder` and returns the file. Aborts past `limit` bytes.
    func download(_ url: URL, limit: Int64, into folder: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL
}

/// Facts about one bundle, each from a Security framework call or a plain file read.
struct UpdateBundleFacts: Equatable, Sendable {
    var bundleID: String?
    var signingID: String?
    var version: String?
    var build: String?
    var signatureValid = false
    var teamID: String?
    var notarised = false
    var stapled = false
    var gatekeeper = false
    var hardenedRuntime = false
}

protocol UpdateInspector: Sendable {
    func running() -> UpdateRunning
    func imageSigned(_ image: URL, team: String) -> Bool
    func facts(_ bundle: URL, team: String, identifier: String) -> UpdateBundleFacts
}

/// Mounting, behind a protocol for the same reason.
protocol UpdateImage: Sendable {
    func attach(_ image: URL, at mountPoint: URL) throws
    func detach(_ mountPoint: URL)
}

/// Small file system steps with no policy of their own.
enum UpdateFiles {
    /// Written into every folder the updater makes, so a later launch removes only its own leftovers.
    static let marker = ".proxa-update"

    /// A new folder only this user can read, made atomically by mkdtemp (mode 0700).
    static func privateFolder(in parent: URL, prefix: String) -> URL? {
        var template = Array(parent.appendingPathComponent(prefix + "XXXXXX").path.utf8CString)
        let made = template.withUnsafeMutableBufferPointer { buffer -> Bool in
            guard let base = buffer.baseAddress else { return false }
            return mkdtemp(base) != nil
        }
        guard made else { return nil }
        let path = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// The size of a regular file that is not a link, or nil.
    static func regularSize(_ url: URL) -> Int64? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return Int64(info.st_size)
    }

    /// True for a real directory, never for a symbolic link to one.
    static func realDirectory(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    static func device(_ url: URL) -> dev_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_dev
    }

    static func rename(_ a: URL, _ b: URL) -> Bool {
        renamex_np(a.path, b.path, UInt32(RENAME_EXCL)) == 0
    }

    static func remove(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func replaceable(_ bundle: URL) -> Bool {
        let parent = bundle.deletingLastPathComponent().path
        return UpdateLocation.replaceable(path: bundle.path, parentWritable: access(parent, W_OK) == 0,
                                          bundleWritable: access(bundle.path, W_OK) == 0)
    }

    /// The single rollback copy beside the running bundle. It does not end in .app, so LaunchServices does
    /// not register it as a second Proxa, and the .noindex suffix keeps Spotlight out of it.
    static func rollback(for bundle: URL) -> URL {
        bundle.deletingLastPathComponent().appendingPathComponent(".Proxa-previous.noindex", isDirectory: true)
    }

    /// Writes the marker, relative to an open folder descriptor, never following a link.
    static func mark(_ folder: Int32, _ text: String) -> Bool {
        let fd = openat(folder, marker, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let bytes = Array((text + "\n").utf8)
        return write(fd, bytes, bytes.count) == bytes.count
    }

    static func mark(_ folder: URL, _ text: String) -> Bool {
        let fd = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return mark(fd, text)
    }

    /// The marker's text, only when the folder is a real directory owned by this user and the marker a
    /// small regular file owned by this user. Anything else is not the updater's and is left alone.
    static func markedBy(_ folder: URL) -> String? {
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { return nil }
        let file = folder.appendingPathComponent(marker)
        var m = stat()
        guard lstat(file.path, &m) == 0, m.st_mode & S_IFMT == S_IFREG, m.st_uid == getuid(), m.st_size <= 64 else { return nil }
        guard let data = FileManager.default.contents(atPath: file.path) else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The staging folder beside the running bundle. Both it and the bundle's parent are held open by
/// descriptor (O_DIRECTORY | O_NOFOLLOW), the copy is checked to still be in the folder this app made, and
/// the swap is one renameatx_np(RENAME_SWAP) relative to those descriptors, so renaming the folder or
/// putting a link in its place between the checks and the swap cannot redirect it.
final class UpdateStage {
    let url: URL
    let app: URL
    private let target: String
    private let bundlePath: String
    private let parentFD: Int32
    private let folderFD: Int32
    private let parentNode: (dev_t, ino_t)
    private let folderNode: (dev_t, ino_t)
    private var closed = false

    init?(beside bundle: URL) {
        let parent = bundle.deletingLastPathComponent()
        let p = open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard p >= 0 else { return nil }
        var pinfo = stat()
        guard fstat(p, &pinfo) == 0, let folder = UpdateFiles.privateFolder(in: parent, prefix: ".Proxa-update.") else {
            close(p)
            return nil
        }
        let f = openat(p, folder.lastPathComponent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard f >= 0, fstat(f, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o777 == 0o700,
              UpdateFiles.mark(f, "staged") else {
            if f >= 0 { close(f) }
            close(p)
            UpdateFiles.remove(folder)
            return nil
        }
        url = folder
        app = folder.appendingPathComponent("Proxa.app", isDirectory: true)
        target = bundle.lastPathComponent
        bundlePath = bundle.path
        parentFD = p
        folderFD = f
        parentNode = (pinfo.st_dev, pinfo.st_ino)
        folderNode = (info.st_dev, info.st_ino)
    }

    deinit { shut() }

    private func shut() {
        guard !closed else { return }
        closed = true
        close(folderFD)
        close(parentFD)
    }

    /// The descriptors still name the folders this app made, owned by this user, and their paths still lead
    /// to them.
    func folderIntact() -> Bool {
        guard !closed else { return false }
        var f = stat(), p = stat(), path = stat(), parentPath = stat()
        guard fstat(folderFD, &f) == 0, f.st_uid == getuid(), f.st_dev == folderNode.0, f.st_ino == folderNode.1 else { return false }
        guard fstat(parentFD, &p) == 0, p.st_dev == parentNode.0, p.st_ino == parentNode.1 else { return false }
        guard lstat(url.path, &path) == 0, path.st_dev == folderNode.0, path.st_ino == folderNode.1 else { return false }
        let parent = url.deletingLastPathComponent().path
        return lstat(parent, &parentPath) == 0 && parentPath.st_ino == parentNode.1
    }

    /// As `folderIntact`, and the copy inside is a real directory owned by this user.
    func intact() -> Bool {
        guard folderIntact() else { return false }
        var a = stat()
        guard fstatat(folderFD, "Proxa.app", &a, AT_SYMLINK_NOFOLLOW) == 0 else { return false }
        return a.st_mode & S_IFMT == S_IFDIR && a.st_uid == getuid()
    }

    /// fstat checks immediately before one atomic exchange of the copy and the running bundle.
    func swap() -> Bool {
        intact() && renameatx_np(folderFD, "Proxa.app", parentFD, target, UInt32(RENAME_SWAP)) == 0
    }

    /// The same exchange in reverse. The previous version may belong to another user, so only the folders
    /// are checked.
    func swapBack() -> Bool {
        folderIntact() && renameatx_np(folderFD, "Proxa.app", parentFD, target, UInt32(RENAME_SWAP)) == 0
    }

    /// The second attempt when `swapBack` fails, for example because a descriptor check no longer holds: the
    /// same exchange by absolute path. Either way the two directories trade places or nothing moves.
    func swapBackByPath() -> Bool {
        renamex_np(app.path, bundlePath, UInt32(RENAME_SWAP)) == 0
    }

    @discardableResult func mark(_ text: String) -> Bool {
        !closed && UpdateFiles.mark(folderFD, text)
    }

    /// Moves the copy inside (after a swap, the previous version) to the single rollback name.
    func promote(to name: String) -> Bool {
        guard folderIntact() else { return false }
        var old = stat()
        if fstatat(parentFD, name, &old, AT_SYMLINK_NOFOLLOW) == 0 {
            if old.st_mode & S_IFMT == S_IFDIR {
                UpdateFiles.remove(url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true))
            } else {
                unlinkat(parentFD, name, 0)
            }
        }
        return renameatx_np(folderFD, "Proxa.app", parentFD, name, UInt32(RENAME_EXCL)) == 0
    }

    /// Removes the folder, but only while it is still the one this app made. Otherwise it is left alone.
    func discard() {
        if folderIntact() { UpdateFiles.remove(url) }
        shut()
    }
}

/// The download, held open by one descriptor (opened without following a link) from hashing until the
/// mount. hdiutil opens the image by path, so immediately before attaching, the path must still name this
/// descriptor's regular file with the same device, inode and size, and the bytes are hashed again through
/// the descriptor. A same-user process could still replace the file in the instant between that check and
/// hdiutil's open; the bundle checks after mounting remain the boundary.
final class UpdateDownload: @unchecked Sendable {
    let url: URL
    private let fd: Int32
    private let device: dev_t
    private let inode: ino_t
    private let size: off_t

    init?(_ url: URL) {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { close(fd); return nil }
        self.url = url
        self.fd = fd
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
    }

    deinit { close(fd) }

    /// SHA-256 and size from the first byte, in 1 MB reads by offset, so an earlier pass does not matter.
    /// Any read error returns nil, never a partial hash.
    func digest() -> (hex: String, size: Int64)? {
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        var total: Int64 = 0
        while true {
            let n = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, $0.count, off_t(total)) }
            if n < 0 { return nil }
            if n == 0 { break }
            hasher.update(data: buffer[0..<n])
            total += Int64(n)
            if total > UpdateSource.assetLimit { return nil }
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (hex, total)
    }

    /// The descriptor and the path both still lead to the file that was hashed, at the size it had.
    func unchanged() -> Bool {
        var held = stat(), path = stat()
        guard fstat(fd, &held) == 0, lstat(url.path, &path) == 0, path.st_mode & S_IFMT == S_IFREG else { return false }
        let same = held.st_dev == device && held.st_ino == inode && held.st_size == size
        return same && path.st_dev == device && path.st_ino == inode && path.st_size == size
    }
}

enum UpdateDigest {
    static func sha256(_ url: URL) -> (hex: String, size: Int64)? {
        UpdateDownload(url)?.digest()
    }
}

/// Ed25519 with the key pinned at build time. CryptoKit is part of macOS, not a dependency.
enum UpdateSignature {
    static func verify(key: Data, message: Data, signature: Data) -> Bool {
        guard let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: key) else { return false }
        return pub.isValidSignature(signature, for: message)
    }
}

/// Runs one check or one install at a time. Every step after a failure, a refusal or Stop removes what it
/// made, and the running bundle is touched only by the single atomic swap at the end, which is undone if the
/// final path fails verification, the relaunch helper does not start or quitting is cancelled.
@MainActor final class UpdateEngine {
    private(set) var state: UpdateState = .idle {
        didSet { if state != oldValue { onChange?(state) } }
    }
    private(set) var running: UpdateRunning
    /// The reason for the last refusal, for the check tool and the plain message. Never logged.
    private(set) var lastRefusal: UpdateRefusal?
    var onChange: ((UpdateState) -> Void)?
    /// Starts the relaunch helper after a verified swap and returns whether it started. Only then may the
    /// app quit. False undoes the swap.
    var relaunch: (URL) -> Bool = { _ in false }
    var swap: (UpdateStage) -> Bool = { $0.swap() }
    /// Putting the previous version back: by descriptor first, then by absolute path.
    var swapBack: (UpdateStage) -> Bool = { $0.swapBack() }
    var swapBackByPath: (UpdateStage) -> Bool = { $0.swapBackByPath() }
    /// For tools/UpdaterCheck.swift only: false ends the install at that point as a crash would, leaving every
    /// file and marker as it is for the next launch's sweep. Always true in the app.
    var checkpoint: (String) -> Bool = { _ in true }
    var replaceable: (URL) -> Bool = UpdateFiles.replaceable
    /// False while a meeting, a capture, the agent loop or a video export runs. Checked when Install is
    /// clicked and again just before the swap.
    var mayInstall: () -> Bool = { true }
    var system: [Int] = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return [v.majorVersion, v.minorVersion, v.patchVersion]
    }()
    var now: () -> Date = { Date() }

    private struct Held {
        let stage: UpdateStage
        let offer: UpdateOffer
        let downloaded: Int64
        let manifest: UpdateManifest
    }

    private let transport: any UpdateTransport
    private let inspector: any UpdateInspector
    private let image: any UpdateImage
    private let bundle: URL
    private let temporary: URL
    private var work: Task<Void, Never>?
    private var beta = false
    private var held: Held?
    private var swapped = false

    init(transport: any UpdateTransport, inspector: any UpdateInspector, image: any UpdateImage,
         bundle: URL, temporary: URL) {
        self.transport = transport
        self.inspector = inspector
        self.image = image
        self.bundle = bundle
        self.temporary = temporary
        self.running = inspector.running()
    }

    var busy: Bool { work != nil }
    /// A verified copy is waiting for the swap.
    var waiting: Bool { held != nil && state == .readyToInstall }

    @discardableResult private func apply(_ event: UpdateEvent) -> Bool {
        guard let next = UpdateMachine.next(state, event, supported: running.supported) else { return false }
        state = next
        return true
    }

    /// One version request to GitHub. `skipped` hides a version only from an automatic check.
    func check(beta: Bool, automatic: Bool, skipped: String?) async {
        guard work == nil, apply(.check) else { return }
        self.beta = beta
        let task = Task { await self.runCheck(beta: beta, automatic: automatic, skipped: skipped) }
        work = task
        await task.value
        if work == task { work = nil }
    }

    private func runCheck(beta: Bool, automatic: Bool, skipped: String?) async {
        let data: Data
        do {
            data = try await transport.release(beta: beta)
        } catch UpdateTransportError.notFound {
            apply(.none)
            return
        } catch {
            if !Task.isCancelled { apply(.fail(.network)) }
            return
        }
        guard !Task.isCancelled else { return }
        switch UpdateRelease.parse(data, beta: beta) {
        case .offer(let offer):
            let shown = UpdateRelease.newer(offer, than: running) &&
                UpdateMachine.offerable(offer, skipped: skipped, automatic: automatic)
            apply(shown ? .found(offer) : .none)
        case .none: apply(.none)
        case .refused(let reason): apply(.fail(reason))
        }
    }

    /// Only a click on Install calls this. Download, verification and the swap follow without another click,
    /// unless a meeting, capture, agent task or export starts meanwhile: then the verified copy waits in
    /// readyToInstall for "Install now".
    func install() async {
        guard work == nil, case .available(let offer) = state, mayInstall() else { return }
        guard apply(.install), state == .downloading(0) else { return }
        guard replaceable(bundle) else { apply(.fail(.notWritable)); return }
        let task = Task { await self.runInstall(offer) }
        work = task
        await task.value
        if work == task { work = nil }
        if waiting { await finish() }
    }

    /// The swap, straight after verification or from "Install now".
    func finish() async {
        guard work == nil, waiting, let held, mayInstall() else { return }
        let task = Task { await self.runFinish(held) }
        work = task
        await task.value
        if work == task { work = nil }
    }

    /// Stop. Ends a check, download or verification, or drops a verified copy that is waiting, and removes
    /// their files. The swap and the checks right after it cannot be stopped.
    func cancel() {
        guard state.cancellable else { return }
        work?.cancel()
        discard()
        apply(.cancel)
    }

    func later() { apply(.later) }
    func skip() { apply(.skip) }

    /// Quitting was cancelled after the relaunch helper started: the previous version goes back in place.
    func terminationCancelled() {
        guard state == .installing else { return }
        undo()
    }

    /// The app is quitting after a successful swap. The previous version becomes the single rollback copy.
    func commit() {
        guard swapped, let held else { return }
        if held.stage.promote(to: UpdateFiles.rollback(for: bundle).lastPathComponent) { held.stage.discard() }
        self.held = nil
        swapped = false
    }

    /// At launch: removes what an earlier run left after a crash or a forced quit. Only folders with this
    /// app's prefix, a real directory owned by this user and holding this app's marker. A mount inside is
    /// detached first, and a folder whose mount will not detach is never deleted through. An unfinished swap
    /// is settled by `settle`, which checks both copies.
    func sweep() {
        guard work == nil, held == nil else { return }
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix("ProxaUpdate.") {
            let folder = temporary.appendingPathComponent(name, isDirectory: true)
            guard UpdateFiles.markedBy(folder) == "download", let home = UpdateFiles.device(folder) else { continue }
            let mount = folder.appendingPathComponent("mount", isDirectory: true)
            if let inner = UpdateFiles.device(mount), inner != home {
                image.detach(mount)
                if UpdateFiles.device(mount) != home { continue }
            }
            UpdateFiles.remove(folder)
        }
        let parent = bundle.deletingLastPathComponent()
        for name in (try? fm.contentsOfDirectory(atPath: parent.path)) ?? [] where name.hasPrefix(".Proxa-update.") {
            let folder = parent.appendingPathComponent(name, isDirectory: true)
            switch UpdateFiles.markedBy(folder) {
            case "staged": UpdateFiles.remove(folder)
            case "swapping", "swapped": settle(folder)
            default: continue
            }
        }
    }

    /// A swap an earlier run did not finish ("swapping": the final path was never verified) or did not
    /// commit ("swapped"). Nothing is taken from the marker, which a same-user process could plant: both
    /// copies are checked in full with the team requirement. A passing copy ends up at the bundle path or in
    /// the rollback slot and is never deleted; a failing copy is removed and never promoted, so the genuine
    /// rollback stays. When neither passes nothing is moved or deleted.
    private func settle(_ folder: URL) {
        guard running.supported else { return }
        let copy = folder.appendingPathComponent("Proxa.app", isDirectory: true)
        guard UpdateFiles.realDirectory(copy) else { UpdateFiles.remove(folder); return }
        let current = keepable(bundle)
        let other = keepable(copy)
        if current && other {
            // Keep what is in place; the other genuine copy becomes the single rollback copy.
            let rollback = UpdateFiles.rollback(for: bundle)
            UpdateFiles.remove(rollback)
            if UpdateFiles.rename(copy, rollback) { UpdateFiles.remove(folder) }
        } else if current {
            UpdateFiles.remove(folder)
        } else if other {
            // The copy in the folder is the genuine one: it goes to the bundle path, the failing one is removed.
            let moved = UpdateFiles.exists(bundle) ? renamex_np(copy.path, bundle.path, UInt32(RENAME_SWAP)) == 0
                                                    : UpdateFiles.rename(copy, bundle)
            if moved { UpdateFiles.remove(folder) }
        }
    }

    /// The facts of a copy found at launch, with the team requirement, against `UpdateVerdict.keepable`.
    private func keepable(_ url: URL) -> Bool {
        guard let team = running.teamID else { return false }
        let b = inspector.facts(url, team: team, identifier: running.bundleID)
        return UpdateVerdict.keepable(facts(b, downloaded: 0, declared: 0, build: nil), running: running)
    }

    private func fail(_ reason: UpdateFailure) {
        if !Task.isCancelled { apply(.fail(reason)) }
    }

    private func discard() {
        held?.stage.discard()
        held = nil
        swapped = false
    }

    private func runInstall(_ offer: UpdateOffer) async {
        lastRefusal = nil
        guard let team = running.teamID, let key = running.key else { refuse(.unsupportedBuild); return }
        guard let folder = UpdateFiles.privateFolder(in: temporary, prefix: "ProxaUpdate.") else { fail(.disk); return }
        var stage: UpdateStage?
        var mounted: URL?
        var keep = false
        defer {
            if let mounted { image.detach(mounted) }
            if !keep { stage?.discard() }
            UpdateFiles.remove(folder)
        }
        guard UpdateFiles.mark(folder, "download") else { fail(.disk); return }

        // 1. The signed manifest and its signature, a few kilobytes, before anything large is fetched.
        let manifestData: Data
        let signatureData: Data
        do {
            manifestData = try await transport.fetch(offer.manifestURL, limit: UpdateManifest.byteLimit)
            signatureData = try await transport.fetch(offer.signatureURL, limit: UpdateManifest.signatureLimit)
        } catch UpdateTransportError.tooLarge {
            refuse(.manifestTooLarge); return
        } catch {
            fail(.network); return
        }
        guard !Task.isCancelled else { return }
        let rules = UpdateManifest.Check(running: running, offer: offer, beta: beta, now: now(), system: system)
        let outcome = UpdateManifest.accept(manifestData, signature: signatureData, verify: { message, signature in
            UpdateSignature.verify(key: key, message: message, signature: signature)
        }, rules)
        guard case .accepted(let manifest) = outcome else {
            if case .refused(let reason) = outcome { refuse(reason) }
            return
        }

        // 2. The DMG, capped at the size the manifest signs.
        let file: URL
        do {
            let size = Double(manifest.size)
            let limit = min(manifest.size, UpdateSource.assetLimit)
            file = try await transport.download(offer.url, limit: limit, into: folder) { [weak self] bytes in
                Task { @MainActor in self?.apply(.progress(Double(bytes) / size)) }
            }
        } catch UpdateTransportError.tooLarge {
            fail(.sizeMismatch); return
        } catch {
            fail(.network); return
        }
        guard !Task.isCancelled else { return }
        guard let downloaded = UpdateFiles.regularSize(file), file.deletingLastPathComponent().path == folder.path else {
            fail(.sizeMismatch); return
        }
        guard downloaded == manifest.size else { fail(.sizeMismatch); return }
        apply(.progress(1))
        guard apply(.downloaded) else { return }

        // 3. Size and SHA-256 against the signed manifest, before any signature check or mount. The file
        // stays open by descriptor until the mount.
        guard let download = UpdateDownload(file) else { fail(.sizeMismatch); return }
        let digest = await Task.detached { download.digest() }.value
        guard !Task.isCancelled else { return }
        guard let digest, manifest.matches(sha256: digest.hex, size: digest.size) else { refuse(.hashMismatch); return }

        // 4. The image's own Developer ID signature, before hdiutil parses a single byte of it.
        let inspector = self.inspector
        let imageSigned = await Task.detached { inspector.imageSigned(file, team: team) }.value
        guard !Task.isCancelled else { return }
        guard imageSigned else { refuse(.imageSignature); return }

        // Immediately before the mount: the same file, unchanged, and the same bytes hashed again.
        let again = await Task.detached { download.unchanged() ? download.digest() : nil }.value
        guard !Task.isCancelled else { return }
        guard let again, again.hex == digest.hex, again.size == digest.size, download.unchanged() else {
            refuse(.hashMismatch); return
        }

        // 5. Mount read only, check the bundle, copy it out, detach, check the copy.
        let mountPoint = folder.appendingPathComponent("mount", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            try image.attach(file, at: mountPoint)
            mounted = mountPoint
        } catch {
            fail(.mount); return
        }
        let source = mountPoint.appendingPathComponent("Proxa.app", isDirectory: true)
        guard UpdateFiles.realDirectory(source) else { refuse(.wrongIdentifier); return }
        let identifier = running.bundleID
        let first = await Task.detached { inspector.facts(source, team: team, identifier: identifier) }.value
        guard !Task.isCancelled else { return }
        if let refusal = verdict(first, downloaded: downloaded, manifest: manifest, offer: offer) {
            refuse(refusal); return
        }
        guard let made = UpdateStage(beside: bundle) else { fail(.notWritable); return }
        stage = made
        let staged = made.app
        let copied = await Task.detached { () -> Bool in
            (try? FileManager.default.copyItem(at: source, to: staged)) != nil
        }.value
        image.detach(mountPoint)
        mounted = nil
        guard !Task.isCancelled else { return }
        guard copied, made.intact() else { fail(.install); return }
        // The copy is what will run, so it is checked again from scratch.
        let second = await Task.detached { inspector.facts(staged, team: team, identifier: identifier) }.value
        guard !Task.isCancelled else { return }
        if let refusal = verdict(second, downloaded: downloaded, manifest: manifest, offer: offer) {
            refuse(refusal); return
        }
        guard made.intact() else { fail(.install); return }
        // Stop may run inside the state change, so the copy is kept only if the state really is ready.
        guard apply(.verified), state == .readyToInstall, !Task.isCancelled else { return }
        held = Held(stage: made, offer: offer, downloaded: downloaded, manifest: manifest)
        keep = true
    }

    private func runFinish(_ h: Held) async {
        guard let team = running.teamID else { discard(); fail(.verification); return }
        let identifier = running.bundleID
        let inspector = self.inspector
        let staged = h.stage.app
        guard h.stage.intact() else { discard(); fail(.install); return }
        // The copy once more, just before the swap: it may have waited.
        let again = await Task.detached { inspector.facts(staged, team: team, identifier: identifier) }.value
        guard !Task.isCancelled, held != nil, state == .readyToInstall else { return }
        if let refusal = verdict(again, downloaded: h.downloaded, manifest: h.manifest, offer: h.offer) {
            discard(); refuse(refusal); return
        }
        guard mayInstall(), apply(.swap) else { return }
        // "swapping" before the swap and "swapped" only once the final path passed, so a launch after a
        // crash anywhere in between checks both copies instead of trusting either.
        guard h.stage.mark("swapping") else { discard(); apply(.fail(.install)); return }
        guard checkpoint("swapping") else { return }
        guard swap(h.stage) else { discard(); apply(.fail(.install)); return }
        swapped = true
        guard checkpoint("swapped, not verified") else { return }
        // The final path is what will launch, so it is verified again in full. Any refusal swaps back.
        let bundle = self.bundle
        let final = await Task.detached { inspector.facts(bundle, team: team, identifier: identifier) }.value
        if let refusal = verdict(final, downloaded: h.downloaded, manifest: h.manifest, offer: h.offer) {
            lastRefusal = refusal
            guard checkpoint("refused") else { return }
            if restore(h.stage) {
                discard()
                apply(.fail(.install))
            } else {
                // Keep the folder and its "swapping" marker: it holds the previous version, and the next
                // launch checks both copies. Nothing about the bundle path is proven, so no "unchanged".
                held = nil
                swapped = false
                apply(.fail(.damaged))
            }
            return
        }
        h.stage.mark("swapped")
        guard checkpoint("swapped") else { return }
        if !relaunch(bundle) { undo() }
    }

    /// The previous version back in place: by descriptor, then by absolute path.
    private func restore(_ stage: UpdateStage) -> Bool {
        swapBack(stage) || swapBackByPath(stage)
    }

    /// Puts the previous version back after a swap and waits in readyToInstall with the verified copy.
    private func undo() {
        guard swapped, let h = held else { return }
        if restore(h.stage) {
            swapped = false
            h.stage.mark("staged")
            apply(.back)
        } else {
            held = nil
            swapped = false
            apply(.fail(.damaged))
        }
    }

    private func verdict(_ b: UpdateBundleFacts, downloaded: Int64, manifest: UpdateManifest, offer: UpdateOffer) -> UpdateRefusal? {
        let f = facts(b, downloaded: downloaded, declared: offer.size, build: manifest.build)
        return UpdateVerdict.refusal(f, offer: offer, running: running)
    }

    private func facts(_ b: UpdateBundleFacts, downloaded: Int64, declared: Int64, build: String?) -> UpdateFacts {
        UpdateFacts(downloaded: downloaded, declared: declared, hashMatches: true, imageSigned: true,
                    bundleID: b.bundleID, signingID: b.signingID, version: b.version, build: b.build,
                    manifestBuild: build, signatureValid: b.signatureValid, teamID: b.teamID,
                    notarised: b.notarised, stapled: b.stapled, gatekeeper: b.gatekeeper,
                    hardenedRuntime: b.hardenedRuntime)
    }

    private func refuse(_ refusal: UpdateRefusal) {
        lastRefusal = refusal
        fail(refusal == .systemTooOld ? .system : .verification)
    }
}

/// HTTPS to GitHub only. Ephemeral: no cookie, cache or stored credential. A fixed User-Agent, no other
/// identifying header, redirects only to the allowed hosts, system proxies bypassed as in CloudTransport.
struct URLSessionUpdateTransport: UpdateTransport {
    enum Purpose { case api, download }

    private final class Guard: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
        let purpose: Purpose
        let limit: Int64
        let folder: URL?
        let progress: (@Sendable (Int64) -> Void)?
        private let lock = NSLock()
        private var continuation: CheckedContinuation<URL, Error>?
        private var finished = false
        private var reported: Int64 = -1

        init(purpose: Purpose, limit: Int64, folder: URL?, progress: (@Sendable (Int64) -> Void)?) {
            self.purpose = purpose
            self.limit = limit
            self.folder = folder
            self.progress = progress
        }

        func allowed(_ url: URL?) -> Bool {
            purpose == .api ? UpdateHosts.apiAllowed(url) : UpdateHosts.downloadAllowed(url)
        }

        func wait(_ continuation: CheckedContinuation<URL, Error>) {
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }

        func finish(_ result: Result<URL, Error>) {
            lock.lock()
            let waiting = finished ? nil : continuation
            finished = true
            continuation = nil
            lock.unlock()
            waiting?.resume(with: result)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            if allowed(request.url) {
                completionHandler(request)
            } else {
                task.cancel()
                finish(.failure(UpdateTransportError.refused))
                completionHandler(nil)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // Certificate checks stay the system's. Any password or client certificate challenge is refused.
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
                completionHandler(.performDefaultHandling, nil)
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            if totalBytesWritten > limit || totalBytesExpectedToWrite > limit {
                downloadTask.cancel()
                finish(.failure(UpdateTransportError.tooLarge))
                return
            }
            let step = max(1, limit / 200)
            if totalBytesWritten - reported >= step {
                reported = totalBytesWritten
                progress?(totalBytesWritten)
            }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            guard let http = downloadTask.response as? HTTPURLResponse, http.statusCode == 200,
                  allowed(http.url), let folder else {
                finish(.failure(UpdateTransportError.status))
                return
            }
            guard let size = UpdateFiles.regularSize(location), size <= limit else {
                finish(.failure(UpdateTransportError.tooLarge))
                return
            }
            let target = folder.appendingPathComponent("download.dmg")
            do {
                try FileManager.default.moveItem(at: location, to: target)
                finish(.success(target))
            } catch {
                finish(.failure(UpdateTransportError.refused))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            finish(.failure(error ?? UpdateTransportError.refused))
        }
    }

    private func session(_ delegate: Guard, seconds: Double) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.connectionProxyDictionary = [:]
        config.httpAdditionalHeaders = ["User-Agent": UpdateSource.userAgent]
        config.waitsForConnectivity = false
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = seconds
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(UpdateSource.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    func release(beta: Bool) async throws -> Data {
        let url = beta ? UpdateSource.list : UpdateSource.latest
        guard UpdateHosts.apiAllowed(url) else { throw UpdateTransportError.refused }
        let delegate = Guard(purpose: .api, limit: Int64(UpdateSource.jsonLimit), folder: nil, progress: nil)
        let session = session(delegate, seconds: 30)
        defer { session.invalidateAndCancel() }
        var http = request(url)
        http.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: http, delegate: delegate)
        guard let answer = response as? HTTPURLResponse, UpdateHosts.apiAllowed(answer.url) else {
            throw UpdateTransportError.refused
        }
        if answer.statusCode == 404 { throw UpdateTransportError.notFound }
        guard answer.statusCode == 200 else { throw UpdateTransportError.status }
        guard answer.expectedContentLength <= Int64(UpdateSource.jsonLimit) else { throw UpdateTransportError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < UpdateSource.jsonLimit else { throw UpdateTransportError.tooLarge }
            data.append(byte)
        }
        return data
    }

    func fetch(_ url: URL, limit: Int) async throws -> Data {
        guard UpdateHosts.downloadAllowed(url), limit > 0 else { throw UpdateTransportError.refused }
        let delegate = Guard(purpose: .download, limit: Int64(limit), folder: nil, progress: nil)
        let session = session(delegate, seconds: 60)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request(url), delegate: delegate)
        guard let answer = response as? HTTPURLResponse, UpdateHosts.downloadAllowed(answer.url) else {
            throw UpdateTransportError.refused
        }
        if answer.statusCode == 404 { throw UpdateTransportError.notFound }
        guard answer.statusCode == 200 else { throw UpdateTransportError.status }
        guard answer.expectedContentLength <= Int64(limit) else { throw UpdateTransportError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw UpdateTransportError.tooLarge }
            data.append(byte)
        }
        return data
    }

    func download(_ url: URL, limit: Int64, into folder: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        guard UpdateHosts.downloadAllowed(url), limit > 0 else { throw UpdateTransportError.refused }
        let delegate = Guard(purpose: .download, limit: limit, folder: folder, progress: progress)
        let session = session(delegate, seconds: 20 * 60)
        defer { session.invalidateAndCancel() }
        let task = session.downloadTask(with: request(url))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                delegate.wait(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
            delegate.finish(.failure(CancellationError()))
        }
    }
}

/// Facts from the Security framework. Notarisation is the "notarized" requirement and the stapled ticket
/// read through SecCodeCopySigningInformation. The only external program is `spctl`, because Gatekeeper's
/// assessment API is not public; its exit status can only add a refusal, never stand in for a check, and
/// its output is discarded unread.
struct SecurityUpdateInspector: UpdateInspector {
    static let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures |
        kSecCSCheckNestedCode | kSecCSRestrictSymlinks | kSecCSRestrictToAppLike | kSecCSRestrictSidebandData)
    /// kSecCodeSignatureRuntime: the hardened runtime flag in the code directory.
    private static let runtimeFlag: UInt32 = 0x10000
    /// kSecCodeSignatureAdhoc.
    private static let adhocFlag: UInt32 = 0x2

    /// The running app. The update key, channel and expected Team ID come from the sealed Info.plist; the
    /// running process must satisfy the Developer ID requirement for that Team ID.
    func running() -> UpdateRunning {
        let info = Bundle.main.infoDictionary ?? [:]
        var result = UpdateRunning(bundleID: Bundle.main.bundleIdentifier ?? "",
                                   version: info["CFBundleShortVersionString"] as? String ?? "",
                                   build: info["CFBundleVersion"] as? String ?? "", teamID: nil, adHoc: true)
        result.key = UpdateKey.parse(info["ProxaUpdateKey"] as? String)
        result.channel = UpdateChannel.sealed(info["ProxaChannel"] as? String)
        result.expectedTeam = info["ProxaTeamID"] as? String
        var me: SecCode?
        var code: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code else { return result }
        let signing = Self.signing(code)
        result.teamID = signing.team
        result.adHoc = signing.flags & Self.adhocFlag != 0 || signing.team == nil
        if let expected = result.expectedTeam,
           let text = UpdateRequirement.text(team: expected, identifier: result.bundleID),
           let requirement = Self.requirement(text) {
            result.selfValid = SecCodeCheckValidity(me, [], requirement) == errSecSuccess
        }
        return result
    }

    func imageSigned(_ image: URL, team: String) -> Bool {
        guard let text = UpdateRequirement.imageText(team: team), let code = Self.code(image) else { return false }
        return Self.satisfies(code, text, flags: SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSRestrictSidebandData))
    }

    func facts(_ bundle: URL, team: String, identifier: String) -> UpdateBundleFacts {
        var facts = UpdateBundleFacts()
        let plist = Self.plist(bundle.appendingPathComponent("Contents/Info.plist"))
        facts.bundleID = plist["CFBundleIdentifier"] as? String
        facts.version = plist["CFBundleShortVersionString"] as? String
        facts.build = plist["CFBundleVersion"] as? String
        guard let code = Self.code(bundle), let text = UpdateRequirement.text(team: team, identifier: identifier) else {
            return facts
        }
        facts.signatureValid = Self.satisfies(code, text, flags: Self.strict)
        let signing = Self.signing(code)
        facts.signingID = signing.identifier
        facts.teamID = signing.team
        facts.hardenedRuntime = signing.flags & Self.runtimeFlag != 0
        facts.notarised = Self.satisfies(code, UpdateRequirement.notarised, flags: [])
        facts.stapled = Self.ticket(code)
        facts.gatekeeper = facts.signatureValid && Self.assess(bundle)
        return facts
    }

    /// The stapled notarisation ticket, as the Security framework reads it from the signature.
    private static func ticket(_ code: SecStaticCode) -> Bool {
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSContentInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let ticket = dict[kSecCodeInfoStapledNotarizationTicket as String] as? Data else { return false }
        return !ticket.isEmpty
    }

    static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }

    static func code(_ url: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess else { return nil }
        return code
    }

    private static func satisfies(_ code: SecStaticCode, _ text: String, flags: SecCSFlags) -> Bool {
        guard let requirement = requirement(text) else { return false }
        return SecStaticCodeCheckValidityWithErrors(code, flags, requirement, nil) == errSecSuccess
    }

    private static func signing(_ code: SecStaticCode) -> (identifier: String?, team: String?, flags: UInt32) {
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return (nil, nil, 0) }
        let identifier = dict[kSecCodeInfoIdentifier as String] as? String
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        let bits = (dict[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        return (identifier, team, bits)
    }

    /// A regular file under 1 MB, read as a property list. Anything else reads as empty.
    private static func plist(_ url: URL) -> [String: Any] {
        guard let size = UpdateFiles.regularSize(url), size < 1_048_576,
              let data = try? Data(contentsOf: url),
              let value = try? PropertyListSerialization.propertyList(from: data, format: nil) else { return [:] }
        return value as? [String: Any] ?? [:]
    }

    private static func assess(_ bundle: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
        process.arguments = ["--assess", "--type", "execute", bundle.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationReason == .exit && process.terminationStatus == 0
    }
}

/// hdiutil, read only, never browsed, never auto-opened, at a mount point inside the private folder.
/// Only the exit status is used. An image that asks for a licence agreement reads end of input and fails.
struct HdiutilUpdateImage: UpdateImage {
    enum Failure: Error { case attach }

    func attach(_ image: URL, at mountPoint: URL) throws {
        let arguments = ["attach", "-readonly", "-nobrowse", "-noautoopen", "-quiet",
                         "-mountpoint", mountPoint.path, image.path]
        guard Self.run(arguments) else { throw Failure.attach }
    }

    func detach(_ mountPoint: URL) {
        if !Self.run(["detach", "-quiet", mountPoint.path]) {
            _ = Self.run(["detach", "-quiet", "-force", mountPoint.path])
        }
    }

    private static func run(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationReason == .exit && process.terminationStatus == 0
    }
}
