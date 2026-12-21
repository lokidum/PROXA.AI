import AppKit
import Carbon
import Security

/// A playback command may press one visible native control. No guessed keys,
/// coordinate clicks, document values or retries after a messaging timeout.
enum EditorControls {
    @MainActor static func press(action: EditorTransport, origin: AppIdentity, windowID: CGWindowID,
                                 authorised: @escaping @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        func current() -> Bool {
            !Task.isCancelled && authorised() && AXIsProcessTrusted() && !IsSecureEventInputEnabled()
                && NSEvent.pressedMouseButtons == 0
                && NSEvent.modifierFlags.intersection([.command,.option,.shift,.control]).isEmpty
                && MacWorkspace().active == origin && ContinuousClock.now < deadline
        }
        guard origin.pid > 0, windowID != kCGNullWindowID,
              let editor = EditorTransport.editor(bundle: origin.bundle), current(),
              LearningScreen.frontWindowID(origin.pid) == windowID else { return false }
        let worker = Task.detached(priority: .userInitiated) { () -> Prepared? in
            guard !Task.isCancelled, let target = LaunchTarget.resolve(editor.rawValue),
                  target.bundle == origin.bundle, target.url.path == origin.path,
                  signed(origin, editor: editor), !Task.isCancelled else { return nil }
            let tree = Reader(pid: origin.pid, windowID: windowID, deadline: deadline)
            return try? tree.prepare(target, editor: editor, action: action)
        }
        let prepared = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard let prepared, current(), let app = NSWorkspace.shared.frontmostApplication,
              prepared.target.matches(app), MacWorkspace.identity(app) == origin,
              windowFrame(pid: origin.pid, id: windowID, point: prepared.centre) == prepared.windowFrame,
              ContinuousClock.now < prepared.expiry, current() else { return false }
        // Playback state may flip without a change of AX identity. Recheck the
        // exact labels with a short shared deadline before dispatching once.
        let final = Reader(pid: origin.pid, windowID: windowID,
                           deadline: min(prepared.expiry, .now.advanced(by: .milliseconds(24))), timeout: 0.004)
        guard (try? final.element(AXUIElementCreateApplication(origin.pid),"AXFocusedUIElement")) == prepared.focus,
              (try? final.visibleButton(prepared.button)) == prepared.frame,
              (try? final.labels(prepared.button)) == prepared.labels,
              current(), ContinuousClock.now < final.deadline else { return false }
        return AXUIElementPerformAction(prepared.button, kAXPressAction as CFString) == .success
    }

    /// The same install and signature checks a playback press makes, for a recipe that runs through the agent.
    @MainActor static func installIsGenuine(_ origin:AppIdentity) -> Bool {
        guard let editor = EditorTransport.editor(bundle:origin.bundle), let target = LaunchTarget.resolve(editor.rawValue),
              target.bundle == origin.bundle, target.url.path == origin.path else { return false }
        return signed(origin,editor:editor)
    }

    /// Check the running code independently of the installation on disk.
    static func signedSystemApp(_ origin:AppIdentity) -> Bool {
        origin.name != nil && signed(origin,editor:nil)
    }

