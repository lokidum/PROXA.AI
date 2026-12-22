import AppKit
import Carbon

/// Public APIs attest a Space change, not a numbered destination.
@MainActor enum AgentSpace {
    static func perform(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                        current:@MainActor ()->Bool) async -> Bool? {
        guard step.arguments == [.word("next")] || step.arguments == [.word("previous")],
              CGPreflightPostEventAccess(), binding.displays.count == 1 else { return nil }
        let right = step.arguments == [.word("next")]
        let key = CGKeyCode(right ? kVK_RightArrow : kVK_LeftArrow)
        guard let settings = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
                                                       "com.apple.symbolichotkeys" as CFString) as? [String:Any],
              let entry = settings[right ? "81" : "79"] as? [String:Any],entry["enabled"] as? Bool == true,
              let value = entry["value"] as? [String:Any],let parameters = value["parameters"] as? [Int],
              parameters.count == 3, parameters[1] == Int(key), parameters[2] == Int(CGEventFlags.maskControl.rawValue),
              let down = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:false) else { return nil }
        let centre = NSWorkspace.shared.notificationCenter
        var changed = false
        let observer = centre.addObserver(forName:NSWorkspace.activeSpaceDidChangeNotification,object:nil,queue:.main) { _ in
            MainActor.assumeIsolated { changed = true }
        }
        defer { centre.removeObserver(observer) }
        guard current(),binding.isCurrent(for:origin.pid),onset.current(origin),current() else { return nil }
        down.flags = .maskControl
        up.flags = .maskControl
        down.postTracked(tap:.cghidEventTap)
        up.postTracked(tap:.cghidEventTap)
        for _ in 0..<12 {
            do { try await Task.sleep(for:.milliseconds(100)) } catch { return false }
            if changed && binding.displays == ScreenBinding.currentDisplays(),
                let ids = visibleIDs, !ids.contains(binding.window.id) { return true }
        }
        return false
    }

    private static var visibleIDs:Set<CGWindowID>? {
        guard let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]],
              !rows.isEmpty,rows.allSatisfy({ $0[kCGWindowNumber as String] is CGWindowID }) else { return nil }
        return Set(rows.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    }
}
