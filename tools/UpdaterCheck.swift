import Foundation
import CryptoKit
import Security

/// Drives `apps/macos/Updater.swift`'s engine with a fake network, a fake disk image and a fake Security
/// inspector over real files in a private temporary folder, with real Ed25519 signatures from a throwaway key
/// made in memory (never written to disk) and real SHA-256. Proves that success swaps the bundle and keeps
/// one rollback copy, and that every failure, refusal, undo and Stop leaves the running bundle byte for byte
/// unchanged and removes every temporary file. Makes no network request and mounts nothing.
///
/// Honest about fakes: SecurityUpdateInspector's facts for a genuine release, HdiutilUpdateImage, the
/// URLSession limits and redirects, and the relaunch helper are only exercised through fakes here. The real
/// parts below are the requirement strings (compiled by SecRequirementCreateWithString), an ad hoc signed
/// bundle failing them, the stapled-ticket read, CryptoKit verification and the streamed SHA-256.

final class FakeTransport: UpdateTransport, @unchecked Sendable {
    private let lock = NSLock()
    var json = ""
    var releaseError: Error?
    var bytes = 0
    var downloadError: Error?
    var fetchError: Error?
    var slow = false
    /// A stale download.dmg is already in the folder, so moving the download into place fails.
    var planted = false
    var manifest = Data()
    var signature = Data()
    private(set) var downloads = 0
    private(set) var fetches = 0

    func release(beta: Bool) async throws -> Data {
        if let releaseError { throw releaseError }
        return Data(json.utf8)
    }

    func fetch(_ url: URL, limit: Int) async throws -> Data {
        lock.withLock { fetches += 1 }
        if let fetchError { throw fetchError }
        let data = url.lastPathComponent.hasSuffix(".sig") ? signature : manifest
        if data.count > limit { throw UpdateTransportError.tooLarge }
        return data
    }

    func download(_ url: URL, limit: Int64, into folder: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        lock.withLock { downloads += 1 }
        if let downloadError { throw downloadError }
        if Int64(bytes) > limit { throw UpdateTransportError.tooLarge }
        progress(Int64(bytes / 2))
        if slow {
            for _ in 0..<200 {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
        }
        let file = folder.appendingPathComponent("download.dmg")
        if planted {
            try Data("stale".utf8).write(to: file)
            throw UpdateDiskError.Write(underlying: CocoaError(.fileWriteFileExists))
        }
        try UpdaterCheck.payload(bytes).write(to: file)
        progress(Int64(bytes))
        return file
    }
}

final class ResultBox: @unchecked Sendable { var value: Bool? }

final class FakeImage: UpdateImage, @unchecked Sendable {
    var source: URL
    var fails = false
    var link = false
    private(set) var attached = 0
    private(set) var detached = 0
    private(set) var aborts = 0
    /// True if either call ever ran on the main thread, which the engine must never do.
    private(set) var onMain = false

    init(source: URL) { self.source = source }

    func abort() { aborts += 1 }

    func attach(_ image: URL, at mountPoint: URL) throws {
        if Thread.isMainThread { onMain = true }
        if fails { throw UpdateTransportError.refused }
        attached += 1
        let target = mountPoint.appendingPathComponent("Proxa.app")
        if link {
            try FileManager.default.createSymbolicLink(at: target, withDestinationURL: source)
        } else {
            try FileManager.default.copyItem(at: source, to: target)
        }
    }

    func detach(_ mountPoint: URL) {
        if Thread.isMainThread { onMain = true }
        detached += 1
        let items = (try? FileManager.default.contentsOfDirectory(at: mountPoint, includingPropertiesForKeys: nil)) ?? []
        for item in items { try? FileManager.default.removeItem(at: item) }
    }
}

/// Facts by call: 1 the mounted bundle, 2 the staged copy, 3 the copy just before the swap, 4 the final path.
final class FakeInspector: UpdateInspector, @unchecked Sendable {
    var identity: UpdateRunning
    var genuine: UpdateBundleFacts
    var bad: [Int: UpdateBundleFacts] = [:]
    var image = true
    var delay = false
    /// Runs inside the image signature check: stands in for a process changing the download meanwhile.
    var onImage: ((URL) -> Void)?
    /// Facts by path instead of by call, for the launch sweep.
    var judge: ((URL) -> UpdateBundleFacts)?
    private let lock = NSLock()
    private var calls = 0
    private(set) var imageCalls = 0

    init(identity: UpdateRunning, facts: UpdateBundleFacts) {
        self.identity = identity
        self.genuine = facts
    }

    func running() -> UpdateRunning { identity }

    func imageSigned(_ image: URL, team: String) -> Bool {
        lock.withLock { imageCalls += 1 }
        onImage?(image)
        return self.image
    }

    /// Call numbers whose check runs long, as a slow spctl would: up to 3 s, ended early only through the
    /// cancel flag of the cancellable form.
    var holds: Set<Int> = []

    func facts(_ bundle: URL, team: String, identifier: String) -> UpdateBundleFacts {
        facts(bundle, team: team, identifier: identifier, cancelled: { false })
    }

    func facts(_ bundle: URL, team: String, identifier: String, cancelled: @Sendable () -> Bool) -> UpdateBundleFacts {
        if delay { usleep(50_000) }
        let n = lock.withLock { () -> Int in calls += 1; return calls }
        if holds.contains(n) {
            let until = Date().addingTimeInterval(3)
            while Date() < until && !cancelled() { usleep(10_000) }
        }
        if let judge { return judge(bundle) }
        return bad[n] ?? genuine
    }
}

@main struct UpdaterCheck {
    static var passed = 0
    static var untouched = 0
    static let key = Curve25519.Signing.PrivateKey()

    static func expect(_ ok: Bool, _ name: String) {
        guard ok else {
            FileHandle.standardError.write(Data("Updater check failed: \(name)\n".utf8))
            exit(1)
        }
        passed += 1
    }

    static func payload(_ count: Int) -> Data { Data(repeating: 7, count: count) }

    static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Every path under the bundle with its bytes, plus the bundle folder's inode.
    static func snapshot(_ url: URL) -> [String: Data] {
        var result: [String: Data] = [:]
        var info = stat()
        if lstat(url.path, &info) == 0 { result["."] = Data("\(info.st_ino)".utf8) }
        let walker = FileManager.default.enumerator(atPath: url.path)
        while let item = walker?.nextObject() as? String {
            let path = url.appendingPathComponent(item)
            result[item] = (try? Data(contentsOf: path)) ?? Data("dir".utf8)
        }
        return result
    }

