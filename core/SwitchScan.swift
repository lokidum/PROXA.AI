import Foundation

/// Window choices open a review. Approval is never a scan target.
enum SwitchTarget: Equatable {
    case app(Int)
    case panel(NumberChoice)
    case window(WindowChoice)
    case speed, pause, exit
}

struct SwitchScan: Equatable {
    private static let panelOrder: [SwitchTarget] = [
        .panel(.draft), .panel(.words), .panel(.activity), .panel(.commands),
        .panel(.settings), .speed, .pause, .exit
    ]
    private static let speeds = [1, 2, 3, 5]
    let appID: UUID?
    let windowID: UUID?
    let windowChoices: [WindowChoice]
    private let order: [SwitchTarget]
    private var index = 0
    private var speedIndex: Int
    private(set) var paused = false

    var target: SwitchTarget { order[index] }
    var speed: Int { Self.speeds[speedIndex] }

    init(speed: Int = 2) {
        appID = nil
        windowID = nil
        windowChoices = []
        order = Self.panelOrder
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    init?(window: WindowNumbers, speed: Int = 2) {
        guard window.hasValidGeometry, window.pid > 0, window.deadline.isFinite, window.deadline > 0 else { return nil }
        appID = nil
        windowID = window.id
        windowChoices = WindowChoice.allCases.filter { window.frames[$0] != nil }
        order = windowChoices.map(SwitchTarget.window) + [.exit]
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    init(apps: RunningApps, speed: Int = 2) {
        appID = apps.id
        windowID = nil
        windowChoices = []
        order = apps.choices.indices.map(SwitchTarget.app) + [.exit]
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    mutating func advance() {
        guard !paused else { return }
        index = (index + 1) % order.count
    }

    mutating func changeSpeed() {
        guard windowID == nil, appID == nil else { return }
        speedIndex = (speedIndex + 1) % Self.speeds.count
        index = 0
    }

    mutating func togglePause() {
        guard windowID == nil, appID == nil else { return }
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
