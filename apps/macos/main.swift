import Cocoa
import AVFoundation

final class Strip: NSPanel {
    override var canBecomeKey: Bool { true }
}
@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { stop() }
    let voice = Voice(), desktop = Desktop()
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let panel = Strip(contentRect:NSRect(x:0,y:0,width:564,height:335),styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
    let heard = NSTextField(labelWithString:"Try “draft Hello Nunik”")
    let plan = NSTextField(labelWithString:"One command at a time")
    let state = NSTextField(labelWithString:"Ready")
    let input = NSTextField()
    let talk = NSButton()
    var draft = Draft()
    let speech = AVSpeechSynthesizer()
    let draftPanel = Strip(contentRect:NSRect(x:0,y:0,width:564,height:275),styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
    let preview = NSTextView()
    let undoButton = NSButton(), redoButton = NSButton(), copyButton = NSButton()
    var ticket = UUID()
    var capturedAt: TimeInterval = 0
    var startedByKey = false
    var voiceTarget: pid_t = 0
    var front: pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1 }
    func applicationDidFinishLaunching(_ note: Notification) {
        item.button?.title = "◯ Proxa"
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
        let view = panel.contentView!
        func place(_ control: NSControl,_ x:Int,_ y:Int,_ width:Int,_ height:Int) {
            control.frame = NSRect(x:x,y:y,width:width,height:height)
            view.addSubview(control)
        }
        for (i,pair) in [("Heard",heard),("Plan",plan),("Status",state)].enumerated() {
            let label = NSTextField(labelWithString:pair.0)
            label.font = .systemFont(ofSize:15,weight:.medium)
            label.textColor = .secondaryLabelColor
            place(label,20,293-i*36,74,23)
            let line = pair.1
            line.font = .systemFont(ofSize:20,weight:i == 2 ? .semibold : .regular)
            line.lineBreakMode = .byTruncatingTail
            line.setAccessibilityLabel(pair.0)
            place(line,98,290-i*36,447,29)
        }
        input.placeholderString = "Type a command"
        input.font = .systemFont(ofSize:20)
        input.setAccessibilityLabel("Command")
        input.target = self
        input.action = #selector(submit)
        place(input,20,158,426,44)
        func button(_ text:String,_ action:Selector,_ x:Int,_ y:Int,_ width:Int,_ b:NSButton = NSButton()) {
            b.title = text
            b.target = self
            b.action = action
            b.bezelStyle = .regularSquare
            b.font = .systemFont(ofSize:16,weight:.medium)
            place(b,x,y,width,44)
        }
        button("Run",#selector(submit),454,158,90)
        button("Listen",#selector(toggle),20,104,151,talk)
        button("Stop   ⌥ Esc",#selector(stop),179,104,190)
        button("Commands",#selector(help),377,104,167)
        button("Enable voice",#selector(enable),20,50,151)
        button("Accessibility",#selector(access),179,50,190)
        button("Clear captions",#selector(clear),377,50,167)
        let hint = NSTextField(labelWithString:"Hold ⌥ Space to talk, or choose Listen then Finish.")
        hint.font = .systemFont(ofSize:15)
        place(hint,20,13,524,24)
        voice.report = { [weak self] in self?.report($0) }
        voice.caption = { [weak self] in self?.heard.stringValue = $0 }
        voice.review = { [weak self] text in
            guard let self else { return }
            self.desktop.cancel()
            self.input.stringValue = text
            self.plan.stringValue = "Check text before running"
            self.show()
        }
        voice.execute = { [weak self] text in
            guard let self else { return }
            if Command.parse(text) == .stop { self.stop(); return }
            self.run(text,pid:self.voiceTarget,fromVoice:true)
        }
        let failed = installKeys { [weak self] id,down in
            guard let self else { return }
            if id == 2 { if down { self.stop() } }
            else if down { self.start() } else if self.startedByKey { self.voice.release() }
        }
        if !failed.isEmpty { hint.stringValue = "Unavailable: " + failed.map { $0 == 1 ? "⌥ Space" : "⌥ Esc" }.joined(separator:", ") + ". Use the buttons." }
        configureDraft()
        panel.center()
        show()
        if CommandLine.arguments.contains("--smoke") {
            voice.review("open TextEdit")
            precondition(input.stringValue == "open TextEdit" && plan.stringValue == "Check text before running")
            voice.execute("stop")
            precondition(input.stringValue.isEmpty && state.stringValue == "Stopped")
            capturedAt = ProcessInfo.processInfo.systemUptime - 26
            voice.execute("type late")
            precondition(input.stringValue == "type late")
            stop()
            run("time",pid:front)
            precondition(panel.isVisible && plan.stringValue == "Read the local time")
            run("draft Hello Nunik",pid:front)
            run("new line",pid:front)
            run("draft press send",pid:front)
            precondition(preview.string == "Hello Nunik\npress send" && draftPanel.isVisible)
            run("undo draft",pid:front)
            precondition(preview.string == "Hello Nunik\n")
            run("redo draft",pid:front)
            precondition(preview.string == "Hello Nunik\npress send")
            run("open TextEdit",pid:front)
            stop()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            precondition(state.stringValue == "Stopped" && !voice.active)
            precondition(!draftPanel.isVisible && draft.text == "Hello Nunik\npress send")
            print("Strip, draft, undo, redo and stop passed")
            quit()
        }
    }
    func configureDraft() {
        draftPanel.title = "Local draft  ·  Discarded on quit"
        draftPanel.isReleasedWhenClosed = false
        draftPanel.level = .floating
        draftPanel.hidesOnDeactivate = false
        draftPanel.delegate = self
        draftPanel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        let scroll = NSScrollView(frame:NSRect(x:14,y:70,width:536,height:190))
        scroll.hasVerticalScroller = true
        preview.isEditable = false
        preview.isSelectable = true
        preview.isRichText = false
        preview.isVerticallyResizable = true
        preview.autoresizingMask = [.width]
        preview.frame = NSRect(origin:.zero,size:scroll.contentSize)
        preview.textContainer?.widthTracksTextView = true
        preview.textContainerInset = NSSize(width:10,height:10)
        preview.font = .systemFont(ofSize:20)
        preview.setAccessibilityLabel("Draft text")
        scroll.documentView = preview
        draftPanel.contentView?.addSubview(scroll)
        let actions = [(undoButton,"Undo",#selector(undoPhrase)),(redoButton,"Redo",#selector(redoPhrase)),
                       (NSButton(),"Read aloud",#selector(readPhrase)),(copyButton,"Copy",#selector(copyDraft))]
        for (index,entry) in actions.enumerated() {
            let (button,title,action) = entry
            button.title = title
            button.action = action
            button.target = self
            button.bezelStyle = .regularSquare
            button.font = .systemFont(ofSize:16,weight:.medium)
            button.frame = NSRect(x:14+index*136,y:14,width:128,height:44)
            draftPanel.contentView?.addSubview(button)
        }
    }
    @objc func showDraft() {
        preview.string = draft.text
        preview.scrollToEndOfDocument(nil)
        undoButton.isEnabled = draft.canUndo
        redoButton.isEnabled = draft.canRedo
        copyButton.isEnabled = draft.canUndo
        if !draftPanel.isVisible {
            let area = panel.screen?.visibleFrame ?? panel.frame
            let width = draftPanel.frame.width, height = draftPanel.frame.height
            let right = panel.frame.maxX + 8
            let x = right + width <= area.maxX ? right : panel.frame.minX - width - 8
            if x >= area.minX {
                draftPanel.setFrameOrigin(NSPoint(x:x,y:panel.frame.maxY-height))
            } else {
                let y = max(area.minY,min(panel.frame.minY-height-8,area.maxY-panel.frame.height-height-8))
                panel.setFrameOrigin(NSPoint(x:panel.frame.minX,y:y+height+8))
                draftPanel.setFrameOrigin(NSPoint(x:panel.frame.minX,y:y))
            }
            draftPanel.orderFrontRegardless()
        }
    }
    @objc func undoPhrase() { run("undo draft",pid:front) }
    @objc func redoPhrase() { run("redo draft",pid:front) }
    @objc func readPhrase() { run("read draft",pid:front) }
    @objc func copyDraft() {
        guard !draft.text.isEmpty else { return }
        NSPasteboard.general.prepareForNewContents(with:.currentHostOnly)
        report(NSPasteboard.general.setString(draft.text,forType:.string) ? "Copied to system clipboard" : "Copy failed")
    }
    func report(_ message:String) {
        state.stringValue = message
        talk.title = voice.active ? "Finish" : "Listen"
        item.button?.title = voice.active ? "● Proxa" : message == "Stopped" ? "■ Proxa" : "◯ Proxa"
        NSAccessibility.post(element:panel,notification:.announcementRequested,userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.high.rawValue])
    }
    @objc func show() { panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(input) }
    @objc func quit() { desktop.cancel(clearUndo:true); voice.cancel(); NSApp.terminate(nil) }
    @objc func enable() { voice.enable() }
    @objc func access() {
        let ok = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        report(ok ? "Accessibility enabled" : "Allow Proxa in System Settings")
    }
    private func interrupt(_ message: String) {
        ticket = UUID()
        desktop.cancel(clearUndo:true)
        stopHeldShortcut()
        speech.stopSpeaking(at:.immediate)
        voice.cancel()
        draftPanel.orderOut(nil)
        input.stringValue = ""
        heard.stringValue = ""
        plan.stringValue = ""
        report(message)
    }
    @objc func clear() { interrupt("Ready") }
    @objc func stop() { interrupt("Stopped") }
    func start(handsFree: Bool = false) {
        guard !voice.active else { return }
        ticket = UUID()
        speech.stopSpeaking(at:.immediate)
        startedByKey = !handsFree
        capturedAt = ProcessInfo.processInfo.systemUptime
        voiceTarget = front
        desktop.capture(voiceTarget)
        panel.orderFrontRegardless()
        heard.stringValue = ""
        plan.stringValue = "Release or choose Finish to run"
        voice.begin(handsFree:handsFree)
    }
    @objc func toggle() { if voice.active { voice.release() } else { start(handsFree:true) } }
    @objc func submit() {
        let text = input.stringValue
        input.stringValue = ""
        run(text,pid:front)
    }
    @objc func help() {
        stop()
        let alert = NSAlert()
        alert.messageText = "Local commands"
        alert.informativeText = """
        “Draft Hello Nunik” adds a phrase to a temporary draft. Try “new line”, “undo draft”, “redo draft”, “read draft”, “hide draft” or “show draft”. Copy uses the system clipboard. Quit discards the draft.

        Open or switch to \(Command.apps.values.sorted().joined(separator:", ")).

        In a TextEdit document, try “type Hello”, “undo”, “select all”, “go to start”, “go to end”, “scroll up”, “scroll down”, “scroll to top”, “scroll to bottom”, “press zoom” or “press minimise”.

        Also try “current app”, “time” or “clear captions”. Say “stop”, “wait” or “cancel” while listening. Option Escape cancels pending work. Completed actions remain.
        """
        alert.beginSheetModal(for:panel)
    }
    func run(_ text:String,pid:pid_t,fromVoice:Bool = false) {
        if Command.parse(text) == .stop { stop(); return }
        speech.stopSpeaking(at:.immediate)
        if !fromVoice { desktop.cancel() }
        voice.cancel()
        let id = UUID()
        ticket = id
        heard.stringValue = text
        guard let command = Command.parse(text) else {
            plan.stringValue = "No action"
            report("Unknown command · try Commands")
            return
        }
        plan.stringValue = command.plan
        switch command {
        case .draft(let phrase):
            guard draft.append(phrase) else { report("Draft full · copy before quitting"); return }
            showDraft()
            report("Draft · \(draft.text.count) characters")
        case .showDraft: showDraft(); report("Draft open · temporary")
        case .hideDraft: draftPanel.orderOut(nil); report("Draft hidden")
        case .undoDraft, .redoDraft:
            if command == .undoDraft { draft.undo() } else { draft.redo() }
            showDraft()
            report("Draft · \(draft.text.count) characters")
        case .readDraft:
            guard !draft.text.isEmpty else { report("Draft empty"); return }
            speech.speak(AVSpeechUtterance(string:draft.text))
            report("Read requested · ⌥ Esc to stop")
        case .stop: stop()
        case .clear: clear()
        case .help: help()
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
            report("Pending · ⌥ Esc to cancel")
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
