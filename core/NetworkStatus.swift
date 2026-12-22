import Foundation

/// The latest network path as plain values, so the decisions made from it can be tested without the Network framework.
/// `expensive` and `constrained` are nil until the first path arrives, which the update schedule reads as unknown.
struct NetworkSnapshot: Equatable {
    enum Reachability: Equatable { case satisfied, unsatisfied, requiresConnection }

    var reachability: Reachability
    var expensive: Bool
    var constrained: Bool

    /// The bubble's offline state: only a path the system calls unsatisfied. A path that requires a connection is
    /// not shown as offline, exactly as before.
    var offline: Bool { reachability == .unsatisfied }
}

/// Who is listening to the one shared monitor. Pure bookkeeping: the monitor starts when the first listener joins
/// and stops when the last one leaves, and a listener removed twice changes nothing.
struct NetworkRoster {
    private(set) var ids: [Int] = []
    private var next = 0

    var isEmpty: Bool { ids.isEmpty }
    var count: Int { ids.count }

    /// Returns the new listener's id and whether the monitor must start.
    mutating func add() -> (id: Int, start: Bool) {
        next += 1
        ids.append(next)
        return (next, ids.count == 1)
    }

    /// Returns whether the monitor must stop (the last listener just left).
    mutating func remove(_ id: Int) -> Bool {
        guard let index = ids.firstIndex(of: id) else { return false }
        ids.remove(at: index)
        return ids.isEmpty
    }
}
