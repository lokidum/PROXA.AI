import Cocoa
import SwiftUI
import AVFoundation

final class Strip: NSPanel {
    override var canBecomeKey: Bool { true }
}
@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { stop() }
    let voice = Voice(), desktop = Desktop()
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let panel = Strip(contentRect:NSRect(x:0,y:0,width:460,height:380),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let model = ConsoleState()
    let speech = AVSpeechSynthesizer()
    var draft: Draft {
        get { model.draft }
        set { model.draft = newValue }
    }
    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }
    func position() {
        guard let view = panel.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = NSSize(width:460,height:374 + (model.drawer == nil ? 0 : 215) + (model.failed.isEmpty ? 0 : 30))
        let area = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? panel.frame
        let y = max(area.minY, min(panel.frame.maxY-size.height,area.maxY-size.height))
        panel.setFrame(NSRect(x:panel.frame.minX,y:y,width:size.width,height:size.height),display:true)
    }
    func drawer(_ value: ConsoleState.Drawer?) {
        model.refresh()
        model.drawer = value
        DispatchQueue.main.async { self.position() }
    }
    func hide() { stop(); panel.orderOut(nil) }
    var rehearsal: Voice?
    private var diagnostic: Task<Void,Never>?
    func practiceChanged() {
        guard !model.guided else { return }
        ticket = UUID()
        desktop.cancel()
        speech.stopSpeaking(at:.immediate)
        model.heard = ""
        model.plan = ""
        report(model.practice ? "Practice on. Commands stay here." : "Ready")
    }
    func useEngine(_ locale: Locale?) {
        voice.installed = locale
        model.usesAnalyzer = locale != nil
        model.engineName = locale.map { "Offline · " + $0.identifier.replacingOccurrences(of:"_",with:"-") } ?? "Classic speech"
        model.probing = false
        model.refresh()
    }
    func enableMic() { voice.enable(micOnly:true) }
    func enableClassic() { voice.enable(speechOnly:true) }
    func checkSpeech() {
        guard !model.guided, diagnostic == nil, !voice.active else { return }
        guard let url = Bundle.main.url(forResource:"VoiceCheck",withExtension:"aiff") else {
            report("Voice check missing. Reinstall Proxa.")
            return
        }
        ticket = UUID()
        desktop.cancel()
        speech.stopSpeaking(at:.immediate)
        model.heard = ""
        model.plan = ""
        report("Checking a sample phrase on this Mac…")
        model.checking = true
        diagnostic = Task {
            let code = await runSpeechFixture(url,locale:voice.installed)
            guard !Task.isCancelled else { return }
            model.checking = false
            diagnostic = nil
            switch code {
            case 0: report("Speech check passed. Microphone not tested.")
            case 1: report("Speech heard, but the words differed.")
            case 2: report("Choose Allow Speech Recognition in Settings.")
            case 8: report("Speech denied. Open speech settings.")
            case 9: report("Speech access is restricted.")
            case 3: report("Offline English unavailable. Check Dictation.")
            case 4: report("Voice sample unavailable. Reinstall Proxa.")
            case 6: report("No final result for the sample. Check Dictation.")
            default: report("Speech check failed. Check offline English.")
            }
        }
    }
    func cancelCheck() {
        diagnostic?.cancel()
        diagnostic = nil
        model.checking = false
    }
    var lastRevocation: UInt64?
    var ticket = UUID()
    var capturedAt: TimeInterval = 0
    var startedByKey = false
    var voiceTarget: pid_t = 0
    var front: pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1 }
    func applicationDidFinishLaunching(_ note: Notification) {
        if let i = CommandLine.arguments.firstIndex(of:"--speech-fixture"), CommandLine.arguments.indices.contains(i+1) {
            let url = URL(fileURLWithPath:CommandLine.arguments[i+1])
            Task {
                let locale = await Voice.preferredLocale()
                let expected: Command = CommandLine.arguments.contains("--expect-stop") ? .stop :
                    CommandLine.arguments.contains("--expect-editor") ? .launch("TextEdit") : .time
                exit(await runSpeechFixture(url,locale:locale,expected:expected))
            }
            return
        }
        let arguments = CommandLine.arguments
        var diagnosticLaunch = arguments.contains("--smoke") || arguments.contains("--stop-benchmark")
        #if DEBUG
        if let index = arguments.firstIndex(of:"--rehearsal-test"), arguments.indices.contains(index+2) {
            Task {
                do {
                    try await checkGuidedPipeline(Array(arguments[(index+1)...(index+2)]))
                    exit(0)
                } catch { print("Guided pipeline failed: \(error)"); exit(1) }
            }
            return
        }
        diagnosticLaunch = diagnosticLaunch || arguments.contains("--preview")
        #endif
        if arguments.contains("--instance-check") { exit(InstanceGuard.acquire() ? 0 : 10) }
        if !diagnosticLaunch {
            guard InstanceGuard.reserve() else { exit(10) }
            while !InstanceGuard.acquire() {
                let alert = NSAlert()
                alert.messageText = "Proxa couldn’t take control of the shortcuts"
                alert.informativeText = "Check for another Proxa in the menu bar. Copy any draft you want to keep, quit the older copies, then try again. This window has no microphone or desktop access."
                alert.addButton(withTitle:"Try again")
                alert.addButton(withTitle:"Close this copy")
                guard alert.runModal() == .alertFirstButtonReturn else { exit(0) }
            }
        }
        model.refresh()
        Task { useEngine(await Voice.preferredLocale()) }
        voice.localFailure = { [weak self] in
            guard let self, self.model.classicSpeech == .authorized else { return }
            self.useEngine(nil)
        }
        item.button?.image = NSImage(systemSymbolName:"waveform.circle.fill",accessibilityDescription:"Proxa")
        item.button?.toolTip = "Proxa"
        let menu = NSMenu()
        for (title,action) in [("Show captions",#selector(show)),("Show draft",#selector(showDraft)),("Stop",#selector(stop)),("Commands",#selector(help)),("Quit Proxa",#selector(quit))] {
            menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        item.menu = menu
        panel.title = "Proxa    /    Local commands"
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.setAccessibilityLabel("Proxa captions")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.appearance = NSAppearance(named:.darkAqua)
        let host = NSHostingView(rootView:Console(model:model,owner:self))
        host.sizingOptions = []
        panel.contentView = host
        voice.level = { [weak self] value in
            guard let self else { return }
            self.model.samples.removeFirst()
            self.model.samples.append(value)
        }
        voice.report = { [weak self] in self?.report($0) }
        voice.caption = { [weak self] in self?.model.heard = $0 }
        voice.review = { [weak self] text in
            guard let self else { return }
            self.desktop.cancel()
            if self.model.practice {
                self.model.heard = text
                self.model.plan = "Practice only"
                self.report("Incomplete speech. Nothing ran.")
                return
            }
            self.model.recovered = true
            self.model.input = text
            self.report("Review the transcript, then press Run")
            self.model.plan = "Check text before running"
            self.show()
        }
        voice.execute = { [weak self] text in
            guard let self else { return }
            if Command.parse(text) == .stop { self.stop(); return }
            self.run(text,pid:self.voiceTarget,fromVoice:true)
        }
        let failed = installKeys(global:!diagnosticLaunch) { [weak self] id,down in
            guard let self else { return }
            if id == 2 { if down { self.stop() } }
            else if down { self.start() }
            else if self.startedByKey { (self.rehearsal ?? self.voice).release() }
        }
        model.failed = failed
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sessionBoundary),name:name,object:nil)
        }
        if !failed.isEmpty {
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(retryKeys),
                name:NSWorkspace.didTerminateApplicationNotification,object:nil)
        }
        position()
        panel.center()
        let editMenu = NSMenu()
        let edit = NSMenuItem()
        edit.submenu = editMenu
        editMenu.title = "Edit"
        for (title, action, key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            editMenu.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        let mainMenu = NSMenu()
        mainMenu.addItem(NSMenuItem())
        mainMenu.addItem(edit)
        NSApp.mainMenu = mainMenu
        if !diagnosticLaunch { show() }
        if CommandLine.arguments.contains("--stop-benchmark") {
            exit(measureStop() ? 0 : 1)
        }
        #if DEBUG
        if CommandLine.arguments.contains("--preview") {
            show()
            model.failed = []
            func snapshot(_ name:String) {
                RunLoop.current.run(until:Date().addingTimeInterval(0.24))
                position()
                RunLoop.current.run(until:Date().addingTimeInterval(0.15))
                let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
                host.cacheDisplay(in:host.bounds,to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/tmp/proxa-\(name).png"))
            }
            snapshot("ready")
            model.ready = true
            model.recording = true
            model.active = true
            model.status = "Listening. Pause to finish."
            model.samples = (0..<53).map { abs(sin(Double($0)*0.22)*cos(Double($0)*0.32)) }
            model.heard = "Draft the first line of my next post"
            snapshot("listening")
            stop()
            run("draft Today we’re sharing a first look at Proxa.",pid:front)
            snapshot("draft")
            drawer(.settings)
            snapshot("settings")
            openRehearsal()
            snapshot("guide")
            closeRehearsal()
            quit()
        }
        #endif
        if CommandLine.arguments.contains("--smoke") {
            show()
            precondition(panel.frame.width == 460 && panel.frame.height >= 374)
            model.active = true
            model.finishing = true
            voice.execute("commands")
            precondition(!model.active && !model.finishing && model.drawer == .guide)
            model.input = "draft unsubmitted"
            start(handsFree:true)
            precondition(!voice.active && model.input == "draft unsubmitted")
            stop()
            checkSpeech()
            precondition(model.checking)
            stop()
            precondition(!model.checking && model.status == "Stopped")
            voice.review("open TextEdit")
            precondition(model.input == "open TextEdit" && model.plan == "Check text before running")
            voice.execute("stop")
            precondition(model.input.isEmpty && model.status == "Stopped")
            capturedAt = ProcessInfo.processInfo.systemUptime - 26
            voice.execute("type late")
            precondition(model.input == "type late")
            stop()
            model.practice = true
            voice.execute("draft should not appear")
            precondition(draft.text.isEmpty && model.status.contains("practice"))
            voice.execute("stop")
            precondition(model.status == "Stopped")
            voice.review("open Notes")
            precondition(model.input.isEmpty && model.heard == "open Notes")
            model.practice = false
            practiceChanged()
            submit()
            precondition(model.input.isEmpty && model.status == "Ready")
            run("time",pid:front)
            precondition(panel.isVisible && model.plan == "Read the local time")
            run("draft Hello Nunik",pid:front)
            run("new line",pid:front)
            run("draft press send",pid:front)
            precondition(draft.text == "Hello Nunik\npress send" && model.drawer == .draft)
            run("undo draft",pid:front)
            precondition(draft.text == "Hello Nunik\n")
            run("redo draft",pid:front)
            precondition(draft.text == "Hello Nunik\npress send")
            run("open TextEdit",pid:front)
            stop()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            precondition(model.status == "Stopped" && !voice.active)
            precondition(model.drawer == nil && draft.text == "Hello Nunik\npress send")
            model.input = "draft not yet sent"
            openRehearsal()
            precondition(model.practice && model.guided && !voice.active)
            let saved = draft.text
            submit()
            run("draft must not run",pid:front)
            precondition(model.input == "draft not yet sent" && draft.text == saved)
            let first = model.check.begin()!
            let initialCapture = prepareRehearsal(first)
            initialCapture.bufferReceived()
            initialCapture.execute("What time is it?")
            precondition(model.check.step == .stop && rehearsal == nil)
            let second = model.check.begin()!
            let stopCapture = prepareRehearsal(second)
            stopCapture.bufferReceived()
            initialCapture.spokenStop?()
            precondition(model.check.active)
            stopCapture.spokenStop?()
            precondition(model.check.step == .passed && rehearsal == nil)
            closeRehearsal()
            openRehearsal()
            let stale = prepareRehearsal(model.check.begin()!)
            stop()
            stop()
            stale.spokenStop?()
            precondition(!model.guided && model.practice && model.input == "draft not yet sent")
            precondition(model.check.step == .time && draft.text == saved)
            sessionBoundary(Notification(name:NSWorkspace.willSleepNotification))
            precondition(!panel.isVisible && !voice.active && model.input == "draft not yet sent")
            print("Strip, draft, undo, redo and stop passed")
            quit()
        }
    }
    @objc private func sessionBoundary(_ notification: Notification) {
        stop()
        resetShortcutState()
        startedByKey = false
        panel.orderOut(nil)
    }
    @objc private func retryKeys(_ notification: Notification) {
        guard !model.failed.isEmpty else { return }
        model.failed = registerShortcuts(model.failed)
        position()
    }
    @objc func showDraft() { guard !model.guided else { return }; drawer(.draft); panel.orderFrontRegardless() }
    @objc func undoPhrase() { run("undo draft",pid:front) }
    @objc func redoPhrase() { run("redo draft",pid:front) }
    @objc func readPhrase() { run("read draft",pid:front) }
    @objc func copyDraft() {
        guard !model.practice, !draft.text.isEmpty else { return }
        NSPasteboard.general.prepareForNewContents(with:.currentHostOnly)
        report(NSPasteboard.general.setString(draft.text,forType:.string) ? "Copied to system clipboard" : "Copy failed")
    }
    func report(_ message:String) {
        model.status = message
        let current = rehearsal ?? voice
        model.active = current.active
        model.recording = current.recording
        model.finishing = current.finishing
        model.refresh()
        item.button?.image = NSImage(systemSymbolName:current.recording ? "mic.fill" : message == "Stopped" ? "stop.circle" : "waveform.circle.fill",accessibilityDescription:"Proxa")
        NSAccessibility.post(element:panel,notification:.announcementRequested,userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.high.rawValue])
    }
    @objc func show() { panel.makeKeyAndOrderFront(nil); model.focus += 1 }
    @objc func quit() { cancelRehearsalAudio(); desktop.cancel(clearUndo:true); voice.cancel(); NSApp.terminate(nil) }
    @objc func enable() { voice.enable() }
    @objc func access() {
        let ok = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        report(ok ? "Accessibility enabled" : "Allow Proxa in System Settings")
    }
    func revokeWork() {
        ticket = UUID()
        desktop.cancel(clearUndo:true)
        lastRevocation = DispatchTime.now().uptimeNanoseconds
    }
    private func interrupt(_ message: String) {
        if model.guided { closeRehearsal(); return }
        revokeWork()
        stopHeldShortcut()
        cancelCheck()
        speech.stopSpeaking(at:.immediate)
        voice.cancel()
        drawer(nil)
        if model.recovered || message == "Ready" { model.input = "" }
        model.recovered = false
        model.heard = ""
        model.plan = ""
        report(message)
    }
    @objc func clear() { interrupt("Ready") }
    @objc func stop() { interrupt("Stopped") }
    func start(handsFree: Bool = false) {
        if model.guided { beginRehearsal(held:!handsFree); return }
        guard !voice.active, !model.checking else { return }
        guard model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            show()
            report("Run or clear your typed command first")
            return
        }
        guard !model.probing else { report("Checking local speech. Try again shortly."); return }
        ticket = UUID()
        speech.stopSpeaking(at:.immediate)
        startedByKey = !handsFree
        capturedAt = ProcessInfo.processInfo.systemUptime
        voiceTarget = front
        if !model.practice { desktop.capture(voiceTarget) } else { desktop.cancel() }
        panel.orderFrontRegardless()
        model.heard = ""
        model.plan = handsFree ? "Pause or choose Finish" : "Release to run"
        model.samples = Array(repeating:0,count:53)
        voice.begin(handsFree:handsFree)
    }
    @objc func toggle() { if voice.active { voice.release() } else { start(handsFree:true) } }
    @objc func submit() {
        guard !model.guided, !model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        let text = model.input
        model.recovered = false
        model.input = ""
        run(text,pid:front)
    }
    @objc func help() { guard !model.guided else { return }; show(); drawer(.guide) }
    func run(_ text:String,pid:pid_t,fromVoice:Bool = false) {
        if Command.parse(text) == .stop { stop(); return }
        guard !model.guided else { return }
        speech.stopSpeaking(at:.immediate)
        cancelCheck()
        if !fromVoice { desktop.cancel() }
        voice.cancel()
        let id = UUID()
        ticket = id
        model.heard = text
        guard let command = Command.parse(text) else {
            model.plan = "No action"
            report("Unknown command · try Commands")
            return
        }
        model.plan = command.plan
        if model.practice {
            desktop.cancel()
            report("Recognised in practice. Nothing ran.")
            return
        }
        switch command {
        case .draft(let phrase):
            guard draft.append(phrase) else { report("Draft full · copy before quitting"); return }
            showDraft()
            report("Draft · \(draft.text.count) characters")
        case .showDraft: showDraft(); report("Draft open · temporary")
        case .hideDraft: drawer(nil); report("Draft hidden")
        case .undoDraft, .redoDraft:
            if command == .undoDraft { draft.undo() } else { draft.redo() }
            showDraft()
            report("Draft · \(draft.text.count) characters")
        case .readDraft:
            guard !draft.text.isEmpty else { report("Draft empty"); return }
            speech.speak(AVSpeechUtterance(string:draft.text))
            report("Reading requested · choose Stop to cancel")
        case .stop: stop()
        case .clear: clear()
        case .help: help(); report("Commands open")
        case .time: report(DateFormatter.localizedString(from:Date(),dateStyle:.none,timeStyle:.short))
        case .front: report(NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown app")
        default:
            if fromVoice && ProcessInfo.processInfo.systemUptime - capturedAt >= 24 {
                if case .launch = command { /* Explicit app names have no document lease. */ }
                else {
                    voice.review(text)
                    report("Focus the document again, then press Run")
                    return
                }
            }
            if !fromVoice {
                if case .launch = command { /* No AX access needed. */ }
                else { desktop.capture(pid) }
            }
            report("Pending · choose Stop to cancel")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
                guard self.ticket == id else { return }
                if case .launch(let name) = command {
                    let path = name == "Finder" ? "/System/Library/CoreServices/Finder.app" : name == "Safari" ? "/Applications/Safari.app" : "/System/Applications/\(name).app"
                    NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:path),configuration:.init()) { app,_ in
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) {
                            guard id == self.ticket else { return }
                            self.report(app?.processIdentifier == self.front ? "\(name) is in front" : "Could not verify \(name)")
                        }
                    }
                } else {
                    self.desktop.execute(command,pid:pid) { message in
                        if id == self.ticket { self.report(message) }
                    }
                }
            }
        }
    }
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { App() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
