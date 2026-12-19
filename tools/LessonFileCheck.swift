import CoreGraphics
import CoreText
import Foundation

/// All input is generated here. The check never opens a picker or uses a personal file.
@main struct LessonFileCheck {
    private enum FixtureError: Error { case pdf, missingRejection, unexpectedFailure, missingCancellation }

    static func main() async throws {
        try await Task.detached { try run() }.value
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try LessonFile.read(URL(fileURLWithPath: "/missing.txt"))
                throw FixtureError.missingCancellation
            } catch is CancellationError {}
        }
        try await cancelled.value
        print("Local lesson text, PDF citations, limits, unsafe files and cancellation passed")
    }

    private static func makePDF(_ url: URL, pages: Int = 2, locked: Bool = false) throws {
        var frame = CGRect(x: 0, y: 0, width: 480, height: 240)
        let options: [String: Any] = locked ? [kCGPDFContextOwnerPassword as String: "fixture-owner",
                                               kCGPDFContextUserPassword as String: "fixture-reader"] : [:]
        guard let context = CGContext(url as CFURL, mediaBox: &frame, options as CFDictionary) else {
            throw FixtureError.pdf
        }
        for index in 0..<pages {
            context.beginPDFPage(nil)
            if index == 1 {
                let text = NSAttributedString(string: "Blue whales breathe air.", attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 16, nil)
                ])
                context.textPosition = CGPoint(x: 20, y: 120)
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
    }

    private static func run() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: root) }
        func file(_ name: String, _ data: Data) throws -> URL {
            let url = root.appendingPathComponent(name)
            try data.write(to: url)
            return url
        }
        func reject(_ url: URL, _ reason: LessonFile.Failure) throws {
            do {
                _ = try LessonFile.read(url)
                throw FixtureError.missingRejection
            } catch let failure as LessonFile.Failure {
                guard failure == reason, !failure.localizedDescription.contains(root.path) else {
                    print("Expected \(reason), received \(failure)")
                    throw FixtureError.unexpectedFailure
                }
            }
        }

        let text = try file("lesson.TXT", Data("\u{FEFF}Café\r\n\r\nOpen Chrome".utf8))
        let reference = try LessonFile.read(text)
        precondition(reference.passages.first?.text == "Café")
        precondition(reference.passages.last?.location == "Line 3" && reference.passages.last?.text == "Open Chrome")
        let notes = try LessonFile.read(file("notes.md", Data(String(repeating: "practice ", count: 20_000).utf8)))
        precondition(notes.truncated)
        let pdf = root.appendingPathComponent("lesson.pdf")
        try makePDF(pdf)
        let book = try LessonFile.read(pdf)
        precondition(book.passages.first?.location == "Page 2" && book.passages.first?.text == "Blue whales breathe air.")
        try makePDF(pdf, locked: true)
        try reject(pdf, .locked)
        try makePDF(pdf, pages: 1)
        try reject(pdf, .empty)
        try makePDF(pdf, pages: 101)
        try reject(pdf, .size)
        try reject(file("large.pdf", Data(count: 8 * 1_048_576 + 1)), .size)
        try reject(file("large.txt", Data(count: 1_048_577)), .size)
        try reject(file("empty.md", Data("   \n".utf8)), .empty)
        try reject(file("wrong.pdf", Data("plain text".utf8)), .format)
        try reject(file("wrong.txt", Data("%PDF-1.7".utf8)), .format)
        try reject(file("control.txt", Data([65, 0, 66])), .format)
        try reject(file("invalid.txt", Data([0xFF, 0xFF])), .format)
        try reject(file("notes.rtf", Data("text".utf8)), .format)
        try reject(URL(string: "https://example.invalid/file.pdf")!, .local)
        try reject(URL(string: "file://example.invalid/file.txt")!, .local)
        let link = root.appendingPathComponent("alias.txt")
        try files.createSymbolicLink(at: link, withDestinationURL: text)
        try reject(link, .local)
        let folder = root.appendingPathComponent("folder")
        try files.createSymbolicLink(at: folder, withDestinationURL: root)
        try reject(folder.appendingPathComponent("lesson.TXT"), .local)
        let cloud = root.appendingPathComponent("CloudStorage")
        try files.createDirectory(at: cloud, withIntermediateDirectories: false)
        try reject(file("CloudStorage/test.txt", Data("text".utf8)), .local)
        let hardLink = root.appendingPathComponent("hard.txt")
        try files.linkItem(at: text, to: hardLink)
        try reject(hardLink, .local)
    }
}
