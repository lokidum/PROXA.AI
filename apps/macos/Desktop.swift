import Cocoa
import CryptoKit

/// Explicit insertion and search requests fingerprint document text during
/// preparation so a pending review need not retain the original document.
struct WriteIdentity {
    static let maximumLength = DictationInsert.documentLimit
    private let document: SHA256.Digest
    private let payload: SHA256.Digest
    private let isDraft: Bool

    init?(original: String, text: String, state: DocumentState, isDraft: Bool = false) {
        guard state.count <= Self.maximumLength, original.utf16.count == state.count,
              state.selection.length == 0,
              isDraft ? DraftTransfer.accepts(text) : (!text.isEmpty && text.utf16.count <= 1_000 &&
                  text.rangeOfCharacter(from: .controlCharacters) == nil),
              state.selection.location == state.count ||
              original.indices.contains(String.Index(utf16Offset:state.selection.location, in:original))
        else { return nil }
        // A combining mark or join at either edge can make the inserted range
        // impossible to select independently for undo.
        guard let edit = Insertion(original, state.selection, text),
              let range = Range(edit.range, in: edit.after),
              edit.after.indices.contains(range.lowerBound),
              range.upperBound == edit.after.endIndex || edit.after.indices.contains(range.upperBound)
        else { return nil }
        self.isDraft = isDraft
        document = SHA256.hash(data: Data(original.utf8))
        payload = SHA256.hash(data: Data(text.utf8))
    }

