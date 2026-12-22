import Foundation

/// One reading of the front window, as far as pointing is concerned. The native side builds it from a snapshot.
struct GazeFrame: Sendable {
    let generation: UUID
    let window: UInt32
    let bundle: String
    let windowOnly: Bool
    let partial: Bool
    /// A sheet is attached, the window is modal, or it is a dialog. Decided from Accessibility, never assumed.
    let inDialog: Bool
    let targets: [GazeTarget]
    /// False when the reading is too old. Age is measured on a clock that keeps counting through sleep.
    let fresh: Bool

    init(generation: UUID, window: UInt32, bundle: String, windowOnly: Bool, partial: Bool, inDialog: Bool,
         targets: [GazeTarget], fresh: Bool) {
        self.generation = generation
        self.window = window
        self.bundle = bundle
        self.windowOnly = windowOnly
        self.partial = partial
        self.inDialog = inDialog
        self.targets = targets
        self.fresh = fresh
    }
}

/// What was announced when a control became ready. "Proxa confirm" and the confirm key press only this.
struct GazeBinding: Equatable, Sendable {
    let window: UInt32
    let bundle: String
    let key: String
    let label: String
    let role: ScreenSnapshot.Role
    let frame: CGRect
}

/// The whole decision of one sample, with no AppKit in it. Production calls `step` from its timer and the tests
/// call the same `step`, so what is tested is what runs.
struct GazeEngine: Sendable {
    struct Lock: Equatable, Sendable {
        /// Where the pointer was when the lock began. Nil until the first sample after a pause or a resume.
        var centre: CGPoint?
        var until: Double
    }

    struct Input: Sendable {
        var time: Double
        /// The raw pointer, AppKit coordinates. Nil when none could be read.
        var raw: CGPoint?
        var facts: GazeRules.Facts
        /// Near an outer screen edge, off every screen, or on one of Proxa's own windows.
        var rest: Bool
        var buttonDown: Bool
        var frame: GazeFrame?
        var tolerance: Double
        /// The top of the main display, for turning AppKit points into Accessibility points.
        var top: Double
    }

    struct Output: Equatable, Sendable {
        var event: GazeDwell.Event = .none
        var paused: GazeRules.Pause?
        var sampled = false
        var subject: GazeTarget?
        var progress = 0.0
        var eligibility: GazeEligibility = .never
        var binding: GazeBinding?
    }

    enum Confirm: Equatable, Sendable {
        case press(GazeTarget)
        /// What was ready is no longer there as it was.
        case changed
        case nothing
    }

    var filter = GazeFilter()
    var detector = GazeFixationDetector()
    var tracker = GazeTracker()
    var dwell = GazeDwell()
    private(set) var smoothed: CGPoint?
    private(set) var lock: Lock?
    private(set) var binding: GazeBinding?
    private var wasPaused = true
    private var lastTime: Double?
    /// What the last good reading and the last snapped control were, to notice new content under a still pointer.
    private var lastScene: String?
    private var lastGeneration: UUID?
    private var lastIDs: Set<String> = []
    private var hadGoodFrame = false
    /// The control a person's cancel left disarmed, and since when the pointer has been off it. It stays until a
    /// snap returns another control, or none, for half a second, however the reading changes in between.
    private(set) var disarmedKey: String?
    private var clearSince: Double?
    private var lastSeenKey: String?
    /// True while the smoothed pointer is in a real fixation.
    private(set) var steady = false

    /// A gap between samples longer than this is treated as sleep or a stalled timer.
    static let stall = 1.0
    /// How long the snap must be on another control, or none, before a disarmed control may count down again.
    static let disarmClear = 0.5

    init(seconds: Double = GazeSettings.defaultDwell) { dwell = GazeDwell(seconds: seconds) }

    var isReady: Bool { dwell.isReady }
    /// A countdown is running on a control, or it has finished and waits for the confirm key.
    var countingOrReady: Bool { dwell.counting || dwell.isReady }

