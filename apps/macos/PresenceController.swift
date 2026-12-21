import AppKit
import Carbon
import Observation

/// Owns one `PresenceMachine` and feeds it from events the app already has. Thin on purpose: every decision
/// is in `core/PresenceBridge.swift`. It describes and gates only. It never cancels work and never opens the
/// microphone. With both keys off it holds nothing, shows nothing and refuses nothing.
@MainActor @Observable final class PresenceController {
    static let displayKey = "proxa.presence.display"
    static let voiceKey = "proxa.presence.voice"

    private(set) var machine = PresenceMachine(state: .ready)
    @ObservationIgnored private var locked = false
    @ObservationIgnored private var latest = PresenceFacts()
    @ObservationIgnored private var settle: Task<Void,Never>?
    @ObservationIgnored private(set) var displayApplied = false

    var displayOn: Bool { UserDefaults.standard.bool(forKey: Self.displayKey) }
    var voiceOn: Bool { UserDefaults.standard.bool(forKey: Self.voiceKey) }
    var active: Bool { displayOn || voiceOn }

    /// The state to show, or nil when the display key is off.
    var shown: PresenceState? { displayOn ? machine.state : nil }

    /// The word to show beside the shape. The shape never stands alone and neither does a colour.
    var shownWord: String? { displayOn ? machine.tooltip : nil }

    /// Called whenever the app's own status changes. The activity comes from the existing bubble state.
    func observe(activity: PresenceActivity, secureInput: Bool) {
        latest = PresenceFacts(activity: activity, screenLocked: locked, secureInput: secureInput)
        reconcile()
    }

    /// The session became inactive (locked or switched away) or active again. These are notifications the
    /// app already observes. No new observer is added.
    func setLocked(_ value: Bool) {
        locked = value
        latest.screenLocked = value
        reconcile()
    }

    /// The person pressed or said Stop. The existing Stop path has already been taken or is taken right after.
    func stopPressed() {
        guard active else { return }
        machine.apply(.stop)
        scheduleSettle()
    }

    /// Drive heard something. True when presence took it (a sleep or wake phrase, or speech while asleep), so
    /// the caller drops it. Always false when the voice key is off or when it is Stop.
    func consumes(_ spoken: String) -> Bool {
        guard voiceOn else { return false }
        switch PresenceVoice.decide(spoken, machine: machine) {
        case .proceed: return false
        case .swallow: return true
        case .consume(let event):
            machine.apply(event)
            if machine.state == .stopped { scheduleSettle() }
            return true
        }
    }

    var cue: String { PresenceVoice.cue(for: machine) }

    /// The wake listener heard a sleep or wake phrase. Presence is the only thing that applies it, so the shown
    /// state stays right. False when the voice key is off or the machine refused it.
    @discardableResult
    func applyHeardPhrase(_ event: PresenceEvent) -> Bool {
        guard voiceOn, event == .sleepPhrase || event == .wakePhrase else { return false }
        let accepted = machine.apply(event).accepted
        refreshStatusItem?()
        return accepted
    }

    /// True while the session is inactive (locked or switched away).
    var sessionLocked: Bool { locked }

    private func reconcile() {
        guard active else { return }
        for event in PresenceBridge.events(for: machine, facts: latest) { machine.apply(event) }
        if machine.state == .stopped { scheduleSettle() }
    }

    /// Show Stopped briefly, then rest. A newer stop replaces the timer.
    private func scheduleSettle() {
        settle?.cancel()
        settle = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.machine.apply(.stopSettled)
            self.settle = nil
            self.reconcile()
            self.refreshStatusItem?()
        }
    }

    /// Set by the app. Redraws the menu bar item after a delayed change.
    @ObservationIgnored var refreshStatusItem: (() -> Void)?

    /// Apply or withdraw the menu bar presentation. Display only: a template symbol plus a label and tooltip
    /// carrying the word. When the key is off the item is left exactly as the app set it.
    func present(on button: NSStatusBarButton?) {
        guard let button else { return }
        if let state = shown {
            displayApplied = true
            let word = machine.tooltip
            let image = NSImage(systemSymbolName: state.symbol, accessibilityDescription: word)
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Proxa: " + word
            button.setAccessibilityLabel("Proxa, " + word)
        } else if displayApplied {
            displayApplied = false
            button.image = WaveMark.menuImage()
            button.toolTip = "Proxa"
            button.setAccessibilityLabel(nil)
        }
    }
}

@MainActor extension App {
    /// Existing bubble state mapped to presence activity.
    var presenceActivity: PresenceActivity {
        switch bubbleState {
        case .listening, .transcribing: .listening
        case .thinking, .researching: .thinking
        case .driving, .working: .acting
        case .waiting: .waiting
        case .idle, .stuck, .done, .paused, .offline: .resting
        }
    }

    /// Cheap when both keys are off: one early return.
    func syncPresence() {
        syncWake()
        guard presence.active || presence.displayApplied else { return }
        presence.observe(activity: presenceActivity, secureInput: IsSecureEventInputEnabled())
        presence.refreshStatusItem = { [weak self] in
            guard let self else { return }
            self.presence.present(on: self.item.button)
        }
        presence.present(on: item.button)
    }
}
