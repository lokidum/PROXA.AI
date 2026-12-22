import Foundation

/// "Proxa, mission control" and "show all windows". Mission Control is a view of the whole screen that Proxa
/// cannot read, so nothing may press, type or run a plan step while it is showing. This file holds the
/// grammar, the one route that exists, and the rule. Nothing here reads a screen or acts.
enum MissionControl: Sendable {
    enum Kind: Equatable, Sendable { case allWindows, appWindows, desktop, close }

    /// What was found by reading `/System/Applications/Mission Control.app` on macOS 27.2. Its Info.plist names
    /// the bundle `com.apple.exposelauncher` and marks it as an agent app. Its one executable holds no argument
    /// handling and only three Dock notice names (`com.apple.expose.awake`, `com.apple.showdesktop.awake`,
    /// `com.apple.expose.front.awake`), and its Menu.plist lists only the Dock menu items Show Desktop and Show
    /// Application Windows. No launch argument is documented. So the one public route is to open the bundle with
    /// no argument, which shows all windows. Show Desktop and App Windows have no launch argument, so they go through
    /// the person's own keyboard shortcut for them instead, read from the shortcuts preferences and sent the same
    /// guarded way as "desktop 3" (core/DesktopJump.swift). Off, unreadable or unsafe to send means refused.
    static let bundlePath = "/System/Applications/Mission Control.app"
    static let bundleID = "com.apple.exposelauncher"

    enum Route: Equatable, Sendable {
        case open
        case dismiss
        /// The person's own shortcut for App Windows or Show Desktop, once.
        case send(Keys)
        /// `button` is true when the one button should open Keyboard settings.
        case refused(String, button: Bool)
    }

    static let noDesktopRoute = "I couldn’t read your Show Desktop shortcut, so I did not do it."
    static let noAppWindowsRoute = "I couldn’t read your App Windows shortcut, so I did not do it. Say mission control to see all windows."
    static let appWindowsOff = "App Windows is turned off in Keyboard settings, Shortcuts, Mission Control, so I did not do it. Turn it on there, or say mission control."
    static let desktopOff = "Show Desktop is turned off in Keyboard settings, Shortcuts, Mission Control, so I did not do it. Turn it on there."
    static let appWindowsUnsafe = "Your App Windows shortcut uses a key I won’t send, in case it types into the app or another feature owns it. Choose a function key without Option, or Control with an arrow, in Keyboard settings."
    static let desktopUnsafe = "Your Show Desktop shortcut uses a key I won’t send, in case it types into the app or another feature owns it. Choose a function key without Option, or Control with an arrow, in Keyboard settings."
    static let appWindowsSent = "I sent your App Windows shortcut. I can’t see App Windows, so I can’t confirm it opened, and I will not press or type until you say close mission control or press Escape."
    static let desktopShown = "Show Desktop is on. The windows moved aside. Say show desktop again to bring them back."
    static let desktopBack = "Your windows are back."
    static let desktopUnconfirmed = "I sent your Show Desktop shortcut but could not confirm the windows moved. Check the screen."
    static let shortcutUnsent = "I couldn’t send that shortcut."
    static let opened = "Mission Control opened. I can’t see inside it, so I will not press or type until you say close mission control."
    static let closed = "I asked Mission Control to close. If it is still showing, press Escape."
    static let pressEscape = "Press Escape to close Mission Control."
    static let unavailable = "I couldn’t open Mission Control."
    static let whileShowing = "Mission Control is showing. Say Proxa, close mission control, or press Escape."
    static let alreadyShowing = "Mission Control is already showing. Say Proxa, close mission control, or press Escape."

    /// Closing opens the launcher again, which toggles the view. That is only ever done on positive evidence that
    /// it is showing, never on a belief. Reading the window list cannot give that evidence (see
    /// `AppCycleFlow.missionEvidence`), so today the answer is to press Escape and nothing is sent.
    /// App Windows and Show Desktop go through `shortcut`, the person's own key for them, read from their shortcuts
    /// preferences. With nothing read they stay refused.
    static func route(_ kind: Kind, evidence: Bool = false, shortcut: Shortcut = .unread) -> Route {
        switch kind {
        case .allWindows: return .open
        case .close: return evidence ? .dismiss : .refused(pressEscape, button: false)
        case .appWindows, .desktop:
            let windows = kind == .appWindows
            switch shortcut {
            case .on(let keys): return .send(keys)
            case .off: return .refused(windows ? appWindowsOff : desktopOff, button: true)
            case .unsafe: return .refused(windows ? appWindowsUnsafe : desktopUnsafe, button: true)
            case .unread: return .refused(windows ? noAppWindowsRoute : noDesktopRoute, button: false)
            }
        }
    }