    /// Starts again from nothing, as when dwell is resumed or turned on. A pointer that has not moved since
    /// then never arms.
    mutating func resume() {
        filter.reset()
        detector.reset()
        tracker.reset()
        smoothed = nil
        binding = nil
        _ = dwell.cancel(.paused)
        lock = Lock(centre: nil, until: 0)
        wasPaused = true
        lastTime = nil
        lastScene = nil
        lastGeneration = nil
        lastIDs = []
        hadGoodFrame = false
        disarmedKey = nil
        clearSince = nil
        lastSeenKey = nil
    }

    /// Speech, Stop, a key, a switch or a click. A person's cancel ends a countdown and starts the cooldown.
    @discardableResult
    mutating func cancel(_ why: GazeCancel, at time: Double) -> GazeDwell.Event {
        let keepsReady = why == .speech && dwell.isReady
        let event = dwell.cancel(why)
        if !keepsReady {
            // Any person's cancel, speech included, needs the pointer to move on before anything counts down
            // again. A missing target or a stale reading in between must not make the same look new.
            binding = nil
            lock = Lock(centre: smoothed, until: time + GazeSettings.cooldown)
            disarmedKey = lastSeenKey
            clearSince = nil
        }
        return event
    }

    static func quartz(_ point: CGPoint, top: Double) -> CGPoint { CGPoint(x: point.x, y: CGFloat(top) - point.y) }

    mutating func step(_ input: Input) -> Output {
        var out = Output()
        // A gap of more than a second between samples is sleep or a stall. Nothing carries across it.
        if let last = lastTime, input.time - last > Self.stall {
            let was = dwell.counting || dwell.isReady
            let event = dwell.cancel(.paused)
            if was { out.event = event }
            filter.reset()
            detector.reset()
            tracker.reset()
            smoothed = nil
            binding = nil
            lock = Lock(centre: nil, until: 0)
            lastScene = nil
            lastGeneration = nil
            hadGoodFrame = false
            disarmedKey = nil
            clearSince = nil
            lastSeenKey = nil
        }
        lastTime = input.time
        var facts = input.facts
        if let frame = input.frame, frame.inDialog { facts.systemDialog = true }
        if let why = GazeRules.pause(facts) {
            out.paused = why
            smoothed = nil
            filter.reset()
            detector.reset()
            tracker.reset()
            binding = nil
            let was = dwell.counting || dwell.isReady
            let event = dwell.cancel(why == .typing ? .key : .paused)
            if was { out.event = event }
            if !wasPaused || lock == nil { lock = Lock(centre: nil, until: 0) }
            wasPaused = true
            lastScene = nil
            lastGeneration = nil
            hadGoodFrame = false
            disarmedKey = nil
            clearSince = nil
            lastSeenKey = nil
            return out
        }
        wasPaused = false
        guard let raw = input.raw, let point = filter.feed(GazeSample(time: input.time, point: raw)) else { return out }
        out.sampled = true
        smoothed = point
        let fixation = detector.feed(time: input.time, point: point)
        steady = fixation != nil
        if input.buttonDown {
            tracker.reset()
            let event = dwell.cancel(.switchPress)
            binding = nil
            lock = Lock(centre: point, until: input.time + GazeSettings.cooldown)
            disarmedKey = lastSeenKey
            clearSince = nil
            out.event = event
            return out
        }
        updateLock(point: point, time: input.time)
        let live = dwell.counting || dwell.isReady
        guard !input.rest, let frame = input.frame, frame.fresh else {
            // A reading that goes missing or stale is a break: when it comes back the pointer must have moved.
            if hadGoodFrame { lock = Lock(centre: point, until: input.time + GazeSettings.cooldown) }
            hadGoodFrame = false
            lastScene = nil
            lastGeneration = nil
            tracker.reset()
            out.event = dwell.update(time: input.time, target: nil, agrees: false, eligibility: .never, active: true)
            if !dwell.isReady { binding = nil }
            return out
        }
        let seen = tracker.update(time: input.time, point: Self.quartz(point, top: input.top), targets: frame.targets,
                                  tolerance: input.tolerance)
        // New content under a still pointer never arms. Another app or window in front, or a reading that brings a
        // control the last one did not have, under where the raw pointer already is: the pointer must move on
        // and wait first, however soon after arriving it was. This does not gate on a fixation having formed.
        let scene: String = Self.sceneID(frame)
        if hadGoodFrame, let was = lastScene, was != scene {
            lock = Lock(centre: point, until: input.time + GazeSettings.cooldown)
        } else if hadGoodFrame, lastGeneration != frame.generation, let raw = input.raw,
                  case .target(let under) = GazeSnap.snap(at: Self.quartz(raw, top: input.top), in: frame.targets,
                                                          tolerance: input.tolerance),
                  !lastIDs.contains(Self.targetID(under)) {
            lock = Lock(centre: raw, until: input.time + GazeSettings.cooldown)
        }
        if lastGeneration != frame.generation {
            lastGeneration = frame.generation
            lastIDs = Set(frame.targets.map { Self.targetID($0) })
        }
        hadGoodFrame = true
        lastScene = scene
        // A countdown needs a real fixation, and nothing starts while a press, a ready state or a click is
        // still cooling down.
        var target = seen.target
        if fixation == nil || (lock != nil && !live) { target = nil }
        // A person's cancel leaves its control disarmed until the snap has been elsewhere for half a second.
        if let key = disarmedKey {
            if seen.target?.key == key {
                clearSince = nil
                target = nil
            } else if let since = clearSince {
                if input.time - since >= Self.disarmClear { disarmedKey = nil; clearSince = nil } else { target = nil }
            } else {
                clearSince = input.time
                target = nil
            }
        }
        lastSeenKey = seen.target?.key
        let screen = GazeRules.Screen(bundle: frame.bundle, windowOnly: frame.windowOnly, partial: frame.partial,
                                      inDialog: frame.inDialog, secureInput: facts.secureInput)
        let rule = target.map { GazeRules.eligibility($0, in: screen) } ?? .never
        let event = dwell.update(time: input.time, target: target, agrees: seen.agrees && target != nil,
                                 eligibility: rule, active: true)
        switch event {
        case .press, .confirm:
            lock = Lock(centre: point, until: input.time + GazeSettings.cooldown)
            binding = nil
        case .ready(let found):
            lock = Lock(centre: point, until: input.time + GazeSettings.cooldown)
            binding = GazeBinding(window: frame.window, bundle: frame.bundle, key: found.key, label: found.label,
                                  role: found.role, frame: found.frame)
        case .cancelled:
            binding = nil
        case .none, .started:
            break
        }
        if !dwell.isReady { binding = nil }
        out.event = event
        out.subject = dwell.subject
        out.progress = dwell.progress(at: input.time)
        out.eligibility = rule
        out.binding = binding
        return out
    }

