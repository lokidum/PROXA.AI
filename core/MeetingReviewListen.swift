import Foundation

/// The click-opened listener on the meeting Record view. One short command capture, opened only by the person's
/// click, that hands its final text to `MeetingVoice` and to nothing else, then closes. Pure: no audio, no file
/// and no log. The text is judged here and dropped.
enum MeetingReviewListen {
    static let buttonLabel = "Listen for a command"
    static let stopLabel = "Stop listening"
    static let listeningStatus = "Listening for a meeting command. Say Stop or choose Stop listening to cancel."
    /// The main key was pressed while the Record view's listener is open.
    static let keyRefused = "Listening on the meeting record. Say Stop or choose Stop listening first"
    static let notACommand = "Not a meeting command"
    static let needsKey = "Turn on “Act on a finished meeting” in Settings, Experimental, to use this."
    static let incomplete = "Did not hear a whole command. Nothing was done."
    static let stopped = "Stopped listening."

    enum Refusal: Equatable, Sendable {
        case noRecord, meetingLive, microphoneBusy, voiceNotReady

        var message: String {
            switch self {
            case .noRecord: return "Open the meeting record first"
            case .meetingLive: return "Stop the meeting first"
            case .microphoneBusy: return "Proxa is already listening for something else"
            case .voiceNotReady: return "Voice is not set up. Allow microphone and speech in Settings first"
            }
        }
    }

    /// What the one capture produced. An incomplete capture never carries its text here, so recovered text can
    /// never be acted on.
    enum Heard: Equatable, Sendable {
        case final(String)
        case incomplete
        case stopped
    }

    enum Outcome: Equatable, Sendable {
        /// Hand the decision to the same code the Drive hook uses.
        case act(MeetingVoiceDecision)
        /// The record left the screen while listening. Dropped without a word.
        case closed
        case notACommand
        case needsKey
        case incomplete
        case stopped

        /// What the Record view says, or nil when the decision itself says it.
        var message: String? {
            switch self {
            case .act, .closed: return nil
            case .notACommand: return MeetingReviewListen.notACommand
            case .needsKey: return MeetingReviewListen.needsKey
            case .incomplete: return MeetingReviewListen.incomplete
            case .stopped: return MeetingReviewListen.stopped
            }
        }
    }

    /// Nil when a click may open the capture. Never during a live meeting, never without a record on screen,
    /// never while another capture holds the microphone, and never by asking for a permission.
    static func openRefusal(recordOnScreen: Bool, meetingLive: Bool, microphoneBusy: Bool, voiceReady: Bool) -> Refusal? {
        if meetingLive { return .meetingLive }
        if !recordOnScreen { return .noRecord }
        if microphoneBusy { return .microphoneBusy }
        if !voiceReady { return .voiceNotReady }
        return nil
    }

    /// The capture closed. Only the exact `MeetingVoice` phrases act. Everything else is dropped. The channel
    /// is always the microphone: this capture never hears call audio. `carryOn` and `wideActions` are the real
    /// switch states, read the same way as the Drive hook, so a follow-up without them is refused by name.
    static func outcome(_ heard: Heard, recordOnScreen: Bool, meetingLive: Bool, record: MeetingRecord?,
                        followUpEnabled: Bool, carryOn: Bool, wideActions: Bool) -> Outcome {
        let text: String
        switch heard {
        case .stopped: return .stopped
        case .incomplete: return .incomplete
        case .final(let value): text = value
        }
        guard recordOnScreen, let record else { return .closed }
        let decision = MeetingVoice.decide(text, channel: .microphone, meetingLive: meetingLive, record: record,
                                           followUpEnabled: followUpEnabled, carryOn: carryOn,
                                           wideActions: wideActions)
        guard decision == .ignore else { return .act(decision) }
        let request = MeetingVoice.match(text)
        if request != nil && request != .deleteMeeting && !followUpEnabled { return .needsKey }
        return .notACommand
    }
}
