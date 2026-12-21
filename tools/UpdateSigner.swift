import Foundation
import CryptoKit
import Darwin

/// The owner's side of update signing, shared by tools/update-key.sh, tools/update-sign.sh and the updater
/// check (which signs with a throwaway key made in memory, never written to disk). Never shipped in the app.
enum UpdateSigner {
    enum Failure: Error { case version, build, minimum, digest, key, manifest, product }

    /// The manifest bytes for one DMG. The channel follows the version: a prerelease is beta.
    static func manifest(version: String, build: String, sha256: String, size: Int64,
                         minimumMacOS: String, expires: Date, product: String? = nil) throws -> Data {
        guard let v = UpdateVersion(version), v.build == nil else { throw Failure.version }
        guard UpdateVersion.number(Substring(build)) != nil else { throw Failure.build }
        guard UpdateManifest.system(minimumMacOS) != nil else { throw Failure.minimum }
        guard UpdateManifest.hex(sha256), size > 0, size <= UpdateSource.assetLimit else { throw Failure.digest }
        if let product, !UpdateRequirement.validIdentifier(product) { throw Failure.product }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        var fields: [String: Any] = [
            "format": UpdateManifest.format,
            "version": v.core,
            "build": build,
            "channel": v.isPrerelease ? "beta" : "stable",
            "sha256": sha256,
            "size": size,
            "minimumMacOS": minimumMacOS,
            "expires": formatter.string(from: expires)
        ]
        if let product { fields["product"] = product }
        let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])
        // What the app will parse must be exactly what is signed.
        guard UpdateManifest.parse(data) != nil else { throw Failure.manifest }
        return data
    }

    /// The signature asset: base64 of the Ed25519 signature over the domain-prefixed manifest, one newline.
    static func sign(_ manifest: Data, with key: Curve25519.Signing.PrivateKey) throws -> Data {
        let signature = try key.signature(for: UpdateManifest.message(manifest))
        return Data((signature.base64EncodedString() + "\n").utf8)
    }

    static func publicKey(_ key: Curve25519.Signing.PrivateKey) -> String {
        key.publicKey.rawRepresentation.base64EncodedString()
    }

    /// The private key file holds 44 characters of base64 and an optional newline.
    static func privateKey(_ data: Data) throws -> Curve25519.Signing.PrivateKey {
        guard var text = String(data: data, encoding: .utf8) else { throw Failure.key }
        if text.hasSuffix("\n") { text.removeLast() }
        guard let raw = UpdateKey.parse(text) else { throw Failure.key }
        return try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    }

    static func encode(_ key: Curve25519.Signing.PrivateKey) -> Data {
        Data((key.rawRepresentation.base64EncodedString() + "\n").utf8)
    }

    /// The key matches the public key the owner expects, given as 44 characters of base64. Checked before
    /// anything is signed, so a wrong key file never produces a manifest.
    static func matches(_ key: Curve25519.Signing.PrivateKey, expected: String) -> Bool {
        guard let raw = UpdateKey.parse(expected) else { return false }
        return key.publicKey.rawRepresentation == raw
    }

    /// SHA-256 and size of a regular file, streamed from one descriptor opened without following a link.
    /// Any read error is an error: a partial hash is never returned.
    static func digest(_ url: URL) -> (hex: String, size: Int64)? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return digest(reading: { buffer, count in Darwin.read(fd, buffer, count) })
    }

    /// The loop on its own, so the check tool can make a read fail partway.
    static func digest(reading read: (UnsafeMutableRawPointer, Int) -> Int) -> (hex: String, size: Int64)? {
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        var total: Int64 = 0
        while true {
            let n = buffer.withUnsafeMutableBytes { read($0.baseAddress!, $0.count) }
            if n < 0 { return nil }
            if n == 0 { break }
            hasher.update(data: buffer[0..<n])
            total += Int64(n)
        }
        return (hasher.finalize().map { String(format: "%02x", $0) }.joined(), total)
    }
}
