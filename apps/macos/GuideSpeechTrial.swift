#if DEBUG
import AppKit
import AVFoundation

/// Only generated input and a disposable native window. The first question
/// changes selection during speech. The repeat must point and stay interruptible.
@MainActor final class GuideSpeechTrial {
    private let directory:URL
    private let pid:pid_t
    private var origin:AppIdentity?
    private var turn = 0
    private var starts = 0
    private var first:GuideOnset?
    private var changed:GuideOnset?
    private var stable:GuideOnset?
    private var staleRejected = false
    private let overview = CommandLine.arguments.contains("--speech-overview")
    private let staleTrial = CommandLine.arguments.contains("--speech-stale")
    private var arrived = false
    private var arrivedAt:ContinuousClock.Instant?
    private var withdrawn = false
    private var lostCue = false
    private var stopAudioStarted = false
    private var wake = false
    private var stopped = false
    private var visibleAtStop = false
    private var absentAtStop = false
    private var parked = CGPoint.zero
    private var expected = CGPoint.zero
    private var finalAt = ContinuousClock.now

    init(directory:URL,pid:pid_t) { self.directory = directory; self.pid = pid }

    private func fail(_ reason:String) -> Never {
        print("Spoken guidance failed",turn,reason)
        exit(1)
    }

    private func validate(_ app:App) {
        guard let origin, MacWorkspace().active == origin, app.front == pid else { fail("fixture lost focus") }
        guard !app.voice.inputRunning else { fail("live input active") }
        guard app.historyStore == nil, app.draft.text.isEmpty else { fail("history or draft active") }
        guard app.island.request == nil, !app.pointerDriver.active, !app.pointLesson.offersClick
        else { fail("unexpected action or click offer") }
        guard !app.tutor.speaking else { fail("unexpected narration") }
    }

    private func signalSelection(afterArrival:Bool) {
        let folder = directory.resolvingSymlinksInPath()
        guard let origin, origin.pid == pid, MacWorkspace().active == origin,
              folder.deletingLastPathComponent().path == URL(fileURLWithPath:"/private/tmp").resolvingSymlinksInPath().path,
              folder.lastPathComponent.hasPrefix("proxa-controls."),
              let fixture = NSRunningApplication(processIdentifier:pid),
              fixture.bundleIdentifier == "co.nunik.proxa.controlfixture",
              fixture.bundleURL?.resolvingSymlinksInPath().path == folder.appendingPathComponent("ControlFixture.app").path
        else { fail("unexpected fixture location") }
        let prefix = afterArrival ? "after-arrival" : "selection"
        do {
            try Data().write(to:folder.appendingPathComponent("\(prefix)-\(pid)"),options:.withoutOverwriting)
        } catch { fail("selection signal") }
    }

    private func showing(_ app:App) -> Bool {
        guard overview else { return app.pointLesson.showingControl }
        let hint = app.model.pointHint
        return hint.contains("Volume") && hint.contains("text field") && !hint.contains("Fictional") &&
            !app.pointLesson.panelVisible && app.pointer.settledTip == parked && app.pointerPoint == parked
    }

    private func cueAbsent(_ app:App) -> Bool {
        !app.pointLesson.panelVisible && !app.pointLesson.showingControl &&
        app.model.pointHint.isEmpty && app.model.pointTitle.isEmpty && !app.bubble.pointing
    }

    private func checkCleanup(_ app:App) {
        validate(app)
        guard starts == 3, app.voice.isClosed, !app.model.continuous, app.driveTask == nil,
              app.bubble.stopped, cueAbsent(app) else { fail("Stop cleanup or late reappearance") }
    }

