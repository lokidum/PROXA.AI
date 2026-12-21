import Foundation

/// "Proxa, desktop 3". There is no public call that switches to a numbered Space, so this file only decides:
/// what was asked, how many guarded next or previous steps reach it, and whether the person's own "Switch to
/// Desktop N" shortcut is on. Native code reads the Spaces list and the shortcut table (read only), sends only
/// the existing guarded steps, and checks each one. Nothing here reads a screen or acts.
enum DesktopJump: Sendable {
    // MARK: Grammar

    private static let words = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                                "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                                "eighteen", "nineteen", "twenty"]
    private static let ordinals = ["", "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth",
                                   "ninth", "tenth", "eleventh", "twelfth"]

    /// A cardinal as digits (1 to 99) or as a word (one to twenty). Nothing else is a desktop number. The sounds
    /// a recogniser writes for a bare number ("for", "to") are not accepted, so "desktop to" is a near miss.
    private static func cardinal(_ text: String) -> Int? {
        if let value = Int(text), (1...99).contains(value), String(value) == text { return value }
        return words.firstIndex(of: text).flatMap { $0 > 0 ? $0 : nil }
    }

    private static func ordinal(_ text: String) -> Int? {
        ordinals.firstIndex(of: text).flatMap { $0 > 0 ? $0 : nil }
    }

    /// Exact phrases after the wake name, already normalised: "desktop 3", "go to desktop three", "switch to
    /// desktop 3", "go to the third desktop", "third desktop". The caller checks these before the numbers
    /// grammar, and the numbers grammar needs a bare number or "click", so the two never overlap.
    static func parse(_ phrase: String) -> Int? {
        for lead in ["", "go to ", "switch to "] where phrase.hasPrefix(lead + "desktop ") {
            return cardinal(String(phrase.dropFirst(lead.count + 8)))
        }
        for lead in ["", "go to ", "switch to "] {
            for article in ["", "the "] where phrase.hasPrefix(lead + article) && phrase.hasSuffix(" desktop") {
                let middle = phrase.dropFirst((lead + article).count).dropLast(8)
                if let value = ordinal(String(middle)) { return value }
            }
        }
        return nil
    }

    // MARK: Wording

    static let cantTell = "I can’t tell which desktop you are on, so I did not move."
    static let tooFar = "That is more desktops than I will step through."
    static let privateInFront = "A private app is in front, so I stopped here."
    static let secureInput = "A secure field is active, so I stopped here."

    static func noSuch(_ number: Int, count: Int) -> String {
        let have = count == 1 ? "You have one desktop." : "You have " + String(count) + " desktops."
        return "There is no desktop " + String(number) + ". " + have
    }

    static func already(_ number: Int) -> String { "You are already on desktop " + String(number) + "." }
    static func arrived(_ number: Int) -> String { "You are on desktop " + String(number) + "." }

    static func unconfirmed(_ number: Int) -> String {
        "I moved, but I can’t confirm you are on desktop " + String(number) + ". Check the screen."
    }

    static func stopped(done: Int, of total: Int) -> String {
        "Stopped after " + String(done) + " of " + String(total) + (total == 1 ? " step." : " steps.")
    }

    static func needsShortcut(_ number: Int) -> String {
        "Turn on Switch to Desktop " + String(number) + " in Keyboard settings, Shortcuts, Mission Control, or say next desktop."
    }

    static let openSettingsButton = "Open Keyboard settings"
    static let settingsURL = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    // MARK: The Spaces list

    enum Kind: Equatable, Sendable { case desktop, other }

    struct Space: Equatable, Sendable {
        let id: Int
        let kind: Kind
    }

    /// The Spaces of one display, left to right, and the one in view. Full-screen apps and other kinds sit in the
    /// same row as the desktops, so they count when stepping, and they are not numbered as desktops.
    struct Map: Equatable, Sendable {
        let spaces: [Space]
        let current: Int

        var desktops: Int { spaces.filter { $0.kind == .desktop }.count }
        var currentIndex: Int? { spaces.firstIndex { $0.id == current } }

        func index(ofDesktop number: Int) -> Int? {
            guard number >= 1 else { return nil }
            var seen = 0
            for (index, space) in spaces.enumerated() where space.kind == .desktop {
                seen += 1
                if seen == number { return index }
            }
            return nil
        }

        func spaceID(ofDesktop number: Int) -> Int? { index(ofDesktop: number).map { spaces[$0].id } }

        /// The desktop number of the Space in view, or nil when a full-screen app is in view.
        var currentDesktop: Int? {
            guard let at = currentIndex, spaces[at].kind == .desktop else { return nil }
            return spaces[0...at].filter { $0.kind == .desktop }.count
        }
    }