    private static func sceneID(_ frame: GazeFrame) -> String {
        var text: String = frame.bundle
        text += "|"
        text += String(frame.window)
        return text
    }

    private static func targetID(_ target: GazeTarget) -> String {
        var text: String = target.key
        text += "|"
        text += target.label
        text += "|"
        text += String(describing: target.frame)
        return text
    }

    private mutating func updateLock(point: CGPoint, time: Double) {
        guard var held = lock else { return }
        if held.centre == nil { held.centre = point }
        lock = held
        guard let centre = held.centre, time >= held.until,
              GazeSnap.distance(from: point, to: CGRect(origin: centre, size: .zero)) > GazeSettings.fixationRadius
        else { return }
        lock = nil
    }

    /// "Proxa confirm" and the confirm key. Finds the announced control again in the current reading and presses
    /// it only if its name, role and place are what was announced and the pointer still picks it.
    mutating func confirm(time: Double, frame: GazeFrame?, tolerance: Double, top: Double) -> Confirm {
        guard dwell.isReady, let bound = binding else { return .nothing }
        func fail() -> Confirm {
            _ = dwell.cancel(.movedAway)
            binding = nil
            return .changed
        }
        guard let frame, frame.fresh, !frame.inDialog, frame.window == bound.window, frame.bundle == bound.bundle,
              let point = smoothed,
              let now = frame.targets.first(where: { $0.key == bound.key }),
              now.label == bound.label, now.role == bound.role, now.frame == bound.frame,
              case .target(let snapped) = GazeSnap.snap(at: Self.quartz(point, top: top), in: frame.targets, tolerance: tolerance),
              snapped.key == bound.key, snapped.label == bound.label else { return fail() }
        let screen = GazeRules.Screen(bundle: frame.bundle, windowOnly: frame.windowOnly, partial: frame.partial,
                                      inDialog: false, secureInput: false)
        guard GazeRules.eligibility(now, in: screen) != .never else { return fail() }
        guard case .confirm = dwell.confirm(at: time) else {
            binding = nil
            return .nothing
        }
        binding = nil
        lock = Lock(centre: point, until: time + GazeSettings.cooldown)
        return .press(now)
    }
}

