import Foundation

/// In-app updates from the repository's GitHub Releases. Every decision lives here as pure data: what the
/// release JSON may contain, which asset may be fetched and from where, how versions compare, when an
/// automatic check may run, which state may follow which, and whether a downloaded bundle may replace the
/// running one. `apps/macos/Updater.swift` only gathers facts and moves files. Nothing here touches the
/// network or the disk.
enum UpdateSource {
    static let owner = "lokidum"
    static let repository = "PROXA.AI"
    static let apiHost = "api.github.com"
    /// The only request an automatic or manual check makes. No query, no header that names the person.
    static let latest = URL(string: "https://api.github.com/repos/lokidum/PROXA.AI/releases/latest")!
    /// Used only when the beta setting is on, because the latest endpoint never returns a prerelease.
    static let list = URL(string: "https://api.github.com/repos/lokidum/PROXA.AI/releases")!
    /// A fixed page. Never a URL taken from the release JSON.
    static let downloadPage = URL(string: "https://github.com/lokidum/PROXA.AI/releases/latest")!
    /// Hosts a download may start on or be redirected to. Nothing else, ever. GitHub serves release assets
    /// from either storage host. TLS to these hosts is not the trust boundary: the pinned Ed25519 manifest
    /// signature, the SHA-256 in it and the code signature checks are.
    static let downloadHosts: Set<String> = ["github.com", "objects.githubusercontent.com",
                                             "release-assets.githubusercontent.com"]
    static let userAgent = "Proxa-Updater"
    static let jsonLimit = 512 * 1024
    static let assetLimit: Int64 = 300 * 1024 * 1024
    static let assetCountLimit = 64
    static let releaseCountLimit = 30
    static let notesLimit = 4000
    static let nameLimit = 128
}

