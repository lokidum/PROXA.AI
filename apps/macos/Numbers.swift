import SwiftUI

@MainActor extension App {
    func openNumbers() { openPanels(scanning:false) }
    @objc func openScan() { openPanels(scanning:true) }

    private func openPanels(scanning:Bool) {
        guard !island.exclusive else { return }
        guard island.numbersID == nil, !model.practice, !model.guided, !model.checking, !model.active,
              island.phase != .approval, island.phase != .working else { return }
        ticket = UUID()
        desktop.cancel()
        voice.cancel()
        resetIsland()
        let id = UUID()
        island.numbersID = id
        let duration:TimeInterval = scanning ? 300 : 60
        island.numbersDeadline = ProcessInfo.processInfo.systemUptime + duration
        if scanning { island.scan = SwitchScan(speed:scanSpeed) }
        report("Choose a Proxa panel")
        present(.idle,page:.numbers)
        panel.makeKeyAndOrderFront(nil)
        if scanning { scheduleScan(id) }
        DispatchQueue.main.asyncAfter(deadline:.now()+duration) { [weak self] in
            guard let self, self.island.numbersID == id else { return }
            if self.island.scan != nil { self.dismissScan() }
            else { self.stop() }
        }
    }

    func validNumbers(_ id:UUID) -> Bool {
        island.numbersID == id && island.page == .numbers && island.phase == .idle &&
            !model.practice && !model.guided && !model.checking &&
            ProcessInfo.processInfo.systemUptime < island.numbersDeadline
    }

    func endNumbers(keepingWindow:Bool = false,reportClosure:Bool = true) {
        guard island.numbersID != nil else { return }
        endScan()
        island.apps = nil
        island.numbersID = nil
        if !keepingWindow, island.windowNumbers != nil {
            island.windowNumbers = nil
            desktop.cancel()
        }
        // Keep intercepting a second click over the native title bar until
        // the review closes. The consumed session ID rejects further choices.
        if keepingWindow { windowBadges.lock() }
        else { windowBadges.hide() }
        numberVoice?.cancel()
        numberVoice = nil
        startedByKey = false
        stopHeldShortcut()
        if reportClosure { report("Ready") }
    }

    func choose(_ choice:NumberChoice, id:UUID) {
        guard validNumbers(id), island.apps == nil, island.windowNumbers == nil else { return }
        endNumbers()
        model.heard = ""
        model.plan = ""
        report(choice.title + " open")
        switch choice {
        case .draft: showDraft()
        case .words: openWords()
        case .activity: openWords(history:true)
        case .commands: help()
        case .settings: show(); drawer(.settings); position()
        }
    }

    /// Only route choices within this session. Never run arbitrary commands.
    func numberCapture(_ id:UUID) -> Voice {
        let capture = Voice()
        numberVoice = capture
        capture.installed = voice.installed
        capture.localFailure = voice.localFailure
        capture.pause = model.pause
        capture.report = { [weak self, weak capture] message in
            guard let self, let capture, self.numberVoice === capture, self.validNumbers(id) else { return }
            self.report(message)
            if !capture.active { self.numberVoice = nil }
        }
        capture.execute = { [weak self, weak capture] text in
            guard let self, let capture, self.numberVoice === capture, self.island.numbersID == id else { return }
            if Command.parse(text) == .stop { self.stop(); return }
            if Command.normal(text) == "hide numbers" { self.stop(); return }
            guard self.validNumbers(id) else { return }
            if let apps = self.island.apps {
                guard let index = apps.choice(text) else {
                    self.numberVoice = nil
                    self.report("Say “choose” and an app name or number.")
                    return
                }
                self.chooseApp(index,id:id)
            } else if let window = self.island.windowNumbers {
                guard let choice = WindowChoice.parse(text), window.frames[choice] != nil else {
                    self.numberVoice = nil
                    self.report("Choose a displayed name or number, or say “stop”.")
                    return
                }
                self.chooseWindow(choice,id:id)
            } else if let choice = NumberChoice.parse(text) { self.choose(choice,id:id) }
            else { self.numberVoice = nil; self.report("Say “choose” and a number from 1 to 5.") }
        }
        capture.review = { [weak self, weak capture] _ in
            guard let self, let capture, self.numberVoice === capture, self.validNumbers(id) else { return }
            self.numberVoice = nil
            self.report("Incomplete choice. Try again.")
        }
        return capture
    }

