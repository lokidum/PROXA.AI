import Foundation

// Head and eye pointing, as a pure model. macOS already moves the system pointer for Head Pointer and for eye
// trackers, so Proxa reads the system pointer as one more pointing source. That pointer is jittery and cannot
// click. Everything here is plain values: a timestamped sample goes in, and a smoothed point, a fixation, a
// target, a countdown and one decision come out. Nothing here reads the screen, posts an event or touches a
// review card. Points and frames are in one coordinate space chosen by the caller, so the model never converts.

/// One pointer reading. `time` is seconds on a monotonic clock.
struct GazeSample: Equatable, Sendable {
    let time: Double
    let point: CGPoint
}

enum GazeSettings {
    static let dwellKey = "proxa.pointer.dwell"
    static let dwellSecondsKey = "proxa.pointer.dwell.seconds"
    static let toleranceKey = "proxa.pointer.dwell.tolerance"

    static let dwellRange: ClosedRange<Double> = 0.6...3.0
    static let defaultDwell = 1.2
    static let toleranceRange: ClosedRange<Double> = 0...40
    static let defaultTolerance = 12.0

    /// The pointer stays within this many points for a fixation.
    static let fixationRadius = 28.0
    static let fixationMinimum = 0.3
    /// Twenty readings a second. The ceiling is thirty.
    static let sampleInterval = 0.05
    static let maxSamplesPerSecond = 30.0
    /// A person who has pressed a key in the last few seconds is typing, so dwell rests.
    static let typingQuiet = 2.0
    /// A target held after a neighbour starts to win, and how long a neighbour must win to take over.
    static let holdMargin = 10.0
    static let switchDelay = 0.35
    /// How long "ready" stays open for “Proxa confirm” or the switch.
    static let readyWindow = 8.0
    /// Distance from an outer screen edge inside which the eyes may rest.
    static let edgeRest = 48.0
    /// After any press, "ready" or mouse click, no new countdown starts for this long, and not until the pointer
    /// has also left by more than the fixation radius.
    static let cooldown = 1.0
    /// A reading of the window older than this is never used, and time spent asleep counts.
    static let contextFreshness = 2.5
    static let confirmKeyKey = "proxa.pointer.dwell.confirmkey"
    static let pauseKeyKey = "proxa.pointer.dwell.pausekey"

    static func dwell(_ raw: Double) -> Double {
        guard raw.isFinite else { return defaultDwell }
        return min(max(raw, dwellRange.lowerBound), dwellRange.upperBound)
    }

    static func tolerance(_ raw: Double) -> Double {
        guard raw.isFinite else { return defaultTolerance }
        return min(max(raw, toleranceRange.lowerBound), toleranceRange.upperBound)
    }
}

// MARK: Smoothing

/// A median of three readings, then a one euro filter.
///
/// Why this pair. A head or eye pointer has two faults that pull in opposite directions: it shakes while the
/// person holds still, and it lags if it is smoothed hard. A fixed low pass filter cannot fix both. The one euro
/// filter lowers its cut off while the pointer is slow, which removes the shake where a fixation lives, and raises
/// it as the speed rises, so a saccade (a quick look from one control to another) is followed with little lag.
/// The median of three first throws away a single wild reading, such as a tracker losing the eye for one frame,
/// which a low pass filter would only smear. A reading that is not finite, runs backwards in time or is absurdly
/// large is dropped, and a gap of more than half a second restarts the filter, so a dropout never drags the
/// pointer across the screen.
struct GazeFilter: Sendable {
    static let gap = 0.5
    static let limit = 1_000_000.0

    var minCutoff = 0.8
    var beta = 0.006
    var derivativeCutoff = 1.0

    private var window: [CGPoint] = []
    private var lastTime: Double?
    private var position: CGPoint?
    private var vx = 0.0
    private var vy = 0.0

    var current: CGPoint? { position }

    mutating func reset() {
        window = []
        lastTime = nil
        position = nil
        vx = 0
        vy = 0
    }

    static func valid(_ sample: GazeSample) -> Bool {
        guard sample.time.isFinite, sample.point.x.isFinite, sample.point.y.isFinite else { return false }
        return abs(sample.point.x) <= limit && abs(sample.point.y) <= limit
    }

