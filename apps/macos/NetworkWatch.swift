import Foundation
import Network

/// The one network path monitor. It runs on its own queue, starts when the first listener joins and is cancelled
/// when the last one leaves. Updates reach every listener on the main actor, in the order the system sent them.
/// A listener that joins while a path is already known is told it on the next turn of the main queue, as a fresh
/// monitor would have done. Nothing about the path is logged or stored.
@MainActor final class NetworkWatch {
    static let shared = NetworkWatch()

    /// Hold this for as long as updates are wanted. Releasing it, or calling `cancel()`, removes the listener.
    final class Subscription: @unchecked Sendable {
        private let watch: NetworkWatch
        private let id: Int
        fileprivate init(watch: NetworkWatch, id: Int) { self.watch = watch; self.id = id }
        deinit { let watch = watch, id = id; Task { @MainActor in watch.remove(id) } }
        @MainActor func cancel() { watch.remove(id) }
    }

    private let queue = DispatchQueue(label: "co.nunik.proxa.network-watch", qos: .utility)
    private var monitor: NWPathMonitor?
    private var generation = 0
    private var roster = NetworkRoster()
    private var handlers: [Int: @MainActor (NetworkSnapshot) -> Void] = [:]
    /// The latest path, or nil before the first update and after the monitor stops.
    private(set) var latest: NetworkSnapshot?

    var listeners: Int { roster.count }
    var running: Bool { monitor != nil }

    func subscribe(_ handler: @escaping @MainActor (NetworkSnapshot) -> Void) -> Subscription {
        let entry = roster.add()
        handlers[entry.id] = handler
        if entry.start { start() }
        if let known = latest {
            let id = entry.id
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let live = NetworkWatch.shared.handlers[id] { live(known) }
            } }
        }
        return Subscription(watch: self, id: entry.id)
    }

    fileprivate func remove(_ id: Int) {
        handlers[id] = nil
        if roster.remove(id) { stop() }
    }

    private func start() {
        generation += 1
        let mine = generation
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let reach: NetworkSnapshot.Reachability
            switch path.status {
            case .satisfied: reach = .satisfied
            case .unsatisfied: reach = .unsatisfied
            default: reach = .requiresConnection
            }
            let snapshot = NetworkSnapshot(reachability: reach, expensive: path.isExpensive, constrained: path.isConstrained)
            // A serial queue feeding the main queue keeps updates in order.
            DispatchQueue.main.async { MainActor.assumeIsolated { NetworkWatch.shared.deliver(snapshot, generation: mine) } }
        }
        self.monitor = monitor
        monitor.start(queue: queue)
    }

    private func stop() {
        monitor?.cancel()
        monitor = nil
        generation += 1
        latest = nil
    }

    private func deliver(_ snapshot: NetworkSnapshot, generation from: Int) {
        guard from == generation, monitor != nil else { return }
        latest = snapshot
        for id in roster.ids { handlers[id]?(snapshot) }
    }
}