/// A strict semantic version: MAJOR.MINOR.PATCH with ASCII digits and no leading zeros, an optional
/// prerelease after "-" and an optional build number after "+" (digits only). "1.10" is not a version.
struct UpdateVersion: Equatable, Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: [String]
    let build: Int?

    /// The version as an asset name carries it: no build number.
    var core: String {
        let base = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty { return base }
        return base + "-" + prerelease.joined(separator: ".")
    }
    var description: String { core }
    var isPrerelease: Bool { !prerelease.isEmpty }

    init?(_ raw: String, allowPrefix: Bool = false) {
        var text = Substring(raw)
        if allowPrefix && text.first == "v" { text = text.dropFirst() }
        guard !text.isEmpty, text.count <= 64 else { return nil }
        let ascii = text.unicodeScalars.allSatisfy { $0.isASCII }
        guard ascii else { return nil }
        var buildPart: Substring?
        if let plus = text.firstIndex(of: "+") {
            buildPart = text[text.index(after: plus)...]
            text = text[..<plus]
        }
        var prePart: Substring?
        if let dash = text.firstIndex(of: "-") {
            prePart = text[text.index(after: dash)...]
            text = text[..<dash]
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        guard let a = UpdateVersion.number(parts[0]) else { return nil }
        guard let b = UpdateVersion.number(parts[1]) else { return nil }
        guard let c = UpdateVersion.number(parts[2]) else { return nil }
        var pre: [String] = []
        if let prePart {
            let ids = prePart.split(separator: ".", omittingEmptySubsequences: false)
            for id in ids {
                guard UpdateVersion.identifier(id) else { return nil }
                pre.append(String(id))
            }
        }
        var buildNumber: Int?
        if let buildPart {
            guard let n = UpdateVersion.number(buildPart) else { return nil }
            buildNumber = n
        }
        major = a; minor = b; patch = c; prerelease = pre; build = buildNumber
    }

    init(major: Int, minor: Int, patch: Int, prerelease: [String] = [], build: Int? = nil) {
        self.major = major; self.minor = minor; self.patch = patch
        self.prerelease = prerelease; self.build = build
    }

    /// Digits only, at most nine of them, no leading zero unless the number is zero.
    static func number(_ text: Substring) -> Int? {
        guard !text.isEmpty, text.count <= 9 else { return nil }
        guard text.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        if text.count > 1 && text.first == "0" { return nil }
        return Int(text)
    }

    static func identifier(_ text: Substring) -> Bool {
        guard !text.isEmpty, text.count <= 20 else { return false }
        let allowed = text.utf8.allSatisfy { c in
            (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45
        }
        guard allowed else { return false }
        let digits = text.utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
        if digits && text.count > 1 && text.first == "0" { return false }
        return true
    }

    /// SemVer precedence. The build number breaks a tie only when both sides carry one.
    static func < (l: UpdateVersion, r: UpdateVersion) -> Bool {
        let left = [l.major, l.minor, l.patch]
        let right = [r.major, r.minor, r.patch]
        if left != right { return left.lexicographicallyPrecedes(right) }
        let order = preOrder(l.prerelease, r.prerelease)
        if order != 0 { return order < 0 }
        guard let lb = l.build, let rb = r.build else { return false }
        return lb < rb
    }

    static func == (l: UpdateVersion, r: UpdateVersion) -> Bool {
        !(l < r) && !(r < l)
    }

    /// -1, 0 or 1. A version without a prerelease outranks one with.
    static func preOrder(_ l: [String], _ r: [String]) -> Int {
        if l == r { return 0 }
        if l.isEmpty { return 1 }
        if r.isEmpty { return -1 }
        for i in 0..<min(l.count, r.count) {
            let a = l[i], b = r[i]
            if a == b { continue }
            let na = Int(a), nb = Int(b)
            if let na, let nb { return na < nb ? -1 : 1 }
            if na != nil { return -1 }
            if nb != nil { return 1 }
            return a < b ? -1 : 1
        }
        return l.count < r.count ? -1 : 1
    }
}

/// The running app, as the native side read it from its own bundle and signature.
struct UpdateRunning: Equatable {
    var bundleID: String
    var version: String
    var build: String
    /// nil when the signature has no Team ID, which is always the case for an ad hoc signature.
    var teamID: String?
    var adHoc: Bool
    /// The Ed25519 public key pinned at build time (Info.plist ProxaUpdateKey). nil: no update can be trusted.
    var key: Data? = nil
    /// The channel sealed at build time (Info.plist ProxaChannel).
    var channel: UpdateChannel = .stable
    /// The Team ID compiled in by the release build (Info.plist ProxaTeamID).
    var expectedTeam: String? = nil
    /// SecCodeCheckValidity on the running process against the Developer ID requirement for `expectedTeam`.
    var selfValid = false

    /// The running version with its prerelease kept, so 0.121.0-beta.1 sorts before 0.121.0.
    var parsed: UpdateVersion? {
        guard let v = UpdateVersion(version), v.build == nil else { return nil }
        guard let b = UpdateVersion.number(Substring(build)) else { return nil }
        return UpdateVersion(major: v.major, minor: v.minor, patch: v.patch, prerelease: v.prerelease, build: b)
    }

    /// Nothing can be verified without a Developer ID signature carrying the Team ID this build was compiled
    /// for, a valid signature on the running process and a pinned update key, so such a build may only check
    /// and point at the download page.
    var supported: Bool {
        guard !adHoc, selfValid, let teamID, let expectedTeam, key?.count == 32 else { return false }
        return UpdateRequirement.validTeam(teamID) && teamID == expectedTeam
    }
}

/// One update the person may install, built only from fields that passed every check.
struct UpdateOffer: Equatable {
    var version: UpdateVersion
    var tag: String
    var assetName: String
    var url: URL
    var size: Int64
    /// The signed manifest and its detached signature, on the same release.
    var manifestURL: URL
    var signatureURL: URL
    /// Plain text, capped, with control characters removed. Never shown as Markdown, never linked, never
    /// given to a model or the agent.
    var notes: String
}

enum UpdateFailure: String, Equatable, CaseIterable {
    case network, response, noRelease, noAsset, twoAssets, badHost, tooLarge, badVersion
    case sizeMismatch, mount, notWritable, verification, install, disk, noManifest, system, damaged
    /// The download could not be written because the disk or the person's quota is full.
    case diskFull
    /// The download could not be created, written or moved on this Mac for another reason.
    case diskWrite

    /// Fixed text only. No URL, host, path, version string from the server or release note ever appears.
    var message: String {
        switch self {
        case .network: "Proxa could not reach GitHub. Nothing was changed."
        case .response: "GitHub sent an answer Proxa could not read. Nothing was changed."
        case .noRelease: "No release is published yet."
        case .noAsset: "The release has no Proxa download for this version. Nothing was downloaded."
        case .twoAssets: "The release has more than one matching download, so Proxa refused it."
        case .badHost: "The download address is not on GitHub, so Proxa refused it."
        case .tooLarge: "The download is larger than Proxa allows, so it was refused."
        case .badVersion: "The release version is not a plain version number, so Proxa refused it."
        case .sizeMismatch: "The download size did not match the release. It was deleted."
        case .mount: "The download could not be opened read only. It was deleted."
        case .notWritable: "Proxa cannot replace itself where it is installed. Move Proxa to your Applications folder, or use the download page."
        case .verification: "The update failed a security check, so it was refused and deleted. Your current Proxa is unchanged."
        case .install: "The update could not be put in place. Your current Proxa is unchanged."
        case .disk: "There was not enough room or access for a private download folder. Nothing was changed."
        case .noManifest: "The release has no signed manifest, so Proxa refused it. Nothing was downloaded."
        case .system: "This update needs a newer version of macOS. Nothing was installed."
        // Only when putting the previous version back failed twice. Nothing about the bundle is proven then.
        case .damaged: "The update could not be put in place, and Proxa could not put the previous version back. Proxa may be damaged. Reinstall it from the download page."
        case .diskFull: "There is not enough free space to download the update. Nothing was changed."
        case .diskWrite: "Proxa could not write the update to disk. Nothing was changed."
        }
    }
}

/// The one hand-off between a URLSession delegate and the task awaiting it. The first outcome wins and the
/// awaiting task is resumed exactly once whatever the order, including an outcome that arrives before the task
/// waits (a Stop just as a download starts runs the cancel handler first). The caller holds one lock around
/// both calls and resumes outside it.
struct UpdateHandoff<Outcome> {
    private(set) var outcome: Outcome?
    private(set) var waiting = false
    private(set) var resumed = false

    /// What the caller does with the continuation of a task that just started waiting.
    enum Step {
        /// Keep it: `finish` resumes it later.
        case keep
        /// Resume it now with an outcome that arrived first.
        case resume(Outcome)
        /// A second wait. The first continuation stays kept; resume this one at once with a cancellation so it
        /// is never stored over the first and never left waiting.
        case duplicate
    }

    /// The task is waiting. Never nil, so a caller cannot mistake a second wait for "keep".
    mutating func wait() -> Step {
        guard !waiting else { return .duplicate }
        waiting = true
        guard let outcome, !resumed else { return .keep }
        resumed = true
        return .resume(outcome)
    }

    /// An outcome arrived. True when the kept continuation must be resumed with it now. Only the first outcome
    /// counts; later ones are ignored.
    mutating func finish(_ value: Outcome) -> Bool {
        guard outcome == nil else { return false }
        outcome = value
        guard waiting, !resumed else { return false }
        resumed = true
        return true
    }
}

/// The marker in the staging folder beside the running bundle. "staged" holds a verified copy, "swapping" is
/// written just before the swap and "swapped" only once the final path passed every check. Only a "swapped"
/// folder may be committed at quit; a quit at any other point leaves the folder, its marker and both copies for
/// the next launch's sweep, which checks both copies and never trusts the marker on its own.
enum UpdateStageMark: String, CaseIterable {
    case staged, swapping, swapped
    /// Written (with the copy inside renamed away) just before a copy is queued for background deletion, so a
    /// quit before the delete runs leaves a folder the sweep only removes and never settles into the rollback
    /// slot. Never reached through `allowed`.
    case discard

    /// The only changes the engine writes: staged to swapping just before the swap, swapping to swapped once the
    /// final path passed, and back to staged only when the swap is undone (`undo`): after a failed relaunch, a
    /// cancelled quit or a "swapped" marker that could not be written, the last of which leaves "swapping".
    static func allowed(from: UpdateStageMark, to: UpdateStageMark, undo: Bool = false) -> Bool {
        switch (from, to) {
        case (.staged, .swapping), (.swapping, .swapped): return true
        case (.swapped, .staged), (.swapping, .staged): return undo
        default: return false
        }
    }

    /// Whether quitting may turn the previous version into the rollback copy and remove the folder. `text` is
    /// the marker as read from the folder, already trimmed.
    static func mayCommit(_ text: String?) -> Bool {
        guard let text, let mark = UpdateStageMark(rawValue: text) else { return false }
        return mark == .swapped
    }

    enum Sweep: Equatable { case remove, settle, leave }

    /// What the launch sweep does with a folder carrying this app's prefix: a "staged" folder is removed, a
    /// "swapping" or "swapped" one is settled by checking both copies, anything else is left alone.
    /// `text` is nil when the folder or its marker file is not this user's (left alone), and empty when the
    /// marker file is this user's but empty or unreadable, as a write cut short by a full disk leaves it: such
    /// a folder is removed rather than ignored forever.
    static func sweep(_ text: String?) -> Sweep {
        guard let text else { return .leave }
        if text.isEmpty { return .remove }
        guard let mark = UpdateStageMark(rawValue: text) else { return .leave }
        switch mark {
        case .staged, .discard: return .remove
        case .swapping, .swapped: return .settle
        }
    }
}

/// Tells a failure to create, write or move the download on this Mac apart from a network failure, so a full
/// disk is never reported as "could not reach GitHub". Reads only error domains and codes, never a path or a
/// file name.
enum UpdateDiskError {
    /// Wraps an error from creating, writing or moving the download. It always maps to a disk outcome, even
    /// when the system's error names no reason.
    struct Write: Error {
        let underlying: Error
    }

    /// URLSession's own codes for a file it could not create, open, write, close, remove or move.
    private static let urlFileCodes: Set<Int> = [
        URLError.Code.cannotCreateFile.rawValue, URLError.Code.cannotOpenFile.rawValue,
        URLError.Code.cannotCloseFile.rawValue, URLError.Code.cannotWriteToFile.rawValue,
        URLError.Code.cannotRemoveFile.rawValue, URLError.Code.cannotMoveFile.rawValue
    ]
    private static let fullCodes: Set<Int> = [Int(ENOSPC), Int(EDQUOT)]
    private static let writeCodes: Set<Int> = [Int(EROFS), Int(EACCES), Int(EPERM), Int(EIO)]
    private static let cocoaWriteCodes: Set<Int> = [
        CocoaError.Code.fileWriteVolumeReadOnly.rawValue, CocoaError.Code.fileWriteNoPermission.rawValue,
        CocoaError.Code.fileWriteUnknown.rawValue, CocoaError.Code.fileWriteOutOfSpace.rawValue
    ]

    /// `.diskFull`, `.diskWrite`, or nil when the error is not about this Mac's disk. A network error stays
    /// nil even when it carries a POSIX code underneath, because a refused socket can also say EACCES or EPERM.
    static func failure(_ error: Error) -> UpdateFailure? {
        if let write = error as? Write {
            return full(write.underlying) ? .diskFull : .diskWrite
        }
        let top = error as NSError
        if top.domain == NSURLErrorDomain {
            guard urlFileCodes.contains(top.code) else { return nil }
            return full(error) ? .diskFull : .diskWrite
        }
        if full(error) { return .diskFull }
        for e in chain(error) where writeError(e) { return .diskWrite }
        return nil
    }

    /// The error and up to three underlying errors beneath it.
    private static func chain(_ error: Error) -> [NSError] {
        var result: [NSError] = []
        var current: NSError? = error as NSError
        while let e = current, result.count < 4 {
            result.append(e)
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return result
    }

    private static func full(_ error: Error) -> Bool {
        for e in chain(error) {
            if e.domain == NSPOSIXErrorDomain && fullCodes.contains(e.code) { return true }
            if e.domain == NSCocoaErrorDomain && e.code == CocoaError.Code.fileWriteOutOfSpace.rawValue { return true }
        }
        return false
    }

    private static func writeError(_ e: NSError) -> Bool {
        if e.domain == NSPOSIXErrorDomain { return writeCodes.contains(e.code) }
        if e.domain == NSCocoaErrorDomain { return cocoaWriteCodes.contains(e.code) }
        return false
    }
}

/// Why a downloaded bundle was refused. Any one is enough.
enum UpdateRefusal: String, Equatable, CaseIterable {
    case unsupportedBuild, declaredMismatch, sizeOverDeclared, sizeUnderDeclared, sizeOverCap, imageSignature
    case wrongIdentifier, wrongSigningIdentifier, versionMismatch, notNewer
    case badSignature, wrongTeam, notNotarised, noTicket, gatekeeper, noHardenedRuntime
    case manifestTooLarge, manifestSignature, manifestUnreadable, wrongChannel, expired, manifestVersion
    case systemTooOld, hashMismatch, buildMismatch, wrongProduct
}

/// Facts the native side gathered about a downloaded image and the bundle inside it, each by a Security
/// framework call or a file system read, never by parsing tool output.
struct UpdateFacts: Equatable {
    var downloaded: Int64
    var declared: Int64
    /// The download's SHA-256 and size equal the signed manifest's.
    var hashMatches: Bool
    /// The disk image's own signature satisfies the same team requirement.
    var imageSigned: Bool
    var bundleID: String?
    var signingID: String?
    var version: String?
    var build: String?
    /// The build number the signed manifest names. The bundle's CFBundleVersion must equal it.
    var manifestBuild: String?
    /// SecStaticCodeCheckValidity with strict, nested and all-architecture flags and the team requirement.
    var signatureValid: Bool
    var teamID: String?
    /// The "notarized" requirement holds. This is the notarisation check.
    var notarised: Bool
    /// SecCodeCopySigningInformation returns a stapled notarisation ticket (kSecCodeInfoStapledNotarizationTicket).
    var stapled: Bool
    /// `spctl --assess` exits 0. Only ever a further reason to refuse, never evidence on its own.
    var gatekeeper: Bool
    var hardenedRuntime: Bool

    /// Every fact a genuine update has. Tests flip one at a time from here.
    static func genuine(for offer: UpdateOffer, running: UpdateRunning) -> UpdateFacts {
        UpdateFacts(downloaded: offer.size, declared: offer.size, hashMatches: true, imageSigned: true,
                    bundleID: running.bundleID, signingID: running.bundleID,
                    version: offer.version.core, build: "999", manifestBuild: "999", signatureValid: true,
                    teamID: running.teamID, notarised: true, stapled: true,
                    gatekeeper: true, hardenedRuntime: true)
    }
}

enum UpdateVerdict {
    /// For a copy found at launch, with no manifest to compare: the same identifier, a valid Developer ID
    /// signature of the expected team, notarised with a stapled ticket, Gatekeeper and the hardened runtime,
    /// and a plain version. Only a copy that passes is ever put at the bundle path or in the rollback slot.
    static func keepable(_ f: UpdateFacts, running: UpdateRunning) -> Bool {
        guard running.supported, let team = running.teamID else { return false }
        guard f.bundleID == running.bundleID, f.signingID == running.bundleID else { return false }
        guard let version = f.version, UpdateRunning(bundleID: "", version: version, build: f.build ?? "",
                                                     teamID: nil, adHoc: true).parsed != nil else { return false }
        return f.signatureValid && f.teamID == team && f.notarised && f.stapled && f.gatekeeper && f.hardenedRuntime
    }

    /// nil means every fact holds. Otherwise the first refusal found; the update is deleted.
    static func refusal(_ f: UpdateFacts, offer: UpdateOffer, running: UpdateRunning) -> UpdateRefusal? {
        guard running.supported, let team = running.teamID else { return .unsupportedBuild }
        if f.declared != offer.size { return .declaredMismatch }
        if f.downloaded > f.declared { return .sizeOverDeclared }
        if f.downloaded < f.declared { return .sizeUnderDeclared }
        if f.downloaded <= 0 || f.downloaded > UpdateSource.assetLimit { return .sizeOverCap }
        if !f.hashMatches { return .hashMismatch }
        if !f.imageSigned { return .imageSignature }
        if f.bundleID != running.bundleID { return .wrongIdentifier }
        if f.signingID != running.bundleID { return .wrongSigningIdentifier }
        guard let version = f.version, version == offer.version.core else { return .versionMismatch }
        guard let mine = running.parsed else { return .notNewer }
        guard let theirs = UpdateRunning(bundleID: "", version: version, build: f.build ?? "",
                                         teamID: nil, adHoc: true).parsed else { return .notNewer }
        if !(mine < theirs) { return .notNewer }
        if f.manifestBuild == nil || f.build != f.manifestBuild { return .buildMismatch }
        if !f.signatureValid { return .badSignature }
        if f.teamID != team { return .wrongTeam }
        if !f.notarised { return .notNotarised }
        if !f.stapled { return .noTicket }
        if !f.gatekeeper { return .gatekeeper }
        if !f.hardenedRuntime { return .noHardenedRuntime }
        return nil
    }
}

/// The code requirement the downloaded bundle must satisfy. The Team ID is checked before it is ever put
/// into the requirement text, so nothing from a signature or a server can change the requirement.
enum UpdateRequirement {
    static func validTeam(_ team: String) -> Bool {
        guard team.utf8.count == 10 else { return false }
        return team.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) }
    }

    static func validIdentifier(_ id: String) -> Bool {
        guard !id.isEmpty, id.utf8.count <= 128 else { return false }
        return id.utf8.allSatisfy { c in
            (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 46
        }
    }

    /// The Developer ID Application leaf marker and the Developer ID intermediate marker. An Apple
    /// Development or Mac App Store certificate of the same team satisfies neither.
    static let developerID = "certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    static let intermediate = "certificate 1[field.1.2.840.113635.100.6.2.6] exists"

    static func text(team: String, identifier: String) -> String? {
        guard validTeam(team), validIdentifier(identifier) else { return nil }
        let ou = "certificate leaf[subject.OU] = \"\(team)\""
        return "anchor apple generic and identifier \"\(identifier)\" and \(developerID) and \(intermediate) and \(ou)"
    }

    /// For the disk image, which carries no bundle identifier of its own. Same Developer ID markers.
    static func imageText(team: String) -> String? {
        guard validTeam(team) else { return nil }
        let ou = "certificate leaf[subject.OU] = \"\(team)\""
        return "anchor apple generic and \(developerID) and \(intermediate) and \(ou)"
    }

    static let notarised = "notarized"
}

/// Which URLs an update may touch.
enum UpdateHosts {
    private static func plain(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else { return false }
        guard url.user == nil, url.password == nil else { return false }
        if let port = url.port, port != 443 { return false }
        return true
    }

    /// The release request and any redirect it follows.
    static func apiAllowed(_ url: URL?) -> Bool {
        guard let url, plain(url), url.host?.lowercased() == UpdateSource.apiHost else { return false }
        return url.query == nil && url.fragment == nil
    }

    /// Any hop of a download, including redirects.
    static func downloadAllowed(_ url: URL?) -> Bool {
        guard let url, plain(url), let host = url.host?.lowercased() else { return false }
        return UpdateSource.downloadHosts.contains(host)
    }

    /// The address the release JSON gives for the asset: on github.com, under this repository's release
    /// downloads, ending in exactly the asset name, with no query, fragment or dot segment.
    static func assetAllowed(_ raw: String, name: String) -> URL? {
        guard raw.utf8.count <= 512, let url = URL(string: raw) else { return nil }
        guard plain(url), url.host?.lowercased() == "github.com" else { return nil }
        guard url.query == nil, url.fragment == nil else { return nil }
        let path = url.path
        let prefix = "/\(UpdateSource.owner)/\(UpdateSource.repository)/releases/download/".lowercased()
        guard path.lowercased().hasPrefix(prefix) else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 7, parts.last.map(String.init) == name else { return nil }
        let bad = parts.contains { $0 == "." || $0 == ".." }
        if bad || raw.contains("%2F") || raw.contains("%2f") || raw.contains("\\") { return nil }
        return url
    }
}

/// The release JSON. Unknown fields are ignored; a wrong type anywhere refuses the whole answer.
private struct GitHubRelease: Decodable {
    var tag_name: String
    var draft: Bool?
    var prerelease: Bool?
    var body: String?
    var assets: [GitHubAsset]?
}

private struct GitHubAsset: Decodable {
    var name: String
    var size: Int64
    var browser_download_url: String
}

enum UpdateRelease {
    enum Outcome: Equatable {
        case offer(UpdateOffer)
        case none
        case refused(UpdateFailure)
    }

    /// Reads the answer to `UpdateSource.latest` (one object) or `UpdateSource.list` (an array), and picks
    /// the highest acceptable release. Drafts are always ignored, prereleases unless `beta` is on.
    static func parse(_ data: Data, beta: Bool) -> Outcome {
        guard !data.isEmpty, data.count <= UpdateSource.jsonLimit else { return .refused(.response) }
        let decoder = JSONDecoder()
        var releases: [GitHubRelease] = []
        if data.first(where: { !isSpace($0) }) == UInt8(ascii: "[") {
            guard let list = try? decoder.decode([GitHubRelease].self, from: data) else { return .refused(.response) }
            releases = Array(list.prefix(UpdateSource.releaseCountLimit))
        } else {
            guard let one = try? decoder.decode(GitHubRelease.self, from: data) else { return .refused(.response) }
            releases = [one]
        }
        var best: GitHubRelease?
        var bestVersion: UpdateVersion?
        for release in releases {
            if release.draft == true { continue }
            if release.prerelease == true && !beta { continue }
            guard let v = UpdateVersion(release.tag_name, allowPrefix: true) else {
                if releases.count == 1 { return .refused(.badVersion) }
                continue
            }
            if v.isPrerelease && !beta { continue }
            if let current = bestVersion, !(current < v) { continue }
            best = release
            bestVersion = v
        }
        guard let best, let version = bestVersion else { return .none }
        return offer(best, version: version)
    }

    /// Whether the offer is newer than the running build. A tag may carry a build number ("v1.2.0+41") to
    /// offer the same version with a higher build; without one, the same version is never newer.
    static func newer(_ offer: UpdateOffer, than running: UpdateRunning) -> Bool {
        guard let mine = running.parsed else { return false }
        return mine < offer.version
    }

    private static func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 }

    private static func offer(_ release: GitHubRelease, version: UpdateVersion) -> Outcome {
        let assets = release.assets ?? []
        guard assets.count <= UpdateSource.assetCountLimit else { return .refused(.response) }
        let name = "Proxa-\(version.core).dmg"
        let matching = assets.filter { $0.name == name }
        if matching.isEmpty { return .refused(.noAsset) }
        if matching.count > 1 { return .refused(.twoAssets) }
        let asset = matching[0]
        guard asset.size > 0, asset.size <= UpdateSource.assetLimit else { return .refused(.tooLarge) }
        guard let url = UpdateHosts.assetAllowed(asset.browser_download_url, name: name) else {
            return .refused(.badHost)
        }
        let names = UpdateManifest.names(version)
        let manifests = assets.filter { $0.name == names.manifest }
        let signatures = assets.filter { $0.name == names.signature }
        if manifests.isEmpty || signatures.isEmpty { return .refused(.noManifest) }
        if manifests.count > 1 || signatures.count > 1 { return .refused(.twoAssets) }
        guard let manifestURL = UpdateHosts.assetAllowed(manifests[0].browser_download_url, name: names.manifest),
              let signatureURL = UpdateHosts.assetAllowed(signatures[0].browser_download_url, name: names.signature) else {
            return .refused(.badHost)
        }
        let tag = String(release.tag_name.prefix(UpdateSource.nameLimit))
        let notes = plainNotes(release.body ?? "")
        return .offer(UpdateOffer(version: version, tag: tag, assetName: name, url: url, size: asset.size,
                                  manifestURL: manifestURL, signatureURL: signatureURL, notes: notes))
    }

    /// Release notes are untrusted. Control and format characters (bidi overrides, zero width) are dropped,
    /// runs of blank lines collapse, and the text is capped.
    static func plainNotes(_ raw: String) -> String {
        var out = String.UnicodeScalarView()
        var count = 0
        for scalar in raw.unicodeScalars {
            if count >= UpdateSource.notesLimit { break }
            let keep: Bool
            switch scalar.properties.generalCategory {
            case .control: keep = scalar == "\n" || scalar == "\t"
            case .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: keep = false
            default: keep = true
            }
            if keep { out.append(scalar); count += 1 }
        }
        var text = String(out)
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.unicodeScalars.count > UpdateSource.notesLimit { text += "\n…" }
        return text
    }
}

