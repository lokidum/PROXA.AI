import Foundation

/// Only a complete, addressed command can create a design element. The caller
/// checks emergency speech first. Never route the literal suffix as a command.
enum CanvaDictation: Equatable, Sendable {
    case insert(CanvaControl, String)
    case invalid

    static func parse(_ raw: String) -> Self? {
        guard CanvaControl.parse(raw) == nil else { return nil }

        // Reserve malformed attempts too, without intercepting ordinary notes
        // or searches that happen to mention a heading.
        let tokens = raw.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let wake = ["proxa", "proxy", "proxes", "peroxa", "hey"].contains(tokens.first ?? "")
        let command = tokens.dropFirst(wake ? 1 : 0)
        guard command.first == "add", command.dropFirst().first != "to",
              command.prefix(5).contains("heading") || command.prefix(5).contains("box") else { return nil }
        guard raw.utf16.count <= 320, Drive.validWake(raw), Drive.addressed(raw) != nil,
              !raw.unicodeScalars.contains(where: {
                  $0.properties.isDefaultIgnorableCodePoint || CharacterSet.controlCharacters.contains($0) ||
                  CharacterSet.newlines.contains($0)
              }) else { return .invalid }

        // Slice the original string so case, Unicode and interior spacing survive.
        let words = raw.split(separator: " ", maxSplits: 7)
        let prefix = words.dropFirst().prefix(5).map { $0.lowercased() }
        let action: CanvaControl
        let index: Int
        if prefix.starts(with: ["add", "a", "heading", "saying"]) {
            action = .heading
            index = 5
        } else if prefix == ["add", "a", "heading", "say", "in"] {
            // Australian speech can split “saying” here. Keep this exact
            // separator local to the command prefix, never alter the payload.
            action = .heading
            index = 6
        } else if prefix == ["add", "a", "text", "box", "saying"] {
            action = .textBox
            index = 6
        } else {
            return .invalid
        }
        guard words.indices.contains(index) else { return .invalid }
        let literal = raw[words[index].startIndex...].trimmingCharacters(in: .whitespaces)
        guard !literal.isEmpty, literal.utf16.count <= 240 else { return .invalid }
        return .insert(action, literal)
    }
}