    private static func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        let r = 2.0 * Double.pi * cutoff * dt
        return r / (1.0 + r)
    }

    private static func median(_ points: [CGPoint]) -> CGPoint {
        guard points.count == 3 else { return points.last ?? .zero }
        let xs = points.map { Double($0.x) }.sorted()
        let ys = points.map { Double($0.y) }.sorted()
        return CGPoint(x: xs[1], y: ys[1])
    }

    /// The smoothed point, or nil when the reading was refused.
    @discardableResult
    mutating func feed(_ sample: GazeSample) -> CGPoint? {
        guard Self.valid(sample) else { return nil }
        if let last = lastTime {
            if sample.time <= last { return nil }
            if sample.time - last > Self.gap { reset() }
        }
        window.append(sample.point)
        if window.count > 3 { window.removeFirst() }
        let raw = Self.median(window)
        guard let previous = position, let last = lastTime else {
            position = raw
            lastTime = sample.time
            return raw
        }
        let dt = max(0.001, sample.time - last)
        let dx = (Double(raw.x) - Double(previous.x)) / dt
        let dy = (Double(raw.y) - Double(previous.y)) / dt
        let ad = Self.alpha(derivativeCutoff, dt)
        vx += ad * (dx - vx)
        vy += ad * (dy - vy)
        let speed = (vx * vx + vy * vy).squareRoot()
        let a = Self.alpha(minCutoff + beta * speed, dt)
        let nx = Double(previous.x) + a * (Double(raw.x) - Double(previous.x))
        let ny = Double(previous.y) + a * (Double(raw.y) - Double(previous.y))
        let next = CGPoint(x: nx, y: ny)
        position = next
        lastTime = sample.time
        return next
    }
}

// MARK: Fixation

struct GazeFixation: Equatable, Sendable {
    let centre: CGPoint
    let start: Double
    let duration: Double
}

/// A fixation is the smoothed pointer staying within a radius of its own centre for a minimum time. A reading
/// outside the radius starts a new candidate. A gap restarts it. Slow drift is followed by the running centre.
struct GazeFixationDetector: Sendable {
    var radius = GazeSettings.fixationRadius
    var minimum = GazeSettings.fixationMinimum

    private var sumX = 0.0
    private var sumY = 0.0
    private var count = 0
    private var start = 0.0
    private var last = 0.0

    mutating func reset() {
        sumX = 0
        sumY = 0
        count = 0
    }

    private var centre: CGPoint {
        count == 0 ? .zero : CGPoint(x: sumX / Double(count), y: sumY / Double(count))
    }

    private mutating func begin(_ time: Double, _ point: CGPoint) {
        sumX = Double(point.x)
        sumY = Double(point.y)
        count = 1
        start = time
        last = time
    }

    @discardableResult
    mutating func feed(time: Double, point: CGPoint) -> GazeFixation? {
        guard time.isFinite, point.x.isFinite, point.y.isFinite else { return nil }
        if count > 0, time <= last { return nil }
        if count == 0 || time - last > GazeFilter.gap {
            begin(time, point)
            return nil
        }
        let c = centre
        let d = hypot(Double(point.x - c.x), Double(point.y - c.y))
        if d > radius {
            begin(time, point)
            return nil
        }
        sumX += Double(point.x)
        sumY += Double(point.y)
        count += 1
        last = time
        guard last - start >= minimum else { return nil }
        return GazeFixation(centre: centre, start: start, duration: last - start)
    }
}

// MARK: Targets

/// A control the pointer may be on. Built from a screen snapshot, so a label is already masked.
struct GazeTarget: Equatable, Sendable {
    let key: String
    let index: Int
    let role: ScreenSnapshot.Role
    let label: String
    let frame: CGRect
    let source: ScreenSnapshot.Source
    let labelRisk: RiskTier
    let enabled: Bool
    /// True when another enabled control in the same snapshot carries the same label.
    let duplicated: Bool

    var labelled: Bool { !label.isEmpty }

    init(key: String, index: Int, role: ScreenSnapshot.Role, label: String, frame: CGRect,
         source: ScreenSnapshot.Source = .ax, labelRisk: RiskTier = .read, enabled: Bool = true, duplicated: Bool = false) {
        self.key = key
        self.index = index
        self.role = role
        self.label = label
        self.frame = frame
        self.source = source
        self.labelRisk = labelRisk
        self.enabled = enabled
        self.duplicated = duplicated
    }

