import Foundation

/// Window choices open a review. Approval is never a scan target.
enum SwitchTarget: Equatable {
    case app(Int)
    case panel(NumberChoice)
    case window(WindowChoice)
    /// A numbered control of the front window, by its number on the page now showing (1 to 99).
    case control(Int)
    case speed, pause, exit
    /// One control of a first run page, by position. The last row of such a scan is `exit`, which is Stop.
    case row(Int)
}

struct SwitchScan: Equatable {
    private static let panelOrder: [SwitchTarget] = [
        .panel(.draft), .panel(.words), .panel(.activity), .panel(.commands),
        .panel(.settings), .speed, .pause, .exit
    ]
    private static let speeds = [1, 2, 3, 5]
    let appID: UUID?
    let windowID: UUID?
    let numbersID: UUID?
    /// The page of numbers this scan walks. A page turn changes every number, so the scan then chooses nothing.
    let numbersPage: Int?
    let windowChoices: [WindowChoice]
    private let order: [SwitchTarget]
    private var stops: [Int: String] = [:]
    private var index = 0
    private var speedIndex: Int
    private(set) var paused = false

    var target: SwitchTarget { order[index] }
    var speed: Int { Self.speeds[speedIndex] }

    init(speed: Int = 2) {
        appID = nil
        windowID = nil
        numbersID = nil
        numbersPage = nil
        windowChoices = []
        order = Self.panelOrder
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    init?(window: WindowNumbers, speed: Int = 2) {
        guard window.hasValidGeometry, window.pid > 0, window.deadline.isFinite, window.deadline > 0 else { return nil }
        appID = nil
        numbersID = nil
        numbersPage = nil
        windowID = window.id
        windowChoices = WindowChoice.allCases.filter { window.frames[$0] != nil }
        order = windowChoices.map(SwitchTarget.window) + [.exit]
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    init(apps: RunningApps, speed: Int = 2) {
        appID = apps.id
        windowID = nil
        numbersID = nil
        numbersPage = nil
        windowChoices = []
        order = apps.choices.indices.map(SwitchTarget.app) + [.exit]
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    /// The numbered controls of the front window as an ordered scan list: number 1 first, in reading order,
    /// then Exit. Choosing one only asks for that control. The press still takes the usual checks and card.
    /// `pack` is the bundled pack for the window's app, from `PackScan.pack`, and is nil when there is none: the
    /// order is then exactly the numbers as drawn.
    init?(numbers session: NumberOverlay.Session, pack: AppPack? = nil, speed: Int = 2) {
        guard session.live, session.shown > 0 else { return nil }
        appID = nil
        windowID = nil
        numbersID = session.id
        numbersPage = session.page
        windowChoices = []
        let rows = PackScan.rows(session.current, pack: pack)
        order = rows.map { SwitchTarget.control($0.number) } + [.exit]
        stops = pack == nil ? [:] : Dictionary(rows.map { ($0.number, PackScan.announcement($0)) }, uniquingKeysWith: { first, _ in first })
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    /// What to say at a numbered stop: "Number 3", or with a pack's notes "Number 3, Play, Transport".
    func announcement(forNumber number: Int) -> String { stops[number] ?? "Number \(number)" }

    /// True while this numbers scan still walks exactly the numbers showing: the same showing, live, on the same page.
    func walks(_ session: NumberOverlay.Session?) -> Bool {
        guard let session, let numbersID, let numbersPage else { return false }
        return session.live && session.id == numbersID && session.page == numbersPage
    }

    /// The number a chosen stop asks for, or nil. Only the stop highlighted now, only while `walks` holds, and only a
    /// number on the page. Choosing it asks for that one numbered control, the way "click N" does, through every
    /// check and card that press always had. Exit is not a number and is handled by the caller as before.
    func numberChosen(_ chosen: SwitchTarget, session: NumberOverlay.Session?) -> Int? {
        guard !paused, chosen == target, case .control(let number) = chosen, walks(session),
              let session, number >= 1, number <= session.shown else { return nil }
        return number
    }

    /// A scan over the controls of one first run page, in the order the page lists them, then Stop.
    init(rows: Int, speed: Int = 2) {
        appID = nil
        windowID = nil
        numbersID = nil
        numbersPage = nil
        windowChoices = []
        order = (0..<max(0, rows)).map(SwitchTarget.row) + [.exit]
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    mutating func advance() {
        guard !paused else { return }
        index = (index + 1) % order.count
    }

    mutating func changeSpeed() {
        guard windowID == nil, appID == nil, numbersID == nil else { return }
        speedIndex = (speedIndex + 1) % Self.speeds.count
        index = 0
    }

    mutating func togglePause() {
        guard windowID == nil, appID == nil, numbersID == nil else { return }
        paused.toggle()
        if !paused { index = 0 }
    }
}

/// Feed both edges of the same physical key, including after a page change.
/// A fresh non-repeat press establishes a new sequence if key-up was lost.
struct SwitchKey {
    enum Result: Equatable { case pass, consume, select }
    private var captured = false

    mutating func handle(down: Bool, repeating: Bool, eligible: Bool) -> Result {
        guard down else {
            defer { captured = false }
            return captured ? .consume : .pass
        }
        if repeating {
            // A key already held as the scanner opens must never select a row.
            captured = captured || eligible
            return captured ? .consume : .pass
        }
        captured = eligible
        return eligible ? .select : .pass
    }
}