    private static func signed(_ origin: AppIdentity, editor: EditorApp?) -> Bool {
        var guest: SecCode?
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var details: CFDictionary?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: origin.pid)] as CFDictionary
        let rule = editor == .capcut || editor == .premiere ? "anchor apple generic" : "anchor apple"
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecCodeCheckValidity(guest, [], requirement) == errSecSuccess,
              SecCodeCopyStaticCode(guest, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess,
              let info = details as? [String: Any], info[kSecCodeInfoIdentifier as String] as? String == origin.bundle
        else { return false }
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        switch editor {
        case .capcut: return team == "22MMUN2RN5"
        case .premiere: return team == "JQ525L2MZD"
        case .finalCut, .iMovie, nil: return true
        case .resolve: return false
        }
    }

    /// A different document or a floating window covering the button invalidates the request.
    static func windowFrame(pid: pid_t, id: CGWindowID, point: CGPoint? = nil) -> CGRect? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String:Any]] else { return nil }
        for row in windows where (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 {
            guard let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
            if row[kCGWindowOwnerPID as String] as? pid_t == pid,
               row[kCGWindowLayer as String] as? Int == 0 {
                return row[kCGWindowNumber as String] as? CGWindowID == id ? rect.integral : nil
            }
            if let point, rect.contains(point) { return nil }
        }
        return nil
    }

    /// The worker hands over an immutable AX reference once and never uses it again.
    private struct Prepared: @unchecked Sendable {
        let target: LaunchTarget
        let button: AXUIElement
        let focus: AXUIElement
        let frame: CGRect
        let labels: [String]
        let centre: CGPoint
        let windowFrame: CGRect
        let expiry: ContinuousClock.Instant
    }

    private struct Reader: TransportStrip.Tree {
        typealias Node = AXUIElement
        typealias Failure = TransportStrip.Failure
        let pid: pid_t
        let windowID: CGWindowID
        let deadline: ContinuousClock.Instant

        var timeout: Float = 0.015

        func check(_ node: Node) throws {
            try Task.checkCancellation()
            var owner: pid_t = 0
            guard ContinuousClock.now < deadline, !IsSecureEventInputEnabled(),
                  AXUIElementGetPid(node, &owner) == .success, owner == pid,
                  AXUIElementSetMessagingTimeout(node, timeout) == .success else { throw Failure.unsafe }
        }

        func value(_ node: Node, _ key: String) throws -> CFTypeRef? {
            try check(node)
            var result: CFTypeRef?
            switch AXUIElementCopyAttributeValue(node, key as CFString, &result) {
            case .success: return result
            case .attributeUnsupported, .noValue: return nil
            default: throw Failure.unsafe
            }
        }

        func element(_ node: Node, _ key: String) throws -> Node {
            guard let raw = try value(node,key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { throw Failure.unsafe }
            let child = raw as! Node
            try check(child)
            return child
        }

        func role(_ node: Node) throws -> String {
            guard let role = try value(node,"AXRole") as? String else { throw Failure.unsafe }
            return role
        }

        func labels(_ node: Node) throws -> [String] {
            try ["AXTitle","AXDescription","AXHelp"].compactMap { key in
                guard let raw = try value(node,key) else { return nil }
                guard let text = raw as? String else { throw Failure.unsafe }
                return text.isEmpty ? nil : text
            }
        }

        func children(_ node: Node, limit: Int) throws -> [Node] {
            try check(node)
            var count = 0
            let key = "AXChildren" as CFString
            switch AXUIElementGetAttributeValueCount(node,key,&count) {
            case .success: break
            case .attributeUnsupported, .noValue: return []
            default: throw Failure.unsafe
            }
            if count == 0 { return [] }
            var raw: CFArray?
            guard count > 0, count <= limit,
                  AXUIElementCopyAttributeValues(node,key,0,count,&raw) == .success,
                  let children = raw as? [Node], children.count == count else { throw Failure.limit }
            return children
        }

        func frame(_ node: Node) throws -> CGRect {
            var point = CGPoint.zero, size = CGSize.zero
            guard let p = try value(node,"AXPosition"), let s = try value(node,"AXSize"),
                  CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
                  AXValueGetValue(p as! AXValue,.cgPoint,&point), AXValueGetValue(s as! AXValue,.cgSize,&size),
                  point.x.isFinite, point.y.isFinite, (1...100_000).contains(size.width),
                  (1...100_000).contains(size.height) else { throw Failure.unsafe }
            return CGRect(origin: point, size: size)
        }

        func visibleButton(_ node: Node) throws -> CGRect? {
            guard try value(node,"AXEnabled") as? Bool == true else { return nil }
            let rect = try frame(node)
            let app = AXUIElementCreateApplication(pid)
            try check(app)
            var hit: Node?
            var actions: CFArray?
            guard AXUIElementCopyElementAtPosition(app,Float(rect.midX),Float(rect.midY),&hit) == .success,
                  AXUIElementCopyActionNames(node,&actions) == .success else { throw Failure.unsafe }
            guard hit == node, (actions as? [String])?.contains("AXPress") == true else { return nil }
            return rect
        }

        private struct Context: Equatable {
            let window: Node
            let focus: Node
            let rect: CGRect
        }

        private func context() throws -> Context {
            let app = AXUIElementCreateApplication(pid)
            let window = try element(app,"AXFocusedWindow")
            let focus = try element(app,"AXFocusedUIElement")
            let rect = try frame(window)
            guard try value(app,"AXFrontmost") as? Bool == true,
                  try value(window,"AXSubrole") as? String == "AXStandardWindow",
                  try value(window,"AXModal") as? Bool == false,
                  try value(focus,"AXSubrole") as? String != "AXSecureTextField",
                  try ["AXWindow","AXGroup","AXButton","AXSplitGroup","AXScrollArea","AXLayoutArea",
                       "AXLayoutItem","AXToolbar","AXTabGroup"].contains(role(focus)),
                  try focus == window || element(focus,"AXWindow") == window,
                  windowFrame(pid: pid,id: windowID) == rect.integral else { throw Failure.unsafe }
            if let sheets = try value(window,"AXSheets"), (sheets as? [Node])?.isEmpty != true { throw Failure.unsafe }
            return Context(window: window,focus: focus,rect: rect)
        }

        func prepare(_ target: LaunchTarget, editor: EditorApp, action: EditorTransport) throws -> Prepared? {
            let initial = try context()
            guard let match = try TransportStrip.find(self,window: initial.window,editor: editor,action: action),
                  initial.rect.contains(match.frame),
                  try context() == initial,
                  try element(match.button,"AXWindow") == initial.window,
                  try role(match.button) == "AXButton",
                  try labels(match.button) == match.labels,
                  try visibleButton(match.button) == match.frame else { return nil }
            try check(match.button)
            return Prepared(target: target,button: match.button,focus: initial.focus,frame: match.frame,labels: match.labels,centre: CGPoint(x: match.frame.midX,y: match.frame.midY),
                            windowFrame: initial.rect.integral,expiry: .now.advanced(by: .milliseconds(70)))
        }
    }
}
