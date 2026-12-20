import AppKit

// A disposable window with no data, network, actions or microphone.
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect:NSRect(x:0,y:0,width:520,height:200),
                      styleMask:[.titled,.closable],backing:.buffered,defer:false)
window.title = "Proxa control test"
window.center()
let field = NSTextField(frame:NSRect(x:20,y:130,width:480,height:32))
field.stringValue = "Fictional example"
window.contentView?.addSubview(field)
for (i,name) in ["Crop","Volume","Rotate"].enumerated() {
    let button = NSButton(title:name,target:nil,action:nil)
    button.frame = NSRect(x:20+i*160,y:50,width:150,height:48)
    window.contentView?.addSubview(button)
}
window.makeKeyAndOrderFront(nil)
window.makeFirstResponder(field)
app.activate(ignoringOtherApps:true)
let staleTrial = CommandLine.arguments.contains("--speech-stale")
let speech = staleTrial || CommandLine.arguments.contains("--speech")
let synchronised = speech || CommandLine.arguments.contains("--wait-for-hit")
if synchronised {
    let folder = Bundle.main.bundleURL.deletingLastPathComponent()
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
    watch(signal,selection:NSRange(location:3,length:4))
    if staleTrial { watch(second,selection:NSRange(location:9,length:3)) }
}
DispatchQueue.main.asyncAfter(deadline:.now()+8) {
    guard !synchronised else { return }
    field.currentEditor()?.selectedRange = NSRange(location:3,length:4)
}
DispatchQueue.main.asyncAfter(deadline:.now()+(synchronised ? 45 : 18)) { app.terminate(nil) }
app.run()
