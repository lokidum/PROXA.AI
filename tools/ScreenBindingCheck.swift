import AppKit

/// Exercise Window Server metadata against a disposable panel owned by this
/// process. Never activate the app, read pixels, record audio or post input.
@main struct ScreenBindingCheck {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let displays = ScreenBinding.currentDisplays()
        precondition(ScreenBinding.valid(displays))
        let primary = displays[0]
        let rect = CGRect(x:primary.visible.minX+primary.visible.width*0.3-100,y:primary.visible.midY-50,width:200,height:100).integral
        let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.level = .normal
        panel.isFloatingPanel = false
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.alphaValue = 0.1
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        func sample(_ frame:CGRect) async throws -> ScreenBinding.Window {
            let expected = CGRect(x:frame.minX,y:primary.frame.maxY-frame.maxY,width:frame.width,height:frame.height)
            for _ in 0..<30 {
                if let row = ScreenBinding.frontWindow(getpid()), row.id == UInt32(panel.windowNumber),
                   row.bounds == expected { return row }
                try await Task.sleep(for:.milliseconds(20))
            }
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        let first = try await sample(rect)
        let point = CGPoint(x:rect.midX,y:rect.midY)
        let binding = ScreenBinding(window:first,displays:displays,pointer:point,visible:true)!
        precondition(binding.matches(window:first,displays:ScreenBinding.currentDisplays()))
        for frame in [rect.offsetBy(dx:18,dy:14),rect.insetBy(dx:12,dy:10)] {
            panel.setFrame(frame,display:true)
            let changed = try await sample(frame)
            precondition(changed.id == first.id && !binding.matches(window:changed,displays:ScreenBinding.currentDisplays()))
        }
        for display in displays.dropFirst() {
            let other = CGRect(x:display.visible.midX-100,y:display.visible.midY-50,width:200,height:100).integral
            panel.setFrame(other,display:true)
            let row = try await sample(other)
            precondition(row.id == first.id && !binding.matches(window:row,displays:ScreenBinding.currentDisplays()))
            let pointer = CGPoint(x:other.midX,y:other.midY)
            let rebound = ScreenBinding(window:row,displays:displays,pointer:pointer,visible:true)!
            precondition(rebound.matchesPointer(pointer,visible:true))
            precondition(rebound.matches(window:row,displays:ScreenBinding.currentDisplays()))
        }
        panel.setFrame(rect,display:true)
        let restored = try await sample(rect)
        try await checkOcclusion(panel,window:restored)
        print("Distinct backing scales: \(Set(displays.map(\.scale)).count)")
        print("Window Server passed on \(displays.count) display(s). Same-ID moves and resizes rejected.")
    }
}


extension ScreenBindingCheck {
    /// A narrow panel between two clear endpoints must block the intervening drag.
    /// Only the two disposable test windows are made interactive. No events are sent.
    @MainActor private static func checkOcclusion(_ panel:NSPanel,window:ScreenBinding.Window) async throws {
        let pid = getpid()
        let middle = CGPoint(x:window.bounds.midX,y:window.bounds.midY)
        let start = CGPoint(x:window.bounds.minX+20,y:middle.y)
        let end = CGPoint(x:window.bounds.maxX-20,y:middle.y)
        let rect = CGRect(x:panel.frame.midX-3,y:panel.frame.midY-15,width:6,height:30)
        let strip = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        strip.level = .floating
        strip.hasShadow = false
        strip.alphaValue = 0.4
        strip.hidesOnDeactivate = false
        strip.ignoresMouseEvents = false
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        defer {
            strip.orderOut(nil)
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        }

        func expect(_ stage:String,blocked:Bool,shown:Bool = true) async throws {
            for _ in 0..<30 {
                try Task.checkCancellation()
                let scene = PointerOcclusion.current()
                let expected:CGWindowID? = blocked ? nil : window.id
                if scene.target(start,pid:pid)?.id == window.id,
                   scene.target(end,pid:pid)?.id == window.id,
                   scene.target(middle,pid:pid)?.id == expected,
                   scene.target(start,through:end,pid:pid)?.id == expected,
                   scene.target(end,through:start,pid:pid)?.id == expected,
                   panel.isVisible, strip.isVisible == shown, !strip.isKeyWindow, !panel.isKeyWindow {
                    return
                }
                try await Task.sleep(for:.milliseconds(20))
            }
            throw NSError(domain:"ScreenBindingCheck",code:1,userInfo:[NSLocalizedDescriptionKey:"Window Server did not confirm " + stage])
        }

        try await expect("the unobstructed target",blocked:false,shown:false)
        strip.orderFrontRegardless()
        try await expect("the interactive strip",blocked:true)
        strip.ignoresMouseEvents = true
        try await expect("the click-through strip",blocked:false)
        strip.ignoresMouseEvents = false
        try await expect("the restored interactive strip",blocked:true)
        strip.orderOut(nil)
        try await expect("the unobstructed target after dismissal",blocked:false,shown:false)
        print("Window Server blocked clicks and crossing drags only while the floating strip was interactive.")
    }
}
