import Foundation

/// "Scroll to the top" and "scroll to the bottom" for pages and apps whose scroll bar Proxa does not write:
/// Chrome pages, and the apps in `ScreenPrivacy` (Notes, Mail, Calendar, Reminders, Messages). Decisions only.
/// Nothing here reads a screen or acts. Native code reads a position, sends one wheel event, and asks this
/// type what comes next, so every limit and every sentence is tested here.
///
/// The step is view only and reversible: it moves the view and changes nothing in a document. It never sends a
/// keyboard shortcut (no Command arrow, no Home or End), because in Mail and Messages a key can do something
/// else. Stop is checked by the caller before every wheel event and every read.
enum ScrollEnd {
    enum Edge: Equatable, Sendable {
        case top, bottom
        var direction: String { self == .top ? "up" : "down" }
        var noun: String { self == .top ? "top" : "bottom" }
        /// The wheel movement for one event: positive is up, as the existing "scroll up" wheel step has it.
        var wheel: Int { self == .top ? DefaultCommand.lotPoints : -DefaultCommand.lotPoints }
        /// The scroll bar value that means this edge.
        var barValue: Double { self == .top ? 0 : 1 }
    }

    /// Hard limits. A page that loads more as you scroll never ends, so the count and the time are capped.
    static let maxScrolls = 40
    static let maxSeconds = 15.0
    /// With no readable position at all, a fixed few events and then an honest "I can't confirm".
    static let blindScrolls = 6
    /// Two reads in a row that match mean the view stopped moving.
    static let settleReads = 2
    static let barTolerance = 0.002

    /// What a read of the view gave. A scroll bar value is a true position. A fingerprint only says whether the
    /// visible content changed. Nothing readable is `none`.
    enum Reading: Equatable, Sendable {
        case bar(Double)
        case view(Int)
        case none
    }

    enum Outcome: Equatable, Sendable {
        /// The scroll bar reads this edge.
        case reached
        /// The view stopped changing, and nothing proves it is the edge.
        case stoppedMoving
        /// Already at the edge before anything moved.
        case alreadyThere
        /// The count or the time ran out while the view was still changing.
        case capped, timedOut
        /// Events were sent but no position could be checked, or the bar stopped short of the edge.
        case unconfirmed
        case cancelled

        /// Whether the sentence may claim the edge was reached.
        var confirmed: Bool { self == .reached || self == .alreadyThere }
    }

    // MARK: Wording (fixed, never page or app text)

    static func say(_ outcome: Outcome, _ edge: Edge) -> String {
        let n = edge.noun
        switch outcome {
        case .reached: return "At the \(n)."
        case .alreadyThere: return "You are already at the \(n)."
        case .stoppedMoving: return "I scrolled until the view stopped moving, so that should be the \(n)."
        case .capped:
            return "I stopped after \(maxScrolls) scrolls and the view was still moving. This page may load more as you scroll, so I can’t say it is the \(n)."
        case .timedOut:
            return "I stopped after \(Int(maxSeconds)) seconds and the view was still moving. This page may load more as you scroll, so I can’t say it is the \(n)."
        case .unconfirmed: return "I scrolled, but I can’t confirm that is the \(n)."
        case .cancelled: return "Stopped"
        }
    }

    /// Said after a blind run in a web page that is private or not confirmed ordinary: no text, title or address
    /// of that window was read, so nothing can say where the view is.
    static func unreadWindow(_ edge: Edge) -> String {
        "I scrolled a few times without reading this window, because I can’t confirm it is not private. I can’t confirm that is the \(edge.noun)."
    }

    /// A web page's position is read only in a window confirmed not private. Private and unknown scroll blind.
    static func readsWebPosition(_ privacy: PrivateWindow.Signal) -> Bool { privacy == .notPrivate }

    static let askWhich = "I can see two scroll areas of about the same size. Point at the one you want and say it again."
    static let noArea = "I can’t find a scroll area to move here."

    // MARK: What the wheel may meet

    /// Roles that a wheel event could change instead of scrolling: a slider, stepper, combo box, text field, date
    /// field, pop-up and the like. A web page adds text areas, because a page textarea scrolls itself first.
    /// `AXMap` and `AXMapView` are for native map views. A web map usually has no such role, so web pages are also
    /// checked by core/WebMap.swift before the first wheel event and before each later one.
    static let wheelStopRoles: Set<String> = [
        "AXSlider", "AXIncrementor", "AXStepper", "AXComboBox", "AXTextField", "AXSearchField", "AXDateField",
        "AXDateTimeArea", "AXPopUpButton", "AXMenuButton", "AXMap", "AXMapView", "AXColorWell", "AXValueIndicator"
    ]

    /// Whether a wheel event may go on, given the roles from the element under the pointer up to its scroll area
    /// or web area, and whether that element is still inside the area the run began in. Any doubt stops it.
    static func wheelMayContinue(roles: [String], web: Bool, insideOriginal: Bool) -> Bool {
        guard insideOriginal, !roles.isEmpty else { return false }
        for role in roles {
            if wheelStopRoles.contains(role) { return false }
            if web && role == "AXTextArea" { return false }
        }
        return true
    }

