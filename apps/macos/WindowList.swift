import AppKit

/// The on-screen window list (the one both `ScreenBinding.frontWindow` and `PointerOcclusion.current` read), with an
/// optional 40 ms copy for planning reads. A plain read is always fresh and never stores anything. Only a call that
/// passes `cached: true` may be served an earlier copy, and only a copy that one of those calls made: every
/// recheck that guards a press, a release or a drag step, and every drag-release check, uses the plain read.
/// `invalidate()` is called by posted events (`postTracked`, `postToPidTracked`), by the executor's AX press and at
/// the start of every agent step. Other actions (menus, window moves, other AX presses) do not call it.
/// Invariant: a `cached: true` read is safe only in the same uninterrupted main-thread stretch right after the
/// step-start invalidate, with no `await` between, so nothing can have changed since. Main thread only: a read
/// from any other thread is never cached. Window titles and images are not asked for (the list has bounds, ids and owners only).
final class WindowList: @unchecked Sendable {
    static let shared = WindowList()
    static let lifetime = 0.04
    static let options: CGWindowListOption = [.optionOnScreenOnly,.excludeDesktopElements]

    private let lock = NSLock()
    private var cache = ShortLivedCache<[[String:Any]]>(lifetime: WindowList.lifetime)

    private static var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func read() -> [[String:Any]]? {
        CGWindowListCopyWindowInfo(options,kCGNullWindowID) as? [[String:Any]]
    }

    /// The window list. `cached` false reads it now. `cached` true may return a copy younger than 40 ms.
    static func rows(cached:Bool) -> [[String:Any]]? {
        guard cached, Thread.isMainThread else { return read() }
        let now = clock
        shared.lock.lock()
        let hit = shared.cache.fresh(at:now)
        shared.lock.unlock()
        if let hit { return hit }
        guard let rows = read() else { return nil }
        shared.lock.lock()
        shared.cache.store(rows,at:now)
        shared.lock.unlock()
        return rows
    }

    /// Forgets the copy. Cheap, never waits on another app, safe from any thread.
    static func invalidate() {
        shared.lock.lock()
        shared.cache.invalidate()
        shared.lock.unlock()
    }
}

extension PointerOcclusion {
    /// Like `current()`, but a planning read may reuse a window list younger than 40 ms. Never use it for a recheck.
    @MainActor static func planning() -> Self {
        let rows = WindowList.rows(cached:true) ?? []
        return decode(rows, owner:getpid()) { id in
            guard let panel = NSApp?.window(withWindowNumber:Int(id)) else { return false }
            return panel.windowNumber == Int(id) && panel.isVisible && panel.ignoresMouseEvents
        }
    }
}

extension CGEvent {
    /// `post(tap:)`, then forget any copied window list: a posted event can change which window is where.
    func postTracked(tap:CGEventTapLocation) {
        post(tap:tap)
        WindowList.invalidate()
    }

    /// `postToPid(_:)`, then forget any copied window list.
    func postToPidTracked(_ pid:pid_t) {
        postToPid(pid)
        WindowList.invalidate()
    }
}
