import AppKit

@MainActor extension App {
    /// The mark redraws by the pure rule in core/MarkFrameRate.swift. The design system folder is also built on its
    /// own for the component checks, without core, so the rule is handed to it here at launch.
    static func installMarkPacing() {
        MarkPacing.rule = { mark in
            let schedule = MarkFrameRate.schedule(markFacts(mark))
            return MarkPace(paused: schedule.paused, interval: schedule.interval)
        }
    }

    static func markFacts(_ mark: MarkPaceFacts) -> MarkFrameRate.Facts {
        var facts = MarkFrameRate.Facts()
        switch mark.activity {
        case .idle: facts.activity = .idle
        case .moving: facts.activity = .moving
        case .settled: facts.activity = .settled
        }
        facts.still = mark.still
        facts.visible = mark.visible
        facts.screenLocked = mark.screenLocked
        facts.displaysAsleep = mark.displaysAsleep
        facts.lowPower = mark.lowPower
        return facts
    }

    /// For the smoke check: the installed rule is the core rule, idle is slow, and a hidden window never moves.
    func checkMarkPacing() {
        App.installMarkPacing()
        let idle = MarkPacing.rule(MarkPaceFacts(activity: .idle, still: false, visible: true, screenLocked: false,
                                                 displaysAsleep: false, lowPower: false))
        precondition(!idle.paused && idle.interval >= 1.0 / 15 - 0.0001, "the idle mark redraws at about 15 frames a second")
        let hidden = MarkPacing.rule(MarkPaceFacts(activity: .moving, still: false, visible: false, screenLocked: false,
                                                   displaysAsleep: false, lowPower: false))
        precondition(hidden.paused, "a hidden mark never redraws")
        print("Mark pacing: idle about 15 frames a second, still while hidden passed")
    }
}