    /// The controls of one snapshot that a pointer can sensibly rest on.
    static func list(from snapshot: ScreenSnapshot) -> [GazeTarget] {
        guard !snapshot.windowOnly else { return [] }
        var counts: [String: Int] = [:]
        for item in snapshot.elements where item.enabled && !item.label.isEmpty {
            counts[item.label.lowercased(), default: 0] += 1
        }
        var found: [GazeTarget] = []
        for (index, item) in snapshot.elements.enumerated() {
            guard item.enabled, item.source != .menu, GazeSnap.roles.contains(item.role) else { continue }
            let key = item.source.rawValue + ":" + item.path.map(String.init).joined(separator: ".")
            let many = (counts[item.label.lowercased()] ?? 0) > 1
            found.append(GazeTarget(key: key, index: index, role: item.role, label: item.label, frame: item.frame,
                                    source: item.source, labelRisk: item.labelRisk, enabled: item.enabled, duplicated: many))
        }
        return found
    }
}

enum GazeSnap {
    enum Result: Equatable, Sendable {
        case target(GazeTarget)
        case none
        /// Two controls fit equally well. The model never guesses between them.
        case tie
    }

    /// Roles a pointer can rest on to mean "this one". A field, a slider, a scroll area and a bare row are not.
    static let roles: Set<ScreenSnapshot.Role> = [.button, .menuButton, .checkbox, .radio, .tab, .popup, .link, .item]

    static func distance(from point: CGPoint, to rect: CGRect) -> Double {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(Double(dx), Double(dy))
    }

    private struct Scored {
        let target: GazeTarget
        let distance: Double
        let area: Double
        var inside: Bool { distance == 0 }
    }

    private static func usable(_ rect: CGRect) -> Bool {
        let parts = [rect.origin.x, rect.origin.y, rect.width, rect.height]
        return parts.allSatisfy { $0.isFinite && abs($0) <= 1_000_000 } && rect.width > 0 && rect.height > 0
    }

    private static func before(_ a: Scored, _ b: Scored) -> Bool {
        if a.inside != b.inside { return a.inside }
        if a.target.labelled != b.target.labelled { return a.target.labelled }
        if a.area != b.area { return a.area < b.area }
        if a.distance != b.distance { return a.distance < b.distance }
        return a.target.key < b.target.key
    }

    private static func same(_ a: Scored, _ b: Scored) -> Bool {
        guard a.inside == b.inside, a.target.labelled == b.target.labelled else { return false }
        let big = max(a.area, b.area)
        let close = big == 0 ? true : abs(a.area - b.area) / big <= 0.02
        return close && abs(a.distance - b.distance) <= 0.5
    }

    /// The nearest pressable control whose frame holds the point or lies within the tolerance of it. A control
    /// that holds the point beats one that only lies near. Then a labelled control beats an unlabelled one, then
    /// the smaller beats the larger. Two that cannot be told apart are a tie, which means no target.
    static func snap(at point: CGPoint, in targets: [GazeTarget], tolerance: Double) -> Result {
        guard point.x.isFinite, point.y.isFinite else { return .none }
        let reach = GazeSettings.tolerance(tolerance)
        var scored: [Scored] = []
        for target in targets where target.enabled && roles.contains(target.role) && usable(target.frame) {
            let d = distance(from: point, to: target.frame)
            guard d <= reach else { continue }
            let area = Double(target.frame.width) * Double(target.frame.height)
            scored.append(Scored(target: target, distance: d, area: area))
        }
        guard !scored.isEmpty else { return .none }
        scored.sort(by: before)
        if scored.count > 1, same(scored[0], scored[1]) { return .tie }
        return .target(scored[0].target)
    }
}

/// Keeps the highlighted target steady. A neighbour must win for a while before it takes over, and a target the
/// pointer is still close to is held through a tie, so the highlight never flickers between two buttons.
struct GazeTracker: Sendable {
    struct Update: Equatable, Sendable {
        let target: GazeTarget?
        /// True only when a fresh, stateless snap names this same target. A held target that no longer wins
        /// does not agree, so it can be shown but never counted down.
        let agrees: Bool
    }

    var holdMargin = GazeSettings.holdMargin
    var switchDelay = GazeSettings.switchDelay
    private(set) var current: GazeTarget?
    private var challenger: String?
    private var challengerSince = 0.0

