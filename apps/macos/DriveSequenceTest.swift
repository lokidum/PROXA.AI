#if DEBUG
import Cocoa
import AVFoundation

/// File input only. Only fixed, validated commands enter the router.
/// executeNavigation intercepts dispatch before any workspace lookup.
@MainActor final class DriveSequenceTest {
    private let directory:URL
    private let draftSteps = [
        ("Proxa make a note meeting on Tuesday", "meeting on tuesday"),
        ("Proxa change Tuesday to Thursday", "meeting on thursday"),
        ("Proxa undo draft", "meeting on tuesday"),
        ("Proxa restore draft", "meeting on thursday"),
        ("Proxa replace last word with Friday", "meeting on friday"),
        ("Proxa replace last two words with next week", "meeting next week"),
        ("Proxa replace last phrase with bus stop", "bus stop"),
        ("Proxa show wordings", "bus stop"),
        ("Proxa use wording two", "open chrome"),
        ("Proxa undo draft", "bus stop"),
        ("Proxa make a note new site", "bus stop new side"),
        ("Proxa show wordings", "bus stop new side"),
        ("Proxa use wording one", "bus stop new site")
    ]
    let results = CommandLine.arguments.contains("--local-results")
    private var visible:DriveResults?
    private var destinations = [URL]()
    private let choices = ["Proxa open the result about piano lessons", "Proxa open result about coastal walks", "Open result two"]
    private let editing = CommandLine.arguments.contains("--local-draft")
    private var commands:[String] { results ? choices : editing ? draftSteps.map { $0.0 } : ["Open Chrome", "Open Chrome", "New tab", "Search for Canva", "Open the link"] }
    private var index = 0
    private var starts = 0
    private var actions = 0
    private var quiet:AVAudioFile?
    private var wakeStop = false
    private var stopped = false
    private var lastFinal:TimeInterval?
    private var now:TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(directory:URL) { self.directory = directory }

    private func fail(_ reason:String) -> Never {
        print("Drive sequence failed at step",index,reason)
        exit(1)
    }

