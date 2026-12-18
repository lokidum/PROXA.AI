import Cocoa

func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success else { return nil }
    return value as? T
}
func setAttribute(_ element: AXUIElement, _ key: String, _ value: CFTypeRef) -> Bool {
    AXUIElementSetAttributeValue(element,key as CFString,value) == .success
}

final class Desktop {
    // All AX calls and undo data are confined to this serial queue.
    private let queue = DispatchQueue(label:"co.nunik.proxa.desktop",qos:.userInitiated)
    private var undo: (AXUIElement,Insertion)?
    private struct Target {
        let pid: pid_t
        let app, window, field: AXUIElement
        let state: DocumentState
        let started: TimeInterval
        let token: UUID
    }
    private var target: Target?
    private let gate = CancellationGate()
    func cancellationProbe() -> () -> Bool {
        let token = gate.renew()
        return { [gate] in gate.accepts(token) }
    }
    func cancel(clearUndo: Bool = false) {
        gate.renew()
        queue.async {
            self.target = nil
            if clearUndo { self.undo = nil }
        }
    }
    private func state(_ field: AXUIElement) -> DocumentState? {
        var cf = CFRange()
        guard let count: Int = attribute(field,"AXNumberOfCharacters"),
              let selection: AXValue = attribute(field,"AXSelectedTextRange"),
              AXValueGetValue(selection,.cfRange,&cf) else { return nil }
        return DocumentState(count, NSRange(location:cf.location,length:cf.length))
    }
    private func current(_ pid: pid_t) -> Bool {
        let app = NSWorkspace.shared.frontmostApplication
        return app?.processIdentifier == pid && app?.bundleURL?.path == "/System/Applications/TextEdit.app"
    }
    func capture(_ pid: pid_t) {
        let token = gate.renew()
        let started = ProcessInfo.processInfo.systemUptime
        queue.async {
            self.target = nil
            guard self.gate.accepts(token), self.current(pid), AXIsProcessTrusted() else { return }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app,0.08)
            guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
                  attribute(window,"AXSubrole") as String? == "AXStandardWindow",
                  let field: AXUIElement = attribute(app,"AXFocusedUIElement"),
                  attribute(field,"AXRole") as String? == "AXTextArea",
                  let state = self.state(field), self.gate.accepts(token),
                  ProcessInfo.processInfo.systemUptime - started < 0.4 else { return }
            self.target = Target(pid:pid,app:app,window:window,field:field,state:state,started:started,token:token)
        }
    }
    func execute(_ command: Command, pid: pid_t, completion: @escaping (String)->Void) {
        queue.async {
            let message = self.perform(command,pid:pid)
            DispatchQueue.main.async { completion(message) }
        }
    }
    private func perform(_ command: Command, pid: pid_t) -> String {
        guard AXIsProcessTrusted() else { return "Allow Accessibility first" }
        guard let saved = target, saved.pid == pid else { return "Focus a TextEdit document first" }
        target = nil
        let app = saved.app, window = saved.window, field = saved.field
        func focused(_ expected: DocumentState? = nil) -> Bool {
            guard let active: AXUIElement = attribute(app,"AXFocusedWindow"), CFEqual(window,active),
                  let now: AXUIElement = attribute(app,"AXFocusedUIElement"), CFEqual(field,now),
                  (attribute(window,"AXSheets") as [AXUIElement]? ?? []).isEmpty,
                  state(field) == (expected ?? saved.state), current(pid),
                  ProcessInfo.processInfo.systemUptime - saved.started < 25 else { return false }
            return gate.accepts(saved.token)
        }
        guard focused() else { return "Document or selection changed" }
        if case .button(let key) = command {
            guard let button: AXUIElement = attribute(window,key),
                  attribute(button,"AXSubrole") as String? == key, focused() else { return "Button unavailable" }
            return AXUIElementPerformAction(button,"AXPress" as CFString) == .success ? "Press sent · check window" : "Press failed"
        }
        func select(_ range: NSRange) -> Bool {
            var cf = CFRange(location:range.location,length:range.length)
            guard let value = AXValueCreate(.cfRange,&cf), focused() else { return false }
            return setAttribute(field,"AXSelectedTextRange",value)
        }
        let refused = "Target changed or unavailable"
        switch command {
        case .scroll(let direction):
            guard let parent: AXUIElement = attribute(field,"AXParent"),
                  let bar: AXUIElement = attribute(parent,"AXVerticalScrollBar"),
                  let value: Double = attribute(bar,"AXValue") else { return "No vertical scroll bar" }
            let target = direction == "top" ? 0 : direction == "bottom" ? 1 : min(1,max(0,value + (direction == "up" ? -0.15 : 0.15)))
            guard focused(), setAttribute(bar,"AXValue",NSNumber(value:target)) else { return refused }
            return "Scroll requested · check document"
        case .select(let whereTo):
            guard let count: Int = attribute(field,"AXNumberOfCharacters"),
                  select(NSRange(location:whereTo == "end" ? count : 0,length:whereTo == "all" ? count : 0)) else { return refused }
            return "Selection requested"
        case .write(let text):
            var cf = CFRange()
            guard let count: Int = attribute(field,"AXNumberOfCharacters"), count <= 50000,
                  let original: String = attribute(field,"AXValue"),
                  let selection: AXValue = attribute(field,"AXSelectedTextRange"),
                  AXValueGetValue(selection,.cfRange,&cf),
                  let edit = Insertion(original,NSRange(location:cf.location,length:cf.length),text)
            else { return "Use a caret in a short document" }
            guard focused(), setAttribute(field,"AXSelectedText",text as CFString) else { return refused }
            guard let result: String = attribute(field,"AXValue"), edit.matches(result) else { return "Check insertion · undo unavailable" }
            undo = (field,edit)
            return "Inserted · text verified"
        case .undo:
            guard let (old,edit) = undo, CFEqual(old,field),
                  let value: String = attribute(field,"AXValue"), edit.matches(value),
                  select(edit.range), let selected: String = attribute(field,"AXSelectedText"),
                  selected.utf16.elementsEqual(edit.inserted.utf16),
                  let verified: String = attribute(field,"AXValue"), edit.matches(verified),
                  let expected = DocumentState(saved.state.count,edit.range), focused(expected),
                  setAttribute(field,"AXSelectedText","" as CFString) else { return "Cannot safely undo" }
            undo = nil
            guard let restored: String = attribute(field,"AXValue"), restored.utf16.elementsEqual(edit.before.utf16) else { return "Check undo in TextEdit" }
            return "Restored · text verified"
        default: return refused
        }
    }
}