/// Which press, if any, is allowed to finish. Every cancel, speech included, renews the token, so a press that is
/// already on its way finds it stale.
struct GazePressGate: Sendable {
    private(set) var token = UUID()

    mutating func begin() -> UUID {
        token = UUID()
        return token
    }

    mutating func cancel(_ why: GazeCancel) { token = UUID() }

    func isCurrent(_ mine: UUID) -> Bool { mine == token }
}

/// The two global keys. Neither uses Control and Option together, because that pair is VoiceOver's modifier.
enum GazeKeys {
    enum Modifier: String, CaseIterable, Sendable { case control, shift, command, option }

    struct Combo: Equatable, Sendable {
        let modifiers: [Modifier]
        let key: String

        var text: String { (modifiers.map { $0.rawValue } + [key]).joined(separator: "+") }
        var spoken: String { (modifiers.map { $0.rawValue.capitalized } + [key.capitalized]).joined(separator: " ") }
    }

    static let keyChoices = ["return", "space", "p", "g", "k"]
    static let modifierChoices: [[Modifier]] = [[.control, .shift], [.command, .shift], [.option, .shift], [.control, .command]]
    static let confirmDefault = Combo(modifiers: [.control, .shift], key: "return")
    static let pauseDefault = Combo(modifiers: [.control, .shift], key: "p")

    static func parse(_ text: String) -> Combo? {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, parts.count <= 5, let key = parts.last, keyChoices.contains(key) else { return nil }
        var found: [Modifier] = []
        for part in parts.dropLast() {
            guard let one = Modifier(rawValue: part), !found.contains(one) else { return nil }
            found.append(one)
        }
        let sorted = Modifier.allCases.filter { found.contains($0) }
        let combo = Combo(modifiers: sorted, key: key)
        return allowed(combo) ? combo : nil
    }

    /// Two or more modifiers, never Control with Option (VoiceOver), and never Proxa's own Option Space or
    /// Option Escape, which have only one modifier and are therefore refused already.
    static func allowed(_ combo: Combo) -> Bool {
        let mods = Set(combo.modifiers)
        guard mods.count == combo.modifiers.count, mods.count >= 2, keyChoices.contains(combo.key) else { return false }
        return !(mods.contains(.control) && mods.contains(.option))
    }

    static func confirm(stored: String?) -> Combo { stored.flatMap(parse) ?? confirmDefault }

    static func pause(stored: String?, confirm: Combo) -> Combo {
        let found = stored.flatMap(parse) ?? pauseDefault
        guard found == confirm else { return found }
        return pauseDefault == confirm ? pauseAlternate : pauseDefault
    }

    static let pauseAlternate = Combo(modifiers: [.control, .shift], key: "g")

    /// What Settings may show: the confirm key is never the pause key. When they are equal the pause key is
    /// changed for the person, and this says so.
    /// The confirm key's own Return is not typing. While a control is ready and the key is registered, holding
    /// its modifiers does not rest dwell, so the key press cannot end "ready" before its event arrives.
    static func typingIgnored(ready: Bool, registered: Bool, held: Set<Modifier>, combo: Combo) -> Bool {
        ready && registered && Set(combo.modifiers).isSubset(of: held)
    }

    static func conflict(confirm stored: String?, pause storedPause: String?) -> Bool {
        let one = confirm(stored: stored)
        guard let two = storedPause.flatMap(parse) else { return false }
        return one == two
    }

    struct Wanted: Equatable, Sendable {
        var pause: Bool
        var confirm: Bool
    }

    /// Which hot keys may exist. The pause key exists only while dwell is on and not resting. The confirm key
    /// exists only while a control is ready. Resuming is by voice or the menu.
    static func wanted(enabled: Bool, resting: Bool, ready: Bool) -> Wanted {
        Wanted(pause: enabled && !resting, confirm: enabled && !resting && ready)
    }
}
