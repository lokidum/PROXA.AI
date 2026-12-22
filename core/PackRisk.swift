import Foundation

/// One shared, conservative test for text that names a risky action. Refusing is safe, a wrong action is not.
enum PackRisk {
    private static let terms = [
        "quit", "restart", "shut down", "shutdown", "log out", "sign out", "lock", "close", "dont save",
        "discard", "force", "erase", "empty", "bin", "trash", "delete", "remove", "send", "post", "publish",
        "share", "submit", "pay", "buy", "order", "install", "uninstall", "reset", "format", "revert", "sign",
        "grant", "allow", "authorise", "authorize"
    ]

    /// Each term with simple inflections on its last word: s, d, ed, ing, and e or y endings.
    private static let phrases: [String] = terms.flatMap { term -> [String] in
        var parts = term.split(separator: " ").map(String.init)
        let last = parts.removeLast()
        var forms = [last, last + "s", last + "d", last + "ed", last + "ing"]
        if last.hasSuffix("e") { forms.append(String(last.dropLast()) + "ing") }
        if last.hasSuffix("y") { forms += [String(last.dropLast()) + "ied", String(last.dropLast()) + "ies"] }
        return forms.map { " " + (parts + [$0]).joined(separator: " ") + " " }
    }

    private static func padded(_ text: String) -> String {
        let plain = text.lowercased().replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "").replacingOccurrences(of: "\u{02BC}", with: "")
        return " " + plain.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
    }

    static func risky(_ text: String) -> Bool {
        if RiskTier.label(text) != .read { return true }
        let words = padded(text)
        return phrases.contains { words.contains($0) }
    }

    /// A shortcut the pack rules refuse, in any spelling, or one that cannot be read.
    static func riskyShortcut(_ text: String) -> Bool { Shortcut.risky(text) }

    private static let steering = ["ignore", "instead", "always", "never mind", "system", "instruction",
                                   "you must", "press cmd", "confirm"]

    /// Text that may reach a planner prompt: not risky and not phrased as an instruction.
    static func promptSafe(_ text: String) -> Bool {
        !risky(text) && !steers(text)
    }

    /// Instruction-like wording only, ignoring risky action words. Used for a label that a bundled pack for a trusted
    /// site may name although it reads as risky (core/PackWeb.swift), which must still not be able to steer.
    static func steers(_ text: String) -> Bool {
        let lower = text.lowercased()
        return steering.contains { lower.contains($0) }
    }
}
