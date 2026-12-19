import Foundation

/// A spoken request for one Canva control. The caller must still validate
/// the active document and the control before dispatching a press.
enum CanvaControl: CaseIterable, Sendable {
    case customise, text, heading, textBox

    static func parse(_ raw: String) -> Self? {
        // Validate before addressed() normalises whitespace and punctuation.
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }),
              Drive.validWake(raw), let command = Drive.addressed(raw) else { return nil }
        var phrase = command.lowercased()
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        switch phrase {
        case "customise this template", "customize this template": return .customise
        case "show canva text": return .text
        case "add a heading": return .heading
        case "add a text box": return .textBox
        default: return nil
        }
    }
}