    // MARK: The person's shortcut

    /// A key code and the modifier flags exactly as the shortcuts preferences store them.
    struct Keys: Equatable, Sendable {
        let code: Int
        let flags: Int
    }

    enum Shortcut: Equatable, Sendable { case on(Keys), off, unsafe, unread }

    /// Symbolic hotkeys in `com.apple.symbolichotkeys`: 33 is Application windows, 36 is Show Desktop.
    static func hotkeyID(_ kind: Kind) -> Int? {
        switch kind {
        case .appWindows: return 33
        case .desktop: return 36
        default: return nil
        }
    }

    static let shiftFlag = 131_072
    static let controlFlag = 262_144
    static let optionFlag = 524_288
    static let commandFlag = 1_048_576
    static let keypadFlag = 2_097_152
    static let functionFlag = 8_388_608
    /// F1 to F20.
    static let functionKeys: Set<Int> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
    static let arrowKeys: Set<Int> = [123, 124, 125, 126]

    /// The system defaults: Control and Down arrow for App Windows (stored with the function flag, as the system
    /// stores every arrow key), F11 for Show Desktop.
    static func defaultKeys(_ kind: Kind) -> Keys? {
        switch kind {
        case .appWindows: return Keys(code: 125, flags: controlFlag + functionFlag)
        case .desktop: return Keys(code: 103, flags: functionFlag)
        default: return nil
        }
    }

    /// F1 to F8. With Control these are the system's own keyboard navigation keys (Full Keyboard Access, focus the
    /// menu bar, the Dock, the toolbar and so on), so Control with one of them is never sent.
    static let navigationKeys: Set<Int> = [122, 120, 99, 118, 96, 97, 98, 100]

    /// A key that could do something else if the shortcut did not fire is never sent: no Command (it could quit,
    /// close or hide the app), no Option (VoiceOver and its Control Option keys could own it), no Control with F1 to
    /// F8 (keyboard navigation could own it), and no letter, number or symbol (it could type). Only a function key, or
    /// an arrow with Control, with the modifiers the system knows.
    static func sendable(_ keys: Keys) -> Bool {
        let known = shiftFlag | controlFlag | optionFlag | commandFlag | keypadFlag | functionFlag
        guard (0...127).contains(keys.code), keys.flags >= 0, keys.flags & ~known == 0 else { return false }
        if keys.flags & commandFlag != 0 { return false }
        if keys.flags & optionFlag != 0 { return false }
        if keys.flags & controlFlag != 0 && navigationKeys.contains(keys.code) { return false }
        if functionKeys.contains(keys.code) { return true }
        return arrowKeys.contains(keys.code) && keys.flags & controlFlag != 0
    }

    private static func checked(_ keys: Keys) -> Shortcut { sendable(keys) ? .on(keys) : .unsafe }

    /// The decision table for one entry. No entry is the system default, which is on. Off is off. On with no stored
    /// key is the default key. A stored key must be three numbers and safe to send. A stored key that is not three
    /// numbers cannot be read, so it is never guessed at.
    static func shortcut(entry: [String: Any]?, kind: Kind) -> Shortcut {
        guard let fallback = defaultKeys(kind) else { return .unread }
        guard let entry else { return checked(fallback) }
        guard switchedOn(entry["enabled"]) else { return .off }
        guard let value = entry["value"] else { return checked(fallback) }
        guard let fields = value as? [String: Any], let parameters = fields["parameters"] as? [Int],
              parameters.count == 3 else { return .unread }
        return checked(Keys(code: parameters[1], flags: parameters[2]))
    }

    /// The preferences store `enabled` as a number. True or 1 is on; anything else, missing included, is off.
    private static func switchedOn(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let number = value as? Int { return number == 1 }
        return false
    }

    /// The whole `AppleSymbolicHotKeys` value of `com.apple.symbolichotkeys`, read only. Nothing stored means every
    /// shortcut is at its default. Anything that is not a table, or an entry that is not a table, cannot be read.
    static func shortcut(table: Any?, kind: Kind) -> Shortcut {
        guard let id = hotkeyID(kind) else { return .unread }
        guard let table else { return shortcut(entry: nil, kind: kind) }
        guard let rows = table as? [String: Any] else { return .unread }
        guard let raw = rows[String(id)] else { return shortcut(entry: nil, kind: kind) }
        guard let entry = raw as? [String: Any] else { return .unread }
        return shortcut(entry: entry, kind: kind)
    }

