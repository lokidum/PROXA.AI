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
            do {
                _ = try BundledManual.catalogue(in: URL(fileURLWithPath: "/missing.app"))
                fatalError("Cancelled catalogue continued")
            } catch is CancellationError {}
        }
        try await cancelled.value
        print("Bundled guide catalogue, inert help, limits, deduplication, isolation and cancellation passed")
    }

    private static func orderedLists() throws {
        let heading = "<h2>Trim the clip</h2>"
        let items = "<li>Select the clip.</li><li>Drag the handle.</li>"
        let sample = """
        <p>Before.</p><h2>Trim the <em>clip</em></h2>
        <!-- Context --><ol class="steps">
        <li><p>Select the <strong>clip</strong>.</p></li>
        <li id='second'>Drag the
        handle.</li></ol><p>After.</p>
        <h3>Check the result</h3><OL>\(items)</OL>
        """
        let steps = "1. Select the clip.\n2. Drag the handle."
        for join in [true, false] {
            let text = try BundledManual.inertText(sample, joinParagraphLines: join)
            precondition(text == "Before.\nTrim the clip\n" + steps + "\nAfter.\nCheck the result\n" + steps)
        }
        for bad in [
            "<ul>\(items)</ul>", "<ol reversed>\(items)</ol>", "<ol start='3'>\(items)</ol>",
            "<ol type='a'>\(items)</ol>", "<ol>\(items)<li value='7'>Play.</li></ol>",
            "<ol>\(items)<li>More<ul><li>Extra</li></ul></li></ol>",
            "<ol>\(items)<li>More<ol>\(items)</ol></li></ol>",
            "<ol>\(items)<li> </li></ol>", "<ol>\(items)<li>Play.</ol>",
            "<ol>\(items)", "<ol>\(items)</ul>", "<ol>\(items)Extra</ol>",
            "<ol>\(items)<li><b>Play.</li></ol>", "<p>Intro.</p><ol>\(items)</ol>"
        ] {
            let text = try BundledManual.inertText(heading + bad)
            precondition(text?.contains("Select the clip.") == true && text?.contains("1. ") == false, bad)
        }
        let numbered = "<li>1. Select the clip.</li><li>2. Drag the handle.</li>"
        for bad in [
            "<ol reversed>\(numbered)</ol>", "<ul>\(numbered)</ul>",
            "<ol start='3'>\(numbered)</ol>", "<ol>\(numbered)", numbered,
            "<ol>\(numbered)</ol>", "<ol><li><ul>\(numbered)</ul></li></ol>",
            "<ol><li><span hidden>Select the clip.</span></li><li>Drag the handle.</li></ol>",
            "<ol><li>Select the clip.</li><li><b style='display:none'>Drag the handle.</b></li></ol>",
            "<ol><li>Select the clip.</li><li><span aria-hidden='true'>Drag the handle.</span></li></ol>"
        ] {
            let text = try BundledManual.inertText(heading + bad)
            let reference = LessonReference(pages: [text ?? ""], pdf: false)
            precondition(reference?.procedures("How do I trim the clip?").isEmpty == true, bad)
            precondition(text?.contains("\n1. ") == false, bad)
        }
        let valid = try BundledManual.inertText(heading + "<ol>" + items + "</ol>")
        precondition(LessonReference(pages: [valid ?? ""], pdf: false)?.procedures("How do I trim the clip?").count == 1)
        let unrelated = try BundledManual.inertText("<p>Intro.</p><ol>\(items)</ol>")
        precondition(unrelated == "Intro.\nSelect the clip.\nDrag the handle.")
    }

    private static func exercise() throws {
        try orderedLists()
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
        let emptyIndex = try BundledManual.catalogue(in: app)
        precondition(emptyIndex.documents.isEmpty && !emptyIndex.incomplete)
        let secret = root.appendingPathComponent("outside.md")
        try Data("private".utf8).write(to: secret)
        try files.createSymbolicLink(at: resources.appendingPathComponent("User Guide.md"), withDestinationURL: secret)
        try files.linkItem(at: secret, to: resources.appendingPathComponent("Hardlink Manual.md"))
        try files.linkItem(at: secret, to: help.appendingPathComponent("hardlink.html"))
        try files.createSymbolicLink(at: help.appendingPathComponent("linked.html"), withDestinationURL: secret)
        try files.createSymbolicLink(at: resources.appendingPathComponent("Docs"), withDestinationURL: root)
        try Data("ordinary text".utf8).write(to: resources.appendingPathComponent("ReleaseNotes.txt"))
        try Data(repeating: 65, count: 256_001).write(to: help.appendingPathComponent("large.html"))
        try empty()
        let linked = root.appendingPathComponent("Linked.app")
        try files.createSymbolicLink(at: linked, withDestinationURL: app)
        try reject(linked)
        do {
            let index = try BundledManual.catalogue(in: linked)
            precondition(index.documents.isEmpty)
        } catch LessonFile.Failure.local {}
        let unsafe = try BundledManual.catalogue(in: app)
        precondition(unsafe.documents.isEmpty && unsafe.incomplete)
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

        try Data("Drums keep time.".utf8).write(to: resources.appendingPathComponent("More guides.md"))
        try Data("<p>Practice the chord progression.</p>".utf8).write(to: help.appendingPathComponent("Chords.html"))
        try Data("<p>Other lesson.</p>".utf8).write(to: help.appendingPathComponent("Bad[link].html"))
        let index = try BundledManual.catalogue(in: app)
        precondition(index.documents.count == 4 && index.incomplete)
        precondition(index.documents.filter { $0.reference.passages.first?.text == "Drums keep time." }.count == 1)
        let names = index.documents.map(\.name)
        precondition(names.contains("Manual.md") && names.contains("Example.help/Contents/Resources/en.lproj/Topics/Chords.html"))
        precondition(names.allSatisfy { !$0.hasPrefix("/") && !$0.contains("[") })
        precondition(!index.documents.contains { $0.reference.passages.contains { $0.text.contains("private") || $0.text.contains("Bad[link]") } })
        let tempo = index.documents.first { $0.name.hasSuffix("Start.html") }
        precondition(tempo?.reference.passages.first?.location == "Line 1")
        precondition(tempo?.reference.matches("chord").isEmpty == true)

        func bundle(_ name: String) throws -> URL {
            let resources = root.appendingPathComponent(name + ".app/Contents/Resources")
            try files.createDirectory(at: resources, withIntermediateDirectories: true)
            return resources
        }
        let crowded = try bundle("Crowded")
        for folder in ["A.help", "Z.help"] {
            let directory = crowded.appendingPathComponent(folder)
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
            for n in 0..<(folder == "A.help" ? 40 : 1) {
                try Data("<p>Topic \(n) in \(folder).</p>".utf8).write(to: directory.appendingPathComponent("\(n).html"))
            }
        }
        for n in 0..<40 {
            try Data("Practice manual \(n).".utf8).write(to: crowded.appendingPathComponent("Manual \(n).txt"))
        }
        let capped = try BundledManual.catalogue(in: root.appendingPathComponent("Crowded.app"))
        precondition(capped.incomplete && capped.documents.count == 32)
        precondition(capped.documents.contains { $0.name == "Z.help/0.html" })
        precondition(capped.documents.contains { $0.name == "Manual 0.txt" })

        let dense = try bundle("Dense")
        for n in 0..<6 {
            let lines = String(repeating: "Practice rhythm \(n).\n", count: 513)
            try Data(lines.utf8).write(to: dense.appendingPathComponent("Guide \(n).txt"))
        }
        let limited = try BundledManual.catalogue(in: root.appendingPathComponent("Dense.app"))
        precondition(limited.incomplete && limited.documents.reduce(0) { $0 + $1.reference.passages.count } == 2048)
        let enormous = try bundle("Large")
        let padding = String(repeating: " ", count: 1_048_550)
        for n in 0..<13 {
            try Data(("Guide \(n)." + padding).utf8).write(to: enormous.appendingPathComponent("Guide \(n).txt"))
        }
        let byteLimited = try BundledManual.catalogue(in: root.appendingPathComponent("Large.app"))
        precondition(byteLimited.incomplete && byteLimited.documents.count == 12)
    }
}