/// When an automatic check may run. A manual "Check now" ignores the interval and the connection type, but
/// never runs while a meeting, a capture or the agent loop is active either.
enum UpdateSchedule {
    static let interval: TimeInterval = 24 * 60 * 60

    struct Context {
        var automatic: Bool
        var lastCheck: Date?
        var now: Date
        var meeting = false
        var capture = false
        var agent = false
        /// A video export is writing a file.
        var export = false
        /// nil when the native side cannot tell.
        var expensive: Bool?
        var constrained: Bool?
        /// Unsaved work held only in memory, which a restart would lose. These never stop a check, only an
        /// install. A dictated or written draft with text in it.
        var draft = false
        /// A recovered transcript waiting for review in the command box.
        var recovered = false
        /// Memory work is queued or running (`MemoryWork.working`): a confirmed meeting save, a late removal, a
        /// Forget, the launch-time pending-removal job. It ends by itself within moments, and a restart must not
        /// cut it off. Never overridden, and it never stops a check.
        var memoryWork = false
        /// Any open meeting review, saved or not (edits made after Save are not tracked), or captions from a
        /// meeting that ended. Closing the review always clears it.
        var meetingReview = false
        /// The person pressed "Install and lose the draft" in the panel's confirmation. It clears the draft
        /// block only, never running work, a recovered transcript or an open meeting review.
        var draftLossConfirmed = false
    }