    mutating func reset() {
        current = nil
        challenger = nil
    }

    mutating func update(time: Double, point: CGPoint?, targets: [GazeTarget], tolerance: Double) -> Update {
        guard let point, point.x.isFinite, point.y.isFinite, time.isFinite else {
            reset()
            return Update(target: nil, agrees: false)
        }
        let raw = GazeSnap.snap(at: point, in: targets, tolerance: tolerance)
        let reach = GazeSettings.tolerance(tolerance) + holdMargin
        var held: GazeTarget?
        if let was = current { held = targets.first { $0.key == was.key && $0.enabled } }
        guard let kept = held, GazeSnap.distance(from: point, to: kept.frame) <= reach else {
            challenger = nil
            if case .target(let found) = raw {
                current = found
                return Update(target: found, agrees: true)
            }
            current = nil
            return Update(target: nil, agrees: false)
        }
        switch raw {
        case .target(let found) where found.key == kept.key:
            challenger = nil
            current = found
            return Update(target: found, agrees: true)
        case .target(let found):
            if challenger != found.key {
                challenger = found.key
                challengerSince = time
            }
            if time - challengerSince >= switchDelay {
                challenger = nil
                current = found
                return Update(target: found, agrees: true)
            }
            current = kept
            return Update(target: kept, agrees: false)
        case .none, .tie:
            challenger = nil
            current = kept
            return Update(target: kept, agrees: false)
        }
    }
}

// MARK: Rest zones

enum GazeRest {
    /// True where the eyes may rest and no countdown may start: off every screen, near an outer screen edge
    /// (an edge that touches another screen is not an edge), or on or just around one of Proxa's own windows.
    static func resting(_ point: CGPoint, screens: [CGRect], proxa: [CGRect],
                        edge: Double = GazeSettings.edgeRest, pad: Double = 8) -> Bool {
        guard point.x.isFinite, point.y.isFinite else { return true }
        guard screens.contains(where: { $0.contains(point) }) else { return true }
        let reach = CGFloat(edge)
        let probes = [CGPoint(x: point.x - reach, y: point.y), CGPoint(x: point.x + reach, y: point.y),
                      CGPoint(x: point.x, y: point.y - reach), CGPoint(x: point.x, y: point.y + reach)]
        for probe in probes where !screens.contains(where: { $0.contains(probe) }) { return true }
        let margin = CGFloat(pad)
        for frame in proxa where frame.insetBy(dx: -margin, dy: -margin).contains(point) { return true }
        return false
    }
}

// MARK: Dwell

enum GazeCancel: String, CaseIterable, Sendable {
    case movedAway, speech, stop, key, switchPress, paused, expired
    /// The ways a person cancels a countdown on purpose.
    static let byPerson: [GazeCancel] = [.movedAway, .speech, .stop, .key, .switchPress]
}

/// The decision a dwell may make about one control. Decided by `GazeRules.eligibility`.
enum GazeEligibility: Equatable, Sendable {
    /// The existing rules press this control without a card when a person says "click" and its name.
    case press
    /// Anything else. The countdown ends at "ready" and waits for “Proxa confirm” or the switch.
    case readyOnly
    /// No countdown at all: a protected or never read app, Proxa's own windows, secure input.
    case never
}