    func checkNumbers() {
        model.practice = false
        for choice in NumberChoice.allCases {
            run("show numbers",pid:front)
            let id = island.numbersID!
            let capture = numberCapture(id)
            capture.execute("choose " + String(choice.rawValue))
            precondition(island.numbersID == nil && numberVoice == nil)
            switch choice {
            case .draft: precondition(model.drawer == .draft)
            case .words: precondition(island.page == .words)
            case .activity: precondition(island.page == .history)
            case .commands: precondition(model.drawer == .guide)
            case .settings: precondition(model.drawer == .settings)
            }
        }
        for exit in [show, inspect] {
            openNumbers()
            let interrupted = numberCapture(island.numbersID!)
            model.active = true
            model.recording = true
            model.status = "Listening"
            exit()
            interrupted.execute("choose two")
            precondition(model.status == "Ready" && !model.active && !model.recording && interrupted.isClosed)
            precondition(island.numbersID == nil && island.page != .words)
        }
        let original = draft.text
        openNumbers()
        let id = island.numbersID!
        let invalid = numberCapture(id)
        invalid.execute("draft must not run")
        precondition(validNumbers(id) && draft.text == original)
        let stale = numberCapture(id)
        island.numbersDeadline = 0
        stale.execute("open Finder")
        stale.review("type example")
        precondition(!island.canPause && island.request == nil && model.input.isEmpty)
        stop()
        openNumbers()
        stale.execute("choose two")
        choose(.draft,id:id)
        precondition(island.page == .numbers && island.numbersID != id)
        numberCapture(island.numbersID!).execute("stop")
        precondition(!island.expanded && numberVoice == nil)
        model.practice = true
        openNumbers()
        precondition(island.numbersID == nil)
        model.practice = false
        print("Numbered navigation, expired choices, isolation and Stop passed")
    }
}

@MainActor struct NumbersView:View {
    let owner:App
    let id:UUID
    private let accent = Color(red:0,green:0.34,blue:0.77)
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                WaveMark().frame(width:35,height:22)
                Text("Proxa panels").font(.system(size:20,weight:.semibold))
                Spacer()
                Button(action:owner.stop) { Image(systemName:"xmark").frame(width:44,height:44).contentShape(.rect) }
                    .accessibilityLabel("Close numbers and stop")
            }
            ForEach(NumberChoice.allCases,id:\.rawValue) { choice in
                Button { owner.choose(choice,id:id) } label: {
                    HStack(spacing:12) {
                        Text(String(choice.rawValue)).font(.system(size:15,weight:.bold)).foregroundStyle(.white)
                            .frame(width:28,height:28).background(accent.gradient,in:Circle())
                        Text(choice.title).font(.system(size:16,weight:.medium))
                        Spacer()
                        Image(systemName:choice.symbol).foregroundStyle(accent)
                    }.padding(.horizontal,13).frame(height:47).background(.white.opacity(0.63),in:.rect(cornerRadius:14))
                        .contentShape(.rect)
                }.keyboardShortcut(KeyEquivalent(Character(String(choice.rawValue))),modifiers:[])
                    .accessibilityLabel("Choose \(choice.rawValue), \(choice.title)")
            }
            Text(owner.model.status == "Choose a Proxa panel" ?
                 (owner.model.ready ? "Press 1 to 5 or use Talk and say “choose two”." : "Select a panel or press 1 to 5.") : owner.model.status)
                .font(.callout).frame(maxWidth:.infinity,minHeight:42).multilineTextAlignment(.center)
        }.padding(.horizontal,19).frame(maxWidth:.infinity,maxHeight:.infinity).buttonStyle(.plain).glass(26)
    }
}