    func matches(original: String, text: String) -> Bool {
        original.utf16.count <= Self.maximumLength && text.utf16.count <= (isDraft ? DraftTransfer.maximumLength : 1_000) &&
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
    /// Said when the readback after a dictation insert did not match. The text may or may not be there.
    static let unverified = "Could not confirm the text landed. Check the field, or say undo that."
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
        /// True only for a field captured for dictation insert (`proxa.dictation.insert`). Every other capture is the
        /// TextEdit one, exactly as before.
        var dictation = false
    }
    private var target: Target?
    private struct WindowLease {
        let saved: Target
        let snapshot: WindowNumbers
        let frame: CGRect
        let buttons: [WindowChoice:AXUIElement]
    }
    private var windowLease: WindowLease?
    private struct SearchLease {
        let id: UUID
        let saved: Target
        let digest: SHA256.Digest
        let ranges: [NSRange]
    }
    private var searchLease: SearchLease?
    private let gate = CancellationGate()
    func cancellationProbe() -> () -> Bool {
        let token = gate.renew()
        return { [gate] in gate.accepts(token) }
    }
    func cancel(clearUndo: Bool = false) {
        gate.renew()
        queue.async {
            self.target = nil
            self.windowLease = nil
            self.searchLease = nil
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
    private func current(_ pid: pid_t, dictation: Bool = false) -> Bool {
        let app = NSWorkspace.shared.frontmostApplication
        if dictation {
            return app?.processIdentifier == pid &&
                DictationInsert.app(bundle: app?.bundleIdentifier, path: app?.bundleURL?.path) != nil
        }
        return app?.processIdentifier == pid && app?.bundleURL?.path == "/System/Applications/TextEdit.app"
    }
    func capture(_ pid: pid_t) {
        let token = gate.renew()
        let started = ProcessInfo.processInfo.systemUptime
        queue.async {
            self.target = nil
            self.windowLease = nil
            self.searchLease = nil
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
    /// The focused window and field at speech onset, held so a later insert can prove it is the same field.
    struct DictationBinding {
        let window: AXUIElement
        let field: AXUIElement
    }

    /// Binds the focused window and field of an in-scope app, or nil. Reads only roles, no text.
    func bindDictation(_ pid: pid_t) -> DictationBinding? {
        guard AXIsProcessTrusted(), current(pid, dictation: true) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.08)
        guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
              let field: AXUIElement = attribute(app,"AXFocusedUIElement") else { return nil }
        return DictationBinding(window:window,field:field)
    }

    /// Like `capture`, for the field of an in-scope app (`DictationInsert.apps`): a native text field or text area.
    /// The lease, the identity checks and the review are the same ones the TextEdit draft uses. The result is what the
    /// pure gate (`DictationInsert.gate`) decides on, built here from Accessibility reads and never from text. When
    /// the gate refuses, the caller cancels, and nothing is held.
    func captureDictation(_ pid: pid_t, context: WritingContext?, bound: DictationBinding?,
                          completion: @escaping (InsertField?) -> Void) {
        let token = gate.renew()
        let started = ProcessInfo.processInfo.systemUptime
        queue.async {
            self.target = nil
            self.windowLease = nil
            self.searchLease = nil
            func finish(_ reading: InsertField?) {
                DispatchQueue.main.async { completion(reading) }
            }
            guard self.gate.accepts(token), self.current(pid, dictation: true), AXIsProcessTrusted(),
                  let context else { return finish(nil) }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app,0.08)
            guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
                  attribute(window,"AXSubrole") as String? == "AXStandardWindow",
                  let field: AXUIElement = attribute(app,"AXFocusedUIElement"),
                  let role: String = attribute(field,"AXRole"),
                  let state = self.state(field), self.gate.accepts(token) else { return finish(nil) }
            var reading = InsertField(pid: pid, context: context, role: role)
            let subrole: String? = attribute(field,"AXSubrole")
            reading.secure = subrole?.contains("Secure") == true || role.contains("Secure")
            reading.sheet = !self.noSheet(window)
            reading.length = state.count
            reading.writable = attribute(field,"AXEnabled") as Bool? != false && self.settable(field,"AXSelectedText")
            reading.web = self.isWeb(field)
            if let bound {
                reading.sameWindow = CFEqual(bound.window,window)
                reading.sameField = CFEqual(bound.field,field)
            }
            guard self.gate.accepts(token), ProcessInfo.processInfo.systemUptime - started < 0.9 else { return finish(nil) }
            if reading.role.map({ DictationInsert.textRoles.contains($0) }) == true, !reading.web, !reading.secure,
               reading.writable, reading.sameWindow, reading.sameField, !reading.sheet {
                var saved = Target(pid:pid,app:app,window:window,field:field,state:state,started:started,token:token)
                saved.dictation = true
                self.target = saved
            }
            finish(reading)
        }
    }

    private func settable(_ element: AXUIElement, _ key: String) -> Bool {
        var result = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element,key as CFString,&result) == .success && result.boolValue
    }

    /// A web text box shows a DOM tag, or sits inside a web area. Both are refused, so a Chrome page, or any web view,
    /// never reaches the write.
    private func isWeb(_ field: AXUIElement) -> Bool {
        if attribute(field,"AXDOMTag") as String? != nil { return true }
        var node = field
        for _ in 0..<24 {
            if attribute(node,"AXRole") as String? == "AXWebArea" { return true }
            guard let parent: AXUIElement = attribute(node,"AXParent") else { return false }
            node = parent
        }
        return true
    }

    private func isFocused(_ saved: Target, expected: DocumentState? = nil) -> Bool {
        guard gate.accepts(saved.token),
              let active: AXUIElement = attribute(saved.app,"AXFocusedWindow"), CFEqual(saved.window,active),
              let now: AXUIElement = attribute(saved.app,"AXFocusedUIElement"), CFEqual(saved.field,now),
              let owner: AXUIElement = attribute(saved.field,"AXWindow"), CFEqual(owner,saved.window),
              noSheet(saved.window),
              state(saved.field) == (expected ?? saved.state), current(saved.pid, dictation: saved.dictation),
              ProcessInfo.processInfo.systemUptime - saved.started < 25 else { return false }
        return gate.accepts(saved.token)
    }

    /// Use only after capture. Execution consumes the original target without
    /// extending its lease or silently switching to another document.
    func prepareWrite(_ text: String, pid: pid_t, isDraft: Bool = false, completion: @escaping (Bool) -> Void) {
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
                  let identity = WriteIdentity(original:value, text:text, state:saved.state, isDraft:isDraft),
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
        let captured = target
        target = nil
        guard AXIsProcessTrusted() else { return "Allow Accessibility first" }
        guard let saved = captured, saved.pid == pid else { return "Focus a TextEdit document first" }
        let field = saved.field
        func focused(_ expected: DocumentState? = nil) -> Bool {
            isFocused(saved, expected:expected)
        }
        guard focused() else { return "Document or selection changed" }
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
            guard let result: String = attribute(field,"AXValue"), edit.matches(result) else {
                // A dictation insert keeps the existing undo on offer. It still removes the text only if the field
                // matches exactly what was inserted, and otherwise says it cannot.
                if saved.dictation { undo = (field,edit); return Desktop.unverified }
                return "Check insertion · undo unavailable"
            }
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

// Numbered window controls never re-resolve a choice against another target.
// AX references remain on the desktop queue. Only geometry leaves that queue.
extension Desktop {
    private func frame(of element: AXUIElement) -> CGRect? {
        var point = CGPoint.zero
        var size = CGSize.zero
        guard let position: AXValue = attribute(element,"AXPosition"),
              let dimensions: AXValue = attribute(element,"AXSize"),
              AXValueGetValue(position,.cgPoint,&point), AXValueGetValue(dimensions,.cgSize,&size),
              point.x.isFinite, point.y.isFinite, (1...100_000).contains(size.width),
              (1...100_000).contains(size.height) else { return nil }
        return CGRect(origin:point,size:size)
    }

    private func noSheet(_ window:AXUIElement) -> Bool {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window,"AXSheets" as CFString,&value) {
        case .success: return (value as? [AXUIElement])?.isEmpty == true
        case .noValue, .attributeUnsupported:
            // A standard window need not publish AXSheets. Require the focused
            // text field to belong to the exact original window as well.
            return true
        default: return false
        }
    }

    private func available(_ saved:Target, frame expected:CGRect, deadline:TimeInterval) -> Bool {
        guard gate.accepts(saved.token), ProcessInfo.processInfo.systemUptime < deadline,
              AXIsProcessTrusted(), isFocused(saved),
              attribute(saved.window,"AXSubrole") as String? == "AXStandardWindow",
              attribute(saved.window,"AXMinimized") as Bool? == false,
              frame(of:saved.window) == expected,
              current(saved.pid), ProcessInfo.processInfo.systemUptime < deadline else { return false }
        return gate.accepts(saved.token)
    }

    private func control(_ choice:WindowChoice, window:AXUIElement, frame bounds:CGRect) -> (AXUIElement,CGRect)? {
        var names: CFArray?
        guard let button: AXUIElement = attribute(window,choice.key),
              attribute(button,"AXRole") as String? == "AXButton",
              attribute(button,"AXSubrole") as String? == choice.key,
              attribute(button,"AXEnabled") as Bool? == true,
              AXUIElementCopyActionNames(button,&names) == .success,
              (names as? [String])?.contains("AXPress") == true,
              let rect = frame(of:button), bounds.contains(rect),
              WindowNumbers.validFrame(rect) else { return nil }
        return (button,rect)
    }

    func prepareNumbers(pid:pid_t, completion:@escaping (WindowNumbers?) -> Void) {
        queue.async { [self] in
            let lease = makeWindowLease(pid)
            windowLease = lease
            let snapshot = lease?.snapshot
            let token = lease?.saved.token
            DispatchQueue.main.async { [gate] in
                guard let snapshot, let token, gate.accepts(token),
                      ProcessInfo.processInfo.systemUptime < snapshot.deadline else { completion(nil); return }
                completion(snapshot)
            }
        }
    }

    private func makeWindowLease(_ pid:pid_t) -> WindowLease? {
        guard let saved = target else { return nil }
        target = nil
        let deadline = min(saved.started + 25,ProcessInfo.processInfo.systemUptime + 15)
        guard saved.pid == pid, saved.write == nil, gate.accepts(saved.token),
              let bounds = frame(of:saved.window), available(saved,frame:bounds,deadline:deadline) else { return nil }
        var buttons = [WindowChoice:AXUIElement]()
        var frames = [WindowChoice:CGRect]()
        for choice in [WindowChoice.zoom,.minimise] {
            guard gate.accepts(saved.token) else { return nil }
            guard let (button,rect) = control(choice,window:saved.window,frame:bounds) else { continue }
            buttons[choice] = button
            frames[choice] = rect
        }
        guard !buttons.isEmpty, available(saved,frame:bounds,deadline:deadline) else { return nil }
        let snapshot = WindowNumbers(id:UUID(),pid:pid,deadline:deadline,frames:frames)
        guard snapshot.hasValidGeometry else { return nil }
        return WindowLease(saved:saved,snapshot:snapshot,frame:bounds,buttons:buttons)
    }

    private func valid(_ lease:WindowLease) -> Bool {
        let saved = lease.saved
        guard gate.accepts(saved.token), ProcessInfo.processInfo.systemUptime < lease.snapshot.deadline else { return false }
        for (choice,original) in lease.buttons {
            guard gate.accepts(saved.token),
                  let (now,rect) = control(choice,window:saved.window,frame:lease.frame),
                  CFEqual(now,original), rect == lease.snapshot.frames[choice] else { return false }
        }
        return available(saved,frame:lease.frame,deadline:lease.snapshot.deadline)
    }

    func validateNumbers(id:UUID, completion:@escaping (Bool) -> Void) {
        queue.async { [self] in
            guard let lease = windowLease, lease.snapshot.id == id else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let allowed = valid(lease)
            if !allowed { windowLease = nil }
            let token = lease.saved.token
            let deadline = lease.snapshot.deadline
            DispatchQueue.main.async { [gate] in
                completion(allowed && gate.accepts(token) && ProcessInfo.processInfo.systemUptime < deadline)
            }
        }
    }

    func performNumber(id:UUID, choice:WindowChoice, completion:@escaping (String) -> Void) {
        queue.async { [self] in
            guard let lease = windowLease, lease.snapshot.id == id else {
                DispatchQueue.main.async { completion("Window controls expired") }
                return
            }
            windowLease = nil
            guard let button = lease.buttons[choice], valid(lease),
                  let (latest,rect) = control(choice,window:lease.saved.window,frame:lease.frame),
                  CFEqual(latest,button), rect == lease.snapshot.frames[choice], current(lease.saved.pid),
                  lease.snapshot.accepts(choice,id:id,pid:lease.saved.pid,now:ProcessInfo.processInfo.systemUptime),
                  gate.accepts(lease.saved.token) else {
                DispatchQueue.main.async { completion("Window changed or unavailable") }
                return
            }
            // A timeout may mean the press already took effect. Never retry.
            let pressed = AXUIElementPerformAction(button,"AXPress" as CFString) == .success
            queue.asyncAfter(deadline:.now()+0.4) { [self] in
                let window = lease.saved.window
                let message: String
                if !gate.accepts(lease.saved.token) { message = "Stopped" }
                else if pressed, choice == .minimise, attribute(window,"AXMinimized") as Bool? == true {
                    message = "TextEdit minimised"
                } else if pressed, choice == .zoom, let after = frame(of:window), after.size != lease.frame.size {
                    message = "TextEdit resized"
                } else { message = "Could not verify the change. Check TextEdit." }
                DispatchQueue.main.async { completion(message) }
            }
        }
    }
}

// Search keeps AX references and selectable ranges on the desktop queue.
// The caller can approve one preview index, never an arbitrary document range.
extension Desktop {
    func prepareSearch(_ query: String, pid: pid_t, completion: @escaping (SearchSnapshot?) -> Void) {
        queue.async { [self] in
            searchLease = nil
            let captured = target
            target = nil
            guard let saved = captured, saved.pid == pid, saved.write == nil,
                  saved.state.count <= WriteIdentity.maximumLength,
                  ProcessInfo.processInfo.systemUptime < saved.started + 23,
                  AXIsProcessTrusted(), isFocused(saved),
                  let original: String = attribute(saved.field,"AXValue"),
                  original.utf16.count == saved.state.count else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let matches = DocumentSearch.matches(in: original, query: query)
            let snapshot = SearchSnapshot(id: UUID(), pid: pid, deadline: saved.started + 23,
                                          matches: matches.map(\.preview))
            guard isFocused(saved), AXIsProcessTrusted(), gate.accepts(saved.token),
                  ProcessInfo.processInfo.systemUptime < snapshot.deadline else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            if !matches.isEmpty {
                searchLease = SearchLease(id: snapshot.id, saved: saved,
                                          digest: SHA256.hash(data: Data(original.utf8)),
                                          ranges: matches.map(\.range))
            }
            DispatchQueue.main.async { [gate, token = saved.token] in
                guard gate.accepts(token), ProcessInfo.processInfo.systemUptime < snapshot.deadline else {
                    completion(nil)
                    return
                }
                completion(snapshot)
            }
        }
    }

    /// Check the focused document without fetching any more document text.
    func validateSearch(id:UUID,completion:@escaping (Bool)->Void) {
        queue.async { [self] in
            guard let lease = searchLease, lease.id == id else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let valid = AXIsProcessTrusted() && isFocused(lease.saved)
            if !valid { searchLease = nil }
            DispatchQueue.main.async { [gate,token = lease.saved.token] in
                completion(valid && gate.accepts(token))
            }
        }
    }

    func selectMatch(id: UUID, index: Int, completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            guard let lease = searchLease, lease.id == id else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            searchLease = nil
            let verified = selectMatch(lease, index: index)
            DispatchQueue.main.async { [gate, token = lease.saved.token] in
                completion(verified && gate.accepts(token))
            }
        }
    }

    private func selectMatch(_ lease: SearchLease, index: Int) -> Bool {
        let saved = lease.saved
        guard lease.ranges.indices.contains(index), AXIsProcessTrusted(), isFocused(saved) else { return false }
        let range = lease.ranges[index]
        var selection = CFRange(location: range.location, length: range.length)
        guard range.length > 0, let expected = DocumentState(saved.state.count, range),
              let value = AXValueCreate(.cfRange, &selection),
              let original: String = attribute(saved.field,"AXValue"),
              original.utf16.count == saved.state.count,
              SHA256.hash(data: Data(original.utf8)) == lease.digest,
              let span = Range(range, in: original),
              isFocused(saved), AXIsProcessTrusted(), gate.accepts(saved.token),
              ProcessInfo.processInfo.systemUptime < saved.started + 25,
              setAttribute(saved.field,"AXSelectedTextRange",value) else { return false }
        // A failed readback does not mean the setter failed. Never retry it.
        guard gate.accepts(saved.token), AXIsProcessTrusted(), isFocused(saved, expected:expected),
              let selected: String = attribute(saved.field,"AXSelectedText"),
              selected.utf16.elementsEqual(original[span].utf16),
              let after: String = attribute(saved.field,"AXValue"),
              after.utf16.count == saved.state.count,
              SHA256.hash(data: Data(after.utf8)) == lease.digest else { return false }
        return isFocused(saved, expected:expected) && AXIsProcessTrusted() && gate.accepts(saved.token)
    }
}