    func run(_ app:App) async -> Never {
        guard let locale = await Voice.preferredLocale() else { fail("local speech unavailable") }
        app.useEngine(locale)
        app.model.mode = .selfDrive
        app.model.practice = false
        app.model.requireWake = true
        app.present(.idle,page:.drive)
        if results {
            guard !editing else { fail("conflicting scenarios") }
            app.appWorkspace = SampleWorkspace()
            app.voice.level = { value in
                if value >= 0.18 { app.bindSampleResult() }
            }
            app.voice.caption = { text in
                if !text.isEmpty { app.bindSampleResult() }
            }
        }
        app.voice.report = { message in
            app.reportAfterStop(message)
            if app.voice.active { app.present(app.voice.recording ? .listening : .thinking) }
        }
        app.voice.review = { _ in self.fail("incomplete") }
        app.voice.localFailure = { self.fail("recogniser") }
        app.voice.stopEvidence = { self.wakeStop = $0 == .wake }
        app.voice.execute = { raw in
            guard app.model.continuous else { self.fail("inactive") }
            if self.index == self.commands.count {
                guard self.wakeStop, Command.parse(raw) == .stop else { self.fail("Stop evidence") }
                if self.results {
                    guard let visible = self.visible, app.island.results?.id == visible.id,
                          self.now < visible.deadline else { self.fail("list lost before Stop") }
                }
                app.routeVoiceFinal("stop")
                self.stopped = true
                return
            }
            let fixed = self.commands[self.index]
            if self.results {
                let expected:[ResultCommand] = [.about(["piano","lessons"]),.about(["coastal","walks"]),.open(2)]
                guard expected.indices.contains(self.index), let visible = self.visible,
                      app.resultSession.spokenList == visible.id,
                      ResultCommand.parse(Drive.addressed(raw) ?? raw) == expected[self.index],
                      self.index == 2 || Drive.addressed(raw) != nil else { self.fail("choice or binding") }
                self.lastFinal = self.now
                app.routeVoiceFinal(raw)
                guard app.driveTask != nil, app.island.request == nil, self.destinations.count == self.index,
                      app.resultSession.token == nil else { self.fail("result handoff or rearm") }
                if self.index == 0 {
                    guard app.island.results?.id == visible.id, app.island.results?.deadline == visible.deadline
                    else { self.fail("miss changed list") }
                } else {
                    guard app.island.results == nil, self.destinations.last == visible.page.rows[self.index-1].url
                    else { self.fail("wrong destination") }
                }
                self.index += 1
                return
            }
            if self.editing {
                if [7,8,11,12].contains(self.index) {
                    let expected: WordingCommand = self.index == 8 ? .use(2) : self.index == 12 ? .use(1) : .show
                    guard WordingCommand.parse(raw) == expected else { self.fail("unexpected wording request") }
                    self.lastFinal = self.now
                    app.routeVoiceFinal(raw)
                    guard Command.normal(app.draft.text) == self.draftSteps[self.index].1,
                          app.driveTask != nil, app.island.request == nil, app.island.undo == nil,
                          expected == .show ? app.model.wordings?.shown == true : app.model.wordings == nil
                    else { self.fail("wording or rearm") }
                    self.index += 1
                    return
                }
                // Only the expected edit can enter the real local draft route.
                guard let addressed = Drive.addressed(raw), let edit = DriveDraftEdit.parse(addressed),
                      edit != .invalid, !VoiceSession.interrupts(raw,driveInput:true) else { self.fail("missing edit") }
                switch (self.index,edit) {
                case (0,.add), (1,.change), (2,.undo), (3,.redo), (4,.replaceWords(1,_)), (5,.replaceWords(2,_)), (6,.replace), (9,.undo), (10,.add): break
                default: self.fail("wrong edit")
                }
                self.lastFinal = self.now
                app.routeVoiceFinal(raw)
                guard Command.normal(app.draft.text) == self.draftSteps[self.index].1,
                      app.driveTask != nil, app.island.undo == nil, app.island.request == nil,
                      app.historyStore == nil else { self.fail("local draft or rearm") }
                if self.index == 10 {
                    guard let choices = app.model.wordings, !choices.shown,
                          choices.choices.first.map(Command.normal) == "new site"
                    else { self.fail("missing on-device alternative") }
                }
                if self.index == 6 {
                    // Seed deterministic alternatives. The following two spoken
                    // requests must display and apply the second one as text.
                    guard let latest = app.draft.latest,
                          let options = DraftAlternatives(parts:["Proxa make a note", latest],
                              options:[[],["bus station","open Chrome"]],drive:true) else { self.fail("fixture") }
                    app.offerWordings(options)
                }
                self.index += 1
                return
            }
            guard let action = ActionPolicy.navigation(raw), action == ActionPolicy.navigation(fixed)
            else { self.fail("unexpected command") }
            self.lastFinal = self.now
            app.routeVoiceFinal(fixed)
            guard self.actions == self.index, app.driveTask != nil else { self.fail("dispatch count") }
            self.index += 1
        }
        let deadline = now + (editing ? 75 : 55)
        app.beginDrive()
        while !stopped && now < deadline { try? await Task.sleep(for:.milliseconds(50)) }
        try? await Task.sleep(for:.milliseconds(550))
        guard stopped, starts == commands.count + 2, actions == (editing || results ? 0 : 4), app.voice.isClosed,
              !app.model.recording, !app.model.continuous, app.driveTask == nil else { fail("closure or rollover") }
        if results {
            guard destinations.count == 2, app.island.results == nil, app.resultSession.token == nil,
                  app.resultSession.spokenList == nil, (app.appWorkspace as? SampleWorkspace)?.attempts == 0
            else { fail("result cleanup") }
            print("Passed. Title miss, retry on same list, unique title, numbered choice, silence renewal and exact Stop with results visible.")
            exit(0)
        }
        if editing {
            guard app.driveDraftHistory == nil, Command.normal(app.draft.text) == "bus stop new site" else { fail("Stop changed draft") }
            print("Passed. Local note, correction, undo, restore, last word, two words, replacement, spoken choice, undo, on-device alternative, silence renewal and exact wake Stop.")
            exit(0)
        }
        print("Passed. One retry, four simulated actions, silence renewal and exact wake Stop. Listener closed.")
        exit(0)
    }

    func simulateResult(_ url:URL) {
        guard results, index == 1 || index == 2 else { fail("unexpected result") }
        destinations.append(url)
    }

    func dispatched(_ action:ActionPolicy.Navigation) {
        guard index > 0, index < commands.count, actions == index - 1,
              action == ActionPolicy.navigation(commands[index]) else { fail("unexpected dispatch") }
        actions += 1
    }

    func feed(_ app:App) {
        guard !stopped, starts == index || (index == commands.count && starts == index + 1)
        else { fail("extra restart") }
        starts += 1
        app.model.requireWake = editing || index == 0
        if results {
            if index == 0 || index == 2 || (index == commands.count && quiet == nil) {
                let sample = App.sampleResults()
                visible = sample
                app.island.results = sample
                (app.appWorkspace as? SampleWorkspace)?.active = sample.chrome
            }
            guard app.island.results != nil else { fail("missing result list") }
        }
        let file:AVAudioFile
        do {
            if let quiet { file = quiet }
            else {
                let name = index < commands.count ? commands[index] : "quiet-lead"
                file = try AVAudioFile(forReading:directory.appendingPathComponent(name+".wav"))
                if index == commands.count { quiet = file }
            }
        } catch { fail("fixture") }
        Task {
            do {
                try await app.voice.streamTestAudio(file) {
                    app.reportAfterStop("Listening")
                    app.present(.listening)
                    if let previous = self.lastFinal {
                        let elapsed = self.now - previous
                        print("Restart in",Int(elapsed*1000),"ms")
                        guard elapsed < 0.8 else { self.fail("slow restart") }
                        self.lastFinal = nil
                    }
                }
            } catch { fail("audio stream") }
        }
    }
}
#endif
