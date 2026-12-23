import Foundation

/// The microphone that hears only the person's spoken Stop while Proxa reads aloud a card that will listen, and in the
/// echo after it. Everything else heard is dropped: no confirmation, no cancel, no command. What counts as Stop over
/// Proxa's own voice is in core/CardSpeech.swift (`stops`). Nothing it hears is kept, shown or logged.
@MainActor final class CardStopEar {
    private var captures: [Voice] = []
    private var retry: Task<Void, Never>?
    private var script = ""
    private var installed: Locale?
    private var failures = 0
    private(set) var open = false
    /// Set for the smoke check and the other diagnostic launches: no microphone is opened, except by a stand-in.
    static var shutForCheck = false
    /// The person said Stop.
    var stop: () -> Void = {}
    /// The microphone opened or closed.
    var changed: () -> Void = {}

    var capture: Voice? { captures.last }
    var recording: Bool { captures.contains { $0.recording } }
    /// The microphone has failed three times or more and is not open now. Only the Stop key works until it opens.
    var down: Bool { open && failures >= 3 && !recording }
    /// Milliseconds until the next try after `failures` failures in a row. It never gives up while the card is up.
    static func delay(_ failures: Int) -> Int {
        let steps = [20, 300, 1_000, 1_000, 2_000, 4_000]
        return failures < steps.count ? steps[max(0, failures)] : 5_000
    }

    func start(script: String, installed: Locale?) {
        end()
        guard !Self.shutForCheck || DriveCaptureStandIn.current != nil else { return }
        self.script = script
        self.installed = installed
        failures = 0
        open = true
        listen()
    }

    func end() {
        open = false
        retry?.cancel()
        retry = nil
        let old = captures
        captures = []
        for capture in old { capture.cancel() }
        if !old.isEmpty { changed() }
    }

    private func holds(_ capture: Voice) -> Bool { open && captures.contains { $0 === capture } }

    private func listen() {
        guard open else { return }
        let capture = Voice()
        let script = self.script
        captures.append(capture)
        capture.installed = installed
        // Heard the way Drive hears, so every split of "Proxa, stop" that Drive takes is taken here.
        capture.directSpeech = true
        capture.stopFilter = { CardSpeech.stops($0, script: script) }
        capture.spokenStop = { [weak self, weak capture] in
            guard let self, let capture, self.holds(capture) else { return }
            self.stop()
        }
        capture.report = { [weak self, weak capture] _ in
            guard let self, let capture, self.holds(capture) else { return }
            if capture.finishing {
                // Its input has closed and its last words are still coming. They can still be Stop, and the next
                // capture listens meanwhile.
                if self.captures.last === capture { self.listen() }
            } else if !capture.active {
                self.drop(capture, failed: true)
            }
            self.changed()
        }
        capture.renewSilence = { [weak self, weak capture] in self?.drop(capture, failed: false) }
        capture.recoverEmptyDrive = { [weak self, weak capture] in
            self?.drop(capture, failed: true)
            return true
        }
        capture.review = { [weak self, weak capture] _ in self?.drop(capture, failed: false) }
        capture.execute = { [weak self, weak capture] _ in self?.drop(capture, failed: false) }
        // The smoke check speaks to this capture itself. No microphone is opened.
        if let standIn = DriveCaptureStandIn.current {
            standIn.stopOnly = capture
            return
        }
        capture.begin(handsFree: true)
    }

    /// The capture ended with nothing for this ear. Another takes its place, unless one already has.
    private func drop(_ capture: Voice?, failed: Bool) {
        guard let capture, holds(capture) else { return }
        captures.removeAll { $0 === capture }
        failures = failed ? failures + 1 : 0
        guard captures.isEmpty else { return }
        if down { changed() }
        let delay = Self.delay(failures)
        retry?.cancel()
        retry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard let self, !Task.isCancelled, self.open, self.captures.isEmpty else { return }
            self.retry = nil
            self.listen()
        }
    }
}