    /// From the user's own Spaces preferences (`com.apple.spaces`, `SpacesDisplayConfiguration`). Type 0 is a
    /// desktop and every other type is something that fills a Space. Nil for anything that is not exactly one
    /// readable list with its current Space inside it.
    static func map(from configuration: [String: Any]?, display: String = "Main") -> Map? {
        guard let data = configuration?["Management Data"] as? [String: Any],
              let monitors = data["Monitors"] as? [[String: Any]] else { return nil }
        let matches = monitors.filter { $0["Display Identifier"] as? String == display }
        guard matches.count == 1, let monitor = matches.first,
              let rows = monitor["Spaces"] as? [[String: Any]], (1...64).contains(rows.count),
              let current = (monitor["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int else { return nil }
        var spaces = [Space]()
        for row in rows {
            guard let id = row["ManagedSpaceID"] as? Int else { return nil }
            let kind: Kind = (row["type"] as? Int) == 0 ? .desktop : .other
            spaces.append(Space(id: id, kind: kind))
        }
        guard Set(spaces.map(\.id)).count == spaces.count, spaces.contains(where: { $0.id == current }) else { return nil }
        return Map(spaces: spaces, current: current)
    }

    // MARK: The person's shortcut

    enum Shortcut: Equatable, Sendable { case on, off, changed }

    /// The system's own table (`DefaultSpacesShortcuts.xml` in the Keyboard settings extension): "Switch to
    /// Desktop N" is symbolic hotkey 117 + N, on the number key, with Control. Desktops 1 to 10.
    static let keyCodes = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
    static let controlFlag = 262_144
    static func hotkeyID(_ number: Int) -> Int? { (1...10).contains(number) ? 117 + number : nil }
    static func keyCode(_ number: Int) -> Int? { (1...10).contains(number) ? keyCodes[number - 1] : nil }

    /// The decision table. No entry means the system default, which is off for these. Off, or on with no stored
    /// key, is off. On with exactly Control and this number key is on. On with any other key is changed, which is
    /// treated as off, because Proxa will not send a key the person has moved.
    static func shortcut(entry: [String: Any]?, number: Int) -> Shortcut {
        guard let key = keyCode(number), let entry else { return .off }
        guard entry["enabled"] as? Bool == true else { return .off }
        guard let value = entry["value"] as? [String: Any], let parameters = value["parameters"] as? [Int],
              parameters.count == 3 else { return .off }
        return parameters[1] == key && parameters[2] == controlFlag ? .on : .changed
    }

    /// "Move left a space" (79) and "Move right a space" (81), the guarded next and previous steps. No entry is the
    /// system default, which is on. On with no stored key is the default Control and arrow. A stored key must be
    /// the arrow itself with Control, with or without the function flag the system stores for arrow keys. Off, or
    /// any other key, is not sent.
    static func stepShortcut(entry: [String: Any]?, right: Bool) -> Shortcut {
        guard let entry else { return .on }
        guard entry["enabled"] as? Bool == true else { return .off }
        guard let value = entry["value"] as? [String: Any] else { return .on }
        guard let parameters = value["parameters"] as? [Int], parameters.count == 3 else { return .changed }
        let key = right ? 124 : 123
        let flags = [controlFlag, controlFlag + 8_388_608]
        return parameters[1] == key && flags.contains(parameters[2]) ? .on : .changed
    }

    // MARK: The route

    enum Route: Equatable, Sendable {
        /// Already there.
        case already(Int)
        /// The guarded next or previous Space step, this many times (never more than the Spaces there are).
        case steps(right: Bool, count: Int, target: Int)
        /// The person's own Control and number shortcut, once.
        case shortcut(Int)
        /// Nothing safe to do. `button` is true when the one button should open Keyboard settings.
        case refuse(String, button: Bool)
    }

    static let maxSteps = 16

    /// Stepping first, because it uses only the guarded next and previous route and is checked after every step.
    /// The shortcut next, only when stepping cannot be trusted. Otherwise the plain line and the button.
    static func route(map: Map?, target: Int, canStep: Bool, shortcut state: Shortcut) -> Route {
        if let map, target > map.desktops { return .refuse(noSuch(target, count: map.desktops), button: false) }
        if canStep, let map {
            guard let from = map.currentIndex, let to = map.index(ofDesktop: target) else {
                return .refuse(cantTell, button: false)
            }
            if from == to { return .already(target) }
            let count = abs(to - from)
            guard count <= min(maxSteps, map.spaces.count - 1) else { return .refuse(tooFar, button: false) }
            return .steps(right: to > from, count: count, target: target)
        }
        guard (1...10).contains(target) else { return .refuse(cantTell, button: false) }
        if state == .on {
            // With a readable list, the shortcut must land where the list says. A full-screen app before the
            // desktop shifts the number, so the shortcut is not trusted then.
            if let map, map.index(ofDesktop: target) != target - 1 { return .refuse(needsShortcut(target), button: true) }
            return .shortcut(target)
        }
        return .refuse(needsShortcut(target), button: true)
    }

    // MARK: The sequence

    /// Where a run of guarded steps has got to. Native code asks before every send and tells it what it saw after.
    /// It can never allow more sends than `total`, and a Stop or any failed check ends it for good.
    struct Run: Equatable, Sendable {
        enum Next: Equatable, Sendable { case send, finished, stopped(done: Int) }

        let total: Int
        private(set) var done = 0
        private(set) var ended = false

        init(total: Int) { self.total = min(max(total, 0), DesktopJump.maxSteps) }

        mutating func beforeSend(cancelled: Bool, safe: Bool) -> Next {
            if ended { return .stopped(done: done) }
            if cancelled || !safe {
                ended = true
                return .stopped(done: done)
            }
            if done >= total {
                ended = true
                return .finished
            }
            return .send
        }

        /// `changed` is true only when the Space change was seen for this step.
        mutating func afterSend(changed: Bool) {
            guard !ended else { return }
            if changed { done += 1 } else { ended = true }
        }

        var complete: Bool { done == total }
    }
}
