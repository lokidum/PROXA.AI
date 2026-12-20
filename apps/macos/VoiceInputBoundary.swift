import AVFoundation

/// Per-stream latch. Audio and engine notifications can arrive before the
/// main actor processes a queued final. Neither callback owns engine teardown.
final class VoiceInputBoundary: @unchecked Sendable {
    private let lock = NSLock()
    private var previous:TimeInterval?
    private var interrupted = false
    private var observer:NSObjectProtocol?

    func buffer(at time:TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        if let previous, time - previous >= VoiceSession.gapLimit { interrupted = true }
        previous = time
    }

    var broken:Bool {
        lock.lock()
        defer { lock.unlock() }
        return interrupted
    }

    @MainActor func observe(_ engine:AVAudioEngine, changed:@escaping @MainActor @Sendable () -> Void) {
        precondition(observer == nil)
        observer = NotificationCenter.default.addObserver(forName:.AVAudioEngineConfigurationChange,
            object:engine,queue:nil) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            self.interrupted = true
            self.lock.unlock()
            Task { @MainActor in changed() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    @MainActor static func check() {
        let old = VoiceInputBoundary(), fresh = VoiceInputBoundary()
        old.buffer(at:1)
        old.buffer(at:2.1)
        precondition(!old.broken)
        old.buffer(at:3.4)
        old.buffer(at:3.5)
        precondition(old.broken)
        let first = AVAudioEngine(), next = AVAudioEngine()
        let current = VoiceInputBoundary()
        current.observe(first) {}
        fresh.observe(next) {}
        NotificationCenter.default.post(name:.AVAudioEngineConfigurationChange,object:first)
        precondition(current.broken && !fresh.broken)
        print("Microphone gap latch and per-engine configuration isolation passed")
    }
}
