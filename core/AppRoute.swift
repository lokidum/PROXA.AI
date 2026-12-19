import Foundation

/// Every switch has a distinct chooser identity and shares the original expiry.
struct AppRoute: Equatable {
    struct Leg: Equatable {
        let apps: RunningApps
        let index: Int
    }

    let id = UUID()
    let legs: [Leg]
    let names: [String]
    let deadline: TimeInterval

    static func parse(_ text: String) -> [String]? {
        guard text.utf8.count <= 160, text.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        var phrase = text.lowercased().split(separator: " ").joined(separator: " ")
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        let prefix = "switch to "
        guard phrase.hasPrefix(prefix) else { return nil }
        let parts = phrase.components(separatedBy: " then ")
        guard (2...4).contains(parts.count) else { return nil }
        var names: [String] = []
        for part in parts {
            let raw = part.hasPrefix(prefix) ? String(part.dropFirst(prefix.count)) : part
            guard let name = Command.apps[raw == "text edit" ? "textedit" : raw],
                  names.last != name else { return nil }
            names.append(name)
        }
        return names
    }

    init?(names: [String], origin: AppIdentity, candidates: [AppIdentity], deadline: TimeInterval) {
        guard (2...4).contains(names.count) else { return nil }
        var previous = origin
        var legs: [Leg] = []
        for name in names {
            guard let apps = RunningApps(origin: previous, candidates: candidates, deadline: deadline),
                  let index = apps.choices.firstIndex(where: { $0.name == name }) else { return nil }
            let next = apps.choices[index]
            // A return to the starting app must refer to that exact process.
            if next.pid == origin.pid || next.bundle == origin.bundle {
                guard next == origin else { return nil }
            }
            legs.append(Leg(apps: apps, index: index))
            previous = next
        }
        self.legs = legs
        self.names = names
        self.deadline = deadline
    }
}
