import AppKit

// A disposable window with fictional data and no network or microphone.
let agent = CommandLine.arguments.contains("--agent-fixture")
let folder = Bundle.main.bundleURL.deletingLastPathComponent()

@MainActor final class FixtureActions: NSObject {
    private var count = 0
    private var nextFocus = 1
    private var retired: NSButton?
    private let counter: URL

    init(in folder: URL) {
        counter = folder.appendingPathComponent("count-\(getpid())")
        super.init()
        record()
    }

    private func record() {
        do { try Data(String(count).utf8).write(to:counter,options:.atomic) }
        catch { exit(10) }
    }

    @objc private func pressed(_ sender:NSButton) {
        count += 1
        record()
        sender.title = "Forward"
    }

    func install(in view:NSView, first:NSTextField) {
        let other = NSTextField(frame:NSRect(x:270,y:130,width:230,height:32))
        other.stringValue = "Second example"
        view.addSubview(other)
        _ = Timer.scheduledTimer(withTimeInterval:0.015,repeats:true) { timer in
            MainActor.assumeIsolated {
                let index = self.nextFocus
                let request = folder.appendingPathComponent("focus-\(index)-\(getpid())")
                guard FileManager.default.fileExists(atPath:request.path),
                      let window = view.window, window.isKeyWindow, NSApp.isActive else { return }
                let (from,to) = index.isMultiple(of:2) ? (other,first) : (first,other)
                guard let previous = from.currentEditor(), window.firstResponder === previous,
                      window.makeFirstResponder(to), let editor = to.currentEditor(),
                      window.firstResponder === editor, from.currentEditor() == nil,
                      window.isKeyWindow, NSApp.isActive else { exit(12) }
                let ack = folder.appendingPathComponent("focused-\(index)-\(getpid())")
                do { try Data().write(to:ack,options:.withoutOverwriting) }
                catch { exit(13) }
                self.nextFocus += 1
                if index == 100 { timer.invalidate() }
            }
        }

        let button = NSButton(title:"Back",target:self,action:#selector(pressed(_:)))
        button.frame = NSRect(x:180,y:50,width:150,height:48)
        view.addSubview(button)
        let request = folder.appendingPathComponent("replace-\(getpid())")
        let ack = folder.appendingPathComponent("replaced-\(getpid())")
        _ = Timer.scheduledTimer(withTimeInterval:0.04,repeats:true) { timer in
            MainActor.assumeIsolated {
                guard FileManager.default.fileExists(atPath:request.path) else { return }
                timer.invalidate()
                let replacement = NSButton(title:"Back",target:self,action:#selector(self.pressed(_:)))
                replacement.frame = button.frame
                self.retired = button // Keep the old AX identity alive to expose stale dispatch.
                view.replaceSubview(button,with:replacement)
                view.layoutSubtreeIfNeeded()
                do { try Data().write(to:ack,options:.withoutOverwriting) }
                catch { exit(11) }
            }
        }
    }
}
let actions = MainActor.assumeIsolated { agent ? FixtureActions(in:folder) : nil }
let app = NSApplication.shared
app.setActivationPolicy(.regular)
if agent {
    let bar = NSMenu()
    let main = NSMenuItem(title:"Fixture",action:nil,keyEquivalent:"")
    main.submenu = NSMenu(title:"Fixture")
    bar.addItem(main)
    app.mainMenu = bar
}
let window = NSWindow(contentRect:NSRect(x:0,y:0,width:520,height:200),
                      styleMask:agent ? [.titled,.closable,.resizable] : [.titled,.closable],backing:.buffered,defer:false)
window.title = "Proxa control test"
window.center()
let field = NSTextField(frame:NSRect(x:20,y:130,width:agent ? 230 : 480,height:32))
field.stringValue = "Fictional example"
window.contentView?.addSubview(field)
if let actions, let view = window.contentView {
    MainActor.assumeIsolated { actions.install(in:view,first:field) }
} else {
    for (i,name) in ["Crop","Volume","Rotate"].enumerated() {
        let button = NSButton(title:name,target:nil,action:nil)
        button.frame = NSRect(x:20+i*160,y:50,width:150,height:48)
        window.contentView?.addSubview(button)
    }
}
window.makeKeyAndOrderFront(nil)
window.makeFirstResponder(field)
app.activate(ignoringOtherApps:true)
let staleTrial = CommandLine.arguments.contains("--speech-stale")
let speech = staleTrial || CommandLine.arguments.contains("--speech")
let synchronised = agent || speech || CommandLine.arguments.contains("--wait-for-hit")
if synchronised {
    let signal = folder.appendingPathComponent("selection-\(getpid())")
    let second = folder.appendingPathComponent("after-arrival-\(getpid())")
    if !speech {
        let ready = folder.appendingPathComponent("ready-\(getpid())")
        _ = Timer.scheduledTimer(withTimeInterval:0.05,repeats:true) { timer in
            MainActor.assumeIsolated {
                guard app.isActive, window.isKeyWindow, field.currentEditor() != nil else { return }
                try? Data().write(to:ready,options:.atomic)
                timer.invalidate()
            }
        }
    }
    func watch(_ file:URL, selection:NSRange) {
        _ = Timer.scheduledTimer(withTimeInterval:0.04,repeats:true) { timer in
            MainActor.assumeIsolated {
                guard FileManager.default.fileExists(atPath:file.path),
                      let editor = field.currentEditor() else { return }
                editor.selectedRange = selection
                timer.invalidate()
            }
        }
    }
    if !agent { watch(signal,selection:NSRange(location:3,length:4)) }
    if staleTrial { watch(second,selection:NSRange(location:9,length:3)) }
}
DispatchQueue.main.asyncAfter(deadline:.now()+8) {
    guard !synchronised else { return }
    field.currentEditor()?.selectedRange = NSRange(location:3,length:4)
}
DispatchQueue.main.asyncAfter(deadline:.now()+(agent ? 120 : synchronised ? 45 : 18)) { app.terminate(nil) }
app.run()
