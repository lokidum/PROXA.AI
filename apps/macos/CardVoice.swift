import AppKit

/// Says a card aloud when VoiceOver is off, through `ReadAloud`, which marks it as Proxa's own voice. The words and
/// the order are in core/CardSpeech.swift. One card is described at a time. While it is, and while a card's own
/// microphone is open, no other Proxa voice may start (`ReadAloud.mayStart`).
@MainActor final class CardVoice {
    static let shared = CardVoice()
    let voice = ReadAloud()
    private var current: (id: UUID, done: (Bool) -> Void)?
    /// Ends a page reading, a draft being read, a notice and a lesson, so the card is heard on its own. Set by the app.
    var makeQuiet: (() -> Void)?
    /// The card could not be heard, and why. Set by the app, which shows and announces it.
    var unheard: ((String) -> Void)?
    /// Set only by the smoke check and the other diagnostic launches: takes the words instead of a speaker.
    static var standIn: ((String, @escaping (Bool) -> Void) -> Void)?

    /// Set only by the smoke check: the sound output, the lock and the short lines, in place of the Mac's own.
    static var silentForCheck: Bool?
    static var lockedForCheck: Bool?
    /// Set with a stand-in that says nothing: how long the words took. A slow Mac's own delay is not speech.
    static var tookForCheck: TimeInterval?
    static var lineForCheck: ((String) -> Void)?
    /// Set only while a stand-in has the words: how far the description has got, from 0 to 1.
    private(set) static var progressForCheck: ((Double) -> Void)?
    /// The last card could not be heard because the output is muted or its volume is at zero.
    private(set) var soundOff = false

    static var locked: Bool { lockedForCheck ?? FirstRunHost.screenLockedNow }
    private static var silent: Bool { silentForCheck ?? (standIn == nil && OutputRoute.silent()) }

    /// True from the start of a description until it ends.
    var describing: Bool { current != nil }
    /// VoiceOver announces the card itself, so Proxa adds no second voice.
    static var speaks: Bool { !NSWorkspace.shared.isVoiceOverEnabled }

    /// `done` is called once: true only when the whole description was said. It is not called after `stop`.
    func describe(_ id: UUID, _ text: String, progress: @escaping (Double) -> Void = { _ in }, done: @escaping (Bool) -> Void) {
        let earlier = current
        current = nil
        voice.stop()
        earlier?.done(false)
        makeQuiet?()
        current = (id, done)
        // Nothing about a card is said on a locked screen, and words nobody can hear do not count as said.
        soundOff = Self.silent
        guard !Self.locked, !soundOff else { end(id, false); return }
        if let standIn = Self.standIn {
            Self.progressForCheck = progress
            standIn(text) { [weak self] completed in self?.end(id, completed) }
            return
        }
        let began = ProcessInfo.processInfo.systemUptime
        voice.cancelled = { [weak self] in self?.end(id, false) }
        let started = voice.start(text, progress: progress, finished: { [weak self] in
            // Speech that ends far too soon was never heard, for example with no working voice or output.
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            self?.end(id, CardSpeech.plausible(text, elapsed: elapsed))
        })
        if !started { end(id, false) }
    }

    private func end(_ id: UUID, _ completed: Bool) {
        guard let now = current, now.id == id else { return }
        current = nil
        // The same two questions again: the sound or the screen may have gone off while the card was read.
        if completed, Self.silent { soundOff = true }
        now.done(completed && !soundOff && !Self.locked)
        // Last, so the card's own status line does not replace it.
        if soundOff { unheard?(SoundOutput.offLine) } else if !completed, !Self.locked { unheard?(SoundOutput.unreadLine) }
    }

    /// The screen locked. Whatever is being said ends, and a description that was cut short was not said.
    func screenLocked() {
        let earlier = current
        current = nil
        voice.stop()
        earlier?.done(false)
    }

    /// The card closed: answered, cancelled, stopped or expired. Its description ends at once.
    func stop(_ id: UUID) {
        guard let now = current, now.id == id else { return }
        current = nil
        voice.stop()
    }

    /// A short line about a card, such as which button is now selected or why nothing was done.
    func line(_ text: String) {
        guard Self.speaks, !describing, !Self.locked else { return }
        if let check = Self.lineForCheck { check(text); return }
        guard Self.standIn == nil else { return }
        voice.cancelled = nil
        voice.start(text, progress: { _ in }, finished: {})
    }
}

/// The short macOS sound for words Drive heard over Proxa's own voice, when VoiceOver is off. No words are spoken.
@MainActor enum MissedSound {
    /// Set by the smoke check and the other diagnostic launches, so nothing is heard.
    static var playForCheck: (() -> Void)?
    private static var until: TimeInterval = 0
    /// True while it may still be in the room.
    static var sounding: Bool { ProcessInfo.processInfo.systemUptime < until }

    static func play() {
        guard !NSWorkspace.shared.isVoiceOverEnabled else { return }
        if let playForCheck { playForCheck(); return }
        guard let sound = NSSound(named: "Tink") else { NSSound.beep(); return }
        until = ProcessInfo.processInfo.systemUptime + sound.duration + 0.3
        sound.play()
    }
}
