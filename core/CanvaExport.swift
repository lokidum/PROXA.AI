import Foundation

/// Reserve incomplete Canva downloads so they cannot fall through to another
/// Drive action. Only a complete, addressed request can select a file type.
enum CanvaExport: Equatable, Sendable {
    case png, pdf, invalid

    static func parse(_ raw: String) -> Self? {
        let words = raw.lowercased().split { !$0.isLetter && !$0.isNumber }
        let request = words.drop(while: { ["proxa", "proxy", "proxes", "peroxa", "hey"].contains($0) })
        guard let verb = request.first, verb == "download" || verb == "export",
              request.dropFirst().contains("canva") else { return nil }

        // Australian dictation contracts “Canva as” to “Canva’s” before both file types.
        let normal = raw.replacingOccurrences(of:"’",with:"'")
        guard raw.utf8.count <= 96, normal.utf8.allSatisfy({ (32...126).contains($0) }),
              Drive.validWake(raw), let addressed = Drive.addressed(raw) else { return .invalid }
        var phrase = addressed.lowercased().replacingOccurrences(of:"’",with:"'")
            .replacingOccurrences(of:"download canva's ",with:"download canva as ",options:.anchored)
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        switch phrase {
        case "download canva as png", "download canva as p n g": return .png
        case "download canva as pdf standard", "download canva as p d f standard": return .pdf
        default: return .invalid
        }
    }
}
