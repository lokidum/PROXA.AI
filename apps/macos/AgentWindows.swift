import AppKit
import Carbon

/// Changes only the pinned, focused standard window. An uncertain AX write is
/// never repeated or rolled back against a potentially different window.
@MainActor final class AgentWindows {
    private struct Restore {
        let origin: AppIdentity
        let handle: AXUIElement
        let displays: [ScreenBinding.Display]
        let result: ScreenBinding.Window
        let before: CGRect
    }
    private var restore: Restore?
    private var ticket = UUID()
    private var busy = false
    /// True only while a minimise or full screen step runs. Those two change nothing in the window's content.
    private var viewOnlyNow = false

    func clear() {
        ticket = UUID()
        restore = nil
    }

    func canUndo(origin:AppIdentity,binding:ScreenBinding) -> Bool {
        guard !busy, let saved = restore, saved.origin == origin,
              saved.result == binding.window, saved.displays == binding.displays,
              binding.isCurrent(for:origin.pid), let onset = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(22))),
              onset.focus.window == saved.handle else { return false }
        return pinned(origin,binding,onset,handle:saved.handle) == saved.result.bounds
    }

    private func reader(_ pid:pid_t) -> BrowserManual.LiveTree {
        .init(pid:pid,deadline:.now.advanced(by:.milliseconds(35)),timeout:0.005)
    }

    private func pinned(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset,
                        handle:AXUIElement,full:Bool = false) -> CGRect? {
        guard !Task.isCancelled, onset.pid == origin.pid, onset.focus.window == handle,
              origin.pid != getpid(), LearningScreen.allowed(origin,viewOnly:viewOnlyNow), AXIsProcessTrusted(),
              !IsSecureEventInputEnabled(), MacWorkspace().active == origin,
              binding.displays == ScreenBinding.currentDisplays() else { return nil }
        let tree = reader(origin.pid)
        do {
            guard try tree.owned(handle), try tree.text(handle,"AXRole") == "AXWindow",
                  try tree.sheetFree(handle), try !tree.flag(handle,"AXHidden"), try !tree.flag(handle,"AXBusy"),
                  try tree.flag(handle,"AXFullScreen") == full, try tree.containerEnabled(handle),
                  let frame = try tree.frame(handle), try onset.matches(tree),
                  // Gate, not confirmed: moving or sizing a browser window reads no page text, and agent window
                  // choice is on the shared gate. The stamp proves the same page is still in front.
                  try GuideOnset.stamp(tree,focus:onset.focus) == onset.pageStamp,
                  onset.focus.area == nil || onset.pageStamp != nil,
                  LearningScreen.frontWindowSnapshot(origin.pid) == .init(id:binding.window.id,bounds:frame),
                  ContinuousClock.now < tree.deadline else { return nil }
            return frame
        } catch { return nil }
    }

    private func writable(_ handle:AXUIElement,_ key:String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementSetMessagingTimeout(handle,0.008) == .success &&
            AXUIElementIsAttributeSettable(handle,key as CFString,&settable) == .success && settable.boolValue
    }

    private func zoomButton(_ handle:AXUIElement,pid:pid_t,bounds:CGRect) -> AXUIElement? {
        let tree = reader(pid)
        do {
            guard let button = try tree.related(handle,"AXZoomButton"), try tree.owned(button),
                  try tree.parent(button) == handle, try tree.text(button,"AXRole") == "AXButton",
                  try tree.text(button,"AXSubrole") == "AXZoomButton", try tree.flag(button,"AXEnabled"),
                  try !tree.flag(button,"AXHidden"), let rect = try tree.frame(button),
                  WindowNumbers.validFrame(rect), bounds.contains(rect) else { return nil }
            return button
        } catch { return nil }
    }

    func perform(_ step:AgentStep, origin:AppIdentity, binding:ScreenBinding, onset:GuideOnset,
                 current:@MainActor () -> Bool) async -> Bool? {
        guard !busy, current(), binding.isCurrent(for:origin.pid) else { return nil }
        viewOnlyNow = step.op == .minimise || step.op == .fullScreen
        defer { viewOnlyNow = false }
        let before = binding.window.bounds
        let tree = reader(origin.pid)
        // "Exit full screen" is the one step that starts from a window already in full screen.
        let leaving = step.op == .fullScreen && step.arguments == [.word("exit")]
        guard let handle = try? tree.focused().window, handle == onset.focus.window,
              pinned(origin,binding,onset,handle:handle,full:leaving) == before else { return nil }
        let action = ticket
        func valid() -> Bool { ticket == action && !Task.isCancelled && current() }
        func matches(_ frame:CGRect) -> Bool {
            valid() && pinned(origin,binding,onset,handle:handle) == frame && valid()
        }
        let goal: CGRect?
        switch step.op {
        case .undo:
            guard canUndo(origin:origin,binding:binding), let saved = restore,
                  saved.handle == handle else { return nil }
            goal = saved.before
        case .moveWindow, .resizeWindow, .moveToDisplay:
            guard let target = AgentGeometry.destination(for:step,in:binding) else { return nil }
            goal = target
        case .zoomWindow:
            // A modern green button can enter full screen. Never press it
            // as a substitute for a missing dedicated zoom control.
            if zoomButton(handle,pid:origin.pid,bounds:before) != nil { goal = nil }
            else {
                guard let target = AgentGeometry.destination(for:step,in:binding) else { return nil }
                goal = target
            }
        case .minimise, .fullScreen: goal = nil
        default: return nil
        }

        busy = true
        defer { busy = false }
        if let goal {
            guard goal.origin == before.origin || writable(handle,"AXPosition"),
                  goal.size == before.size || writable(handle,"AXSize") else { return nil }
            var prior = before
            for next in AgentGeometry.stages(from:before,to:goal) {
                let moving = prior.origin != next.origin
                let key = moving ? "AXPosition" : "AXSize"
                var point = next.origin
                var size = next.size
                let value = moving ? AXValueCreate(.cgPoint,&point) : AXValueCreate(.cgSize,&size)
                guard let value, writable(handle,key), matches(prior) else { return prior == before ? nil : false }
                restore = nil
                guard AXUIElementSetAttributeValue(handle,key as CFString,value) == .success else { return false }
                try? await Task.sleep(for:.milliseconds(65))
                if !matches(next) {
                    guard valid() else { return false }
                    try? await Task.sleep(for:.milliseconds(120))
                    guard matches(next) else { return false }
                }
                prior = next
            }
            if step.op != .undo {
                restore = .init(origin:origin,handle:handle,displays:binding.displays,
                                result:.init(id:binding.window.id,bounds:goal),before:before)
            }
            return true
        }

        if step.op == .zoomWindow {
            guard let button = zoomButton(handle,pid:origin.pid,bounds:before), matches(before),
                  zoomButton(handle,pid:origin.pid,bounds:before) == button, valid() else { return nil }
            restore = nil
            guard AXUIElementPerformAction(button,"AXPress" as CFString) == .success else { return false }
            try? await Task.sleep(for:.milliseconds(400))
            guard valid(), let frame = pinned(origin,binding,onset,handle:handle), frame.size != before.size else { return false }
            try? await Task.sleep(for:.milliseconds(70))
            guard matches(frame) else { return false }
            restore = .init(origin:origin,handle:handle,displays:binding.displays,
                            result:.init(id:binding.window.id,bounds:frame),before:before)
            return true
        }

        if leaving {
            // The window is in full screen. Turn the flag off once, wait for the change, and trust only the
            // window's own flag afterwards. Its number and frame may change while the Space animates.
            guard writable(handle,"AXFullScreen"), (try? reader(origin.pid).flag(handle,"AXFullScreen")) == true,
                  valid(), pinned(origin,binding,onset,handle:handle,full:true) == before, valid() else { return nil }
            restore = nil
            guard AXUIElementSetAttributeValue(handle,"AXFullScreen" as CFString,kCFBooleanFalse) == .success else { return false }
            try? await Task.sleep(for:.milliseconds(1000))
            guard valid(), AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  (try? reader(origin.pid).owned(handle)) == true,
                  (try? reader(origin.pid).flag(handle,"AXFullScreen")) == false else { return false }
            return valid()
        }

        let minimise = step.op == .minimise
        let key = minimise ? "AXMinimized" : "AXFullScreen"
        guard writable(handle,key), (try? reader(origin.pid).attribute(handle,key) as? Bool) == false,
              matches(before) else { return nil }
        restore = nil
        guard AXUIElementSetAttributeValue(handle,key as CFString,kCFBooleanTrue) == .success else { return false }
        try? await Task.sleep(for:.milliseconds(minimise ? 450 : 850))
        guard valid(), AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              (try? reader(origin.pid).owned(handle)) == true,
              (try? reader(origin.pid).flag(handle,key)) == true else { return false }
        if minimise {
            // A minimised window loses focus. Verify its own AX flag and
            // absence from the visible window list, never the new focus.
            guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly],kCGNullWindowID) as? [[String:Any]],
                  !rows.isEmpty, rows.allSatisfy({ row in
                      guard let id = row[kCGWindowNumber as String] as? CGWindowID else { return false }
                      return id != binding.window.id
                  }) else { return false }
            return valid()
        }
        guard let frame = pinned(origin,binding,onset,handle:handle,full:true),
              let top = binding.displays.first?.frame.maxY else { return false }
        return binding.displays.contains { screen in
            frame == CGRect(x:screen.frame.minX,y:top-screen.frame.maxY,width:screen.frame.width,height:screen.frame.height)
        } && valid()
    }
}
