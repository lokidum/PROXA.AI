import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Standalone Vision integration check. Only synthetic local files enter the reader.
/// Never print recognised text or send it to the command executor.
@main
struct ImageFixture {
    private enum FixtureError: Error { case render, encode, orientation, wrongText, unexpectedResult }

    private static func makeImage(at url: URL, type: UTType, text: Bool = true,
                                  inverted: Bool = false, width: Int = 1200, height: Int = 420) throws {
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw FixtureError.render }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if inverted {
            context.translateBy(x: CGFloat(width), y: CGFloat(height))
            context.rotate(by: .pi)
        }
        if text {
            let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 84, nil)
            for (index, phrase) in ["Open Finder", "Stop now"].enumerated() {
                let attributed = NSAttributedString(string: phrase, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
                ])
                context.textPosition = CGPoint(x: 90, y: 260 - index * 160)
                CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
            }
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw FixtureError.encode }
        let properties: [CFString: Any] = [kCGImagePropertyOrientation: inverted ? 3 : 1]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.encode }
        if inverted {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  metadata[kCGImagePropertyOrientation] as? Int == 3 else { throw FixtureError.orientation }
        }
    }

    static func main() async throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--sample" {
            let output = URL(fileURLWithPath: CommandLine.arguments[2])
            guard output.deletingLastPathComponent().path == "/private/tmp",
                  output.pathExtension == "png" else { throw FixtureError.encode }
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try makeImage(at: temporary, type: .png)
            try Data(contentsOf: temporary).write(to: output, options: .withoutOverwriting)
            return
        }
        // Mirror the app's background Vision request and let the main queue run.
        try await Task.detached(priority: .userInitiated) { try runChecks() }.value
    }

    private static func runChecks() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("proxa-image-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: root) }
        var checks = 0
        func verify(_ url: URL) throws {
            let scan = try ImageReader().scan(url)
            let lines = scan.lines.map {
                $0.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
            guard lines == ["Open Finder", "Stop now"] else { throw FixtureError.wrongText }
            checks += 1
            let top = scan.lines[0].box
            let bottom = scan.lines[1].box
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            guard scan.image.width == 1200, scan.image.height == 420,
                  unit.contains(top), unit.contains(bottom), top.minY > bottom.maxY,
                  top.contains(CGPoint(x: 0.24, y: 0.69)),
                  bottom.contains(CGPoint(x: 0.18, y: 0.30)) else { throw FixtureError.orientation }
            checks += 1
        }
        func reject(_ url: URL, _ expected: ImageReadError, reader: ImageReader = ImageReader()) throws {
            do { _ = try reader.read(url); throw FixtureError.unexpectedResult }
            catch let error as ImageReadError {
                guard error == expected else { throw error }
                checks += 1
            }
        }

        let png = root.appendingPathComponent("two-lines.png")
        try makeImage(at: png, type: .png)
        try verify(png)
        let jpeg = root.appendingPathComponent("two-lines.jpg")
        try makeImage(at: jpeg, type: .jpeg)
        try verify(jpeg)
        let rotated = root.appendingPathComponent("rotated.jpg")
        try makeImage(at: rotated, type: .jpeg, inverted: true)
        try verify(rotated)

        let blank = root.appendingPathComponent("blank.png")
        try makeImage(at: blank, type: .png, text: false)
        try reject(blank, .empty)
        let cancelled = ImageReader()
        cancelled.cancel()
        try reject(png, .cancelled, reader: cancelled)
        let corrupt = root.appendingPathComponent("corrupt.png")
        try Data("not an image".utf8).write(to: corrupt)
        try reject(corrupt, .invalid)
        let unsupported = root.appendingPathComponent("disguised.png")
        try makeImage(at: unsupported, type: .tiff)
        try reject(unsupported, .invalid)
        let link = root.appendingPathComponent("link.jpg")
        try files.createSymbolicLink(at: link, withDestinationURL: jpeg)
        try reject(link, .invalid)
        let wide = root.appendingPathComponent("wide.png")
        try makeImage(at: wide, type: .png, text: false, width: 12_001, height: 8)
        try reject(wide, .tooLarge)
        let large = root.appendingPathComponent("large.png")
        try files.copyItem(at: png, to: large)
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: 16 * 1024 * 1024 + 1)
        try handle.close()
        try reject(large, .tooLarge)
        print("\(checks) local Vision image checks passed")
    }
}
