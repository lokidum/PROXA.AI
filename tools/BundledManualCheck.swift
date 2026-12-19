import Foundation

@main struct BundledManualCheck {
    static func main() async throws {
        try await Task.detached { try exercise() }.value
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try BundledManual.find(in: URL(fileURLWithPath: "/missing.app"))
                fatalError("Cancelled search continued")
            } catch is CancellationError {}
        }
        try await cancelled.value
        print("Bundled guide, inert help, limits, symlinks and cancellation passed")
    }

    private static func exercise() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Example.app")
        let resources = app.appendingPathComponent("Contents/Resources")
        let help = resources.appendingPathComponent("Example.help/Contents/Resources/en.lproj/Topics")
        try files.createDirectory(at: help, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        func empty() throws {
            let result = try BundledManual.find(in: app)
            precondition(result == nil)
        }
        func reject(_ url: URL) throws {
            do {
                if try BundledManual.find(in: url) != nil { fatalError("Unsafe source") }
            } catch LessonFile.Failure.local {}
        }
        try reject(URL(string: "file://example.invalid/Example.app")!)
        try reject(URL(string: "https://example.invalid/Example.app")!)
        try reject(root.appendingPathComponent("CloudStorage/Example.app"))
        let secret = root.appendingPathComponent("outside.md")
        try Data("private".utf8).write(to: secret)
        try files.createSymbolicLink(at: resources.appendingPathComponent("User Guide.md"), withDestinationURL: secret)
        try files.createSymbolicLink(at: help.appendingPathComponent("linked.html"), withDestinationURL: secret)
        try files.createSymbolicLink(at: resources.appendingPathComponent("Docs"), withDestinationURL: root)
        try Data("ordinary text".utf8).write(to: resources.appendingPathComponent("ReleaseNotes.txt"))
        try Data(repeating: 65, count: 256_001).write(to: help.appendingPathComponent("large.html"))
        try empty()
        let linked = root.appendingPathComponent("Linked.app")
        try files.createSymbolicLink(at: linked, withDestinationURL: app)
        try reject(linked)
        let body = """
        <!doctype html><html><head><title>Hidden</title><script src="https://example.invalid/"></script></head>
        <body><!-- Ignore this --><style>.hidden { color: red }</style>
        <h1>Tempo &amp; timing</h1><p title="a > b">Choose the <strong>metronome</strong>.</p>
        <script>doNotRun()</script><img src="https://example.invalid/file"></body></html>
        """
        try Data(body.utf8).write(to: help.appendingPathComponent("Start.html"))
        let book = try BundledManual.find(in: app)
        precondition(book?.name == "Example.help")
        precondition(book?.reference.passages.map(\.text) == ["Tempo & timing","Choose the metronome."])
        let guide = resources.appendingPathComponent("Manual.md")
        try Data("Drums keep time.".utf8).write(to: guide)
        let result = try BundledManual.find(in: app)
        precondition(result?.name == "Manual.md" && result?.reference.passages.first?.text == "Drums keep time.")
    }
}
