import AVFoundation

/// One lesson example at a time. Cancellation clears the highlight without
/// calling finished, so a dismissed lesson can never start another sound.
@MainActor final class ExamplePlayer {
    private var active: UUID?
    private var player: AVAudioPlayer?
    private var delegate: Completion?
    private var render: Task<Void, Never>?
    private var clock: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var slotChanged: ((Int?) -> Void)?
    private var completed: ((Bool) -> Void)?
    private var lastSlot: Int?

    func play(_ example: MusicExample, slot: @escaping (Int?) -> Void,
              finished: @escaping (Bool) -> Void) {
        let id = begin(slot: slot, finished: finished)
        guard example.duration.isFinite, example.duration > 0, example.duration <= 30 else {
            finish(id, success: false)
            return
        }
        // Covers generation, device startup and missing delegate callbacks.
        watchdog = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(example.duration + 3)) } catch { return }
            self?.finish(id, success: false)
        }
        render = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            let data = example.wave()
            guard !Task.isCancelled else { return }
            await self?.start(data, example: example, id: id)
        }
    }

    private func begin(slot: @escaping (Int?) -> Void, finished: @escaping (Bool) -> Void) -> UUID {
        stop()
        let id = UUID()
        active = id
        slotChanged = slot
        completed = finished
        return id
    }

    private func start(_ data: Data, example: MusicExample, id: UUID) {
        guard active == id else { return }
        render = nil
        guard data.count > 44, data.count <= 8 * 1024 * 1024,
              let audio = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue),
              audio.duration.isFinite, abs(audio.duration - example.duration) < 0.05 else {
            finish(id, success: false)
            return
        }
        let relay = Completion { [weak self] success in self?.finish(id, success: success) }
        delegate = relay
        player = audio
        audio.delegate = relay
        audio.numberOfLoops = 0
        audio.volume = 0.65
        guard audio.prepareToPlay(), audio.play() else {
            finish(id, success: false)
            return
        }
        clock = Task { @MainActor [weak self, weak audio] in
            while !Task.isCancelled {
                guard let audio, self?.active == id else { return }
                // The media clock, not a tick counter, survives busy UI frames.
                let seconds = audio.currentTime
                if audio.isPlaying, seconds.isFinite, seconds >= 0, seconds < example.duration {
                    self?.publish(example.slot(at: seconds), id: id)
                }
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
            }
        }
    }

    private func publish(_ value: Int?, id: UUID) {
        guard active == id, value != lastSlot else { return }
        lastSlot = value
        slotChanged?(value)
    }

    private func finish(_ id: UUID, success: Bool) {
        guard active == id else { return }
        let callback = completed
        stop()
        // A highlight observer may have started a replacement while clearing.
        if active == nil { callback?(success) }
    }

    func stop() {
        active = nil
        render?.cancel()
        render = nil
        watchdog?.cancel()
        watchdog = nil
        clock?.cancel()
        clock = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        delegate = nil
        let clear = slotChanged
        slotChanged = nil
        completed = nil
        lastSlot = nil
        clear?(nil)
    }

    @MainActor private final class Completion: NSObject, AVAudioPlayerDelegate {
        let callback: (Bool) -> Void
        init(_ callback: @escaping (Bool) -> Void) { self.callback = callback }

        nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
            Task { @MainActor [weak self] in self?.callback(flag) }
        }

        nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
            Task { @MainActor [weak self] in self?.callback(false) }
        }
    }

    /// Exercise the same transport state transitions without an output device.
    static func check() {
        let transport = ExamplePlayer()
        var slots: [Int?] = []
        var results: [Bool] = []
        let slot: (Int?) -> Void = { slots.append($0) }
        let done: (Bool) -> Void = { results.append($0) }
        let first = transport.begin(slot: slot, finished: done)
        transport.publish(0, id: first)
        transport.publish(0, id: first)
        let second = transport.begin(slot: slot, finished: done)
        transport.publish(3, id: first)
        transport.finish(first, success: true)
        precondition(transport.active == second && results.isEmpty && slots == [0, nil])
        transport.publish(1, id: second)
        transport.stop()
        transport.stop()
        transport.finish(second, success: false)
        precondition(results.isEmpty && slots == [0, nil, 1, nil] && transport.active == nil)
        let failed = transport.begin(slot: slot, finished: done)
        transport.finish(failed, success: false)
        transport.finish(failed, success: true)
        let played = transport.begin(slot: slot, finished: done)
        transport.finish(played, success: true)
        precondition(results == [false, true] && transport.clock == nil && transport.watchdog == nil)
        // Stop synchronously before the detached renderer can re-enter the
        // main actor. This path cannot construct an AVAudioPlayer or play sound.
        guard let example = MusicExample(diagram: .pulse) else { preconditionFailure("Missing pulse") }
        transport.play(example, slot: slot, finished: done)
        precondition(transport.render != nil && transport.watchdog != nil && transport.player == nil)
        transport.stop()
        precondition(transport.render == nil && transport.watchdog == nil && transport.active == nil)
        precondition(results == [false, true])
        print("Lesson audio cancellation, slot deduplication and stale callbacks passed")
    }
}