    static func makeBundle(_ url: URL, version: String, build: String, marker: String) throws {
        let contents = url.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "co.nunik.proxa.local", "CFBundleExecutable": "Proxa",
                                    "CFBundleShortVersionString": version, "CFBundleVersion": build]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: url.appendingPathComponent("Contents/Info.plist"))
        try Data(marker.utf8).write(to: contents.appendingPathComponent("Proxa"))
    }

    static func releaseJSON(_ tag: String, size: Int, host: String = "github.com", signed: Bool = true) -> String {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let core = version.split(separator: "+").first.map(String.init) ?? version
        let base = "https://\(host)/lokidum/PROXA.AI/releases/download/\(tag)/"
        func asset(_ name: String, _ size: Int) -> String {
            "{\"name\":\"\(name)\",\"size\":\(size),\"browser_download_url\":\"\(base)\(name)\"}"
        }
        var assets = [asset("Proxa-\(core).dmg", size)]
        if signed {
            assets.append(asset("Proxa-\(core).manifest.json", 300))
            assets.append(asset("Proxa-\(core).manifest.json.sig", 89))
        }
        return "{\"tag_name\":\"\(tag)\",\"body\":\"Fixes\",\"assets\":[\(assets.joined(separator: ","))]}"
    }

    static func manifest(version: String = "1.2.0", build: String = "41", bytes: Int = 4096,
                         days: Double = 30, product: String? = "co.nunik.proxa.local") -> Data {
        let expires = Date().addingTimeInterval(days * 86_400)
        return try! UpdateSigner.manifest(version: version, build: build, sha256: hex(payload(bytes)),
                                          size: Int64(bytes), minimumMacOS: "14.0", expires: expires, product: product)
    }

    /// The executable's text, which says which build a folder holds.
    static func marker(_ bundle: URL) -> String? {
        try? String(contentsOf: bundle.appendingPathComponent("Contents/MacOS/Proxa"), encoding: .utf8)
    }

    /// Genuine facts, except a failing signature for the builds named.
    static func judged(failing: Set<String>, unknown: Set<String> = []) -> (URL) -> UpdateBundleFacts {
        { url in
            var f = genuine
            if failing.contains(marker(url) ?? "") { f.signatureValid = false }
            if unknown.contains(marker(url) ?? "") { f.gatekeeper = false; f.gatekeeperUnknown = true }
            return f
        }
    }

    /// The next launch after a crash or a damaged install: a new engine over the same folders, then the sweep.
    @MainActor static func relaunched(_ r: Rig, failing: Set<String>, unknown: Set<String> = []) -> UpdateEngine {
        let inspector = FakeInspector(identity: identity, facts: genuine)
        inspector.judge = judged(failing: failing, unknown: unknown)
        // A new launch: the last run's deletes either finished or, when held, never ran. None is still running.
        settleRemovals()
        let next = UpdateEngine(transport: r.transport, inspector: inspector, image: r.image, bundle: r.bundle, temporary: r.temp)
        next.sweep()
        return next
    }

    /// Staging folders beside the bundle. Deletes run on a background queue, so every one queued so far is
    /// waited for before looking, unless they are being held to stand for a quit before they ran.
    static func unfinished(_ r: Rig) -> [URL] {
        settleRemovals()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: r.apps.path)) ?? []
        return names.filter { $0.hasPrefix(".Proxa-update.") }.map { r.apps.appendingPathComponent($0) }
    }

    static func sign(_ t: FakeTransport, _ data: Data, with signer: Curve25519.Signing.PrivateKey = key) {
        t.manifest = data
        t.signature = try! UpdateSigner.sign(data, with: signer)
    }

    static var identity: UpdateRunning {
        var r = UpdateRunning(bundleID: "co.nunik.proxa.local", version: "1.1.0", build: "40",
                              teamID: "ABCDE12345", adHoc: false)
        r.key = key.publicKey.rawRepresentation
        r.expectedTeam = "ABCDE12345"
        r.selfValid = true
        return r
    }
    static let genuine = UpdateBundleFacts(bundleID: "co.nunik.proxa.local", signingID: "co.nunik.proxa.local",
                                           version: "1.2.0", build: "41", signatureValid: true, teamID: "ABCDE12345",
                                           notarised: true, stapled: true, gatekeeper: true, hardenedRuntime: true)

    struct Rig {
        let root: URL
        let apps: URL
        let bundle: URL
        let temp: URL
        let image: FakeImage
        let inspector: FakeInspector
        let transport: FakeTransport
        let engine: UpdateEngine
    }

    @MainActor static func rig(_ name: String, identity: UpdateRunning = UpdaterCheck.identity) throws -> Rig {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("proxa-updater-check-\(getpid())-\(name)")
        try? FileManager.default.removeItem(at: root)
        let apps = root.appendingPathComponent("Applications")
        let temp = root.appendingPathComponent("tmp")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let bundle = apps.appendingPathComponent("Proxa.app")
        try makeBundle(bundle, version: "1.1.0", build: "40", marker: "old build")
        let fresh = root.appendingPathComponent("fixture/Proxa.app")
        try makeBundle(fresh, version: "1.2.0", build: "41", marker: "new build")
        let image = FakeImage(source: fresh)
        let inspector = FakeInspector(identity: identity, facts: genuine)
        let transport = FakeTransport()
        transport.json = releaseJSON("v1.2.0", size: 4096)
        transport.bytes = 4096
        sign(transport, manifest())
        let engine = UpdateEngine(transport: transport, inspector: inspector, image: image, bundle: bundle, temporary: temp)
        engine.relaunch = { _ in true }
        return Rig(root: root, apps: apps, bundle: bundle, temp: temp, image: image, inspector: inspector,
                   transport: transport, engine: engine)
    }

    /// True while queued deletes are held, as a crash or a quit before they ran leaves them.
    static var holding = false

    /// Waits for every delete queued so far, then holds the ones queued after, so none of them is running or
    /// can start while the folders are read or the next launch's sweep runs over them.
    static func hold() {
        UpdateFiles.drain()
        UpdateFiles.holdRemovals()
        holding = true
    }

    static func release() {
        holding = false
        UpdateFiles.releaseRemovals()
    }

    /// Every queued delete has finished, unless they are held. Called before any folder is read and before a
    /// relaunch's sweep, so a delete still running on the background queue never races either.
    static func settleRemovals() {
        if !holding { UpdateFiles.drain() }
    }

    /// The end of a case: waits for its queued deletes, then removes its folder, so a delete still running
    /// cannot make the removal fail part way and leave the folder in the temporary directory.
    static func finished(_ r: Rig) {
        if holding { expect(false, "queued deletes released before the case ends") }
        UpdateFiles.drain()
        try? FileManager.default.removeItem(at: r.root)
    }

    static func leftovers(_ rig: Rig) -> Bool {
        settleRemovals()
        let temp = (try? FileManager.default.contentsOfDirectory(atPath: rig.temp.path)) ?? []
        let apps = (try? FileManager.default.contentsOfDirectory(atPath: rig.apps.path)) ?? []
        return !temp.isEmpty || apps.contains { $0.hasPrefix(".Proxa-update.") }
    }

    /// Runs a failing or cancelled install and proves the running bundle and the temporary folders.
    @MainActor static func failing(_ name: String, expected: UpdateState, refusal: UpdateRefusal? = nil,
                                   mounts: Int? = nil, setup: (Rig) -> Void,
                                   during: ((UpdateEngine, UpdateState) -> Void)? = nil) async throws {
        let r = try rig(name)
        setup(r)
        let before = snapshot(r.bundle)
        await r.engine.check(beta: false, automatic: false, skipped: nil)
        if let during { r.engine.onChange = { state in during(r.engine, state) } }
        await r.engine.install()
        r.engine.onChange = nil
        if r.engine.state == .readyToInstall { r.engine.cancel() }
        expect(r.engine.state == expected, "\(name): state \(r.engine.state)")
        if let refusal { expect(r.engine.lastRefusal == refusal, "\(name): refusal \(String(describing: r.engine.lastRefusal))") }
        if let mounts { expect(r.image.attached == mounts, "\(name): mounted \(r.image.attached) times") }
        expect(snapshot(r.bundle) == before, "\(name): running bundle unchanged")
        expect(!leftovers(r), "\(name): temporary files removed")
        expect(!FileManager.default.fileExists(atPath: UpdateFiles.rollback(for: r.bundle).path), "\(name): no rollback copy")
        expect(r.image.detached >= r.image.attached, "\(name): every mount detached")
        untouched += 1
        finished(r)
    }

    @MainActor static func main() async {
        do {
            try await run()
            try await manifests()
            try await undoing()
            try await restoring()
            try await crashes()
            try await markerWrites()
            try await discarding()
            try sweeping()
            try forged()
            try unknownVerdicts()
            try await backgroundSweep()
            children()
            real()
            pins()
        } catch {
            FileHandle.standardError.write(Data("Updater check could not set up its fixtures\n".utf8))
            exit(1)
        }
        print("Updater check: \(passed) checks passed, running bundle unchanged after \(untouched) failures, undos and cancels, no network; fake-driven only: SecurityUpdateInspector on a genuine release, HdiutilUpdateImage, URLSession limits, relaunch helper")
    }

    @MainActor static func run() async throws {
        // Success: manifest, download, hash, image signature, mount, three checks, one swap, a final check,
        // one relaunch, and on quit a single rollback copy that LaunchServices does not register.
        do {
            let r = try rig("success")
            var seen: [UpdateState] = []
            var relaunched: [URL] = []
            r.engine.relaunch = { relaunched.append($0); return true }
            r.engine.onChange = { seen.append($0) }
            await r.engine.check(beta: false, automatic: true, skipped: nil)
            guard case .available(let offer) = r.engine.state else { expect(false, "success: offer"); return }
            expect(offer.size == 4096 && offer.version.core == "1.2.0", "success: offer details")
            expect(r.transport.downloads == 0 && r.transport.fetches == 0, "success: nothing fetched before Install")
            await r.engine.install()
            expect(r.engine.state == .installing, "success: installing")
            expect(relaunched == [r.bundle], "success: relaunch once")
            expect(r.transport.fetches == 2, "success: manifest and signature fetched")
            let marker = try String(contentsOf: r.bundle.appendingPathComponent("Contents/MacOS/Proxa"), encoding: .utf8)
            expect(marker == "new build", "success: new bundle in place")
            r.engine.commit()
            let rollback = UpdateFiles.rollback(for: r.bundle)
            expect(!rollback.lastPathComponent.hasSuffix(".app"), "success: rollback name is not an app")
            let old = rollback.appendingPathComponent("Contents/MacOS/Proxa")
            expect((try? String(contentsOf: old, encoding: .utf8)) == "old build", "success: rollback copy kept")
            expect(!leftovers(r), "success: temporary files removed")
            expect(r.image.attached == 1 && r.image.detached == 1, "success: mounted once, detached")
            expect(!r.image.onMain, "success: mount and detach ran off the main thread")
            expect(seen.contains(.verifying) && seen.contains(.readyToInstall), "success: verifying then ready")
            let progressed = seen.contains { if case .downloading(let p) = $0 { return p > 0 && p < 1 } else { return false } }
            expect(progressed, "success: progress reported")
            finished(r)
        }

        // Check outcomes that never download.
        do {
            let r = try rig("checks")
            let t = r.transport
            let before = snapshot(r.bundle)
            t.releaseError = UpdateTransportError.status
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .failed(.network), "network failure")
            t.releaseError = UpdateTransportError.notFound
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .upToDate, "no release published")
            t.releaseError = nil
            t.json = releaseJSON("v1.2.0", size: 4096, host: "evil.example")
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .failed(.badHost), "asset off GitHub")
            t.json = releaseJSON("v1.2.0", size: 4096, signed: false)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .failed(.noManifest), "release without a signed manifest")
            t.json = releaseJSON("v1.0.9", size: 4096)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .upToDate, "older release not offered")
            t.json = releaseJSON("v1.1.0", size: 4096)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .upToDate, "same version not offered")
            t.json = releaseJSON("v1.1.0+41", size: 4096)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state.isAvailable, "same version, higher build offered")
            r.engine.later()
            t.json = releaseJSON("v1.2.0", size: 4096)
            await r.engine.check(beta: false, automatic: true, skipped: "1.2.0")
            expect(r.engine.state == .upToDate, "skipped version hidden from an automatic check")
            await r.engine.check(beta: false, automatic: false, skipped: "1.2.0")
            expect(r.engine.state.isAvailable, "manual check shows a skipped version")
            r.engine.skip()
            expect(r.engine.state == .idle, "skip")
            await r.engine.install()
            expect(r.engine.state == .idle && t.downloads == 0, "install without an offer does nothing")
            expect(snapshot(r.bundle) == before && !leftovers(r), "checks never write")
            untouched += 1
            finished(r)
        }

        // Builds that cannot verify can check but never download.
        var adhoc = identity
        adhoc.adHoc = true
        adhoc.teamID = nil
        var keyless = identity
        keyless.key = nil
        var invalid = identity
        invalid.selfValid = false
        var otherTeam = identity
        otherTeam.expectedTeam = "ZZZZZ99999"
        for (name, who) in [("adhoc", adhoc), ("no key", keyless), ("self invalid", invalid), ("other team", otherTeam)] {
            let r = try rig(name, identity: who)
            let before = snapshot(r.bundle)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            expect(r.engine.state == .unsupportedBuild(UpdateVersion("1.2.0")), "\(name) sees the version only")
            await r.engine.install()
            expect(r.transport.downloads == 0 && r.transport.fetches == 0, "\(name) never downloads")
            expect(snapshot(r.bundle) == before, "\(name) unchanged")
            untouched += 1
            finished(r)
        }

        // Busy: Install does nothing at all.
        do {
            let r = try rig("busy")
            r.engine.mayInstall = { false }
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.engine.state.isAvailable && r.transport.fetches == 0, "busy: install refused before any fetch")
            finished(r)
        }

        try await failing("download", expected: .failed(.network)) { r in r.transport.downloadError = UpdateTransportError.status }
        try await failing("offline", expected: .failed(.network), mounts: 0) { r in
            r.transport.downloadError = URLError(.notConnectedToInternet)
        }
        // A full or read-only disk is its own outcome, never "could not reach GitHub".
        try await failing("disk full", expected: .failed(.diskFull), mounts: 0) { r in
            r.transport.downloadError = UpdateDiskError.Write(underlying: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)))
        }
        try await failing("quota full", expected: .failed(.diskFull), mounts: 0) { r in
            let under = NSError(domain: NSPOSIXErrorDomain, code: Int(EDQUOT))
            r.transport.downloadError = URLError(.cannotWriteToFile, userInfo: [NSUnderlyingErrorKey: under])
        }
        try await failing("read-only disk", expected: .failed(.diskWrite), mounts: 0) { r in
            let under = NSError(domain: NSPOSIXErrorDomain, code: Int(EROFS))
            r.transport.downloadError = UpdateDiskError.Write(underlying: CocoaError(.fileWriteVolumeReadOnly, userInfo: [NSUnderlyingErrorKey: under]))
        }
        try await failing("no write access", expected: .failed(.diskWrite), mounts: 0) { r in
            r.transport.downloadError = UpdateDiskError.Write(underlying: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)))
        }
        // A stale download.dmg in the way: "could not write to disk", and the install's own cleanup removes it.
        try await failing("download.dmg already there", expected: .failed(.diskWrite), mounts: 0) { r in
            r.transport.planted = true
        }
        try await failing("oversize", expected: .failed(.sizeMismatch), mounts: 0) { r in r.transport.bytes = 5000 }
        try await failing("short", expected: .failed(.sizeMismatch), mounts: 0) { r in r.transport.bytes = 4000 }
        try await failing("mount", expected: .failed(.mount)) { r in r.image.fails = true }
        // A mount that failed or timed out may still be attached, so the cleanup always tries one detach.
        do {
            let r = try rig("mount left attached")
            r.image.fails = true
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.image.detached == 1, "mount failure: the cleanup tries a detach (\(r.image.detached))")
            expect(!leftovers(r), "mount failure: the folder is removed after the detach was tried")
            finished(r)
        }
        try await failing("link", expected: .failed(.verification), refusal: .wrongIdentifier) { r in r.image.link = true }
        try await failing("image", expected: .failed(.verification), refusal: .imageSignature, mounts: 0) { r in
            r.inspector.image = false
        }
        try await failing("writable", expected: .failed(.notWritable)) { r in r.engine.replaceable = { _ in false } }
        try await failing("swap", expected: .failed(.install)) { r in r.engine.swap = { _ in false } }
        // The download changed between hashing and the mount: refused before hdiutil sees it.
        try await failing("dmg replaced after hashing", expected: .failed(.verification), refusal: .hashMismatch, mounts: 0) { r in
            r.inspector.onImage = { file in
                let other = file.deletingLastPathComponent().appendingPathComponent("other.dmg")
                try? payload(4096).write(to: other)
                _ = rename(other.path, file.path)
            }
        }
        try await failing("dmg rewritten in place after hashing", expected: .failed(.verification), refusal: .hashMismatch, mounts: 0) { r in
            r.inspector.onImage = { file in
                guard let handle = try? FileHandle(forWritingTo: file) else { return }
                try? handle.write(contentsOf: Data([8]))
                try? handle.close()
            }
        }

        var flips: [(String, UpdateBundleFacts)] = []
        var f = genuine
        f.bundleID = "co.nunik.other"; flips.append(("bundle id", f))
        f = genuine; f.signingID = nil; flips.append(("signing id", f))
        f = genuine; f.version = "1.3.0"; flips.append(("version", f))
        f = genuine; f.version = "1.1.0"; f.build = "39"; flips.append(("downgrade", f))
        f = genuine; f.build = "42"; flips.append(("build not the manifest's", f))
        f = genuine; f.signatureValid = false; flips.append(("signature", f))
        f = genuine; f.teamID = "ZZZZZ99999"; flips.append(("team", f))
        f = genuine; f.notarised = false; flips.append(("notarised", f))
        f = genuine; f.stapled = false; flips.append(("stapled", f))
        f = genuine; f.gatekeeper = false; flips.append(("gatekeeper", f))
        f = genuine; f.hardenedRuntime = false; flips.append(("runtime", f))
        f = genuine; f.gatekeeper = false; f.gatekeeperUnknown = true; flips.append(("gatekeeper unknown", f))
        for (name, facts) in flips {
            try await failing("mounted " + name, expected: .failed(.verification)) { r in r.inspector.bad[1] = facts }
            try await failing("staged " + name, expected: .failed(.verification)) { r in r.inspector.bad[2] = facts }
            try await failing("before swap " + name, expected: .failed(.verification)) { r in r.inspector.bad[3] = facts }
            // The final path after the swap: refused, swapped back, previous version in place.
            try await failing("final " + name, expected: .failed(.install)) { r in r.inspector.bad[4] = facts }
        }

        try await failing("stop downloading", expected: .idle, setup: { r in r.transport.slow = true }) { engine, state in
            if case .downloading(let p) = state, p > 0 { engine.cancel() }
        }
        try await failing("stop verifying", expected: .idle, setup: { r in r.inspector.delay = true }) { engine, state in
            if state == .verifying { engine.cancel() }
        }
        try await failing("stop when ready", expected: .idle, setup: { _ in }) { engine, state in
            if state == .readyToInstall { engine.cancel() }
        }
        try await failing("stop while installing is ignored, failure still safe", expected: .failed(.install), setup: { r in
            r.engine.swap = { _ in false }
        }) { engine, state in
            if state == .installing { engine.cancel() }
        }

        // Stop during the check of the waiting copy just before the swap ends that check at once, instead of
        // leaving the updater busy until it runs to the end.
        do {
            let r = try rig("stop during the last check")
            var allow = true
            r.engine.mayInstall = { allow }
            r.engine.onChange = { state in if state == .readyToInstall { allow = false } }
            let before = snapshot(r.bundle)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.engine.waiting, "stop during the last check: the copy waits")
            r.engine.onChange = nil
            allow = true
            r.inspector.holds = [3]
            let engine = r.engine
            let stopper = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 100_000_000)
                engine.cancel()
            }
            let started = Date()
            await r.engine.finish()
            await stopper.value
            expect(Date().timeIntervalSince(started) < 2, "stop during the last check: ended at once")
            expect(r.engine.state == .idle && !r.engine.busy, "stop during the last check: idle and free")
            expect(snapshot(r.bundle) == before && !leftovers(r), "stop during the last check: nothing swapped or left")
            untouched += 1
            finished(r)
        }
    }

    /// The signed manifest, with real Ed25519 signatures. Every refusal happens before the DMG is fetched,
    /// except a hash mismatch, which happens before any signature check or mount.
    @MainActor static func manifests() async throws {
        let other = Curve25519.Signing.PrivateKey()
        try await failing("wrong key", expected: .failed(.verification), refusal: .manifestSignature, mounts: 0) { r in
            sign(r.transport, manifest(), with: other)
        }
        try await failing("altered byte", expected: .failed(.verification), refusal: .manifestSignature, mounts: 0) { r in
            var data = r.transport.manifest
            data[data.count / 2] ^= 0x01
            r.transport.manifest = data
        }
        try await failing("altered signature", expected: .failed(.verification), refusal: .manifestSignature, mounts: 0) { r in
            let raw = UpdateManifest.signature(r.transport.signature)!
            var bad = raw
            bad[0] ^= 0x80
            r.transport.signature = Data((bad.base64EncodedString() + "\n").utf8)
        }
        try await failing("no signature prefix", expected: .failed(.verification), refusal: .manifestSignature, mounts: 0) { r in
            let plain = try! key.signature(for: r.transport.manifest)
            r.transport.signature = Data(plain.base64EncodedString().utf8)
        }
        try await failing("wrong hash", expected: .failed(.verification), refusal: .hashMismatch, mounts: 0) { r in
            let expires = Date().addingTimeInterval(86_400)
            let data = try! UpdateSigner.manifest(version: "1.2.0", build: "41", sha256: String(repeating: "a", count: 64),
                                                  size: 4096, minimumMacOS: "14.0", expires: expires)
            sign(r.transport, data)
        }
        try await failing("expired", expected: .failed(.verification), refusal: .expired, mounts: 0) { r in
            r.engine.now = { Date().addingTimeInterval(60 * 86_400) }
        }
        try await failing("replayed older manifest", expected: .failed(.verification), refusal: .manifestVersion, mounts: 0) { r in
            sign(r.transport, manifest(version: "1.0.0", build: "30"))
        }
        try await failing("manifest for another version", expected: .failed(.verification), refusal: .manifestVersion, mounts: 0) { r in
            sign(r.transport, manifest(version: "1.3.0", build: "50"))
        }
        try await failing("manifest build not the tag's", expected: .failed(.verification), refusal: .manifestVersion, mounts: 0) { r in
            r.transport.json = releaseJSON("v1.1.0+41", size: 4096)
            sign(r.transport, manifest(version: "1.1.0", build: "42"))
        }
        try await failing("oversize manifest", expected: .failed(.verification), refusal: .manifestTooLarge, mounts: 0) { r in
            r.transport.manifest = Data(repeating: 32, count: UpdateManifest.byteLimit + 1)
        }
        try await failing("manifest size differs", expected: .failed(.verification), refusal: .declaredMismatch, mounts: 0) { r in
            sign(r.transport, manifest(bytes: 4000))
        }
        try await failing("older macOS", expected: .failed(.system), refusal: .systemTooOld, mounts: 0) { r in
            r.engine.system = [13, 6, 0]
        }
        try await failing("manifest for another product", expected: .failed(.verification), refusal: .wrongProduct, mounts: 0) { r in
            sign(r.transport, manifest(product: "co.nunik.other"))
        }
        try await failing("manifest without a product", expected: .idle, mounts: 1) { r in
            sign(r.transport, manifest(product: nil))
            r.engine.mayInstall = { r.engine.state != .readyToInstall }
        }
        try await failing("manifest unreachable", expected: .failed(.network), mounts: 0) { r in
            r.transport.fetchError = UpdateTransportError.status
        }
    }

    /// The swap undone: the relaunch helper did not start, quitting was cancelled, or the swap had to wait.
    @MainActor static func undoing() async throws {
        do {
            let r = try rig("no helper")
            r.engine.relaunch = { _ in false }
            let before = snapshot(r.bundle)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.engine.state == .readyToInstall, "no helper: back to ready")
            expect(snapshot(r.bundle) == before, "no helper: previous version back in place")
            r.engine.relaunch = { _ in true }
            await r.engine.finish()
            expect(r.engine.state == .installing, "no helper: install now swaps again")
            r.engine.terminationCancelled()
            expect(r.engine.state == .readyToInstall, "quit cancelled: back to ready")
            expect(snapshot(r.bundle) == before, "quit cancelled: previous version back in place")
            r.engine.cancel()
            expect(r.engine.state == .idle && !leftovers(r), "Stop discards the waiting copy")
            expect(r.image.aborts >= 1, "Stop tells the image helper to end")
            expect(snapshot(r.bundle) == before, "undo: running bundle unchanged")
            untouched += 1
            finished(r)
        }
        do {
            let r = try rig("waits")
            var allow = true
            r.engine.mayInstall = { allow }
            r.engine.onChange = { state in if state == .readyToInstall { allow = false } }
            let before = snapshot(r.bundle)
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.engine.state == .readyToInstall && r.engine.waiting, "busy before the swap: waits")
            expect(snapshot(r.bundle) == before, "busy before the swap: nothing swapped")
            await r.engine.finish()
            expect(r.engine.state == .readyToInstall, "still busy: still waiting")
            allow = true
            r.engine.onChange = nil
            await r.engine.finish()
            expect(r.engine.state == .installing, "free again: install now swaps")
            r.engine.commit()
            expect(!leftovers(r), "waits: nothing left behind")
            finished(r)
        }
    }

    /// Putting the previous version back when the final path is refused or quitting is cancelled.
    @MainActor static func restoring() async throws {
        var refused = genuine
        refused.signatureValid = false
        // The descriptor exchange fails; the absolute-path exchange puts the previous version back.
        try await failing("final refused, swapped back by path", expected: .failed(.install)) { r in
            r.inspector.bad[4] = refused
            r.engine.swapBack = { _ in false }
        }
        let text = UpdateFailure.damaged.message
        expect(text.contains("may be damaged") && text.contains("Reinstall it from the download page"), "damaged: distinct text")
        expect(!text.contains("unchanged") && UpdateFailure.install.message.contains("unchanged"), "damaged: never says unchanged")

        // Both exchanges fail: a distinct failure, and the folder with the previous version is kept.
        do {
            let r = try rig("damaged")
            let before = snapshot(r.bundle)
            r.inspector.bad[4] = refused
            r.engine.swapBack = { _ in false }
            r.engine.swapBackByPath = { _ in false }
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.engine.state == .failed(.damaged), "damaged: state \(r.engine.state)")
            expect(marker(r.bundle) == "new build", "damaged: the refused copy is what sits at the bundle path")
            let kept = unfinished(r)
            expect(kept.count == 1, "damaged: one folder kept")
            if let folder = kept.first {
                expect(UpdateFiles.markedBy(folder) == "swapping", "damaged: marker still says swapping")
                expect(marker(folder.appendingPathComponent("Proxa.app")) == "old build", "damaged: previous version kept")
            }
            _ = relaunched(r, failing: ["new build"])
            expect(snapshot(r.bundle) == before, "damaged: next launch puts the previous version back")
            expect(unfinished(r).isEmpty && !leftovers(r), "damaged: refused copy removed at the next launch")
            untouched += 1
            finished(r)
        }

        // Undo after a cancelled quit, with both exchanges failing: damaged, never unchanged.
        do {
            let r = try rig("undo damaged")
            r.engine.relaunch = { _ in false }
            r.engine.swapBack = { _ in false }
            r.engine.swapBackByPath = { _ in false }
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            expect(r.engine.state == .failed(.damaged), "undo damaged: state \(r.engine.state)")
            expect(marker(r.bundle) == "new build", "undo damaged: verified copy in place")
            _ = relaunched(r, failing: [])
            expect(marker(r.bundle) == "new build", "undo damaged: next launch keeps the passing copy in place")
            let rollback = UpdateFiles.rollback(for: r.bundle)
            expect(marker(rollback) == "old build" && unfinished(r).isEmpty, "undo damaged: previous version kept as rollback")
            finished(r)
        }
    }

    /// A crash at each point between the "swapping" marker and the commit, then the next launch's sweep.
    @MainActor static func crashes() async throws {
        let points: [(String, Set<String>, String, String?)] = [
            ("swapping", [], "old build", "new build"),
            ("swapped, not verified", [], "new build", "old build"),
            ("swapped, not verified", ["new build"], "old build", nil),
            ("refused", ["new build"], "old build", nil),
            ("swapped", [], "new build", "old build")
        ]
        var n = 0
        for (point, failing, inPlace, kept) in points {
            n += 1
            let name = "crash at " + point + (failing.isEmpty ? "" : ", new copy fails")
            let r = try rig("crash\(n)")
            let before = snapshot(r.bundle)
            r.engine.checkpoint = { $0 != point }
            if point == "refused" {
                var f = genuine
                f.signatureValid = false
                r.inspector.bad[4] = f
            }
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            // A crash: no delete queued from here on ran, so the sweep alone must clean up.
            hold()
            await r.engine.install()
            expect(unfinished(r).count == 1, "\(name): the folder is left as a crash leaves it")
            _ = relaunched(r, failing: failing)
            release()
            expect(marker(r.bundle) == inPlace, "\(name): \(inPlace) at the bundle path")
            if inPlace == "old build" { expect(snapshot(r.bundle) == before, "\(name): previous version exactly") }
            let rollback = UpdateFiles.rollback(for: r.bundle)
            expect(marker(rollback) == kept, "\(name): rollback \(kept ?? "none")")
            expect(unfinished(r).isEmpty && !leftovers(r), "\(name): nothing unfinished left")
            finished(r)
        }

        // Quitting after the swap but before the final path passed: commit must not turn the previous version
        // into the rollback copy, so the next launch can still check both copies and put back the one that passes.
        for failing in [Set<String>(), Set(["new build"])] {
            n += 1
            let name = "quit during the final check" + (failing.isEmpty ? "" : ", new copy fails")
            let r = try rig("crash\(n)")
            let before = snapshot(r.bundle)
            let engine = r.engine
            r.engine.checkpoint = { point in
                guard point == "swapped, not verified" else { return true }
                engine.commit()
                return false
            }
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            await r.engine.install()
            UpdateFiles.drain()
            let kept = unfinished(r)
            expect(kept.count == 1, "\(name): the folder is kept")
            if let folder = kept.first {
                expect(UpdateFiles.markedBy(folder) == "swapping", "\(name): marker still says swapping")
                expect(marker(folder.appendingPathComponent("Proxa.app")) == "old build", "\(name): previous version still in the folder")
            }
            let rollback = UpdateFiles.rollback(for: r.bundle)
            expect(!FileManager.default.fileExists(atPath: rollback.path), "\(name): no rollback copy before the check passed")
            _ = relaunched(r, failing: failing)
            if failing.isEmpty {
                expect(marker(r.bundle) == "new build" && marker(rollback) == "old build", "\(name): new copy kept, old one as rollback")
            } else {
                expect(snapshot(r.bundle) == before, "\(name): previous version exactly back in place")
                expect(!FileManager.default.fileExists(atPath: rollback.path), "\(name): the refused copy is not kept")
            }
            expect(unfinished(r).isEmpty && !leftovers(r), "\(name): nothing unfinished left")
            finished(r)
        }
    }

    /// A marker write that fails (full or read-only disk) at each step: "swapping" before the swap, "swapped"
    /// after the final check, and "staged" when a cancelled quit undoes the swap. A genuine rollback copy
    /// from an earlier update is in place throughout; neither it nor the running bundle may ever be lost.
    @MainActor static func markerWrites() async throws {
        let steps: [(String, Set<UpdateStageMark>, Bool)] = [
            ("swapping write fails", [.swapping], false),
            ("swapped write fails", [.swapped], false),
            ("staged write fails on undo", [.staged], true),
            ("swapped and staged writes fail", [.swapped, .staged], false)
        ]
        var n = 0
        for (name, broken, quitCancelled) in steps {
            for crash in [false, true] {
                n += 1
                let label = name + (crash ? ", then a crash" : "")
                let r = try rig("marker\(n)")
                let rollback = UpdateFiles.rollback(for: r.bundle)
                try makeBundle(rollback, version: "1.0.0", build: "39", marker: "older build")
                let keep = snapshot(rollback)
                let before = snapshot(r.bundle)
                var relaunches = 0
                r.engine.relaunch = { _ in relaunches += 1; return true }
                r.engine.markWrite = { !broken.contains($0) }
                await r.engine.check(beta: false, automatic: false, skipped: nil)
                // With a crash no delete queued from here on ran, so the sweep alone must clean up. Without
                // one, the engine's own queued deletes must; `unfinished` and `leftovers` wait for them.
                if crash { hold() }
                await r.engine.install()
                if quitCancelled {
                    expect(r.engine.state == .installing && relaunches == 1, "\(label): swapped and restarting")
                    r.engine.terminationCancelled()
                }
                let state = r.engine.state
                if broken.contains(.swapped) || broken.contains(.staged) || broken.contains(.swapping) {
                    expect(state != .installing, "\(label): never left installing")
                }
                if broken == [.swapped] {
                    expect(state == .readyToInstall && relaunches == 0, "\(label): swap undone, no restart, \(state)")
                } else {
                    expect(state == .failed(.install), "\(label): plain failure, \(state)")
                }
                expect(snapshot(r.bundle) == before, "\(label): running bundle exactly as before")
                expect(snapshot(rollback) == keep, "\(label): genuine rollback copy kept")
                r.engine.commit()
                expect(snapshot(r.bundle) == before && snapshot(rollback) == keep, "\(label): a quit commits nothing")
                if crash {
                    // The next launch, whatever the marker on disk says.
                    _ = relaunched(r, failing: [])
                    release()
                    expect(snapshot(r.bundle) == before, "\(label): after the sweep, running bundle as before")
                    expect(snapshot(rollback) == keep, "\(label): after the sweep, rollback copy kept")
                } else if state == .readyToInstall {
                    // The verified copy waits beside a "staged" marker; Install now with the disk fixed works.
                    r.engine.markWrite = { _ in true }
                    await r.engine.finish()
                    expect(r.engine.state == .installing && relaunches == 1, "\(label): Install now swaps again")
                    r.engine.commit()
                    expect(marker(r.bundle) == "new build" && marker(rollback) == "old build", "\(label): then commits")
                }
                expect(unfinished(r).isEmpty && !leftovers(r), "\(label): nothing unfinished left")
                finished(r)
            }
        }
    }

    /// A copy being thrown away after a failure is queued for deletion; a quit before the delete runs must not
    /// let the next sweep move it into the rollback slot. And a staging folder whose marker is empty or
    /// unreadable (a write cut short) is removed, not ignored forever.
    @MainActor static func discarding() async throws {
        var refused = genuine
        refused.signatureValid = false
        for undoFails in [false, true] {
            let name = undoFails ? "staged write fails, quit before the delete" : "final refused, quit before the delete"
            let r = try rig(undoFails ? "discard2" : "discard1")
            let rollback = UpdateFiles.rollback(for: r.bundle)
            try makeBundle(rollback, version: "1.0.0", build: "39", marker: "older build")
            let keep = snapshot(rollback)
            let before = snapshot(r.bundle)
            if undoFails {
                r.engine.markWrite = { $0 != .staged }
            } else {
                r.inspector.bad[4] = refused
            }
            await r.engine.check(beta: false, automatic: false, skipped: nil)
            hold()
            await r.engine.install()
            if undoFails { r.engine.terminationCancelled() }
            expect(r.engine.state == .failed(.install), "\(name): plain failure, \(r.engine.state)")
            let queued = unfinished(r)
            expect(queued.count == 1, "\(name): the folder is still there before its delete")
            if let folder = queued.first {
                expect(UpdateFiles.markedBy(folder) == "discard", "\(name): marked discard before the delete was queued")
                expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Proxa.app").path),
                       "\(name): the copy was renamed away")
            }
            // The quit happens here: the next launch sweeps, with the newer copy judged genuine.
            _ = relaunched(r, failing: [])
            expect(snapshot(r.bundle) == before, "\(name): running bundle exactly as before")
            expect(snapshot(rollback) == keep, "\(name): genuine rollback copy not replaced")
            expect(unfinished(r).isEmpty, "\(name): the sweep removed the folder")
            release()
            expect(!leftovers(r), "\(name): nothing left behind")
            finished(r)
        }
        do {
            let r = try rig("torn markers")
            let fm = FileManager.default
            let empty = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
            expect(UpdateFiles.mark(empty, ""), "torn: empty marker written")
            try makeBundle(empty.appendingPathComponent("Proxa.app"), version: "1.2.0", build: "41", marker: "new build")
            let garbled = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
            try Data([0xff, 0xfe, 0x00]).write(to: garbled.appendingPathComponent(UpdateFiles.marker))
            let bare = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
            let before = snapshot(r.bundle)
            _ = relaunched(r, failing: [])
            expect(!fm.fileExists(atPath: empty.path), "torn: a folder with an empty marker is removed")
            expect(!fm.fileExists(atPath: garbled.path), "torn: a folder with an unreadable marker is removed")
            expect(fm.fileExists(atPath: bare.path), "torn: a folder without a marker file is still left alone")
            expect(snapshot(r.bundle) == before, "torn: running bundle unchanged")
            finished(r)
        }
    }

    /// A same-user process plants a folder with this app's prefix and a "swapped" or "swapping" marker.
    @MainActor static func forged() throws {
        for mark in ["swapped", "swapping"] {
            let r = try rig("forged " + mark)
            let fm = FileManager.default
            let rollback = UpdateFiles.rollback(for: r.bundle)
            try makeBundle(rollback, version: "1.0.0", build: "30", marker: "genuine rollback")
            let planted = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
            expect(UpdateFiles.mark(planted, mark), "forged \(mark): marker planted")
            try makeBundle(planted.appendingPathComponent("Proxa.app"), version: "9.9.9", build: "999", marker: "forged")
            let before = snapshot(r.bundle)
            _ = relaunched(r, failing: ["forged"])
            expect(!fm.fileExists(atPath: planted.path), "forged \(mark): failing copy removed")
            expect(marker(rollback) == "genuine rollback", "forged \(mark): never promoted, genuine rollback kept")
            expect(snapshot(r.bundle) == before, "forged \(mark): running bundle unchanged")
            finished(r)
        }
        // Neither copy passes: nothing is moved or deleted.
        let r = try rig("forged neither")
        let planted = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
        expect(UpdateFiles.mark(planted, "swapping"), "neither: marker planted")
        try makeBundle(planted.appendingPathComponent("Proxa.app"), version: "9.9.9", build: "999", marker: "forged")
        let before = snapshot(r.bundle)
        _ = relaunched(r, failing: ["forged", "old build"])
        expect(snapshot(r.bundle) == before && marker(planted.appendingPathComponent("Proxa.app")) == "forged", "neither passes: both left alone")
        finished(r)
    }

    /// A Gatekeeper timeout at launch is not a "no": every pass, fail and unknown for the bundle in place and the
    /// copy in an unfinished swap folder. With either unknown nothing is moved and nothing is deleted.
    @MainActor static func unknownVerdicts() throws {
        enum Answer { case pass, fail, unknown }
        for mark in ["swapping", "swapped"] {
            for current in [Answer.pass, .fail, .unknown] {
                for other in [Answer.pass, .fail, .unknown] {
                    let name = "settle \(mark) current \(current) copy \(other)"
                    let r = try rig(name)
                    let rollback = UpdateFiles.rollback(for: r.bundle)
                    let planted = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
                    expect(UpdateFiles.mark(planted, mark), "\(name): marker planted")
                    let copy = planted.appendingPathComponent("Proxa.app")
                    try makeBundle(copy, version: "1.2.0", build: "41", marker: "new build")
                    let before = snapshot(r.bundle)
                    var failing = Set<String>(), unknown = Set<String>()
                    if current == .fail { failing.insert("old build") }
                    if current == .unknown { unknown.insert("old build") }
                    if other == .fail { failing.insert("new build") }
                    if other == .unknown { unknown.insert("new build") }
                    _ = relaunched(r, failing: failing, unknown: unknown)
                    if current == .unknown || other == .unknown {
                        expect(snapshot(r.bundle) == before && marker(r.bundle) == "old build", "\(name): the bundle in place is untouched")
                        expect(FileManager.default.fileExists(atPath: planted.path) && marker(copy) == "new build", "\(name): the other copy is left where it was")
                        expect(!FileManager.default.fileExists(atPath: rollback.path), "\(name): nothing promoted to the rollback slot")
                    } else if current == .pass && other == .pass {
                        expect(marker(r.bundle) == "old build" && marker(rollback) == "new build", "\(name): the one in place stays, the other becomes the rollback")
                    } else if current == .pass {
                        expect(marker(r.bundle) == "old build" && !FileManager.default.fileExists(atPath: planted.path), "\(name): the failing copy is removed")
                    } else if other == .pass {
                        expect(marker(r.bundle) == "new build", "\(name): the passing copy takes the bundle path")
                    } else {
                        expect(marker(r.bundle) == "old build" && marker(copy) == "new build", "\(name): neither passes, nothing moved")
                    }
                    finished(r)
                }
            }
        }
        // A copy that fails whatever Gatekeeper says is a definite no, even with Gatekeeper unknown.
        let r = try rig("settle definite no")
        let planted = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
        expect(UpdateFiles.mark(planted, "swapping"), "definite no: marker planted")
        try makeBundle(planted.appendingPathComponent("Proxa.app"), version: "1.2.0", build: "41", marker: "new build")
        _ = relaunched(r, failing: ["new build"], unknown: ["new build"])
        expect(!FileManager.default.fileExists(atPath: planted.path) && marker(r.bundle) == "old build", "a copy that fails anyway is removed")
        finished(r)
    }

    /// The sweep runs off the main thread, counts as the engine's one piece of work, and reports an unknown answer.
    @MainActor static func backgroundSweep() async throws {
        let r = try rig("background sweep")
        let planted = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
        expect(UpdateFiles.mark(planted, "swapping"), "background: marker planted")
        let copy = planted.appendingPathComponent("Proxa.app")
        try makeBundle(copy, version: "1.2.0", build: "41", marker: "new build")
        let before = snapshot(r.bundle)
        let inspector = FakeInspector(identity: identity, facts: genuine)
        let onMain = ResultBox()
        let base = judged(failing: [], unknown: ["new build"])
        inspector.judge = { url in
            if Thread.isMainThread { onMain.value = true }
            usleep(100_000)
            return base(url)
        }
        let engine = UpdateEngine(transport: r.transport, inspector: inspector, image: r.image, bundle: r.bundle, temporary: r.temp)
        let task = Task { await engine.sweepInBackground() }
        await Task.yield()
        expect(engine.busy, "background: the sweep is the engine's one piece of work while it runs")
        await engine.check(beta: false, automatic: false, skipped: nil)
        expect(engine.state == .idle, "background: a check waits its turn and does nothing while the sweep runs")
        let unknown = await task.value
        expect(unknown, "background: an unknown answer is reported")
        expect(onMain.value != true, "background: no assessment ran on the main thread")
        expect(!engine.busy, "background: the engine is free again afterwards")
        expect(snapshot(r.bundle) == before && marker(copy) == "new build" && FileManager.default.fileExists(atPath: planted.path),
               "background: nothing moved or deleted on unknown")
        let clean = UpdateEngine(transport: r.transport, inspector: { let i = FakeInspector(identity: identity, facts: genuine); i.judge = judged(failing: []); return i }(),
                                 image: r.image, bundle: r.bundle, temporary: r.temp)
        let again = await clean.sweepInBackground()
        expect(!again, "background: a known answer reports no unknown")
        finished(r)
    }

    /// The launch sweep removes only this app's own leftovers.
    @MainActor static func sweeping() throws {
        let r = try rig("sweep")
        let fm = FileManager.default
        let download = UpdateFiles.privateFolder(in: r.temp, prefix: "ProxaUpdate.")!
        expect(UpdateFiles.mark(download, "download"), "sweep: marker written")
        // A stale download.dmg left by a run that crashed goes with its folder.
        try Data("stale".utf8).write(to: download.appendingPathComponent("download.dmg"))
        try fm.createDirectory(at: download.appendingPathComponent("mount"), withIntermediateDirectories: false)
        let foreign = r.temp.appendingPathComponent("ProxaUpdate.foreign")
        try fm.createDirectory(at: foreign, withIntermediateDirectories: false)
        let linked = r.temp.appendingPathComponent("ProxaUpdate.link")
        try fm.createSymbolicLink(at: linked, withDestinationURL: download)
        let staged = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
        expect(UpdateFiles.mark(staged, "staged"), "sweep: staged marker")
        let swapped = UpdateFiles.privateFolder(in: r.apps, prefix: ".Proxa-update.")!
        expect(UpdateFiles.mark(swapped, "swapped"), "sweep: swapped marker")
        try makeBundle(swapped.appendingPathComponent("Proxa.app"), version: "1.0.0", build: "30", marker: "older build")
        let before = snapshot(r.bundle)
        r.engine.sweep()
        expect(!fm.fileExists(atPath: download.path), "sweep: own download folder removed")
        expect(fm.fileExists(atPath: foreign.path), "sweep: folder without the marker kept")
        expect(UpdateFiles.exists(linked), "sweep: link kept")
        expect(!fm.fileExists(atPath: staged.path), "sweep: own staging folder removed")
        expect(!fm.fileExists(atPath: swapped.path), "sweep: swapped folder emptied")
        let kept = UpdateFiles.rollback(for: r.bundle).appendingPathComponent("Contents/MacOS/Proxa")
        expect((try? String(contentsOf: kept, encoding: .utf8)) == "older build", "sweep: previous version kept as rollback")
        expect(snapshot(r.bundle) == before, "sweep: running bundle unchanged")
        finished(r)
    }

    /// Real Security framework and CryptoKit calls, no fakes.
    static func real() {
        let texts = [UpdateRequirement.text(team: "ABCDE12345", identifier: "co.nunik.proxa.local")!,
                     UpdateRequirement.imageText(team: "ABCDE12345")!, UpdateRequirement.notarised]
        for text in texts {
            expect(SecurityUpdateInspector.requirement(text) != nil, "requirement compiles: \(text.prefix(40))")
        }
        expect(SecurityUpdateInspector.requirement("anchor apple generic and (") == nil, "a broken requirement does not compile")

        // An ad hoc signed bundle is validly signed but fails every Developer ID requirement.
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("proxa-updater-real-\(getpid())")
        try? fm.removeItem(at: root)
        let bundle = root.appendingPathComponent("Proxa.app")
        do {
            try makeBundle(bundle, version: "1.2.0", build: "41", marker: "x")
            let exe = bundle.appendingPathComponent("Contents/MacOS/Proxa")
            try fm.removeItem(at: exe)
            try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: exe)
        } catch { expect(false, "ad hoc fixture") }
        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--force", "--sign", "-", "--identifier", "co.nunik.proxa.local", bundle.path]
        codesign.standardOutput = FileHandle.nullDevice
        codesign.standardError = FileHandle.nullDevice
        expect((try? codesign.run()) != nil, "codesign ran")
        codesign.waitUntilExit()
        expect(codesign.terminationStatus == 0, "ad hoc signature made")
        if let code = SecurityUpdateInspector.code(bundle) {
            expect(SecStaticCodeCheckValidityWithErrors(code, [], nil, nil) == errSecSuccess, "ad hoc signature is valid")
        } else { expect(false, "ad hoc code object") }
        let facts = SecurityUpdateInspector().facts(bundle, team: "ABCDE12345", identifier: "co.nunik.proxa.local")
        expect(!facts.signatureValid, "ad hoc fails the Developer ID requirement")
        expect(facts.teamID == nil && !facts.notarised && !facts.stapled && !facts.gatekeeper, "ad hoc has no team, notarisation or ticket")
        expect(facts.signingID == "co.nunik.proxa.local" && facts.build == "41", "facts read from the real bundle")
        let plain = root.appendingPathComponent("plain.dmg")
        try? Data(repeating: 1, count: 1000).write(to: plain)
        expect(!SecurityUpdateInspector().imageSigned(plain, team: "ABCDE12345"), "an unsigned image fails")
        try? fm.removeItem(at: root)

        // CryptoKit and SHA-256.
        let data = manifest()
        let signature = UpdateManifest.signature(try! UpdateSigner.sign(data, with: key))!
        let pub = key.publicKey.rawRepresentation
        expect(UpdateSignature.verify(key: pub, message: UpdateManifest.message(data), signature: signature), "real signature verifies")
        expect(!UpdateSignature.verify(key: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation,
                                       message: UpdateManifest.message(data), signature: signature), "other key fails")
        expect(!UpdateSignature.verify(key: Data(count: 31), message: data, signature: signature), "malformed key fails")
        expect(UpdateKey.parse(pub.base64EncodedString()) == pub, "public key round trip")
        expect(UpdateSigner.publicKey(key) == pub.base64EncodedString(), "signer prints the matching public key")
        let encoded = UpdateSigner.encode(key)
        expect((try? UpdateSigner.privateKey(encoded))?.rawRepresentation == key.rawRepresentation, "private key round trip in memory")
        let file = fm.temporaryDirectory.appendingPathComponent("proxa-updater-digest-\(getpid())")
        try? Data("abc".utf8).write(to: file)
        let known = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        expect(UpdateDigest.sha256(file)?.hex == known && UpdateDigest.sha256(file)?.size == 3, "streamed SHA-256")
        expect(UpdateSigner.digest(file)?.hex == known, "signer SHA-256 agrees")
        expect(UpdateSigner.digest(fm.temporaryDirectory) == nil, "signer refuses to hash a folder")
        var reads = 0
        let partial = UpdateSigner.digest(reading: { buffer, count in
            reads += 1
            if reads > 1 { return -1 }
            memset(buffer, 1, 10)
            return 10
        })
        expect(partial == nil, "a read error partway gives no hash, never a partial one")
        expect(UpdateSigner.matches(key, expected: pub.base64EncodedString()), "expected public key matches")
        let stranger = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        expect(!UpdateSigner.matches(key, expected: stranger), "another expected public key stops signing")
        expect(!UpdateSigner.matches(key, expected: "short"), "a malformed expected key stops signing")
        let withProduct = manifest()
        expect(UpdateManifest.parse(withProduct)?.product == "co.nunik.proxa.local", "signer writes the product")
        let bad = try? UpdateSigner.manifest(version: "1.2.0", build: "41", sha256: hex(payload(1)), size: 1,
                                             minimumMacOS: "14.0", expires: Date(), product: "bad id!")
        expect(bad == nil, "signer refuses a malformed product")
        try? fm.removeItem(at: file)
    }

    /// The helper program runner behind hdiutil and spctl: bounded, and ended at once by Stop. It runs only
    /// /usr/bin/true, /usr/bin/false and /bin/sleep, which touch nothing.
    static func children() {
        let runner = UpdateChildren()
        expect(runner.run(.assess, program: "/usr/bin/true", arguments: [], timeout: 5) == .pass, "a helper that exits 0 passes")
        expect(runner.run(.assess, program: "/usr/bin/false", arguments: [], timeout: 5) == .fail, "a helper that exits 1 fails")
        expect(runner.run(.assess, program: "/nonexistent/helper", arguments: [], timeout: 5) == .unknown, "a helper that cannot start is unknown, not a no")
        let start = Date()
        let slow = runner.run(.attach, program: "/bin/sleep", arguments: ["30"], timeout: 0.4)
        let took = Date().timeIntervalSince(start)
        expect(slow == .unknown && took < 5, "a helper that outlives its timeout is ended and is unknown, not a no (\(Int(took * 1000)) ms)")
        // Ending a mount or an assessment never ends a detach: one count per kind of helper.
        var ended = 0
        let detachGroup = DispatchGroup()
        let tally = NSLock()
        for _ in 0..<200 {
            detachGroup.enter()
            DispatchQueue.global().async {
                let outcome = runner.run(.detach, program: "/bin/sleep", arguments: ["0.02"], timeout: 5)
                if outcome != .pass { tally.lock(); ended += 1; tally.unlock() }
                detachGroup.leave()
            }
            runner.abort(.attach)
            runner.abort(.assess)
        }
        expect(detachGroup.wait(timeout: .now() + 60) == .success && ended == 0, "aborting a mount or an assessment never ends a detach (\(ended) of 200 ended)")
        let started = Date()
        let never = runner.run(.attach, program: "/bin/sleep", arguments: ["30"], timeout: 20, cancelled: { true })
        expect(never == .unknown && Date().timeIntervalSince(started) < 2, "a Stop before the helper starts stops it from starting")
        expect(SecurityUpdateInspector.assess(URL(fileURLWithPath: "/tmp"), cancelled: { true }) == .unknown, "a cancelled Gatekeeper assessment is unknown")
        let group = DispatchGroup()
        let result = ResultBox()
        group.enter()
        DispatchQueue.global().async {
            result.value = runner.run(.attach, program: "/bin/sleep", arguments: ["30"], timeout: 20) == .unknown
            group.leave()
        }
        Thread.sleep(forTimeInterval: 0.3)
        let stopped = Date()
        runner.abort(.detach)
        Thread.sleep(forTimeInterval: 0.2)
        expect(group.wait(timeout: .now() + 0.01) == .timedOut, "Stop for another kind of helper leaves a mount running")
        runner.abort(.attach)
        expect(group.wait(timeout: .now() + 5) == .success, "Stop ends a mount that is starting")
        expect(Date().timeIntervalSince(stopped) < 4 && result.value == true, "an ended helper reports unknown promptly")
        // The cancel flag a long hash polls.
        let flag = UpdateCancelFlag()
        expect(!flag.isCancelled, "a new flag is clear")
        flag.cancel()
        expect(flag.isCancelled, "a cancelled flag stays set")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("proxa-digest-\(getpid())")
        try? Data(repeating: 7, count: 3_000_000).write(to: file)
        if let download = UpdateDownload(file) {
            expect(download.digest() != nil, "an uncancelled hash completes")
            expect(download.digest(cancelled: { true }) == nil, "a cancelled hash gives nothing, never a partial one")
        } else { expect(false, "digest fixture opens") }
        try? FileManager.default.removeItem(at: file)
        let api = URLSessionUpdateTransport.Collector(purpose: .api, limit: 10)
        expect(api.take(Data(repeating: 1, count: 10)) && !api.take(Data([1])), "release JSON is collected in chunks and capped")
        let good = URL(string: "https://api.github.com/repos/lokidum/PROXA.AI/releases/latest")!
        func answer(_ url: URL, _ status: Int, _ length: Int) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": String(length)])!
        }
        let judge = URLSessionUpdateTransport.Collector(purpose: .api, limit: 100)
        expect(judge.judge(answer(good, 200, 5)) == nil, "a 200 from the API host is read")
        expect(judge.judge(answer(good, 404, 0)) == .notFound, "a 404 is not found")
        expect(judge.judge(answer(good, 500, 0)) == .status, "another status is refused")
        expect(judge.judge(answer(good, 200, 101)) == .tooLarge, "a declared length past the cap is refused before any body")
        expect(judge.judge(answer(URL(string: "https://example.com/x")!, 200, 5)) == .refused, "another host is refused")
        let source = (try? String(contentsOfFile: "apps/macos/Updater.swift", encoding: .utf8)) ?? ""
        expect(!source.contains("for try await byte"), "the updater never reads a body a byte at a time")
        expect(!source.contains("waitUntilExit"), "no helper is waited for without a timeout")
        expect(source.contains("image.abort()") && source.contains("inspector.abort()"), "Stop ends the helper programs")
        expect(source.contains("UpdateFiles.removeLater(url, node: folderNode)"), "a staged copy is deleted off the main thread")
        expect(source.contains("cancelled: { flag.isCancelled }"), "the mount and the facts checks read the cancel flag")
        // The queued delete looks again immediately before it deletes.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("proxa-relook-\(getpid())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        var info = stat()
        _ = lstat(folder.path, &info)
        UpdateFiles.removeLater(folder, node: (info.st_dev, info.st_ino &+ 1))
        UpdateFiles.drain()
        expect(FileManager.default.fileExists(atPath: folder.path), "a folder that is no longer the one checked is not deleted")
        UpdateFiles.removeLater(folder, node: (info.st_dev, info.st_ino))
        UpdateFiles.drain()
        expect(!FileManager.default.fileExists(atPath: folder.path), "the checked folder is deleted")
    }

    /// Source pins for what a fake cannot show.
    static func pins() {
        let controller = (try? String(contentsOfFile: "apps/macos/UpdateController.swift", encoding: .utf8)) ?? ""
        expect(controller.contains("panel.sharingType = .none"), "update panel is kept out of screen captures")
        expect(controller.contains("\"From the release page (not checked by Proxa):\""), "release notes carry the fixed label")
        expect(controller.contains("Text(verbatim: offer.notes)"), "release notes are plain text")
        expect(controller.contains("do { try helper.run() } catch"), "quits only after the helper started")
        let screen = (try? String(contentsOfFile: "apps/macos/LearningScreen.swift", encoding: .utf8)) ?? ""
        expect(screen.contains("guard permitted(), window.owner.pid != getpid(), let match"), "OCR capture never takes Proxa's own windows")
        let updater = (try? String(contentsOfFile: "apps/macos/Updater.swift", encoding: .utf8)) ?? ""
        expect(updater.contains("kSecCSRestrictSidebandData"), "sideband data restricted")
        expect(!updater.contains("CodeResources"), "a CodeResources file is not taken as a ticket")
        let video = (try? String(contentsOfFile: "apps/macos/VideoSession.swift", encoding: .utf8)) ?? ""
        expect(video.contains("update.quitAnswered(proceed)"), "a deferred quit's answer reaches the updater")
        expect(video.contains("await MemoryWork.shared.idle()") && video.contains("update.quitGate.finish(memoryWorking: MemoryWork.shared.working)"),
               "the updater's quit waits for memory work and puts the update back if it is still running")
        expect(controller.contains("if !proceed { quitCancelled(savePending: true) }"), "a deferred quit answered with cancel undoes the swap")
        expect(controller.contains("guard !quitGate.pending else { return }\n        quitCancelled(savePending: false)"), "a quit cancelled at once undoes the swap")
        // A Stop that runs the cancel handler before the task waits must still resume it (UpdateHandoff, tested in core).
        expect(updater.components(separatedBy: "switch handoff.wait() {").count == 3, "both URLSession delegates use the one-shot hand-off")
        expect(updater.components(separatedBy: "case .duplicate: now = .failure(CancellationError())").count == 3,
               "a second wait is resumed at once with a cancellation, never kept over the first")
        expect(updater.contains("guard mark(h.stage, .swapped) else { undo(); return }"), "no restart without the swapped marker")
        expect(!updater.contains("h.stage.mark("), "every marker write goes through the checked path")
        expect(!updater.contains("private var finished = false"), "the download no longer keeps its own finished flag")
        let app = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
        expect(app.contains("UpdateController.shared.unsaved = "), "the app tells the updater about unsaved drafts")
        expect(controller.contains("c.draft = held.draft") && controller.contains("c.meetingReview = held.meetingReview"),
               "an install counts unsaved drafts, recovered transcripts and meeting reviews")
        // The ready text promises no automatic install: nothing installs when the activity ends.
        expect(!controller.contains("as soon as no meeting"), "ready text promises no automatic install")
        expect(controller.contains("Press Install now to put it in place"), "ready text says Install now puts it in place")
        // Install anyway: only on the draft block, a press-only confirmation whose default and Escape are Cancel.
        expect(controller.contains("Text(\"Install anyway\")") && controller.contains("if controller.offersInstallAnyway {"), "the panel offers Install anyway")
        expect(controller.contains("\"Your draft will be lost. This cannot be undone.\""), "the confirmation says the draft is lost")
        expect(controller.contains("Text(\"Install and lose the draft\")"), "the confirming button names the loss")
        expect(controller.contains("UpdateSchedule.offersInstallAnyway(plainContext)"), "Install anyway is decided in core")
        expect(app.contains("let meetingReview = model.meetingDraft || heldRecord || endedCaptions"),
               "any open meeting review blocks an install, saved or not")
        // The review line names Clear captions: it closes the review through interrupt("Ready") and never tells
        // the updater to stop, unlike Stop.
        expect(app.contains("@objc func clear() { interrupt(\"Ready\") }"), "Clear captions does not stop the update")
        let console = (try? String(contentsOfFile: "apps/macos/Console.swift", encoding: .utf8)) ?? ""
        expect(console.contains("wideButton(\"Clear captions\",action:owner.clear)"), "Clear captions is the control the line names")
        expect(controller.contains("UpdateDraftConsent.valid(consent, draft: draftToken(), update: offeredTag)"),
               "the confirmation covers only the draft and update it was given for")
        expect(app.contains("hasher.combine(model.revision)") && app.contains("hasher.combine(model.writing)"),
               "every draft edit changes the token")
        let ignore = (try? String(contentsOfFile: ".gitignore", encoding: .utf8)) ?? ""
        expect(ignore.contains("*.key") && ignore.contains("*.pem"), "key files ignored by git")
    }
}

extension UpdateState {
    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }
}
