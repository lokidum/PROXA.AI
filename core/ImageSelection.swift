import Foundation
import CoreGraphics

enum ImageGeometry {
    /// Vision's origin is at the bottom left. The view centres a fitted image.
    static func rect(_ box: CGRect, image: CGSize, canvas: CGSize) -> CGRect? {
        guard [image.width,image.height,canvas.width,canvas.height,box.size.width,box.size.height]
            .allSatisfy({ $0.isFinite && $0 > 0 }),
              box.minX >= 0, box.minY >= 0, box.maxX <= 1, box.maxY <= 1 else { return nil }
        let scale = min(canvas.width / image.width, canvas.height / image.height)
        let width = image.width * scale
        let height = image.height * scale
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        return CGRect(x:(canvas.width-width)/2 + box.minX*width,
                      y:(canvas.height-height)/2 + (1-box.maxY)*height,
                      width:box.width*width,height:box.height*height)
    }
}

struct ImageSelection {
    let lines: [String]
    let revision: UUID

    init(lines: [String], revision: UUID) throws {
        guard !lines.isEmpty else { throw ImageText.Failure.empty }
        guard lines.count <= 500 else { throw ImageText.Failure.full }
        var remaining = 30_000 - (lines.count - 1)
        for line in lines {
            guard line.utf16.prefix(remaining + 1).count <= remaining else { throw ImageText.Failure.full }
            remaining -= line.utf16.count
            guard !line.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  !line.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint ||
                    $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) })
            else { throw ImageText.Failure.unsafe }
        }
        self.lines = lines
        self.revision = revision
    }

    func proposal(_ selected: Set<Int>, draft: Draft) -> ImageText? {
        guard !selected.isEmpty, selected.allSatisfy(lines.indices.contains) else { return nil }
        let text = selected.sorted().map { lines[$0] }.joined(separator:"\n")
        return try? ImageText(text,draft:draft,revision:revision)
    }
}
