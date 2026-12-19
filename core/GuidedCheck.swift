import Foundation

/// A practice capture can advance one step. Never send practice text to the executor.
struct GuidedCheck {
    enum Step: Equatable { case time, stop, passed }
    enum Event { case final(String), spokenStop, failed }

    private(set) var step: Step = .time
    private(set) var hasAudio = false
    private var capture: UUID?
    var active: Bool { capture != nil }

    mutating func begin() -> UUID? {
        guard !active, step != .passed else { return nil }
        let id = UUID()
        capture = id
        hasAudio = false
        return id
    }

    mutating func audio(_ id: UUID) {
        if capture == id { hasAudio = true }
    }

    /// True means this event belonged to the current capture, even on a miss.
    @discardableResult
    mutating func receive(_ event: Event, id: UUID) -> Bool {
        guard capture == id else { return false }
        capture = nil
        guard hasAudio else { return true }
        switch (step, event) {
        case (.time, .final(let phrase)) where Command.parse(phrase) == .time: step = .stop
        case (.stop, .spokenStop): step = .passed
        default: break
        }
        return true
    }

    mutating func cancel() {
        capture = nil
        hasAudio = false
    }
}
