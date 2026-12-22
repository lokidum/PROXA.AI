import AppKit
import Carbon

/// An event invalidates evidence immediately. Only the request for a new
/// observation waits for a quiet interval. Notification payloads are ignored.
@MainActor final class SnapshotWatch {
    private static var listeners = [ObjectIdentifier:@MainActor () -> Void]()
    private var observer:AXObserver?
    private var pending:Task<Void,Never>?
    /// One pending wait for the whole burst (core/QuietDebounce.swift), not a task for each notification.
    private var debounce = QuietDebounce(quiet:AXBudget.observerQuietSeconds)
    private var invalidated:(@MainActor () -> Void)?
    private var settled:(@MainActor () -> Void)?
    private(set) var dirty = false

    func start(_ onset:GuideOnset, invalidate:@escaping @MainActor () -> Void,
               onSettled:@escaping @MainActor () -> Void) -> Bool {
        stop()
        guard onset.pid > 0, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return false }
        let deadline = ContinuousClock.now.advanced(by:.seconds(AXBudget.observerStartSeconds))
        var created:AXObserver?
        guard AXObserverCreate(onset.pid,{ observer,_,_,_ in
            MainActor.assumeIsolated { SnapshotWatch.listeners[ObjectIdentifier(observer)]?() }
        },&created) == .success, let created else { return false }
        let app = AXUIElementCreateApplication(onset.pid)
        guard AXUIElementSetMessagingTimeout(app,Float(AXBudget.observerAddSeconds)) == .success else { return false }
        // Four are required: a change of focus, and a window that moved or an element that was destroyed, which
        // dismiss the card. The deadline is checked before and after every call, so a slow app is refused.
        for name in [kAXFocusedWindowChangedNotification,kAXFocusedUIElementChangedNotification,
                     kAXWindowMovedNotification,kAXUIElementDestroyedNotification] {
            guard ContinuousClock.now < deadline,
                  AXObserverAddNotification(created,app,name as CFString,nil) == .success,
                  ContinuousClock.now < deadline else { return false }
        }
        // Support varies by host. Never use a quiet observer as a target proof.
        for event in [kAXLayoutChangedNotification,kAXTitleChangedNotification,kAXValueChangedNotification,kAXSelectedTextChangedNotification,
                      kAXMenuOpenedNotification,kAXMenuClosedNotification,
                      kAXWindowResizedNotification,kAXSelectedChildrenChangedNotification] {
            guard ContinuousClock.now < deadline else { break }
            AXObserverAddNotification(created,app,event as CFString,nil)
        }
        dirty = false
        invalidated = invalidate
        settled = onSettled
        observer = created
        Self.listeners[ObjectIdentifier(created)] = { [weak self] in self?.changed() }
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(created),.commonModes)
        return true
    }

    private func changed() {
        if debounce.note(at:ProcessInfo.processInfo.systemUptime) {
            pending = Task { @MainActor [weak self] in
                while true {
                    guard let wait = self?.debounce.remaining(at:ProcessInfo.processInfo.systemUptime) else { break }
                    do { try await Task.sleep(for:.seconds(wait),tolerance:.milliseconds(10)) } catch { return }
                }
                guard let self, !Task.isCancelled else { return }
                self.pending = nil
                self.settled?()
            }
        }
        if !dirty {
            dirty = true
            invalidated?()
        }
    }

    private static func detach(_ observer:AXObserver) {
        listeners[ObjectIdentifier(observer)] = nil
        CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
    }

    func stop() {
        pending?.cancel()
        pending = nil
        debounce.cancel()
        invalidated = nil
        settled = nil
        if let observer { Self.detach(observer) }
        observer = nil
    }

    deinit {
        pending?.cancel()
        if let observer { Task { @MainActor in SnapshotWatch.detach(observer) } }
    }

    static func check() async {
        let watch = SnapshotWatch()
        var invalidations = 0, settled = 0
        watch.invalidated = { invalidations += 1 }
        watch.settled = { settled += 1 }
        for _ in 0..<100 { watch.changed() }
        precondition(watch.dirty && invalidations == 1 && settled == 0)
        try? await Task.sleep(for:.milliseconds(180))
        precondition(settled == 1)
        watch.changed()
        watch.stop()
        try? await Task.sleep(for:.milliseconds(160))
        precondition(settled == 1)
    }
}
