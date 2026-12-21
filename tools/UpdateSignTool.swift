import Foundation
import CryptoKit
import Darwin

/// Built and run only by tools/update-key.sh and tools/update-sign.sh, on the owner's Mac. It never prints a
/// private key, writes one only to a new file with mode 0600, and refuses a key file anyone else can read.
@main struct UpdateSignTool {
    static func stop(_ text: String) -> Never {
        FileHandle.standardError.write(Data((text + "\n").utf8))
        exit(2)
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        switch args.first {
        case "generate" where args.count == 2: generate(args[1])
        case "sign" where args.count == 9: sign(args)
        default: stop("Use tools/update-key.sh or tools/update-sign.sh.")
        }
    }

    /// A new key pair. The private key goes to a file that must not exist yet, created with mode 0600.
    static func generate(_ path: String) {
        let key = Curve25519.Signing.PrivateKey()
        let bytes = Array(UpdateSigner.encode(key))
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { stop("Could not create the key file. It must not exist yet.") }
        let written = Darwin.write(fd, bytes, bytes.count)
        let synced = fsync(fd) == 0
        close(fd)
        guard written == bytes.count, synced else { stop("Could not write the key file completely.") }
        print("Private key written to the path you gave, mode 0600. It was not printed.")
        print("Public key, for PROXA_UPDATE_PUBLIC_KEY in release builds:")
        print(UpdateSigner.publicKey(key))
    }

    /// sign KEY DMG VERSION BUILD MINIMUM DAYS PRODUCT EXPECTED: writes the manifest and signature beside the
    /// DMG. EXPECTED is the public key the owner expects, or "-" for no check; a mismatch stops before signing.
    static func sign(_ args: [String]) {
        let keyPath = args[1], dmg = URL(fileURLWithPath: args[2])
        var info = stat()
        guard lstat(keyPath, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { stop("The key path is not a regular file.") }
        guard info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            stop("The key file must be yours and mode 0600. Run: chmod 600 on it.")
        }
        guard let days = Int(args[6]), (1...365).contains(days) else { stop("Days must be 1 to 365.") }
        guard let keyData = FileManager.default.contents(atPath: keyPath),
              let key = try? UpdateSigner.privateKey(keyData) else { stop("The key file is not an update key.") }
        if args[8] != "-", !UpdateSigner.matches(key, expected: args[8]) {
            stop("Refused: the key file does not match EXPECTED_PUBLIC_KEY. Nothing was signed.")
        }
        let product: String? = args[7] == "-" ? nil : args[7]
        guard let digest = UpdateSigner.digest(dmg) else { stop("Could not read the DMG.") }
        let expires = Date().addingTimeInterval(Double(days) * 86_400)
        let manifest: Data
        do {
            manifest = try UpdateSigner.manifest(version: args[3], build: args[4], sha256: digest.hex, size: digest.size,
                                                 minimumMacOS: args[5], expires: expires, product: product)
        } catch {
            stop("Refused: check the version (MAJOR.MINOR.PATCH, optional -beta.N), the build (digits), the minimum macOS and the bundle identifier.")
        }
        guard let signature = try? UpdateSigner.sign(manifest, with: key) else { stop("Signing failed.") }
        guard let v = UpdateVersion(args[3]) else { stop("Bad version.") }
        let names = UpdateManifest.names(v)
        let folder = dmg.deletingLastPathComponent()
        write(manifest, to: folder.appendingPathComponent(names.manifest))
        write(signature, to: folder.appendingPathComponent(names.signature))
        print("Wrote \(names.manifest) and \(names.signature) beside the DMG.")
        print("Public key that verifies them: \(UpdateSigner.publicKey(key))")
    }

    static func write(_ data: Data, to url: URL) {
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard fd >= 0 else { stop("\(url.lastPathComponent) already exists. Nothing was overwritten.") }
        let bytes = Array(data)
        let written = Darwin.write(fd, bytes, bytes.count)
        close(fd)
        guard written == bytes.count else { stop("Could not write \(url.lastPathComponent).") }
    }
}
