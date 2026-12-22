import Foundation

/// How long Accessibility work may block, and the clock rule for a walk that must give up. Pure: the caller
/// supplies the time. These bounds exist so Stop is never held behind a slow or hung app.
struct AXBudget: Equatable {
    /// The default for every Accessibility call without its own per-element timeout, set once at launch.
    static let systemWideSeconds = 0.25
    /// The check that the keyboard focus is safe for an arrow key.
    static let focusCheckSeconds = 0.05
    /// The whole walk that looks for an inspector size field, after which the step is refused. Raised from 150 ms
    /// because Keynote and Pages have deep windows; the walk also goes to the right-hand side first. Still a
    /// bound: the step is refused when it runs out. To be timed on a real Mac (docs/ManualTests.md).
    static let inspectorWalkSeconds = 0.400
    /// One call that adds a notification to a snapshot watch (apps/macos/SnapshotWatch.swift). Raised from 6 ms, which
    /// an ordinary app often cannot answer, so a watch silently never started. Under `focusCheckSeconds`, and the
    /// whole start stays inside `observerStartSeconds`, so a hung app still cannot hold the main thread for long.
    static let observerAddSeconds = 0.020
    /// The whole of adding a watch's notifications, checked before and after each call. Unchanged from the earlier fixed 50 ms.
    static let observerStartSeconds = 0.050
    /// How long a burst of notifications must stay quiet before one new observation is asked for.
    static let observerQuietSeconds = 0.100
    /// The one full private-window read of a browser window whose verdict is kept briefly
    /// (core/WindowPrivacyCache.swift): up to 800 nodes outside the page and 400 inside. It runs off the main thread,
    /// at the start of a spoken request, never on a tight capture path, so it may take longer than any of those; at a
    /// few tenths of a millisecond per call a window of several hundred nodes finishes well inside it, and a slower
    /// or larger window simply gives no kept verdict, so no page stamp (it fails closed). To be timed on a real Mac.
    static let windowPrivacySeconds = 0.400
    /// One call inside that read. Long enough for a busy browser to answer, short enough that a hung one stops the
    /// read early instead of holding its whole budget on one node.
    static let windowPrivacyCallSeconds = 0.050
    /// The one fresh screen reading after a review card was approved too late to act on the first reading
    /// (core/ReRead.swift). The native reader is bounded at 650 ms and a window-only reading at 250 ms; a re-read that
    /// takes longer than this is treated as changed, and nothing is done. To be timed on a real Mac.
    static let rereadSeconds = 0.800

    /// The order to visit sibling containers near the top of a window: the one furthest right first, since an
    /// inspector sits at the right-hand side of the window in Keynote and Pages. Containers whose position could
    /// not be read keep their order and come last. Stable, so equal positions keep their order.
    static func rightFirst(_ xs: [Double?]) -> [Int] {
        let known = xs.indices.filter { xs[$0] != nil }.sorted { a, b in
            let x = xs[a] ?? 0, y = xs[b] ?? 0
            return x != y ? x > y : a < b
        }
        return known + xs.indices.filter { xs[$0] == nil }
    }

    let start: TimeInterval
    let limit: TimeInterval

    init(start: TimeInterval, limit: TimeInterval) {
        self.start = start
        self.limit = limit
    }

    func expired(at now: TimeInterval) -> Bool { now - start >= limit }
}
