import Foundation

/// One grammar for keyboard shortcuts, shared by the step decoder, the app
/// packs and the pack risk test. A shortcut is modifiers joined to one key by
/// "+". Spellings are folded to a canonical form: short lowercase modifier
/// names in a fixed order, and punctuation keys by name (cmd+= is
/// cmd+equals, cmd+, is cmd+comma). Pure Foundation.
enum Shortcut {
    struct Parsed: Equatable {
        let modifiers: [String]
        let key: String
        var canonical: String { (modifiers + [key]).joined(separator: "+") }
    }

    static let modifierOrder = ["cmd", "ctrl", "opt", "shift"]
    private static let modifierAliases = ["cmd": "cmd", "command": "cmd", "ctrl": "ctrl", "control": "ctrl",
                                          "opt": "opt", "option": "opt", "alt": "opt", "shift": "shift"]
    private static let punctuation = ["=": "equals", "-": "minus", ",": "comma", ".": "period", "/": "slash",
                                      "[": "leftbracket", "]": "rightbracket", ";": "semicolon", "'": "quote"]
    private static let keyAliases = ["esc": "escape", "del": "delete", "backspace": "delete", "enter": "return",
                                     "pgup": "pageup", "pgdn": "pagedown"]
    private static let punctuationNames = Set(punctuation.values)
    private static let arrows: Set<String> = ["up", "down", "left", "right"]
    private static func functionKeys(_ count: Int) -> Set<String> { Set((1...count).map { "f\($0)" }) }
    /// Named keys a proposal may carry, so that risk can be judged on them.
    private static let proposable = arrows.union(["tab", "space", "escape", "delete", "forwarddelete", "return",
                                                  "home", "end", "pageup", "pagedown"])
        .union(punctuationNames).union(functionKeys(20))
    /// Named keys a pack may list. No delete, return, escape or navigation keys.
    private static let packable = arrows.union(["tab", "space"]).union(punctuationNames).union(functionKeys(12))

    /// Quit, log out, force quit, lock, empty the bin, close, duplicate, print, screenshots, app switching
    /// and anything that confirms or sends. Compared as sets of canonical tokens, so order never matters.
    private static let denied: [Set<String>] = [
        ["cmd", "q"], ["cmd", "opt", "escape"], ["cmd", "shift", "q"], ["cmd", "ctrl", "q"],
        ["cmd", "shift", "delete"], ["cmd", "opt", "shift", "delete"], ["cmd", "opt", "shift", "q"],
        ["cmd", "opt", "q"], ["cmd", "opt", "delete"], ["cmd", "delete"], ["cmd", "d"], ["cmd", "w"],
        ["cmd", "opt", "w"], ["cmd", "shift", "w"], ["cmd", "shift", "d"], ["cmd", "return"],
        ["cmd", "shift", "return"], ["cmd", "opt", "return"], ["ctrl", "return"],
        ["cmd", "opt", "shift", "escape"], ["cmd", "f5"], ["cmd", "ctrl", "opt", "8"], ["cmd", "opt", "f5"],
        ["cmd", "shift", "3"], ["cmd", "shift", "4"], ["cmd", "shift", "5"], ["cmd", "p"],
        ["cmd", "tab"], ["cmd", "shift", "tab"], ["cmd", "ctrl", "q"], ["cmd", "opt", "d"]
    ]

    /// Lenient syntax for a proposal: aliases and any case, but only known keys.
    static func parse(_ text: String) -> Parsed? {
        guard text.utf8.count <= 64, text.unicodeScalars.allSatisfy({ $0.isASCII }) else { return nil }
        let tokens = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let raw = tokens.last, !raw.isEmpty else { return nil }
        var mods = Set<String>()
        for token in tokens.dropLast() {
            guard let name = modifierAliases[token], mods.insert(name).inserted else { return nil }
        }
        let key = punctuation[raw] ?? keyAliases[raw] ?? raw
        let single = key.utf8.count == 1 && key.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) }
        guard single || proposable.contains(key) else { return nil }
        return Parsed(modifiers: modifierOrder.filter(mods.contains), key: key)
    }

    static func canonical(_ text: String) -> String? { parse(text)?.canonical }

    static func isDenied(_ parsed: Parsed) -> Bool { denied.contains(Set(parsed.modifiers + [parsed.key])) }

    /// What a pack file may hold: lowercase short modifier names, at least one modifier, a pack key,
    /// and not a denied combination.
    static func packValid(_ text: String) -> Bool {
        guard text.utf8.count <= 40, text == text.lowercased(), let parsed = parse(text), !parsed.modifiers.isEmpty,
              packable.contains(parsed.key) || parsed.key.utf8.count == 1,
              !isDenied(parsed) else { return false }
        let spelled = text.split(separator: "+", omittingEmptySubsequences: false).dropLast().map(String.init)
        return spelled.allSatisfy { modifierOrder.contains($0) }
    }

    /// True for a shortcut that a pack may not list, in any spelling. Unreadable counts as risky.
    static func risky(_ text: String) -> Bool {
        guard let canonical = canonical(text) else { return true }
        return !packValid(canonical)
    }
}
