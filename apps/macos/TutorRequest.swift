import Foundation

/// A model can ignore cancellation. The watchdog can still deliver a timeout
/// immediately, and only the active request can publish a lesson.
@MainActor final class TutorRequest {
    private var active: UUID?
    private var generation: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var callback: (@MainActor (TutorResult) -> Void)?

    func start(timeout: Duration = .seconds(12),
               operation: @escaping @MainActor () async -> TutorResult,
               deliver: @escaping @MainActor (TutorResult) -> Void) {
        cancel()
        let id = UUID()
        let deadline = ContinuousClock.now.advanced(by: timeout)
        active = id
        callback = deliver
        generation = Task { @MainActor [weak self] in
            guard self?.active == id, ContinuousClock.now < deadline else { return }
            let result = await operation()
            guard self?.active == id else { return }
            self?.generation = nil
            self?.finish(id, ContinuousClock.now < deadline ? result : .timedOut)
        }
        watchdog = Task { @MainActor [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) }
            catch { return }
            guard self?.active == id else { return }
            self?.watchdog = nil
            self?.finish(id, .timedOut)
        }
    }

    func cancel() {
        active = nil
        callback = nil
        generation?.cancel()
        generation = nil
        watchdog?.cancel()
        watchdog = nil
    }

    private func finish(_ id: UUID, _ result: TutorResult) {
        guard active == id else { return }
        let deliver = callback
        cancel()
        deliver?(result)
    }

    /// Suspend a fake model that succeeds even after cancellation. Awaiting
    /// each old task proves its stale completion ran before checking the result.
    static func check() async {
        let request = TutorRequest()
        var events: [String] = []
        let receive: @MainActor (TutorResult) -> Void = { result in
            precondition(!Task.isCancelled)
            switch result {
            case .lesson(let title, _): events.append(title)
            case .timedOut: events.append("timeout")
            case .unavailable, .referenced: preconditionFailure("Unexpected availability result")
            }
        }
        for scenario in ["stop", "timeout", "supersede"] {
            var pending: CheckedContinuation<Void, Never>?
            request.start(timeout: scenario == "timeout" ? .milliseconds(100) : .seconds(12), operation: {
                await withCheckedContinuation { pending = $0 }
                return .lesson("stale", [])
            }, deliver: receive)
            guard let old = request.generation, let timer = request.watchdog else {
                preconditionFailure("Request did not start")
            }
            while pending == nil && request.active != nil { await Task.yield() }
            guard let pending else { preconditionFailure("Fake model never started") }
            switch scenario {
            case "stop":
                request.cancel()
                request.cancel()
                precondition(events.isEmpty)
            case "timeout":
                await timer.value
                precondition(events == ["timeout"])
            default:
                request.start(operation: { .lesson("new", []) }, deliver: receive)
                await request.generation?.value
                precondition(events == ["timeout", "new"])
            }
            let expected = events
            precondition(old.isCancelled)
            pending.resume()
            await old.value
            precondition(events == expected && request.active == nil && request.callback == nil)
        }
        print("Tutor Stop, timeout and superseded replies passed")
    }
}
