import AVFoundation
import Carbon
import Speech

/// The app's side of the wake listener: the facts it reads and the entry points it calls. Everything here is a
/// read of state the app already has. Nothing requests a permission and nothing opens the microphone.
@MainActor extension App {
    private var wakeEligibility: WakeEligibility {
        WakeEligibility(
            keyOn: ExperimentalFlags.effective(WakeListener.key),
            microphoneGranted: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            speechGranted: SFSpeechRecognizer.authorizationStatus() == .authorized,
            onDeviceAvailable: voice.installed != nil ||
                SFSpeechRecognizer(locale: Locale(identifier: "en_AU"))?.supportsOnDeviceRecognition == true,
            screenLocked: presence.sessionLocked,
            secureInput: IsSecureEventInputEnabled(),
            meetingLive: model.meetingLive,
            // Any capture or lesson that already owns the microphone, and any card waiting on the person.
            microphoneInUse: voice.active || model.continuous || model.practice || model.guided || model.checking ||
                model.recording || subtitles.phase != .off || island.phase != .idle || island.exclusive,
            systemSleeping: wakeListener.systemSleeping)
    }

    /// Wires the listener once, then keeps it in line with the app. With the key off this is one early return
    /// and nothing else.
    func syncWake() {
        if wakeListener.eligibility == nil {
            guard ExperimentalFlags.effective(WakeListener.key) else { return }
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
            // The same entry point the toggle key uses when nothing is running.
            wakeListener.onWake = { [weak self] in self?.start(handsFree: true) }
            ReadAloud.onSpeech = { [weak self] on in self?.wakeListener.proxaSpeech(on) }
        }
        wakeListener.reconcile()
    }
}
