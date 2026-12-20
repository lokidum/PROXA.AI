import Foundation

extension AgentStep {
    static func local(_ op:Op, _ args:[Any] = [], in snapshot:ScreenSnapshot) throws -> AgentStep {
        let data = try JSONSerialization.data(withJSONObject:[snapshot.generation.uuidString,op.rawValue] + args)
        return try decode(data)
    }
}

/// An observation retry must never replay an effect. A run owns one proposal.
struct AgentPermit {
    let step:AgentStep
    let snapshot:ScreenSnapshot
    let origin:AppIdentity
    let gate:CancellationGate
    let token:UUID
    private(set) var consumed = false

    func matches(_ fresh:ScreenSnapshot, active:AppIdentity?, now:ContinuousClock.Instant = .now) -> Bool {
        !consumed && gate.accepts(token) && active == origin && origin.pid == snapshot.pid &&
        origin.bundle == snapshot.bundle && step.generation == snapshot.generation &&
        snapshot.takenAt <= fresh.takenAt && fresh.takenAt <= now && now - snapshot.takenAt <= .seconds(8) &&
        fresh.window == snapshot.window && fresh.pid == snapshot.pid && fresh.bundle == snapshot.bundle &&
        fresh.host == snapshot.host && fresh.partial == snapshot.partial && fresh.elements == snapshot.elements
    }

    mutating func consume(_ fresh:ScreenSnapshot, active:AppIdentity?, evidence:AgentEvidence,
                          reviewed:Bool = false) -> Bool {
        guard matches(fresh,active:active), evidence.gate === gate, evidence.token == token else { return false }
        let risk = RiskTier.assess(step,in:snapshot,evidence:evidence)
        guard risk < .consequential || (reviewed && risk == .consequential) else { return false }
        consumed = true
        return true
    }

    func changedControl(_ after:ScreenSnapshot, expected:String) -> Bool {
        guard consumed, gate.accepts(token), let index = step.target,
              snapshot.elements.indices.contains(index), after.generation != snapshot.generation,
              after.takenAt > snapshot.takenAt, snapshot.window == after.window,
              let diff = after.difference(from:snapshot) else { return false }
        let old = snapshot.elements[index]
        return diff.changed.contains { id in
            guard let item = after.element(id) else { return false }
            return item.path == old.path && item.source == old.source && item.frame == old.frame &&
                item.enabled && item.role == old.role && item.label == expected && item.label != old.label
        }
    }
}

enum AgentCommand {
    static func window(_ text:String) -> (AgentStep.Op,[Any])? {
        let key = Command.normal(text)
        if key == "undo window change" || key == "restore window position" { return (.undo,[]) }
        if key == "zoom window" { return (.zoomWindow,[]) }
        for prefix in ["move window ","move this window ","move the window "] where key.hasPrefix(prefix) {
            let value = String(key.dropFirst(prefix.count))
            if ["left","right","top","bottom","centre"].contains(value) { return (.moveWindow,[value]) }
            let parts = value.split(separator:" ")
            if parts.count == 3, parts[0] == "to", parts[1] == "display",
               let n = Int(parts[2]), (1...32).contains(n) { return (.moveToDisplay,[n]) }
        }
        for value in ["half","third","full"] where key == "resize window to " + value {
            return (.resizeWindow,[value])
        }
        return nil
    }
}
