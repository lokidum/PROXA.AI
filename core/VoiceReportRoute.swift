import Foundation

/// Where one line from the main voice goes (`voice.report` in apps/macos/main.swift), as a pure decision, so the
/// rule can be tested without a microphone or a panel.
///
/// Before this, a line reported while setup was on screen (the microphone Allow on the setup page reports "Choose
/// Allow in the macOS microphone prompt.", then "Microphone allowed") fell through to "show the idle console": the
/// setup page disappeared, setup stopped holding the page, and the speech prompt that follows the person's Allow
/// never came. Setup now keeps the page and says its own line (`FirstRun.voiceReported`).
enum VoiceReportRoute: Equatable, Sendable {
    /// Setup holds the page. The page never changes, Drive is not touched, and setup words and announces the line.
    case setup
    /// The video page shows the line as its own notice.
    case video
    /// A local note is being dictated: the console shows the note's state.
    case dictation
    /// The voice is open: the compact panel, or the inspector when its details are on screen.
    case listening(keepInspector: Bool)
    /// The voice closed with nothing else in front: the idle console.
    case idleConsole
    /// The voice closed on the meeting page: the meeting shows the line.
    case meetingNotice
    /// The status line only. Drive's own page, a card waiting for an answer, or work under way, keeps its page.
    case statusOnly

    enum Page: Equatable, Sendable { case setup, video, meeting, drive, inspector, other }
    enum Phase: Equatable, Sendable { case idle, approval, working, other }

    struct Facts: Equatable, Sendable {
        var page: Page = .other
        /// The first run host holds the page (it appeared and has not closed), whatever the page reads.
        var setupHolding = false
        var voiceActive = false
        var dictatingNote = false
        var phase: Phase = .idle
    }

    static func decide(_ f: Facts) -> VoiceReportRoute {
        // Setup first: nothing a voice line says may move the person off the setup page.
        if f.page == .setup || f.setupHolding { return .setup }
        if f.page == .video { return .video }
        if f.dictatingNote { return .dictation }
        if f.voiceActive { return .listening(keepInspector: f.page == .inspector && f.phase != .idle) }
        if f.phase == .approval || f.phase == .working { return .statusOnly }
        if f.page == .meeting { return .meetingNotice }
        if f.page == .drive { return .statusOnly }
        return .idleConsole
    }

    /// True when a closed voice also ends Drive, as it always has. Never on setup or the video page.
    static func endsDrive(_ f: Facts) -> Bool {
        switch decide(f) {
        case .setup, .video: return false
        default: return !f.voiceActive
        }
    }
}

/// How a status line is announced for VoiceOver.
enum StatusVoice: Equatable, Sendable {
    /// High priority: interrupts whatever is being said. The default for every status line.
    case high
    /// Low priority: queued after what is being said.
    case low
    /// The status line changes and nothing is announced, because the caller announces the same line itself.
    case silent

    /// The status line for a capture's own "Listening" line. When Drive opens its microphone again after a turn
    /// (`rearmDrive` and `waitForDrive` in apps/macos/DriveSession.swift), the turn has just announced a reason at high
    /// priority and then "Ready" at low priority (core/CueTurn.swift). A high "Listening. Pause to finish." there cut the
    /// reason short. It is queued after them instead. Drive's first capture and every other capture are unchanged.
    static func capture(driveOn: Bool, voiceActive: Bool, rearm: Bool) -> StatusVoice {
        driveOn && voiceActive && rearm ? .low : .high
    }
}

/// Whether setup may open now, and why not. Setup takes the keyboard and Return presses its primary button, so it
/// must never open over a step that is running, a review card waiting for an answer, or anything else under way.
enum SetupGate: Equatable, Sendable {
    case open
    case refused(String)

    static let cardLine = "Answer the card on screen first, then open Voice setup."
    static let stepLine = "A step is still running. Wait for it to finish or say Stop, then open Voice setup."
    static let busyLine = "Finish what is on screen first, then open Voice setup."

    /// What keeps setup closed, first match wins, each with its own true line.
    enum Cause: CaseIterable, Equatable, Sendable {
        case reviewCard, agentStep, listening, drive, meeting, dictation, dictationWaiting, readingAloud, dwell,
             lessonPaused, subtitlesQuestion, subtitlesStarting, subtitlesOn, updateDownloading, updateInstalling, other
    }

    static func line(_ cause: Cause) -> String {
        switch cause {
        case .reviewCard: return cardLine
        case .agentStep: return stepLine
        case .listening: return "Proxa is listening. Finish speaking or say Stop, then open Voice setup."
        case .drive: return "Drive is on. Say Stop or press Option Escape to end it, then open Voice setup."
        case .meeting: return "Proxa is listening to a meeting. End the meeting first, then open Voice setup."
        case .dictation: return "A dictation is still being typed. Wait for it to finish, then open Voice setup."
        case .dictationWaiting: return "A dictation is waiting to be typed. Say Stop to drop it, or wait for it, then open Voice setup."
        case .lessonPaused: return "A lesson is paused. Say Proxa stop to end it, or wait a couple of minutes, then open Voice setup."
        case .subtitlesQuestion: return "Answer the live subtitles question first, then open Voice setup."
        case .subtitlesStarting: return "Live subtitles are starting. Wait a moment or say Stop, then open Voice setup."
        case .subtitlesOn: return "Live subtitles are on. Turn them off or say Stop, then open Voice setup."
        case .readingAloud: return "Wait until I finish reading, or say Stop, then open Voice setup."
        case .dwell: return "Dwell is about to press. Look away from the control or wait, then open Voice setup."
        case .updateDownloading: return "Wait for the update to finish downloading and checking, then open Voice setup."
        case .updateInstalling: return "Wait for the update to finish installing, then open Voice setup."
        case .other: return busyLine
        }
    }

    /// Only an update that is downloading, being checked after download, or installing keeps setup closed. A check
    /// for updates is brief, and a verified update waiting for Install can wait for ever, so neither keeps setup
    /// closed: otherwise the only way into setup would be a Stop that throws the verified update away. Stop still
    /// counts them all. Setup's own Stop practice does a real Stop, so `stopKeepsUpdate` keeps a waiting update
    /// through it; a check under way is simply ended by it, as by any Stop.
    static func updateCause(_ state: UpdateState) -> Cause? {
        switch state {
        case .downloading, .verifying: return .updateDownloading
        case .installing: return .updateInstalling
        default: return nil
        }
    }

    /// Whether a Stop leaves the updater alone. Only a verified update waiting for Install, and only when the Stop
    /// comes from setup's Stop practice with nothing else running (`practiceOnly`). Every other Stop discards it
    /// as before.
    static func stopKeepsUpdate(_ state: UpdateState, practiceOnly: Bool) -> Bool {
        practiceOnly && state == .readyToInstall
    }

    static func decide(_ cause: Cause?) -> SetupGate {
        guard let cause else { return .open }
        return .refused(line(cause))
    }

    /// `reviewCard`: a review card is up. `agentWork`: queued or running agent or Talk once work, a checked step, a
    /// late approval or a held control. `otherWork`: anything else the setup rules already refuse.
    static func decide(reviewCard: Bool, agentWork: Bool, otherWork: Bool) -> SetupGate {
        if reviewCard { return .refused(cardLine) }
        if agentWork { return .refused(stepLine) }
        if otherWork { return .refused(busyLine) }
        return .open
    }

    var allowed: Bool { self == .open }
    var reason: String? {
        if case .refused(let line) = self { return line }
        return nil
    }
}
