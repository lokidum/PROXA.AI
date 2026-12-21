import Foundation

/// Whether a Chrome window may be private. Chrome publishes no Accessibility flag for an Incognito or Guest window,
/// so a missing warning is never evidence of an ordinary window (docs/Build.md, build 126). Proxa therefore refuses
/// on every signal there is: the two Accessibility flags, a toolbar button that names a private profile, and words
/// in the window title in the main Chrome interface languages. A window with none of these is read only when the
/// person switched `proxa.page.read` on, knowing Chrome cannot confirm the window is ordinary.
///
/// Not detected: a private window whose title and toolbar carry none of these words, for example one in a language
/// not listed here, or whose page title hides the profile name. That is why the key exists and is off by default.
enum PrivateWindow {
    /// Private and incognito words, matched anywhere in a title or a button (folded: lower case, no accents).
    static let words: [String] = [
        "incognito", "inkognito", "navigation privee", "prive", "anonim", "inprivate", "private",
        "シークレット", "시크릿", "无痕", "無痕",
        "инкогнито", "gizli", "an danh", "גלישה בסתר", "गुप्त", "التصفح المتخفي"
    ]

    /// Guest words. Short Latin words, so they match only as whole words ("Gast" in a title, not "Gastronomy").
    static let guestWords: Set<String> = ["guest", "gast", "invite", "invitado", "ospite", "visitante", "convidado"]

    /// Guest words in scripts without word spaces, matched anywhere.
    static let guestMarks: [String] = ["ゲスト", "访客", "訪客", "게스트"]

    /// A toolbar control, as native code read it. Only these three fields are looked at.
    struct Button: Equatable, Sendable {
        let role: String
        let identifier: String
        let title: String
        let description: String
    }

    static let buttonRoles: Set<String> = ["AXButton", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXImage"]

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
    }

    static func marked(_ text: String) -> Bool {
        let folded = fold(text)
        if words.contains(where: { folded.contains(fold($0)) }) { return true }
        if guestMarks.contains(where: { folded.contains(fold($0)) }) { return true }
        let tokens = folded.split { !$0.isLetter }.map(String.init)
        return tokens.contains { guestWords.contains($0) }
    }

    /// True when any signal says the window may be private. Judged before any page text is read and again after.
    static func isPrivate(title: String, privateFlag: Bool, incognitoFlag: Bool, buttons: [Button]) -> Bool {
        if privateFlag || incognitoFlag { return true }
        if marked(title) { return true }
        for button in buttons where buttonRoles.contains(button.role) {
            if marked(button.identifier) || marked(button.title) || marked(button.description) { return true }
        }
        return false
    }

    /// How many toolbar buttons are read before the window is refused as unchecked. A window with more is not
    /// treated as ordinary: Chrome tabs are radio buttons, and an avatar button past the cap could go unseen.
    static let buttonCap = 200

    static let sentence = "I do not read private browser windows. Chrome does not always say when a window is private, so I also refuse when its title or toolbar looks private."
}
