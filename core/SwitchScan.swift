/// Switch navigation is confined to Proxa. Desktop controls and approvals
/// are deliberately absent from the scan order.
enum SwitchTarget: Equatable {
    case panel(NumberChoice)
    case speed, pause, exit
}

struct SwitchScan: Equatable {
    private static let order: [SwitchTarget] = [
        .panel(.draft), .panel(.words), .panel(.activity), .panel(.commands),
        .panel(.settings), .speed, .pause, .exit
    ]
    private static let speeds = [1, 2, 3, 5]
    private var index = 0
    private var speedIndex: Int
    private(set) var paused = false

    var target: SwitchTarget { Self.order[index] }
    var speed: Int { Self.speeds[speedIndex] }

    init(speed: Int = 2) {
        speedIndex = Self.speeds.firstIndex(of: speed) ?? 1
    }

    mutating func advance() {
        guard !paused else { return }
        index = (index + 1) % Self.order.count
    }

    mutating func changeSpeed() {
        speedIndex = (speedIndex + 1) % Self.speeds.count
        index = 0
    }

    mutating func togglePause() {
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
