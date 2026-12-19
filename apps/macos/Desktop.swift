import Cocoa
import CryptoKit

/// Only an insertion request reads document text for preparation. Keep
/// fingerprints in memory instead of holding another copy while awaiting consent.
struct WriteIdentity {
    static let maximumLength = 50_000
    private let document: SHA256.Digest
    private let payload: SHA256.Digest

    init?(original: String, text: String, state: DocumentState) {
        guard state.count <= Self.maximumLength, original.utf16.count == state.count,
              state.selection.length == 0, !text.isEmpty, text.utf16.count <= 1_000,
              text.rangeOfCharacter(from: .controlCharacters) == nil,
              state.selection.location == state.count ||
              original.indices.contains(String.Index(utf16Offset:state.selection.location, in:original))
        else { return nil }
        document = SHA256.hash(data: Data(original.utf8))
        payload = SHA256.hash(data: Data(text.utf8))
    }

    func matches(original: String, text: String) -> Bool {
        original.utf16.count <= Self.maximumLength && text.utf16.count <= 1_000 &&
        document == SHA256.hash(data: Data(original.utf8)) &&
        payload == SHA256.hash(data: Data(text.utf8))
    }
}

func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success else { return nil }
    return value as? T
}
func setAttribute(_ element: AXUIElement, _ key: String, _ value: CFTypeRef) -> Bool {
    AXUIElementSetAttributeValue(element,key as CFString,value) == .success
}

final class Desktop {
    @MainActor var insertionBounds: ((CGRect, pid_t) -> Void)?

    // All AX calls and undo data are confined to this serial queue.
    private let queue = DispatchQueue(label:"co.nunik.proxa.desktop",qos:.userInitiated)
    private var undo: (AXUIElement,Insertion)?
    private struct Target {
        let pid: pid_t
        let app, window, field: AXUIElement
        let state: DocumentState
        let started: TimeInterval
        let token: UUID
        var write: WriteIdentity?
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
    private func isFocused(_ saved: Target, expected: DocumentState? = nil) -> Bool {
        guard gate.accepts(saved.token),
              let active: AXUIElement = attribute(saved.app,"AXFocusedWindow"), CFEqual(saved.window,active),
              let now: AXUIElement = attribute(saved.app,"AXFocusedUIElement"), CFEqual(saved.field,now),
              (attribute(saved.window,"AXSheets") as [AXUIElement]? ?? []).isEmpty,
              state(saved.field) == (expected ?? saved.state), current(saved.pid),
              ProcessInfo.processInfo.systemUptime - saved.started < 25 else { return false }
        return gate.accepts(saved.token)
    }

    /// Use only after capture. Execution consumes the original target without
    /// extending its lease or silently switching to another document.
    func prepareWrite(_ text: String, pid: pid_t, completion: @escaping (Bool) -> Void) {
        queue.async {
            defer {
                let token = self.target?.token
                DispatchQueue.main.async { [gate = self.gate] in
                    completion(token.map { gate.accepts($0) } ?? false)
                }
            }
            guard var saved = self.target else { return }
            self.target = nil
            guard saved.pid == pid, saved.write == nil, AXIsProcessTrusted(),
                  saved.state.count <= WriteIdentity.maximumLength,
                  saved.state.selection.length == 0, self.isFocused(saved),
                  let value: String = attribute(saved.field,"AXValue"),
                  let identity = WriteIdentity(original:value, text:text, state:saved.state),
                  self.isFocused(saved) else { return }
            saved.write = identity
            self.target = saved
        }
    }

    func execute(_ command: Command, pid: pid_t, completion: @escaping (String)->Void) {
        queue.async {
            let message = self.perform(command,pid:pid)
            DispatchQueue.main.async { completion(message) }
        }
    }
    /// Best effort only. Do not delay the insertion receipt or send
    /// document contents to the UI. AX reports global screen coordinates.
    private func reportBounds(_ range: NSRange, saved: Target) {
        queue.async { [self] in
            guard self.gate.accepts(saved.token), range.length > 0 else { return }
            func line(_ index: Int) -> Int? {
                var value: CFTypeRef?
                guard AXUIElementCopyParameterizedAttributeValue(saved.field,
                    kAXLineForIndexParameterizedAttribute as CFString,
                    NSNumber(value:index), &value) == .success else { return nil }
                return value as? Int
            }
            var input = CFRange(location:range.location, length:range.length)
            var value: CFTypeRef?
            var bounds = CGRect.zero
            guard let first = line(range.location), first >= 0,
                  first == line(NSMaxRange(range) - 1),
                  let parameter = AXValueCreate(.cfRange, &input),
                  AXUIElementCopyParameterizedAttributeValue(saved.field,
                      kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value) == .success,
                  let value, CFGetTypeID(value) == AXValueGetTypeID(),
                  AXValueGetValue(value as! AXValue, .cgRect, &bounds),
                  bounds.origin.x.isFinite, bounds.origin.y.isFinite,
                  (1...1600).contains(bounds.size.width), (1...80).contains(bounds.size.height),
                  let after = self.state(saved.field), after.count == saved.state.count + range.length,
                  after.selection == range || after.selection == NSRange(location:NSMaxRange(range), length:0),
                  self.isFocused(saved, expected:after) else { return }
            DispatchQueue.main.async { [weak self, bounds, pid = saved.pid, token = saved.token] in
                guard let self, self.gate.accepts(token), self.current(pid) else { return }
                self.insertionBounds?(bounds, pid)
            }
        }
    }

    private func perform(_ command: Command, pid: pid_t) -> String {
        guard AXIsProcessTrusted() else { return "Allow Accessibility first" }
        guard let saved = target, saved.pid == pid else { return "Focus a TextEdit document first" }
        target = nil
        let window = saved.window, field = saved.field
        func focused(_ expected: DocumentState? = nil) -> Bool {
            isFocused(saved, expected:expected)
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
            guard let identity = saved.write,
                  let original: String = attribute(field,"AXValue"),
                  identity.matches(original:original, text:text),
                  let edit = Insertion(original,saved.state.selection,text)
            else { return "Document or insertion changed. Try again." }
            guard focused(), setAttribute(field,"AXSelectedText",text as CFString) else { return refused }
            undo = nil
            guard let result: String = attribute(field,"AXValue"), edit.matches(result) else { return "Check insertion · undo unavailable" }
            undo = (field,edit)
            reportBounds(edit.range, saved:saved)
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
