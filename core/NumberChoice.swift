import Foundation

/// Only explicit spoken choices can navigate the numbered Proxa panel.
enum NumberChoice: Int, CaseIterable {
    case draft = 1, words, activity, commands, settings

    var title: String {
        switch self {
        case .draft: "Draft"
        case .words: "Words"
        case .activity: "Activity"
        case .commands: "Commands"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .draft: "doc.text"
        case .words: "character.book.closed"
        case .activity: "clock.arrow.circlepath"
        case .commands: "command"
        case .settings: "slider.horizontal.3"
        }
    }

    static func parse(_ text: String) -> NumberChoice? {
        guard !text.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint }) else { return nil }
        var phrase = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        // Only this isolated menu can interpret the two observed homophones.
        if phrase == "choose to" { return .words }
        if phrase == "choose for" { return .commands }
        if phrase.hasPrefix("choose number ") {
            phrase = "choose " + phrase.dropFirst("choose number ".count)
        }
        return switch phrase {
        case "choose 1", "choose one": .draft
        case "choose 2", "choose two": .words
        case "choose 3", "choose three": .activity
        case "choose 4", "choose four": .commands
        case "choose 5", "choose five": .settings
        default: nil
        }
    }
}
