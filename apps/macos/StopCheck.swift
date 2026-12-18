import Cocoa
import Carbon

/// Test the same cancellation path as the panel, without creating an AX target
/// or sending events to another process. No credentials, files or microphone.
@MainActor extension App {
    func measureStop() -> Bool {
        guard let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: UInt16(kVK_Escape)) else { return false }
        var times = [Double]()
        var failures = 0
        for _ in 0..<100 {
            let pending = ticket
            let valid = desktop.cancellationProbe()
            guard valid() else { return false }
            lastRevocation = nil
            let start = DispatchTime.now().uptimeNanoseconds
            NSApp.sendEvent(escape)
            guard let end = lastRevocation, end >= start, ticket != pending, !valid(),
                  model.status == "Stopped", !voice.active else {
                failures += 1
                continue
            }
            times.append(Double(end - start) / 1_000_000)
        }
        print("Synthetic local Escape to desktop revocation. Trials 100, failures \(failures).")
        guard failures == 0 else { return false }
        let p95 = times.sorted()[94]
        print(String(format:"Software p95 %.3f ms. Physical keys, audio and AX calls excluded.",p95))
        return p95 < 200
    }
}
