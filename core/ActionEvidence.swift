/// Only a stable change from the original control can produce feedback.
/// The caller must pass nil if the app, window or control no longer matches.
struct ActionEvidence: Sendable {
    enum Sample: Equatable, Sendable {
        case scroll(Double)
        case sidebar(showing: Bool)
    }

    private let baseline: Sample
    private let down: Bool?
    private var previous: Sample?
    private(set) var finished = false

    init?(baseline: Sample, down: Bool?) {
        switch (baseline, down) {
        case (.scroll(let value), .some):
            guard value.isFinite, (0...1).contains(value) else { return nil }
        case (.sidebar, nil): break
        default: return nil
        }
        self.baseline = baseline
        self.down = down
    }

    mutating func observe(_ sample: Sample?) -> String? {
        guard !finished else { return nil }
        // Invalid, reversed and successful observations all end this receipt.
        finished = true
        guard let sample else { return nil }
        switch (baseline, sample) {
        case (.scroll(let start), .scroll(let value)):
            guard let down, value.isFinite, (0...1).contains(value) else { return nil }
            if case .scroll(let last) = previous {
                guard down ? value >= last : value <= last else { return nil }
                return down ? "Scrolled down" : "Scrolled up"
            }
            if abs(value - start) < 0.000001 { finished = false; return nil }
            guard down ? value > start : value < start else { return nil }
        case (.sidebar, .sidebar(let showing)):
            if previous != nil {
                guard previous == sample else { return nil }
                return showing ? "Sidebar shown" : "Sidebar hidden"
            }
        default: return nil
        }
        // Initial unchanged samples are expected while the app processes input.
        if sample != baseline { previous = sample }
        finished = false
        return nil
    }
}
