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
        return p95 < 200 && measureStopWithHistory(escape)
    }

    // Exercise the production status announcement and history write without
    // attaching to the user's preferences or performing an actual desktop action.
    private func measureStopWithHistory(_ escape:NSEvent) -> Bool {
        let suite = "co.nunik.proxa.stop.test." + UUID().uuidString
        guard historyStore == nil, model.activity.isEmpty, let prefs = UserDefaults(suiteName:suite) else { return false }
        defer {
            historyStore = nil
            model.activity.removeAll()
            prefs.removePersistentDomain(forName:suite)
        }
        let store = ActivityHistory(prefs)
        store.enabled = true
        historyStore = store
        model.activity = (0..<2000).map { _ in ActivityItem(event:.opened,revision:nil) }
        persistActivity()
        var revoke = [Double](), total = [Double]()
        for _ in 0..<100 {
            island.phase = .working
            let valid = desktop.cancellationProbe()
            let previous = ticket
            lastRevocation = nil
            let start = DispatchTime.now().uptimeNanoseconds
            NSApp.sendEvent(escape)
            let finish = DispatchTime.now().uptimeNanoseconds
            guard let end = lastRevocation, start <= end, end <= finish, ticket != previous, !valid(),
                  island.phase == .idle, model.activity.count == 2000, model.activity.first?.event == .stopped,
                  model.status == "Stopped", voice.isClosed else { return false }
            revoke.append(Double(end-start)/1e6)
            total.append(Double(finish-start)/1e6)
        }
        guard store.load().filter({ $0.event == .stopped }).count == 100 else { return false }
        print(String(format:"100 working-state stops with 2,000 history entries. Revocation p95 %.3f ms, max %.3f ms. Full event p95 %.3f ms, max %.3f ms.",
                     revoke.sorted()[94],revoke.max()!,total.sorted()[94],total.max()!))
        return revoke.allSatisfy { $0 < 32 } && total.allSatisfy { $0 < 200 }
    }
}