    // MARK: Show Desktop evidence

    private static func visibleShare(_ rect: CGRect, displays: [CGRect]) -> CGFloat {
        let area: CGFloat = rect.width * rect.height
        guard area > 0 else { return 0 }
        var seen: CGFloat = 0
        for display in displays {
            let part = rect.intersection(display)
            if !part.isNull { seen += part.width * part.height }
        }
        return seen / area
    }

    enum Moved: Equatable, Sendable {
        /// Some ordinary window was at least half on a display before and none is after.
        case aside
        /// None was before and some is after: the second Show Desktop brought them back.
        case back
        /// Anything else, including nothing to compare. Told as "could not confirm", never as success.
        case unknown
    }

    private static func shown(_ rects: [CGRect], displays: [CGRect]) -> Int {
        var count = 0
        for rect in rects where visibleShare(rect, displays: displays) >= 0.5 { count += 1 }
        return count
    }

    /// Show Desktop pushes every window aside so only an edge shows. Window and display rectangles in one space.
    static func desktopMoved(before: [CGRect], after: [CGRect], displays: [CGRect]) -> Moved {
        guard !displays.isEmpty else { return .unknown }
        let was: Int = shown(before, displays: displays)
        let now: Int = shown(after, displays: displays)
        if was > 0 && now == 0 { return .aside }
        if was == 0 && now > 0 { return .back }
        return .unknown
    }

    /// The line for what was seen after Show Desktop was sent.
    static func desktopLine(_ moved: Moved) -> String {
        switch moved {
        case .aside: return desktopShown
        case .back: return desktopBack
        case .unknown: return desktopUnconfirmed
        }
    }

    // MARK: Grammar

    private static let all: Set<String> = ["mission control", "show mission control", "open mission control",
                                           "show all windows", "show all my windows"]
    private static let appWindows: Set<String> = ["app windows", "show app windows", "show application windows"]
    private static let desktop: Set<String> = ["show desktop", "show the desktop"]
    private static let close: Set<String> = ["close mission control", "hide mission control", "dismiss mission control",
                                             "exit mission control"]

    /// Exact phrases after the wake name, already normalised. Anything else is a near miss.
    static func parse(_ phrase: String) -> Kind? {
        if all.contains(phrase) { return .allWindows }
        if appWindows.contains(phrase) { return .appWindows }
        if desktop.contains(phrase) { return .desktop }
        if close.contains(phrase) { return .close }
        return nil
    }

    // MARK: The rule

    /// How long Proxa believes it is showing when nothing says otherwise. It cannot see Mission Control, so a
    /// belief that outlives this is dropped, and a dismissed or abandoned view cannot block Proxa for good.
    static let holdSeconds: TimeInterval = 60

    struct Watch: Equatable, Sendable {
        private(set) var openedAt: TimeInterval?

        mutating func opened(at now: TimeInterval) { openedAt = now }
        mutating func cleared() { openedAt = nil }

        /// Stop only forgets the belief. It never opens or toggles anything, so it returns nothing to launch.
        mutating func stopped() { openedAt = nil }

        func showing(at now: TimeInterval) -> Bool {
            guard let openedAt, now >= openedAt else { return false }
            return now - openedAt < MissionControl.holdSeconds
        }
    }

    enum Gate: Equatable, Sendable { case pass, refuse(String) }

    /// A spoken phrase while Mission Control is showing. Only Stop and "close mission control" pass. Saying
    /// "mission control" again is refused so it cannot toggle the view shut by accident.
    static func gate(_ phrase: String, showing: Bool) -> Gate {
        guard showing else { return .pass }
        if Command.parse(phrase) == .stop { return .pass }
        switch parse(Command.normal(phrase)) {
        case .close?: return .pass
        case .allWindows?: return .refuse(alreadyShowing)
        default: return .refuse(whileShowing)
        }
    }

    /// An agent step while Mission Control is showing. Every step is refused, whatever it is.
    static func gate(step: AgentStep.Op, showing: Bool) -> Gate {
        showing ? .refuse(whileShowing) : .pass
    }
}
