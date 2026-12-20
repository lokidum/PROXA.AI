import AppKit
import Carbon

/// Standalone count-only diagnostic. Never linked into Proxa.
@main
private enum AXWalkMeasure {
    private enum Refusal: Int32, Error {
        case arguments = 2, permission, secure, front, window, focus, deadline, unexpected
    }

    private static let allowed: Set<String> = [
        "com.apple.finder", "com.apple.Notes", "com.apple.mail", "com.google.Chrome",
        "com.lemon.lvoverseas", "com.adobe.PremierePro.27", "com.apple.TextEdit",
        "co.nunik.proxa.controlfixture"
    ]

    private struct Sample {
        var visited = 0
        var maxChildren = 0
        var partial = false
    }

    private static func checkAccess() throws {
        guard !IsSecureEventInputEnabled() else { throw Refusal.secure }
        guard AXIsProcessTrusted() else { throw Refusal.permission }
    }

    private static func owned(_ element: AXUIElement, by pid: pid_t) -> Bool {
        var actual: pid_t = 0
        return AXUIElementGetPid(element, &actual) == .success && actual == pid
    }

    private static func prepare(_ element: AXUIElement, until deadline: ContinuousClock.Instant) throws {
        let time = ContinuousClock.now.duration(to: deadline).components
        let remaining = Double(time.seconds) + Double(time.attoseconds) / 1e18
        guard remaining > 0.001 else { throw Refusal.deadline }
        guard AXUIElementSetMessagingTimeout(element, Float(min(0.025, remaining))) == .success else {
            throw Refusal.unexpected
        }
    }

    private static func element(_ parent: AXUIElement, _ key: String, pid: pid_t,
                                until deadline: ContinuousClock.Instant, failure: Refusal) throws -> AXUIElement {
        try prepare(parent, until: deadline)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, key as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { throw failure }
        let result = raw as! AXUIElement
        guard owned(result, by: pid) else { throw failure }
        return result
    }

    @MainActor
    private static func validate(_ app: AXUIElement, pid: pid_t, bundle: String,
                                 until deadline: ContinuousClock.Instant) throws -> AXUIElement {
        try checkAccess()
        guard let current = NSWorkspace.shared.frontmostApplication, current.processIdentifier == pid,
              current.bundleIdentifier == bundle, !current.isTerminated else { throw Refusal.front }
        // Validate the expected process directly. The system-wide AX object
        // can refuse access even when the foreground app exposes its tree.
        try prepare(app, until:deadline)
        var isFront:CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,"AXFrontmost" as CFString,&isFront) == .success,
              isFront as? Bool == true else { throw Refusal.front }
        let window = try element(app, "AXFocusedWindow", pid: pid, until: deadline, failure: .window)
        let focus = try element(app, "AXFocusedUIElement", pid: pid, until: deadline, failure: .focus)
        for key in ["AXRole", "AXSubrole"] {
            try prepare(focus, until: deadline)
            var raw: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(focus, key as CFString, &raw)
            if key == "AXSubrole", status == .attributeUnsupported || status == .noValue { continue }
            guard status == .success, let role = raw as? String else { throw Refusal.focus }
            guard role != "AXSecureTextField", role != "AXSecureTextArea" else { throw Refusal.secure }
        }
        try checkAccess()
        guard ContinuousClock.now < deadline else { throw Refusal.deadline }
        return window
    }

    private static func walk(_ window: AXUIElement, pid: pid_t, until deadline: ContinuousClock.Instant) throws -> Sample {
        var sample = Sample()
        let key = "AXChildren" as CFString
        let capacity = 8192
        var queue = [window]
        var seen: Set<AXUIElement> = [window]
        do {
            while sample.visited < queue.count {
                if sample.visited.isMultiple(of: 32) { try checkAccess() }
                let node = queue[sample.visited]
                try prepare(node, until: deadline)
                var count = 0
                let status = AXUIElementGetAttributeValueCount(node, key, &count)
                sample.visited += 1
                if status == .attributeUnsupported || status == .noValue { continue }
                guard status == .success, count >= 0 else { sample.partial = true; continue }
                sample.maxChildren = max(sample.maxChildren, count)
                var offset = 0
                while offset < count {
                    guard queue.count < capacity else { sample.partial = true; return sample }
                    try prepare(node, until: deadline)
                    let length = min(32, count - offset)
                    var children: CFArray?
                    guard AXUIElementCopyAttributeValues(node, key, offset, length, &children) == .success,
                          let page = children as? [AXUIElement], page.count == length else {
                        sample.partial = true
                        break
                    }
                    for child in page {
                        guard owned(child, by: pid) else { sample.partial = true; continue }
                        guard queue.count < capacity else { sample.partial = true; return sample }
                        if seen.insert(child).inserted { queue.append(child) }
                    }
                    offset += length
                }
            }
        } catch Refusal.deadline { sample.partial = true }
        return sample
    }

    @MainActor static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            guard let bundle = args.first, allowed.contains(bundle),
                  bundle == "com.google.Chrome" ? (args.count == 3 && args[1] == "--disposable-chrome") : args.count == 1
            else { throw Refusal.arguments }
            try checkAccess()
            guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundle,
                  front.processIdentifier > 0, front.processIdentifier != getpid() else { throw Refusal.front }
            let pid = front.processIdentifier
            if bundle == "com.google.Chrome", pid_t(args[2]) != pid { throw Refusal.front }
            let app = AXUIElementCreateApplication(pid)
            var initial: AXUIElement?
            for run in 1...3 {
                let start = ContinuousClock.now
                let deadline = start.advanced(by: .milliseconds(650))
                let window = try validate(app, pid: pid, bundle: bundle, until: deadline)
                if let initial, !CFEqual(window, initial) { throw Refusal.window }
                initial = window
                let before = ContinuousClock.now
                let sample = try walk(window, pid: pid, until: deadline.advanced(by: .milliseconds(-70)))
                let after = ContinuousClock.now
                let final = try validate(app, pid: pid, bundle: bundle, until: deadline)
                guard CFEqual(final, window) else { throw Refusal.window }
                func milliseconds(_ duration: Duration) -> Double {
                    Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
                }
                let elapsed = milliseconds(start.duration(to: .now))
                guard elapsed <= 650 else { throw Refusal.deadline }
                print("code=0 run=\(run) visited=\(sample.visited) max_children=\(sample.maxChildren) partial=\(sample.partial ? 1 : 0)",
                      String(format: "walk_ms=%.2f total_ms=%.2f", milliseconds(before.duration(to: after)), elapsed))
            }
        } catch {
            let code = (error as? Refusal ?? .unexpected).rawValue
            print("code=\(code)")
            exit(code)
        }
    }
}
