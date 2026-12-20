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
    private var arrived = false
    private var wake = false
    private var stopped = false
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
                let folder = self.directory.resolvingSymlinksInPath()
                guard folder.deletingLastPathComponent().path == URL(fileURLWithPath:"/private/tmp").resolvingSymlinksInPath().path,
                      folder.lastPathComponent.hasPrefix("proxa-controls."),
                      NSRunningApplication(processIdentifier:self.pid)?.bundleURL?.resolvingSymlinksInPath()
                        .deletingLastPathComponent().path == folder.path
                else { self.fail("unexpected fixture location") }
                do {
                    try Data().write(to:folder.appendingPathComponent("selection-\(self.pid)"),options:.withoutOverwriting)
                } catch { self.fail("selection signal") }
            }
        }
        app.voice.stopEvidence = { self.wake = $0 == .wake }
        app.voice.localFailure = { self.fail("recogniser unavailable") }
        app.voice.review = { _ in self.fail("unconfirmed transcript") }
        app.voice.execute = { raw in
            self.validate(app)
            if self.turn == 2 {
                guard Command.parse(raw) == .stop else { self.fail("missing Stop") }
                guard self.wake else { self.fail("inexact Stop") }
                guard self.arrived else { self.fail("pointer did not arrive") }
                guard app.pointLesson.showingControl else { self.fail("cue vanished before Stop") }
                execute(raw)
                guard !app.pointLesson.panelVisible else { self.fail("Stop left the cue on screen") }
                self.stopped = true
                return
            }
            guard Command.normal(raw) == "where do i make the sound louder" else { self.fail("unexpected phrase") }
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
        var previous = ""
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
            if turn == 2, previous != app.model.pointHint {
                previous = app.model.pointHint
                print("Fixture status",previous,app.pointLesson.showingControl,finalAt.duration(to:.now))
            }
            if turn == 2, !arrived, app.pointLesson.showingControl, let tip = app.pointer.settledTip,
               hypot(tip.x-expected.x,tip.y-expected.y) < 9 {
                guard tip == app.pointerPoint, app.voice.recording, stable?.current(owner) == true,
                      !app.model.pointHint.isEmpty else { fail("cue without live listening or correct target") }
                arrived = true
                print("Visible Volume cue during listening, final to arrival", finalAt.duration(to:.now))
            }
            try? await Task.sleep(for:.milliseconds(20))
        }
        try? await Task.sleep(for:.milliseconds(550))
        validate(app)
        guard stopped, starts == 3, app.voice.isClosed, !app.model.continuous,
              app.driveTask == nil, !app.pointLesson.panelVisible, app.model.pointHint.isEmpty
        else { fail("Stop or late reappearance") }
        print("Passed generated Drive question, changed selection, repeat, visible cue and exact Stop")
        exit(0)
    }

    func feed(_ app:App) {
        guard starts == turn, turn <= 2 else { fail("unexpected restart") }
        starts += 1
        let name = turn == 2 ? "stop.wav" : "goal.wav"
        Task {
            if turn == 0 { await app.guidePreparation?.value }
            validate(app)
            do {
                let file = try AVAudioFile(forReading:directory.appendingPathComponent(name))
                let waitForCue = turn == 2
                try await app.voice.streamTestAudio(file,sendSilenceWhile:{
                    waitForCue && !self.arrived && self.finalAt.duration(to:.now) < .seconds(9)
                },started: {
                    app.reportCaptureStatus("Listening")
                    app.present(.listening)
                })
            } catch { fail("audio input") }
        }
    }
}
#endif