    func run(_ app:App) async -> Never {
        guard let owner = MacWorkspace().active, owner.pid == pid, pid != getpid(),
              owner.bundle == "co.nunik.proxa.controlfixture",
              let window = ScreenBinding.frontWindow(pid), let top = NSScreen.screens.first?.frame.maxY,
              UserDefaults.standard.object(forKey:"proxa.learning.voice") != nil,
              !UserDefaults.standard.bool(forKey:"proxa.learning.voice"),
              !UserDefaults.standard.bool(forKey:"proxa.requireWake") else { fail("fixture or configuration") }
        origin = owner
        expected = CGPoint(x:window.bounds.minX+255,y:top-window.bounds.maxY+74)
        parked = CGPoint(x:window.bounds.minX+95,y:expected.y)
        app.pointerPoint = parked
        app.pointer.show(at:parked,animated:false)
        app.model.pointerVisible = true
        app.model.mode = .selfDrive
        app.model.requireWake = false
        // Use a typed, process-only override. Argument defaults may be strings.
        var arguments = UserDefaults.standard.volatileDomain(forName:UserDefaults.argumentDomain)
        arguments["proxa.learning.voice"] = false
        arguments["proxa.coach.enabled"] = true
        UserDefaults.standard.setVolatileDomain(arguments,forName:UserDefaults.argumentDomain)
        guard UserDefaults.standard.object(forKey:"proxa.learning.voice") as? Bool == false else { fail("audio override") }
        app.connectDriveSpeech()
        let sample = app.voice.audioSample, execute = app.voice.execute
        app.voice.audioSample = { rms,duration in
            self.validate(app)
            sample(rms,duration)
            if self.turn == 0, self.first == nil, let proof = app.guideOnset {
                guard proof.focus.selection != nil else { self.fail("missing initial selection") }
                self.first = proof
                self.signalSelection(afterArrival:false)
            }
        }
        app.voice.stopEvidence = { self.wake = $0 == .wake }
        app.voice.localFailure = { self.fail("recogniser unavailable") }
        app.voice.review = { _ in self.fail("unconfirmed transcript") }
        app.voice.execute = { raw in
            if Command.parse(raw) == .stop {
                // Record the pre-dispatch observation only. Never let a test
                // assertion prevent the real emergency path from running.
                self.visibleAtStop = self.showing(app)
                self.absentAtStop = self.cueAbsent(app)
                let began = ContinuousClock.now
                execute(raw)
                let elapsed = began.duration(to:.now)
                self.checkCleanup(app)
                print("Stop dispatch through cleanup",elapsed)
                self.stopped = true
                return
            }
            self.validate(app)
            guard self.turn < 2 else { self.fail("missing Stop") }
            let expected = self.overview && self.turn == 1 ? "describe this window" : "where do i make the sound louder"
            guard Command.normal(raw) == expected else { self.fail("unexpected phrase") }
            guard let original = self.first, let bound = app.guideOnset else { self.fail("no onset") }
            guard let current = self.changed else { self.fail("no changed focus before final") }
            guard original.focus.window == current.focus.window, original.focus.focus == current.focus.focus else { self.fail("different field") }
            guard current.focus.selection == NSRange(location:3,length:4), original != current else { self.fail("selection did not change") }
            if self.turn == 0 {
                guard bound == original else { self.fail("late rebinding") }
            } else {
                guard self.staleRejected, bound == current else { self.fail("repeat reused stale input") }
                self.stable = bound
            }
            self.turn += 1
            self.finalAt = .now
            execute(raw)
            guard app.model.continuous, app.driveTask != nil else { self.fail("no listening restart") }
        }
        app.present(.idle,page:.drive)
        app.beginDrive()
        let deadline = ContinuousClock.now.advanced(by:.seconds(35))
        var signalled = false
        var witnessedChange = false
        while !stopped && ContinuousClock.now < deadline {
            validate(app)
            if turn == 0, first != nil, changed == nil,
               let live = GuideOnset.capture(owner,deadline:.now.advanced(by:.milliseconds(16))),
               live.focus.selection == NSRange(location:3,length:4) {
                changed = live
            }
            if turn == 1 {
                guard app.pointerPoint == parked, app.pointer.settledTip == parked,
                      !app.pointLesson.panelVisible else { fail("stale pointer movement") }
                if !staleRejected && app.bubble.retryCue == "Keep the same control focused and ask again" {
                    staleRejected = true
                    print("Changed selection rejected before guidance")
                }
            }
            if arrived, !staleTrial, !showing(app) { lostCue = true }
            if overview, turn == 2, !arrived, showing(app), app.voice.recording, stable?.current(owner) == true {
                arrived = true
                print("Masked overview during listening, final to arrival",finalAt.duration(to:.now))
            }
            if !overview, turn == 2, !arrived, app.pointLesson.showingControl, let tip = app.pointer.settledTip,
               hypot(tip.x-expected.x,tip.y-expected.y) < 9 {
                guard tip == app.pointerPoint, app.voice.recording, stable?.current(owner) == true,
                      !app.model.pointHint.isEmpty else { fail("cue without live listening or correct target") }
                arrived = true
                arrivedAt = .now
                print("Visible Volume cue during listening, final to arrival", finalAt.duration(to:.now))
            }
            if staleTrial, let arrivedAt, !withdrawn {
                // Require a changed selection in the same field, with the
                // lesson withdrawn before the overlay's normal expiry.
                guard arrivedAt.duration(to:.now) < .seconds(2) else { fail("no timely withdrawal after arrival") }
                // Let the first refresh finish. Observe the new selection before
                // the next refresh so unrelated early dismissal cannot pass.
                if !signalled, arrivedAt.duration(to:.now) >= .milliseconds(180) {
                    guard app.pointLesson.showingControl else { fail("cue lost before second selection") }
                    signalSelection(afterArrival:true)
                    signalled = true
                }
                if signalled, let stable, let live = GuideOnset.capture(owner,deadline:.now.advanced(by:.milliseconds(16))),
                   live.focus.window == stable.focus.window, live.focus.focus == stable.focus.focus,
                   live.focus.selection == NSRange(location:9,length:3), live != stable {
                    if app.pointLesson.showingControl { witnessedChange = true }
                    if cueAbsent(app) {
                        guard witnessedChange else { fail("selection change not seen before withdrawal") }
                        guard app.voice.recording, app.model.continuous else { fail("listening ended during withdrawal") }
                        withdrawn = true
                        print("Second selection change verified and cue withdrawn while listening")
                    }
                }
            }
            if withdrawn && !cueAbsent(app) { fail("stale cue reappeared") }
            try? await Task.sleep(for:.milliseconds(20))
        }
        guard stopped else { fail("missing generated Stop") }
        try? await Task.sleep(for:.milliseconds(550))
        checkCleanup(app)
        print("Stop remained closed after 550 ms")
        guard turn == 2, wake, stopAudioStarted else { fail("unexpected or inexact Stop") }
        guard arrived else { fail("pointer did not arrive") }
        if staleTrial {
            guard withdrawn, absentAtStop else { fail("Stop preceded cue withdrawal") }
        } else if lostCue || !visibleAtStop { fail("cue vanished before Stop") }
        if overview { print("Passed read-only overview, continued listening and exact Stop"); exit(0) }
        print(staleTrial ? "Passed selection change after arrival, cue withdrawal and exact Stop" :
              "Passed generated Drive question, changed selection, repeat, visible cue and exact Stop")
        exit(0)
    }

    func feed(_ app:App) {
        guard starts == turn, turn <= 2 else { fail("unexpected restart") }
        starts += 1
        let name = turn == 2 ? "stop.wav" : overview && turn == 1 ? "overview.wav" : "goal.wav"
        Task {
            if turn == 0 { await app.guidePreparation?.value }
            validate(app)
            do {
                let file = try AVAudioFile(forReading:directory.appendingPathComponent(name))
                let waitForCue = turn == 2
                try await app.voice.streamTestAudio(file,sendSilenceWhile:{
                    guard waitForCue else { return false }
                    guard self.arrived, !self.staleTrial || self.withdrawn else {
                        guard self.finalAt.duration(to:.now) < .seconds(11) else { self.fail("missing arrival or withdrawal") }
                        return true
                    }
                    if self.staleTrial && !self.cueAbsent(app) { self.fail("cue returned during Stop audio") }
                    self.stopAudioStarted = true
                    return false
                },started: {
                    app.reportCaptureStatus("Listening")
                    app.present(.listening)
                })
            } catch { fail("audio input") }
        }
    }
}
#endif
