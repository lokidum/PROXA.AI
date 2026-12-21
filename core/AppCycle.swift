import Foundation

/// "Proxa, next app" and "Proxa, previous app". No Command Tab is ever sent. This file decides the target from
/// an ordered list of running apps that native code read, and native code then switches to it through the same
/// verified route as "switch to <app>". Nothing here reads a screen or acts.
enum AppCycle: Sendable {
    enum Direction: Equatable, Sendable { case next, previous }

    /// One running app, as native code saw it. `visible` means regular, not hidden, not quit and with a window
    /// on screen. `switchable` means the verified switch route can name and pin it.
    struct Candidate: Equatable, Sendable {
        let bundle: String
        let name: String
        let pid: Int32
        let visible: Bool
        let switchable: Bool

        /// The same app, marked as one the verified switch route could not pin.
        var unswitchable: Candidate {
            Candidate(bundle: bundle, name: name, pid: pid, visible: visible, switchable: false)
        }
    }

    /// `recent` is most recently used first, as far as Proxa has seen apps come to the front. `launch` is only
    /// the order the apps opened, used when Proxa has seen too little to know better. It is always said.
    enum Order: Equatable, Sendable { case recent, launch }

    enum Outcome: Equatable, Sendable {
        case go(Candidate, skipped: [String], order: Order)
        case none(String)
    }

    // MARK: Wording

    static let nobody = "I can’t find a running app to switch to."
    static let onlyOne = "Only one app is open, so there is nothing to switch to."
    static let launchOrder = "Proxa has not seen your recent apps yet, so I used the order the apps opened."

    static func skipped(_ name: String) -> String { "I skipped " + name + ", which is private." }

    static func noneLeft(_ skippedNames: [String]) -> String {
        let said = skippedNames.map(skipped).joined(separator: " ")
        return said.isEmpty ? nobody : said + " There is no other app I can switch to."
    }

    /// The result line after a verified switch: the app, any private app passed over, and the order if it is weak.
    static func line(arrived name: String, skipped names: [String], order: Order) -> String {
        var parts = [name + " is in front."]
        parts += names.map(skipped)
        if order == .launch { parts.append(launchOrder) }
        return parts.joined(separator: " ")
    }

    /// The named refusals every fixed command already has: a secure field, then a protected app in front.
    static func refusal(secureInput: Bool, origin bundle: String) -> String? {
        if secureInput { return DriveSentences.switchBlocked(.secureInput) }
        if DirectControl.isProtected(bundle) { return DefaultCommand.privateApp }
        return nil
    }

    // MARK: Grammar

    private static let nextPhrases: Set<String> = ["next app", "go to next app", "go to the next app"]
    private static let previousPhrases: Set<String> = ["previous app", "go to previous app", "go to the previous app"]

    /// Exact phrases after the wake name. "switch to next app" stays a near miss: it reads like an app name.
    static func parse(_ words: String) -> Direction? {
        if nextPhrases.contains(words) { return .next }
        if previousPhrases.contains(words) { return .previous }
        return nil
    }

    // MARK: Order

    /// Most recently used first for the apps Proxa has seen, then the rest in launch order. `recent` order is
    /// claimed only when at least two apps were seen, because one sighting says nothing about order.
    static func ordered(_ launch: [Candidate], recent: [Int32]) -> (list: [Candidate], order: Order) {
        var byPID = [Int32: Candidate]()
        for app in launch where byPID[app.pid] == nil { byPID[app.pid] = app }
        var list = [Candidate]()
        var used = Set<Int32>()
        for pid in recent {
            guard let app = byPID[pid], !used.contains(pid) else { continue }
            list.append(app)
            used.insert(pid)
        }
        let seen = list.count
        for app in launch where !used.contains(app.pid) {
            list.append(app)
            used.insert(app.pid)
        }
        return (list, seen >= 2 ? .recent : .launch)
    }

    /// The app to switch to. Walks from the front app in the asked direction and wraps at the ends. Skips Proxa
    /// itself, apps with no visible window and apps the verified route cannot pin. A protected app is never a
    /// target: it is skipped and named, once each. Zero or one app in the list is said plainly.
    static func decide(_ direction: Direction, front: Int32, list: [Candidate], order: Order, me: Int32,
                       isProtected: (String) -> Bool) -> Outcome {
        let apps = list.filter { $0.pid != me && ($0.visible || $0.pid == front) }
        if apps.isEmpty { return .none(nobody) }
        if apps.count == 1 { return .none(onlyOne) }
        let start = apps.firstIndex { $0.pid == front }
        var names = [String]()
        let size = apps.count
        for step in 1...size {
            let index = position(direction, start: start, step: step, size: size)
            let app = apps[index]
            if app.pid == front { break }
            if isProtected(app.bundle) { names.append(app.name); continue }
            if !app.visible || !app.switchable { continue }
            return .go(app, skipped: names, order: order)
        }
        return .none(noneLeft(names))
    }

    private static func position(_ direction: Direction, start: Int?, step: Int, size: Int) -> Int {
        let forward = direction == .next
        guard let start else { return forward ? step - 1 : size - step }
        let moved = forward ? start + step : start - step
        return ((moved % size) + size) % size
    }
}

/// Which apps came to the front, newest first. Fed by the workspace's activation notice. Holds process numbers
/// only, never names, and is never written anywhere.
struct AppRecency: Equatable, Sendable {
    static let limit = 64
    private(set) var pids: [Int32] = []

    mutating func activated(_ pid: Int32) {
        guard pid > 0 else { return }
        pids.removeAll { $0 == pid }
        pids.insert(pid, at: 0)
        if pids.count > Self.limit { pids.removeLast(pids.count - Self.limit) }
    }

    mutating func quit(_ pid: Int32) { pids.removeAll { $0 == pid } }
}