    // MARK: Which scroll area

    enum Choice: Equatable, Sendable {
        case none
        case one(Int)
        /// Tied: the caller says `askWhich` and does nothing.
        case ask
    }

    /// The scroll area under the pointer if the bound window has several (the smallest that holds it, so a
    /// nested one beats its container), else the largest. A tie asks. Tiny frames are not scroll areas.
    static func choose(_ frames: [CGRect], pointer: CGPoint?) -> Choice {
        let usable = frames.indices.filter {
            let f = frames[$0]
            return f.width.isFinite && f.height.isFinite && f.width >= 20 && f.height >= 20
        }
        if usable.isEmpty { return .none }
        if usable.count == 1 { return .one(usable[0]) }
        func area(_ i: Int) -> Double { Double(frames[i].width) * Double(frames[i].height) }
        if let pointer {
            let under = usable.filter { frames[$0].contains(pointer) }
            if let smallest = under.map(area).min() {
                let best = under.filter { area($0) <= smallest * 1.02 }
                return best.count == 1 ? .one(best[0]) : .ask
            }
        }
        guard let biggest = usable.map(area).max() else { return .none }
        let top = usable.filter { area($0) >= biggest * 0.95 }
        return top.count == 1 ? .one(top[0]) : .ask
    }

    // MARK: The wheel route

    enum Step: Equatable, Sendable {
        case again
        case done(Outcome)
    }

    /// One bounded run of wheel events. Feed it the first reading before any event (`start`), then one reading
    /// and the elapsed seconds after each event (`after`). It decides whether to send another.
    struct Run: Sendable {
        let edge: Edge
        private(set) var scrolls = 0
        private var last: Reading = .none
        private var same = 0
        private var blind = false
        private var stopped = false

        init(edge: Edge) { self.edge = edge }

        /// Stop, a window change or anything else that ends the run. Nothing after this asks for another event.
        mutating func cancel() { stopped = true }

        /// The reading taken before the first event.
        mutating func start(_ reading: Reading) -> Step {
            if stopped { return .done(.cancelled) }
            last = reading
            switch reading {
            case .bar(let value):
                if abs(value - edge.barValue) <= ScrollEnd.barTolerance { return .done(.alreadyThere) }
            case .none: blind = true
            case .view: break
            }
            return .again
        }

        /// Call after each wheel event, with the new reading and the seconds since the run began.
        mutating func after(_ reading: Reading, elapsed: Double) -> Step {
            if stopped { return .done(.cancelled) }
            scrolls += 1
            if blind {
                return scrolls >= ScrollEnd.blindScrolls ? .done(.unconfirmed) : .again
            }
            switch reading {
            case .bar(let value):
                if abs(value - edge.barValue) <= ScrollEnd.barTolerance { return .done(.reached) }
                if case .bar(let old) = last, abs(old - value) <= 0.000_001 { same += 1 } else { same = 0 }
                last = reading
                // The bar stopped short of the edge: something else is moving the page. Do not claim the edge.
                if same >= ScrollEnd.settleReads { return .done(.unconfirmed) }
            case .view(let print):
                if case .view(let old) = last, old == print { same += 1 } else { same = 0 }
                last = reading
                if same >= ScrollEnd.settleReads { return .done(.stoppedMoving) }
            case .none:
                // The position became unreadable part way. Never guess.
                return .done(.unconfirmed)
            }
            if scrolls >= ScrollEnd.maxScrolls { return .done(.capped) }
            if elapsed >= ScrollEnd.maxSeconds { return .done(.timedOut) }
            return .again
        }
    }

    // MARK: Where it may run

    enum Route: Equatable, Sendable {
        /// Wheel events with a position read after each.
        case wheel
        /// Refused before anything moves, with the fixed sentence.
        case refuse(String)
    }

    /// Never a keyboard route: there is no case for one, so a test can hold that. Protected apps, secure input
    /// and Safari are refused with the sentences the other fixed commands already use.
    static func route(bundle: String, secureInput: Bool) -> Route {
        if secureInput { return .refuse(DriveRefusal.secureTyping.sentence) }
        if DirectControl.isProtected(bundle) { return .refuse(DefaultCommand.privateApp) }
        if bundle.lowercased() == "com.apple.safari" { return .refuse(DefaultCommand.safariRefusal) }
        return .wheel
    }

    /// The fingerprint of what is visible: order matters, so a view that scrolls changes it. Callers pass
    /// rounded frame tops and the first characters of each visible row, and keep nothing.
    static func fingerprint(_ rows: [(top: Int, text: String)]) -> Int {
        var hasher = Hasher()
        for row in rows.prefix(48) {
            hasher.combine(row.top)
            hasher.combine(String(row.text.prefix(24)))
        }
        return hasher.finalize()
    }
}
