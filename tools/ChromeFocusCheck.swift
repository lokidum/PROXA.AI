import AppKit
import Carbon

// Never attach to a user's Chrome. The only event goes to our own child PID.
@main struct ChromeFocusCheck {
    enum Failure:Error { case permissions, launch, focus, stale }
    @MainActor static func trial() async throws {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(), !IsSecureEventInputEnabled() else { throw Failure.permissions }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        let pages = ["one","two"].map { root.appendingPathComponent($0+".html") }
        for url in pages {
            try "<title>Proxa tab test</title><button autofocus>Example</button>".write(to:url,atomically:true,encoding:.utf8)
        }
        let chrome = Process()
        chrome.executableURL = URL(fileURLWithPath:"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        chrome.arguments = ["--user-data-dir="+root.appendingPathComponent("Profile").path,
                            "--no-first-run","--no-default-browser-check","--disable-background-networking",
                            "--disable-sync","--force-renderer-accessibility"] + pages.map(\.absoluteString)
        chrome.standardError = FileHandle.nullDevice
        chrome.standardOutput = FileHandle.nullDevice
        try chrome.run()
        defer { if chrome.isRunning { chrome.terminate() } }
        let pid = chrome.processIdentifier
        func current() -> Bool {
            chrome.isRunning && pid > 0 && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }
        typealias Focus = BrowserManual.GuideFocus<AXUIElement>
        func sample() -> Focus? {
            guard current() else { return nil }
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(16)),timeout:0.003)
            guard let result = try? BrowserManual.guideFocus(tree,chrome:true),
                  result.role == "AXButton", ContinuousClock.now < tree.deadline, current() else { return nil }
            return result
        }
        var original:Focus?
        for _ in 0..<100 {
            try await Task.sleep(for:.milliseconds(100))
            guard chrome.isRunning else { throw Failure.launch }
            if let observed = sample() {
                if observed == original { break }
                original = observed
            }
        }
        guard let original, let area = original.area, sample() == original,
              let down = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_Tab),keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_Tab),keyDown:false),
              current(), !IsSecureEventInputEnabled() else { throw Failure.focus }
        down.flags = .maskControl
        up.flags = .maskControl
        down.postToPid(pid)
        up.postToPid(pid)
        for _ in 0..<50 {
            try await Task.sleep(for:.milliseconds(100))
            guard current() else { throw Failure.focus }
            if let changed = sample(), changed.window == original.window, changed.area != area,
               changed != original, changed == sample() {
                print("Two local tabs with the same button and AX window produced different page identities")
                return
            }
        }
        throw Failure.stale
    }
    static func main() async {
        do { try await trial() } catch { print("Chrome fixture failed",error); exit(1) }
    }
}
