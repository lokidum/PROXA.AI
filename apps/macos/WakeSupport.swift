import AppKit
import AVFoundation
import Carbon
import Speech

/// The app's side of the wake listener: the facts it reads and the entry points it calls. Everything here is a
/// read of state the app already has. Nothing requests a permission and nothing opens the microphone: only the
/// listener's own armer does, and only once every fact below allows it.
@MainActor extension App {
    /// The armer the listener makes the first time listening is allowed. Never called with the key off.
    static func makeWakeArmer() -> WakeArming {
        // The experimental level gate is read each time it matters, so turning it off takes effect at once.
        RecognisingWakeArmer(recogniser: SpeechWakeRecogniser(), levelGate: { ExperimentalFlags.effective(WakeLevelGate.key) })
    }

    /// Any capture, card or lesson that holds the microphone or the person's attention. The armer is released
    /// while this is true and re-arms only after it has been false for a moment. The setup page's practice capture
    /// (`firstRun.capture`) is its own `Voice`, so it is named here as well as the main voice.
    var wakeMicrophoneInUse: Bool {
        let captures = !voice.isClosed || model.active || numberVoice != nil || approvalVoice != nil ||
            rehearsal != nil || video.capture != nil || meeting != nil || meetingRecords.listening ||
            firstRun.capture != nil
        let cards = model.continuous || model.practice || model.guided || model.checking || model.recording ||
            subtitles.phase != .off || island.phase != .idle || island.exclusive
        return captures || cards
    }

    private var wakeEligibility: WakeEligibility {
        WakeEligibility(
            keyOn: ExperimentalFlags.effective(WakeListener.key),
            microphoneGranted: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            speechGranted: SFSpeechRecognizer.authorizationStatus() == .authorized,
            // The armer's own recogniser must be on-device. It never falls back to the server.
            onDeviceAvailable: SpeechWakeRecogniser.onDeviceAvailable,
            screenLocked: presence.sessionLocked,
            secureInput: IsSecureEventInputEnabled(),
            meetingLive: model.meetingLive,
            microphoneInUse: wakeMicrophoneInUse,
            systemSleeping: wakeListener.systemSleeping)
    }

    /// Wires the listener once, then keeps it in line with the app. With the key off this is one early return
    /// and nothing else: no timer, no armer and no audio object.
    func syncWake() {
        let keyOn = ExperimentalFlags.effective(WakeListener.key)
        if wakeListener.eligibility == nil {
            guard keyOn else { return }
            wakeListener.eligibility = { [weak self] in
                self?.wakeEligibility ?? WakeEligibility(keyOn: false, microphoneGranted: false, speechGranted: false,
                    onDeviceAvailable: false, screenLocked: false, secureInput: false, meetingLive: false,
                    microphoneInUse: false, systemSleeping: false)
            }
            wakeListener.machine = { [weak self] in self?.presence.machine ?? PresenceMachine(state: .ready) }
            wakeListener.busy = { [weak self] in
                guard let self else { return false }
                return self.model.active || self.island.phase == .working || self.island.phase == .approval
            }
            wakeListener.sleepPhrasesLive = { [weak self] in self?.presence.voiceOn ?? false }
            wakeListener.applyPhrase = { [weak self] in self?.presence.applyHeardPhrase($0) ?? false }
            wakeListener.onStop = { [weak self] in self?.stop() }
            // The same entry point the toggle key uses when nothing is running, marked as the wake word so a
            // fixed Talk once step never runs from it and setup is not brought forward by it.
            wakeListener.onWake = { [weak self] in self?.start(handsFree: true, byWake: true) }
            ReadAloud.onSpeech = { [weak self] on in self?.wakeListener.proxaSpeech(on) }
            Voice.willOpenMicrophone = { [weak self] in self?.wakeListener.releaseForCapture() }
            wakeListener.observeScreenLock()
            // Low Power Mode pauses listening only when the person chose that (off by default). Read only, no
            // permission. A change reconciles at once, so listening is back before the first command is spoken.
            wakeListener.lowPower = { ProcessInfo.processInfo.isLowPowerModeEnabled }
            wakeListener.pauseInLowPower = { UserDefaults.standard.bool(forKey: WakeListenerNotice.pauseKey) }
            wakeListener.onNotice = { [weak self] notice, speak in
                guard let self else { return }
                self.report(notice)
                if speak, !NSWorkspace.shared.isVoiceOverEnabled { self.speech.start(notice, progress: { _ in }, finished: {}) }
            }
            powerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.wakeListener.reconcile() }
            }
        }
        wakeListener.setTicking(keyOn)
        wakeListener.reconcile()
    }
}
