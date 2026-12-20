import Foundation

/// An activation can precede its workspace callback. Both must refer to the
/// same process, even when a different process reuses the same application URL.
struct DrivePairRun {
    let id = UUID()
    let origin: AppIdentity
    let name: String
    enum Destination: Equatable, Sendable {
        case browser(BrowserCommand)
        case local(String, window:UInt32?)
    }
    let destination: Destination
    let deadline: TimeInterval
    private enum Phase { case checking, opening, validating, closed }
    private var phase = Phase.checking
    private var first: AppIdentity?

    init(origin: AppIdentity, name: String, destination: Destination, deadline: TimeInterval) {
        self.origin = origin
        self.name = name
        self.destination = destination
        self.deadline = deadline
    }

    mutating func activation(_ active:AppIdentity?) -> Bool {
        if phase == .checking && active == origin { return true }
        guard phase == .opening || phase == .validating, let active, active.name == name,
              first == nil || first == active else { phase = .closed; return false }
        first = active
        return true
    }

    mutating func open(id:UUID, active:AppIdentity?, now:TimeInterval) -> Bool {
        guard id == self.id, phase == .checking else { return false }
        guard active == origin, now < deadline else { phase = .closed; return false }
        phase = .opening
        return true
    }

    mutating func validate(id:UUID, callback:AppIdentity, active:AppIdentity?, now:TimeInterval) -> Bool {
        guard id == self.id, phase == .opening else { return false }
        guard now < deadline, active == callback, activation(callback) else { phase = .closed; return false }
        phase = .validating
        return true
    }

    mutating func consume(id:UUID, active:AppIdentity?, now:TimeInterval) -> Destination? {
        guard id == self.id, phase == .validating else { return nil }
        phase = .closed
        guard now < deadline, let first, active == first else { return nil }
        return destination
    }
}
