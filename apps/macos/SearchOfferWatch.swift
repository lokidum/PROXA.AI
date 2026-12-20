import AppKit

/// Only listens for changes to the offered search. Never reads event contents.
@MainActor final class SearchOfferWatch {
    private static var callbacks: [ObjectIdentifier: @MainActor () -> Void] = [:]
    private var observer: AXObserver?
    private(set) var revoked = false

    func start(pid: pid_t, field: NativeSearch.Field) -> Bool {
        guard observer == nil, !revoked, AXIsProcessTrusted() else { return false }
        var created: AXObserver?
        guard AXObserverCreate(pid, { observer, _, _, _ in
            // This source is scheduled exclusively on the main run loop.
            MainActor.assumeIsolated {
                SearchOfferWatch.callbacks[ObjectIdentifier(observer)]?()
            }
        }, &created) == .success, let created else { return false }
        let app = AXUIElementCreateApplication(pid)
        let limit = ContinuousClock.now.advanced(by: .milliseconds(40))
        guard AXUIElementSetMessagingTimeout(app, 0.008) == .success else { return false }
        let required = [(field.node, kAXValueChangedNotification),
                        (app, kAXFocusedUIElementChangedNotification),
                        (app, kAXFocusedWindowChangedNotification)]
        for (node, event) in required {
            guard ContinuousClock.now < limit, AXObserverAddNotification(created, node, event as CFString, nil) == .success else { return false }
        }
        for (node, event) in [(field.node, kAXUIElementDestroyedNotification),
                              (field.window, kAXWindowMovedNotification),
                              (field.window, kAXWindowResizedNotification)] {
            guard ContinuousClock.now < limit else { break }
            AXObserverAddNotification(created, node, event as CFString, nil)
        }
        observer = created
        Self.callbacks[ObjectIdentifier(created)] = { [weak self] in self?.revoke() }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        return true
    }

    func revoke() {
        revoked = true
        detach()
    }

    func detach() {
        guard let observer else { return }
        Self.remove(observer)
        self.observer = nil
    }

    private static func remove(_ observer: AXObserver) {
        callbacks[ObjectIdentifier(observer)] = nil
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    deinit {
        // Retain the exact observer until removal. Never capture a dying watch.
        if let observer {
            Task { @MainActor in SearchOfferWatch.remove(observer) }
        }
    }
}
