import Foundation

/// Decide when a Drive turn can take a snapshot of its destination. This
/// works on audio time, independent of the display meter and ASR latency.
struct SpeechOnset {
    enum Event: Equatable { case none, began, sustained, discard }
    private var voiced = 0.0
    private var quiet = 0.0
    private(set) var hasText = false
    private(set) var uncertain = false

    mutating func sample(rms:Double, duration:TimeInterval) -> Event {
        guard !hasText, !uncertain, rms.isFinite, duration.isFinite,
              duration > 0, duration <= 0.25 else { return .none }
        if rms >= 0.0015 {
            let first = voiced == 0
            let crossing = voiced < 0.08 && voiced + duration >= 0.08
            voiced += duration
            quiet = 0
            return first ? .began : crossing ? .sustained : .none
        }
        guard voiced > 0, voiced < 0.08 else { return .none }
        quiet += duration
        guard quiet >= 0.35 else { return .none }
        // Discard a short isolated noise. A delayed caption must never
        // acquire the window that happens to be frontmost when it arrives.
        voiced = 0
        quiet = 0
        return .discard
    }

    mutating func caption() {
        hasText = true
        if voiced == 0 { uncertain = true }
    }
}

/// When the words of one Drive capture began, so words that began over Proxa's own voice can be told from words said
/// after it (core/ApprovalEcho.swift). A capture can be open for a long time in a room that is never silent, so the
/// first sound says nothing. Sound counts from the start of its own burst: clearly above the room, ended by a quiet
/// gap. The time is fixed at the first words the recogniser gives, and never moves later in that capture, so words
/// that Proxa said can never be given a later time by something heard after them.
struct PhraseClock: Equatable, Sendable {
    /// The quietest sound that can be a voice, and how far above the room it must be.
    static let least = 0.0015
    static let above = 2.5
    /// A burst ends after this much quiet.
    static let gap: TimeInterval = 0.35
    /// How long after a sound the recogniser may still give its first words. Every burst this recent may be them, and
    /// the earliest is taken, so the end of Proxa's own sentence that is captioned late is never taken as fresh.
    static let latency: TimeInterval = 3

    /// How much sound is kept to learn the room from, in seconds. Only levels are kept, never sound.
    static let memory: TimeInterval = 10
    /// The part of that time the room is taken to be as quiet as.
    static let quietest = 0.1

    private struct Level: Equatable { var end: TimeInterval; var length: TimeInterval; var rms: Double }
    private var levels: [Level] = []
    /// When the phrase began. Nil until the first words.
    private(set) var began: TimeInterval?

    /// One buffer of sound, `duration` seconds long, that ended at `now`.
    mutating func sample(rms: Double, duration: TimeInterval, at now: TimeInterval) {
        guard began == nil, rms.isFinite, duration.isFinite, duration > 0, duration <= 0.25 else { return }
        levels.append(Level(end: now, length: duration, rms: rms))
        if let first = levels.first, first.end < now - Self.memory - 1 { levels.removeAll { $0.end < now - Self.memory } }
    }

    /// The first words came at `now`. Later words change nothing.
    mutating func words(at now: TimeInterval) {
        guard began == nil else { return }
        began = start(at: now)
        levels = []
    }

    /// The level of the room. It is judged when the words come, from everything heard before them, so a capture that
    /// opened in the middle of Proxa's voice does not take that voice for the room. Digital silence, which some
    /// microphones give as they start, is not a room.
    private var room: Double {
        let heard = levels.filter { $0.rms > 0.00001 }.sorted { $0.rms < $1.rms }
        var whole: TimeInterval = 0
        for level in heard { whole += level.length }
        let enough = whole * Self.quietest
        var time: TimeInterval = 0
        for level in heard {
            time += level.length
            if time >= enough { return level.rms }
        }
        return 0
    }

    /// When the phrase began, or would have begun if its first words came at `now`: the start of the earliest burst
    /// that may still have been waiting for the recogniser. With no burst at all, the earliest it can have been.
    func start(at now: TimeInterval) -> TimeInterval {
        if let began { return began }
        let loud = max(Self.least, room * Self.above)
        var start: TimeInterval?
        var end: TimeInterval = 0
        for level in levels where level.rms >= loud {
            let from = level.end - level.length
            if start == nil || from - end >= Self.gap {
                if start != nil, end >= now - Self.latency { break }
                start = from
            }
            end = level.end
        }
        guard let start, end >= now - Self.latency else { return now - Self.latency }
        return start
    }
}
