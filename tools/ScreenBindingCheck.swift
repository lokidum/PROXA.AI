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
        let rect = CGRect(x:primary.visible.midX-100,y:primary.visible.midY-50,width:200,height:100).integral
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
        print("Distinct backing scales: \(Set(displays.map(\.scale)).count)")
        print("Window Server passed on \(displays.count) display(s). Same-ID moves and resizes rejected.")
    }
}
