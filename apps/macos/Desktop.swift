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
    var undo: (AXUIElement,Insertion)?
    func perform(_ command: Command, pid: pid_t) -> String {
        guard AXIsProcessTrusted() else { return "Allow Accessibility first" }
        func current() -> Bool {
            let app = NSWorkspace.shared.frontmostApplication
            return app?.processIdentifier == pid && app?.bundleURL?.path == "/System/Applications/TextEdit.app"
        }
        guard current() else { return "Focus a TextEdit document first" }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.08)
        guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
              attribute(window,"AXSubrole") as String? == "AXStandardWindow",
              (attribute(window,"AXSheets") as [AXUIElement]? ?? []).isEmpty else { return "Use a normal document window" }
        if case .button(let key) = command {
            guard let button: AXUIElement = attribute(window,key),
                  attribute(button,"AXSubrole") as String? == key, current() else { return "Button unavailable" }
            return AXUIElementPerformAction(button,"AXPress" as CFString) == .success ? "Press sent · check window" : "Press failed"
        }
        guard let field: AXUIElement = attribute(app,"AXFocusedUIElement"),
              attribute(field,"AXRole") as String? == "AXTextArea" else { return "Place the cursor in TextEdit" }
        func focused() -> Bool {
            guard let now: AXUIElement = attribute(app,"AXFocusedUIElement") else { return false }
            return CFEqual(field,now) && current()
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
                  selected.utf16.elementsEqual(edit.inserted.utf16), focused(),
                  setAttribute(field,"AXSelectedText","" as CFString) else { return "Cannot safely undo" }
            undo = nil
            guard let restored: String = attribute(field,"AXValue"), restored.utf16.elementsEqual(edit.before.utf16) else { return "Check undo in TextEdit" }
            return "Restored · text verified"
        default: return refused
        }
    }
}