    static func busy(_ c: Context) -> Bool { c.meeting || c.capture || c.agent || c.export }

    static func due(_ c: Context) -> Bool {
        guard let last = c.lastCheck else { return true }
        let elapsed = c.now.timeIntervalSince(last)
        // A clock set back by more than a day must not block checks for good.
        if elapsed < -interval { return true }
        return elapsed >= interval
    }

    static func automaticAllowed(_ c: Context) -> Bool {
        guard c.automatic, !busy(c), due(c) else { return false }
        if c.expensive == true || c.constrained == true { return false }
        return true
    }

    static func manualAllowed(_ c: Context) -> Bool { !busy(c) }

    /// Starting an install and the swap itself: never during a meeting, a capture, the agent loop or an export,
    /// and never while unsaved work is held, because the restart would lose it.
    static func installAllowed(_ c: Context) -> Bool { installBlock(c) == nil }

    /// Why Install waits, or nil when nothing is in the way. Running work comes first (the meeting, capture, agent
    /// and export, then memory work), then unsaved work. The draft comes last, so confirming its loss can never
    /// let anything else through.
    static func installBlock(_ c: Context) -> UpdateInstallBlock? {
        if busy(c) { return .activity }
        if c.memoryWork { return .memoryWork }
        if c.meetingReview { return .meetingReview }
        if c.recovered { return .recovered }
        if c.draft && !c.draftLossConfirmed { return .draft }
        return nil
    }

