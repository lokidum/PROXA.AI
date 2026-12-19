import Foundation

/// A PID alone can refer to a new process by the time a choice is approved.
struct AppIdentity: Equatable {
    let pid: pid_t
    let path: String
    let bundle: String
    let launched: Date

    private static let systemApps = [
        "com.apple.TextEdit": "TextEdit", "com.apple.finder": "Finder",
        "com.apple.Safari": "Safari", "com.apple.Notes": "Notes",
        "com.apple.Preview": "Preview", "com.apple.calculator": "Calculator",
        "com.apple.iCal": "Calendar", "com.apple.reminders": "Reminders",
        "com.apple.Music": "Music", "com.apple.Photos": "Photos",
        "com.apple.Maps": "Maps", "com.apple.AddressBook": "Contacts"
    ]

    static func systemPath(_ name: String) -> String {
        switch name {
        case "Finder": "/System/Library/CoreServices/Finder.app"
        case "Safari": "/Applications/Safari.app"
        default: "/System/Applications/\(name).app"
        }
    }

    fileprivate var identifiable: Bool {
        pid > 0 && path.hasPrefix("/") && !bundle.isEmpty && launched.timeIntervalSinceReferenceDate.isFinite
    }

    var name: String? {
        guard identifiable, let name = Self.systemApps[bundle], path == Self.systemPath(name) else { return nil }
        return name
    }
}

struct RunningApps: Equatable {
    let id = UUID()
    let origin: AppIdentity
    let choices: [AppIdentity]
    let deadline: TimeInterval

    init?(origin: AppIdentity, candidates: [AppIdentity], deadline: TimeInterval) {
        guard origin.identifiable, deadline.isFinite, deadline > 0 else { return nil }
        let byPID = Dictionary(grouping: candidates, by: \.pid)
        let byBundle = Dictionary(grouping: candidates, by: \.bundle)
        let supported = candidates.compactMap { app -> (String, AppIdentity)? in
            guard app.pid != origin.pid, app.bundle != origin.bundle, let name = app.name,
                  byPID[app.pid]?.count == 1, byBundle[app.bundle]?.count == 1 else { return nil }
            return (name, app)
        }
        guard !supported.isEmpty else { return nil }
        self.origin = origin
        self.deadline = deadline
        choices = supported.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Only this chooser interprets these phrases. Never route a launch or a panel command.
    func choice(_ text: String) -> Int? {
        guard text.utf8.count <= 80, text.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        var phrase = text.lowercased().trimmingCharacters(in: .whitespaces)
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        guard let argument = phrase.dropPrefix("choose ") else { return nil }
        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        let number = argument.dropPrefix("number ") ?? argument
        return choices.indices.first { index in
            number == String(index + 1) || number == words[index] ||
            argument == choices[index].name?.lowercased() ||
            (argument == "text edit" && choices[index].name == "TextEdit")
        }
    }

    /// Reordering or closing unrelated apps cannot change what a displayed number means.
    func valid(_ index: Int, front: AppIdentity, candidates: [AppIdentity], now: TimeInterval) -> Bool {
        guard choices.indices.contains(index), front == origin, now >= 0, now < deadline else { return false }
        let selected = choices[index]
        return candidates.filter { $0.pid == selected.pid || $0.bundle == selected.bundle } == [selected]
    }
}

private extension String {
    func dropPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
