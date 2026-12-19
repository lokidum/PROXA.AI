import Foundation

/// An exact command grammar. Quoted text, descriptions, compound requests and
/// extra words must never turn into input events.
enum DirectControl: Equatable, Sendable {
    enum Target: Equatable, Sendable {
        case here, square, named(String)
    }
    case scroll(down: Bool), desktop(right: Bool), press(Target), drag(Int, Int)

    static let navigationLabels: Set<String> = [
        "back", "forward", "home", "new tab", "zoom in", "zoom out",
        "show sidebar", "hide sidebar", "previous page", "next page",
        "previous tab", "next tab", "show tabs", "show all tabs"
    ]

    static func parse(_ raw: String) -> Self? {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        let words = Command.normal(raw)
        switch words {
        case "scroll up", "scroll the page up": return .scroll(down:false)
        case "scroll down", "scroll the page down": return .scroll(down:true)
        case "next desktop", "go to the next desktop", "go to my other desktop",
             "go to the other desktop", "switch desktops", "switch to the next desktop",
             "desktop right", "next space": return .desktop(right:true)
        case "previous desktop", "go to the previous desktop", "switch to the previous desktop",
             "desktop left", "previous space": return .desktop(right:false)
        case "click", "click here", "click there", "click that": return .press(.here)
        default: break
        }
        if case .drag(let dx, let dy) = PointerCommand.parse(raw) { return .drag(dx,dy) }
        guard words.hasPrefix("click ") else { return nil }
        var target = String(words.dropFirst(6))
        if target.hasPrefix("on ") { target.removeFirst(3) }
        if target.hasPrefix("the ") { target.removeFirst(4) }
        else if target.hasPrefix("that ") { target.removeFirst(5) }
        if ["square","square on the screen","square you see on the screen"].contains(target) {
            return .press(.square)
        }
        if target.hasSuffix(" button") { target.removeLast(7) }
        return navigationLabels.contains(target) ? .press(.named(target)) : nil
    }

    static func canPress(role: String, labels: [String]) -> Bool {
        guard ["AXButton","AXRadioButton","AXTab"].contains(role), !labels.isEmpty else { return false }
        let names = Set(labels.map { $0.lowercased().trimmingCharacters(in:.whitespacesAndNewlines) })
        return names.count == 1 && names.isSubset(of:navigationLabels)
    }

    static func isSquare(_ size: CGSize) -> Bool {
        (18...500).contains(size.width) && (18...500).contains(size.height) &&
        abs(size.width-size.height) <= max(1,0.04 * size.width)
    }

    static func isProtected(_ bundle: String) -> Bool {
        let key = bundle.lowercased()
        return key.isEmpty || ["securityagent","systempreferences","password","keychain","loginwindow",
            "authorizationhost","coreauth","installer","systemsettings","bank","wallet","authenticator",
            "bitwarden","lastpass","dashlane","keepass","terminal","iterm","scripteditor"].contains(where:key.contains)
    }
}