    /// "Install anyway" is offered only when the draft is the one thing in the way.
    static func offersInstallAnyway(_ c: Context) -> Bool {
        var plain = c
        plain.draftLossConfirmed = false
        return installBlock(plain) == .draft
    }
}

/// The person's "Install and lose the draft": it covers one draft, as it was when they pressed it, and one
/// update. Any edit to the draft, another update, a swap that had to wait, an install that did not start, a
/// swap put back and the end of the update all make it void, so the person is asked again. A new launch
/// holds none.
struct UpdateDraftConsent: Equatable {
    /// A token that changes on every edit to the draft or to the text being edited. Never the text itself.
    let draft: Int
    /// The release tag the person was offered.
    let update: String

    enum Event { case progressed, waited, notStarted, putBack, ended }

    /// Valid only for the same draft and the same update.
    static func valid(_ consent: UpdateDraftConsent?, draft: Int, update: String?) -> Bool {
        guard let consent, let update else { return false }
        return consent.draft == draft && consent.update == update
    }

    /// What is left of it after an event: only moving forward (download, checks, ready) keeps it.
    static func after(_ event: Event, _ consent: UpdateDraftConsent?) -> UpdateDraftConsent? {
        event == .progressed ? consent : nil
    }
}

/// What stops an install, in plain words for the update panel. Fixed text only: never a word of the draft,
/// the transcript or the meeting.
enum UpdateInstallBlock: String, Equatable, CaseIterable {
    case activity, memoryWork, meetingReview, recovered, draft

