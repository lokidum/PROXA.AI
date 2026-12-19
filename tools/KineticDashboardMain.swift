#if DEBUG
import AppKit
import SwiftUI

/// Standalone preview executable. Link only WaveMark and the design system.
@MainActor @main struct KineticDashboard {
    private final class Delegate: NSObject, NSApplicationDelegate {
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = Delegate()
        app.delegate = delegate
        let check = CommandLine.arguments.contains("--smoke")
        app.setActivationPolicy(check ? .accessory : .regular)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:920,height:704),
                              styleMask:[.titled,.closable,.resizable,.miniaturizable],
                              backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.title = "Proxa activity preview"
        window.appearance = NSAppearance(named:.darkAqua)
        var state: ProxaState?
        var playing = false
        let dashboard = ProxaStateDashboardView(inspectState:check ? { mark, active in
            state = mark
            playing = active
        } : nil)
        let host = NSHostingView(rootView:dashboard)
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width:670,height:470)
        if check {
            window.ignoresMouseEvents = true
            window.setFrameOrigin(NSPoint(x:(NSScreen.screens.map { $0.frame.maxX }.max() ?? 0)+100,y:0))
            window.orderFrontRegardless()
            func settle() { RunLoop.current.run(until:Date().addingTimeInterval(0.15)) }
            func key(_ char:String) {
                guard let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
                    timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                    context:nil,characters:char,charactersIgnoringModifiers:char,isARepeat:false,keyCode:0),
                    window.performKeyEquivalent(with:e) else { fatalError("Shortcut failed " + char) }
                settle()
            }
            settle()
            precondition(state == .idle && !playing)
            for (char, expected) in zip("1234567890-=",ProxaState.allCases) {
                key(String(char))
                precondition(state == expected && !playing)
            }
            key("p")
            precondition(playing && state == .idle)
            key("p")
            precondition(!playing)
            settle()
            if let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                host.cacheDisplay(in:host.bounds,to:rep)
                if let path = CommandLine.arguments.dropFirst().drop(while: { $0 != "--snapshot" }).dropFirst().first {
                    try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path),options:.withoutOverwriting)
                }
            }
            print("All 12 state shortcuts and sequence start and stop passed.")
            return
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        app.activate()
        withExtendedLifetime((delegate,window)) { app.run() }
    }
}
#endif
