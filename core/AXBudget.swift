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