    var message: String {
        switch self {
        case .activity: "Proxa installs once the meeting, capture, agent task or video export has ended."
        case .memoryWork: UpdateQuit.savingLine
        case .meetingReview: "Close the meeting review first, with Clear captions in Settings. Closing it with Stop also stops this update; you can check for it again afterwards."
        case .recovered: "Proxa will install this after you run or clear the transcript waiting for review."
        case .draft: "Your draft still has text, which restarting would lose. Copy or insert it, then remove it with Undo, or with Cancel while editing. By voice, say \(DraftClear.phrase). Or choose Install anyway."
        }
    }

    /// Only the draft may be overridden, and only through the panel's confirmation.
    var overridable: Bool { self == .draft }
}

/// The updater's states and the only transitions between them.
enum UpdateState: Equatable {
    case idle, checking, upToDate
    case available(UpdateOffer)
    case downloading(Double)
    case verifying, readyToInstall, installing
    case failed(UpdateFailure)
    /// The running build cannot verify anything. It may check, and then offers the download page only.
    case unsupportedBuild(UpdateVersion?)

    var active: Bool {
        switch self {
        case .checking, .downloading, .verifying, .readyToInstall, .installing: true
        default: false
        }
    }

    /// Stop may end these. An install swap is not interruptible.
    var cancellable: Bool {
        switch self {
        case .checking, .downloading, .verifying, .readyToInstall: true
        default: false
        }
    }
}

