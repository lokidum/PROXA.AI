import Foundation

/// The caller checks Stop before dispatch. The two literal strings are never
/// parsed again as commands. A malformed request cannot become a draft edit.
enum CanvaRevision: Equatable, Sendable {
    case change(String, String)
    case undo
    case invalid

    static func parse(_ raw: String) -> Self? {
        let tokens = raw.lowercased().split { !$0.isLetter && !$0.isNumber }
        let wakeWords: Set<Substring> = ["proxa", "proxy", "proxes", "peroxa", "hey"]
        let request = tokens.drop(while: { wakeWords.contains($0) })
        guard let verb = request.first, verb == "change" || verb == "undo",
              request.dropFirst().prefix(2).contains("canva") else { return nil }
        // A draft can name Canva as the word being corrected.
        if verb == "change", let canva = request.firstIndex(of:"canva"),
           request.dropFirst(canva - request.startIndex + 1).first == "to" { return nil }
        guard raw.utf16.count <= 560, Drive.validWake(raw), Drive.addressed(raw) != nil,
              !raw.unicodeScalars.contains(where: {
                  $0.properties.isDefaultIgnorableCodePoint || CharacterSet.controlCharacters.contains($0) ||
                  CharacterSet.newlines.contains($0)
              }) else { return .invalid }

        let words = raw.split(separator: " ").dropFirst()
        if verb == "undo" {
            var phrase = words.joined(separator: " ").lowercased()
            if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
            return ["undo canva", "undo canva edit"].contains(phrase) ? .undo : .invalid
        }

        guard words.prefix(4).map({ $0.lowercased() }) == ["change", "canva", "text", "from"] else { return .invalid }
        let arguments = words.dropFirst(4)
        let separators = arguments.filter { $0.lowercased() == "to" }
        guard separators.count == 1, let separator = separators.first else { return .invalid }
        // Slice the untouched transcript to retain spacing, punctuation and case.
        let source = raw[arguments[arguments.startIndex].startIndex..<separator.startIndex].trimmingCharacters(in: .whitespaces)
        let replacement = raw[separator.endIndex...].trimmingCharacters(in: .whitespaces)
        guard (1...240).contains(source.utf16.count), (1...240).contains(replacement.utf16.count) else { return .invalid }
        return .change(source, replacement)
    }
}
