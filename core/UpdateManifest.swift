import Foundation

/// The signed manifest that every update release carries beside its DMG. The owner signs it offline with an
/// Ed25519 key (tools/update-sign.sh); the app pins the public key at build time (Info.plist ProxaUpdateKey).
/// Everything here is pure: the signature check itself is passed in, so this file needs no crypto library,
/// and `apps/macos/Updater.swift` supplies CryptoKit's Curve25519 verification.
///
/// Order, enforced by `accept`: size caps, signature over the exact bytes, then parsing, product, channel, expiry,
/// the version rules and the declared size. Only after all of that does the DMG download start, and its
/// size and SHA-256 are compared with the manifest before any signature check or mount.
enum UpdateChannel: String, Equatable, CaseIterable {
    case stable, beta

    /// The channel sealed into the running build. Anything unknown reads as stable.
    static func sealed(_ raw: String?) -> UpdateChannel {
        raw == "beta" ? .beta : .stable
    }
}

/// The pinned public key: 32 bytes as 44 characters of standard base64.
enum UpdateKey {
    static func parse(_ text: String?) -> Data? {
        guard let text, text.utf8.count == 44, text.hasSuffix("=") else { return nil }
        let alphabet = text.utf8.dropLast().allSatisfy { c in
            (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 43 || c == 47
        }
        guard alphabet, let data = Data(base64Encoded: text), data.count == 32 else { return nil }
        guard data.base64EncodedString() == text else { return nil }
        return data
    }
}

struct UpdateManifest: Equatable {
    var version: UpdateVersion
    var build: String
    var channel: UpdateChannel
    /// 64 lowercase hexadecimal characters.
    var sha256: String
    var size: Int64
    var minimumSystem: [Int]
    var expires: Date
    /// The bundle identifier the manifest was signed for. Optional; when present it must be the running one.
    var product: String? = nil

    static let format = 1
    static let byteLimit = 4096
    static let signatureLimit = 256
    /// Prefixed to the manifest bytes before signing, so a signature made for anything else never verifies.
    static let domain = "proxa-update-manifest-v1\n"

    static func names(_ version: UpdateVersion) -> (manifest: String, signature: String) {
        let manifest = "Proxa-\(version.core).manifest.json"
        return (manifest, manifest + ".sig")
    }

    static func message(_ manifest: Data) -> Data {
        Data(domain.utf8) + manifest
    }

    /// The signature asset: base64 of 64 bytes, optionally followed by one newline.
    static func signature(_ data: Data) -> Data? {
        guard data.count <= signatureLimit, var text = String(data: data, encoding: .utf8) else { return nil }
        if text.hasSuffix("\n") { text.removeLast() }
        guard text.utf8.count == 88, let raw = Data(base64Encoded: text), raw.count == 64 else { return nil }
        return raw
    }

    private struct Wire: Decodable {
        var format: Int
        var version: String
        var build: String
        var channel: String
        var sha256: String
        var size: Int64
        var minimumMacOS: String
        var expires: String
        var product: String?
    }

    /// Strict parsing of bytes whose signature already verified. Any wrong field refuses the whole manifest.
    static func parse(_ data: Data) -> UpdateManifest? {
        guard data.count <= byteLimit, let wire = try? JSONDecoder().decode(Wire.self, from: data) else { return nil }
        guard wire.format == format else { return nil }
        guard let version = UpdateVersion(wire.version), version.build == nil else { return nil }
        guard UpdateVersion.number(Substring(wire.build)) != nil else { return nil }
        guard let channel = UpdateChannel(rawValue: wire.channel) else { return nil }
        // A beta is a prerelease and a stable release is not, so one can never pass as the other.
        guard (channel == .beta) == version.isPrerelease else { return nil }
        guard hex(wire.sha256) else { return nil }
        guard wire.size > 0, wire.size <= UpdateSource.assetLimit else { return nil }
        guard let minimum = system(wire.minimumMacOS) else { return nil }
        guard let expires = date(wire.expires) else { return nil }
        if let product = wire.product, !UpdateRequirement.validIdentifier(product) { return nil }
        return UpdateManifest(version: version, build: wire.build, channel: channel, sha256: wire.sha256,
                              size: wire.size, minimumSystem: minimum, expires: expires, product: wire.product)
    }

    static func hex(_ text: String) -> Bool {
        guard text.utf8.count == 64 else { return false }
        return text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    /// "14", "14.0" or "14.0.1".
    static func system(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let n = UpdateVersion.number(part) else { return nil }
            numbers.append(n)
        }
        while numbers.count < 3 { numbers.append(0) }
        return numbers
    }

    static func date(_ text: String) -> Date? {
        guard text.utf8.count == 20, text.hasSuffix("Z") else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    struct Check {
        var running: UpdateRunning
        var offer: UpdateOffer
        /// The person turned on "Include beta releases".
        var beta: Bool
        var now: Date
        /// The running macOS as major, minor, patch.
        var system: [Int]
    }

    enum Outcome: Equatable {
        case accepted(UpdateManifest)
        case refused(UpdateRefusal)
    }

    /// `verify(message, signature)` is the pinned key's Ed25519 check. It sees the bytes before parsing.
    static func accept(_ data: Data, signature raw: Data, verify: (Data, Data) -> Bool, _ c: Check) -> Outcome {
        guard c.running.supported else { return .refused(.unsupportedBuild) }
        guard data.count <= byteLimit, raw.count <= signatureLimit else { return .refused(.manifestTooLarge) }
        guard let signature = signature(raw), verify(message(data), signature) else {
            return .refused(.manifestSignature)
        }
        guard let m = parse(data) else { return .refused(.manifestUnreadable) }
        if let product = m.product, product != c.running.bundleID { return .refused(.wrongProduct) }
        if !channelAllowed(m.channel, running: c.running, beta: c.beta) { return .refused(.wrongChannel) }
        if !(c.now < m.expires) { return .refused(.expired) }
        if m.version.core != c.offer.version.core { return .refused(.manifestVersion) }
        if let tagged = c.offer.version.build, String(tagged) != m.build { return .refused(.manifestVersion) }
        guard let mine = c.running.parsed, let theirs = m.full else { return .refused(.notNewer) }
        if !(mine < theirs) { return .refused(.notNewer) }
        if m.size != c.offer.size { return .refused(.declaredMismatch) }
        if !atLeast(c.system, m.minimumSystem) { return .refused(.systemTooOld) }
        return .accepted(m)
    }

    /// The version with the manifest's build number, for the newer-than rule.
    var full: UpdateVersion? {
        guard let b = UpdateVersion.number(Substring(build)) else { return nil }
        return UpdateVersion(major: version.major, minor: version.minor, patch: version.patch,
                             prerelease: version.prerelease, build: b)
    }

    /// Stable is always allowed. Beta only for a build sealed as beta, or after the person opted in.
    static func channelAllowed(_ channel: UpdateChannel, running: UpdateRunning, beta: Bool) -> Bool {
        channel == .stable || running.channel == .beta || beta
    }

    static func atLeast(_ have: [Int], _ need: [Int]) -> Bool {
        guard have.count == 3, need.count == 3 else { return false }
        return !have.lexicographicallyPrecedes(need)
    }

    /// The downloaded file against the manifest, before any signature check or mount.
    func matches(sha256 digest: String, size bytes: Int64) -> Bool {
        bytes == size && digest == sha256
    }
}