enum UpdateEvent: Equatable {
    case check
    case found(UpdateOffer)
    case none
    /// A click on Install. Nothing else can start a download.
    case install
    case progress(Double)
    case downloaded
    case verified
    case swap
    /// The swap was undone because the relaunch helper did not start or quitting was cancelled.
    case back
    case fail(UpdateFailure)
    case cancel
    case later
    case skip
}

enum UpdateMachine {
    /// The next state, or nil when the event is not allowed in this state and must be ignored.
    static func next(_ state: UpdateState, _ event: UpdateEvent, supported: Bool) -> UpdateState? {
        switch (state, event) {
        case (.checking, _), (.downloading, _), (.verifying, _), (.readyToInstall, _), (.installing, _):
            return during(state, event, supported: supported)
        case (_, .check): return .checking
        case (.available(let offer), .install):
            return supported ? .downloading(0) : .unsupportedBuild(offer.version)
        case (.available, .later), (.available, .skip): return .idle
        case (.failed, .later), (.upToDate, .later), (.unsupportedBuild, .later): return .idle
        default: return nil
        }
    }

    private static func during(_ state: UpdateState, _ event: UpdateEvent, supported: Bool) -> UpdateState? {
        if case .fail(let reason) = event {
            // While installing only two outcomes exist: put back (unchanged), or not provably put back.
            guard state == .installing else { return .failed(reason) }
            return reason == .damaged ? .failed(.damaged) : .failed(.install)
        }
        if event == .cancel { return state.cancellable ? .idle : nil }
        switch (state, event) {
        case (.checking, .found(let offer)): return supported ? .available(offer) : .unsupportedBuild(offer.version)
        case (.checking, .none): return supported ? .upToDate : .unsupportedBuild(nil)
        case (.downloading, .progress(let p)):
            guard p.isFinite else { return nil }
            return .downloading(min(1, max(0, p)))
        case (.downloading, .downloaded): return .verifying
        case (.verifying, .verified): return .readyToInstall
        case (.readyToInstall, .swap): return .installing
        case (.installing, .back): return .readyToInstall
        default: return nil
        }
    }