/// The dwell countdown. It has no way to approve anything: its only outputs are a request to press one control
/// through the normal path, a "ready" notice, and cancellations.
struct GazeDwell: Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case counting(key: String, since: Double)
        case ready(key: String, since: Double)
        case pressed(key: String)
        case disarmed(key: String)
        /// A cancel arrived before any control was held. The first control seen afterwards is disarmed, and
        /// half a second of looking at nothing clears it.
        case waiting(since: Double?)
    }

    enum Event: Equatable, Sendable {
        case none
        case started(GazeTarget)
        /// Press this one control through the normal executor path, with its normal tier and card rules.
        case press(GazeTarget)
        case ready(GazeTarget)
        /// “Proxa confirm” or the switch, after "ready". The same normal path as a spoken "click that".
        case confirm(GazeTarget)
        case cancelled(GazeCancel)
    }

    private(set) var phase = Phase.idle
    private(set) var seconds: Double
    private var held: GazeTarget?
    private var shown: GazeTarget?

    init(seconds: Double = GazeSettings.defaultDwell) { self.seconds = GazeSettings.dwell(seconds) }

    mutating func setSeconds(_ value: Double) { seconds = GazeSettings.dwell(value) }

    /// The control a countdown or a ready state is about.
    var subject: GazeTarget? {
        switch phase {
        case .counting, .ready: return shown
        default: return nil
        }
    }

    var counting: Bool { if case .counting = phase { return true } else { return false } }
    var isReady: Bool { if case .ready = phase { return true } else { return false } }

    /// 0 to 1 while counting, 1 when ready, 0 otherwise.
    func progress(at time: Double) -> Double {
        switch phase {
        case .counting(_, let since):
            guard time.isFinite else { return 0 }
            return min(1, max(0, (time - since) / seconds))
        case .ready: return 1
        default: return 0
        }
    }

    private mutating func settle() { phase = .idle; shown = nil }

    /// One step. `agrees` is `GazeTracker.Update.agrees`. `active` is false while resting or paused.
    mutating func update(time: Double, target: GazeTarget?, agrees: Bool, eligibility: GazeEligibility,
                         active: Bool) -> Event {
        guard time.isFinite else { return .none }
        guard active else { return stopRunning(.paused) }
        if case .waiting(let since) = phase {
            guard let first = target, eligibility != .never else {
                held = nil
                if let since {
                    if time - since >= 0.5 { settle() }
                } else {
                    phase = .waiting(since: time)
                }
                return .none
            }
            held = first
            phase = .disarmed(key: first.key)
            return .none
        }
        guard let t = target, eligibility != .never else {
            held = nil
            return leave(.movedAway)
        }
        held = t
        switch phase {
        case .idle:
            guard agrees else { return .none }
            phase = .counting(key: t.key, since: time)
            shown = t
            return .started(t)
        case .counting(let key, let since):
            guard t.key == key, agrees, !Self.changed(shown, t) else { settle(); return .cancelled(.movedAway) }
            guard time - since >= seconds else { return .none }
            shown = t
            if eligibility == .press {
                phase = .pressed(key: key)
                return .press(t)
            }
            phase = .ready(key: key, since: time)
            return .ready(t)
        case .ready(let key, let since):
            guard t.key == key, agrees, !Self.changed(shown, t) else { settle(); return .cancelled(.movedAway) }
            if time - since > GazeSettings.readyWindow { phase = .disarmed(key: key); shown = nil; return .cancelled(.expired) }
            return .none
        case .pressed(let key):
            if t.key != key { settle() }
            return .none
        case .disarmed(let key):
            if t.key != key { settle() }
            return .none
        case .waiting:
            return .none
        }
    }

    /// The same key but a new name, role or place is a different control as far as a countdown or "ready" goes.
    static func changed(_ was: GazeTarget?, _ now: GazeTarget) -> Bool {
        guard let was else { return false }
        return was.label != now.label || was.role != now.role || was.frame != now.frame
    }

    private mutating func leave(_ why: GazeCancel) -> Event {
        switch phase {
        case .counting, .ready:
            settle()
            return .cancelled(why)
        default:
            settle()
            return .none
        }
    }

    private mutating func stopRunning(_ why: GazeCancel) -> Event {
        guard counting || isReady else { return .none }
        settle()
        return .cancelled(why)
    }

    /// A person's own cancel. A countdown ends and the control stays disarmed until the pointer leaves it, so
    /// the same look cannot start it again. Speech leaves a "ready" state alone, because "Proxa confirm" is
    /// speech. Every other source ends "ready" too.
    mutating func cancel(_ why: GazeCancel) -> Event {
        if why == .speech, isReady { return .none }
        let running = counting || isReady
        if let key = held?.key { phase = .disarmed(key: key) } else { phase = .waiting(since: nil) }
        shown = nil
        return running ? .cancelled(why) : .none
    }

    /// “Proxa confirm”. Only meaningful in "ready", and only for the control that is ready.
    mutating func confirm(at time: Double) -> Event {
        guard time.isFinite, case .ready(let key, let since) = phase, let t = shown, t.key == key,
              time - since <= GazeSettings.readyWindow else { return .none }
        phase = .pressed(key: key)
        return .confirm(t)
    }

    /// A press of the switch confirms in "ready" and cancels a countdown.
    mutating func switchPress(at time: Double) -> Event {
        if isReady { return confirm(at: time) }
        return cancel(.switchPress)
    }
}
