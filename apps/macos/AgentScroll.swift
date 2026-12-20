import AppKit
import Carbon

/// One bounded AX write. A missing proof after dispatch never authorises replay.
@MainActor enum AgentScroll {
    private struct Sample {
        let bar:AXUIElement
        let frame:CGRect
        let value:Double
        let document:AXUIElement?
        let extent:Double?
    }

    private static func destination(_ direction:String, _ amount:AgentStep.Argument,
                                    value:Double, extent:Double?) -> Double? {
        guard (0...1).contains(value), ["up","down","left","right"].contains(direction) else { return nil }
        let target:Double
        switch amount {
        case .word("top") where direction == "up": target = 0
        case .word("bottom") where direction == "down": target = 1
        case .number(let points):
            guard (1...4096).contains(points), let extent, extent.isFinite, extent > 0 else { return nil }
            let sign = direction == "up" || direction == "left" ? -1.0 : 1.0
            target = min(1,max(0,value + sign * Double(points) / extent))
        default: return nil
        }
        return target == value ? nil : target
    }

    private static func sample(_ node:AXUIElement, origin:AppIdentity, onset:GuideOnset,
                               binding:ScreenBinding, vertical:Bool, measure:Bool) throws -> Sample? {
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.006)
        let window = onset.focus.window
        let key = vertical ? "AXVerticalScrollBar" : "AXHorizontalScrollBar"
        let axis = vertical ? "AXVerticalOrientation" : "AXHorizontalOrientation"
        guard try onset.matches(tree), try tree.sheetFree(window),
              try tree.frame(window)?.integral == binding.window.bounds.integral,
              try tree.owned(node), try tree.text(node,"AXRole") == "AXScrollArea",
              try tree.related(node,"AXWindow") == window, try tree.containerEnabled(node),
              try !tree.flag(node,"AXBusy"), try !tree.flag(node,"AXHidden"),
              let frame = try tree.frame(node),
              LearningScreen.guideFrame(origin:origin,id:binding.window.id,bounds:binding.window.bounds,rect:frame) != nil,
              let bar = try tree.related(node,key), try tree.owned(bar),
              try tree.parent(bar) == node, try tree.related(bar,"AXWindow") == window,
              try tree.text(bar,"AXRole") == "AXScrollBar", try tree.text(bar,"AXOrientation") == axis,
              try !tree.flag(bar,"AXHidden"), try !tree.flag(bar,"AXBusy"), try tree.containerEnabled(bar),
              try tree.writable(bar) else { return nil }

        // A nested scroller under the same point belongs to a different target.
        let app = AXUIElementCreateApplication(origin.pid)
        try tree.prepare(app)
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(frame.midX),Float(frame.midY),&hit) == .success,
              var cursor = hit else { return nil }
        var found = false
        for _ in 0..<32 {
            guard try tree.owned(cursor), let role = try tree.text(cursor,"AXRole"),
                  !role.contains("Secure"), !role.contains("Web"), !role.contains("Dialog"),
                  !["AXSheet","AXMenu","AXSystemDialog"].contains(role),
                  try tree.text(cursor,"AXSubrole")?.contains("Secure") != true,
                  try tree.text(cursor,"AXDOMTag") == nil, try !tree.flag(cursor,"AXHidden"),
                  try !tree.flag(cursor,"AXModal") else { return nil }
            if cursor == window { break }
            if role == "AXScrollArea" && !found {
                guard cursor == node else { return nil }
                found = true
            }
            guard let parent = try tree.parent(cursor) else { return nil }
            cursor = parent
        }
        guard found, cursor == window else { return nil }

        var document:AXUIElement?
        var extent:Double?
        if measure {
            // AXValue is normalised. Never guess a point conversion from the viewport alone.
            guard let contents = try tree.attribute(node,"AXContents") as? [AnyObject],
                  contents.count == 1, let raw = contents.first, CFGetTypeID(raw) == AXUIElementGetTypeID()
            else { return nil }
            let content = raw as! AXUIElement
            guard try tree.owned(content),
                  try tree.parent(content) == node, try tree.related(content,"AXWindow") == window,
                  let rect = try tree.frame(content), rect.intersects(frame) else { return nil }
            document = content
            extent = vertical ? rect.height - frame.height : rect.width - frame.width
        }
        guard try tree.related(node,key) == bar, try tree.frame(node) == frame,
              try onset.matches(tree), try tree.sheetFree(window),
              let value = try tree.position(bar), (0...1).contains(value) else { return nil }
        return Sample(bar:bar,frame:frame,value:value,document:document,extent:extent)
    }

    static func perform(_ step:AgentStep,node:AXUIElement,origin:AppIdentity,onset:GuideOnset,
                        binding:ScreenBinding,current:@MainActor () -> Bool) async -> Bool? {
        guard step.op == .scroll, step.arguments.count == 3, step.target != nil,
              case .word(let direction) = step.arguments[1], onset.pid == origin.pid,
              onset.focus.area == nil, origin.pid != getpid(), !DirectControl.isProtected(origin.bundle)
        else { return nil }
        let vertical = direction == "up" || direction == "down"
        let measure = step.arguments[2] != .word("top") && step.arguments[2] != .word("bottom")
        func live() -> Bool {
            !Task.isCancelled && current() && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
                MacWorkspace().active == origin && binding.isCurrent(for:origin.pid)
        }
        func read() -> Sample? {
            try? sample(node,origin:origin,onset:onset,binding:binding,vertical:vertical,measure:measure)
        }
        guard live(), let before = read(),
              let target = destination(direction,step.arguments[2],value:before.value,extent:before.extent),
              live() else { return nil }
        let status = AXUIElementSetAttributeValue(before.bar,"AXValue" as CFString,NSNumber(value:target))
        guard status == .success else { return false }
        for _ in 0..<4 {
            do { try await Task.sleep(for:.milliseconds(45)) } catch { return false }
            guard live(), let after = read(), after.bar == before.bar, after.frame == before.frame,
                  after.document == before.document, after.extent == before.extent, live() else { return false }
            let tolerance = min(abs(target-before.value)/2,0.5 / (before.extent ?? 1000))
            if abs(after.value-target) <= tolerance { return true }
        }
        return false
    }

    static func check() {
        precondition(destination("up",.word("top"),value:0.7,extent:nil) == 0)
        precondition(destination("down",.word("bottom"),value:0.4,extent:nil) == 1)
        precondition(destination("left",.number(50),value:0.5,extent:200) == 0.25)
        precondition(destination("right",.number(200),value:0.5,extent:200) == 1)
        precondition(destination("down",.number(10),value:0.5,extent:nil) == nil)
        precondition(destination("up",.word("top"),value:0,extent:nil) == nil)
        precondition(destination("left",.word("bottom"),value:0.3,extent:nil) == nil)
        precondition(destination("down",.number(20),value:.nan,extent:100) == nil)
    }
}