    /// Whether an automatic check should offer this version. A manual check always shows it.
    static func offerable(_ offer: UpdateOffer, skipped: String?, automatic: Bool) -> Bool {
        guard automatic, let skipped else { return true }
        return skipped != offer.version.core
    }
}

/// Where the running bundle lives decides whether it may replace itself.
enum UpdateLocation {
    /// `path` is the running bundle. Translocated, mounted and read-only locations are refused.
    static func replaceable(path: String, parentWritable: Bool, bundleWritable: Bool) -> Bool {
        guard parentWritable, bundleWritable, path.hasSuffix(".app") else { return false }
        if path.contains("/AppTranslocation/") { return false }
        if path.hasPrefix("/Volumes/") { return false }
        if path.hasPrefix("/System/") { return false }
        return true
    }
}

/// Launches in a row whose sweep left a copy alone because a Gatekeeper answer was unknown. Nothing is ever
/// moved or deleted on unknown. After `limit` in a row, Settings says so in one plain line.
enum UpdateUnknownLaunches {
    static let limit = 3
    static let line = "The update could not be checked at the last few launches, and nothing was changed. Proxa will try again next time it opens."

    /// The count after one more launch: one more when this launch was unknown, back to none when it was not.
    static func next(_ count: Int, unknown: Bool) -> Int { unknown ? min(count + 1, 1000) : 0 }

    static func shouldShow(_ count: Int) -> Bool { count >= limit }
}

/// How the updater's own quit treats memory work (`MemoryWork`): a confirmed meeting save, a late removal, a Forget.
/// An ordinary quit waits for it a short, bounded time (`TerminationHold`) and then goes, because a deletion also
/// leaves a note on disk (`PendingRemoval`) that the next launch finishes. The updater's quit waits the same way,
/// but a restart for an update must never be the thing that cuts off work that is still running: if the wait runs
/// out with memory work still going, the update is put back and Proxa stays open to finish it.
enum UpdateQuit {
    enum Reply: Equatable { case quit, putBack }

    /// The line while memory work is queued or running and Install waits. Fixed words, never a title or text.
    static let savingLine = "Proxa is finishing a save. Press Install again once it is done."
    /// The line after the wait ran out and the update was put back.
    static let putBackLine = "A save was still running, so the update was put back and Proxa stayed open. Install now tries again once it has finished."

    /// Whether `applicationShouldTerminate` must answer terminateLater: an export is still draining or memory work
    /// is queued or running. The updater reads the same answer to know its quit was deferred, not cancelled.
    static func deferred(draining: Bool, memoryWorking: Bool) -> Bool { draining || memoryWorking }

    /// The reply once the bounded wait has ended. An ordinary quit always goes. The updater's own quit goes only
    /// when memory work is idle; otherwise the update is put back instead of restarting.
    static func reply(updateRelaunch: Bool, memoryWorking: Bool) -> Reply {
        updateRelaunch && memoryWorking ? .putBack : .quit
    }
}

/// The order of quit calls. AppKit may call `applicationShouldTerminate` more than once while a `terminateLater` is
/// pending, and a person's Command Q can land between the updater starting its relaunch and its quit being answered.
/// This keeps one wait and exactly one reply, and marks the updater's own quit by a token taken just before it asks
/// to quit and consumed by the first call, so a later call from the person is an ordinary quit that is never refused.
struct UpdateQuitGate: Equatable {
    enum Entry: Equatable {
        /// Nothing is pending: terminate now.
        case terminateNow
        /// Start the one wait.
        case wait
        /// A reply is already pending: answer terminateLater and start nothing.
        case alreadyPending
    }

    private(set) var pending = false
    private var token = false
    private var updateQuit = false
    private var personJoined = false

    /// Taken in the updater's `quit()`, just before it asks the app to quit.
    mutating func arm() { token = true }

    /// Dropped when that ask returns without the first call having consumed it.
    mutating func disarm() { token = false }

    /// A call to `applicationShouldTerminate`. `deferred` is `UpdateQuit.deferred`.
    mutating func enter(deferred: Bool) -> Entry {
        if pending {
            // Someone asked again while the wait runs. If the first was the updater's, the person's quit now stands.
            personJoined = true
            return .alreadyPending
        }
        updateQuit = token
        token = false
        guard deferred else { return .terminateNow }
        pending = true
        personJoined = false
        return .wait
    }

    /// The reply once the wait ends: nil when none is pending (so a reply is never sent twice).
    mutating func finish(memoryWorking: Bool) -> UpdateQuit.Reply? {
        guard pending else { return nil }
        pending = false
        let update = updateQuit && !personJoined
        updateQuit = false
        personJoined = false
        return UpdateQuit.reply(updateRelaunch: update, memoryWorking: memoryWorking)
    }
}
