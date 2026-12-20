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
let speech = CommandLine.arguments.contains("--speech")
if speech {
    let signal = Bundle.main.bundleURL.deletingLastPathComponent()
        .appendingPathComponent("selection-\(getpid())")
    Timer.scheduledTimer(withTimeInterval:0.04,repeats:true) { timer in
        MainActor.assumeIsolated {
            guard FileManager.default.fileExists(atPath:signal.path),
                  let editor = field.currentEditor() else { return }
            editor.selectedRange = NSRange(location:3,length:4)
            timer.invalidate()
        }
    }
}
DispatchQueue.main.asyncAfter(deadline:.now()+8) {
    guard !speech else { return }
    field.currentEditor()?.selectedRange = NSRange(location:3,length:4)
}
DispatchQueue.main.asyncAfter(deadline:.now()+(speech ? 45 : 18)) { app.terminate(nil) }
app.run()
