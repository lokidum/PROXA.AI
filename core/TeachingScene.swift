import Foundation
import CoreGraphics

/// A single inert annotation. Only the placement routine can create one.
/// The frame uses AppKit screen points. Shapes use a top-left unit square
/// local to that frame, so rendering never needs the desktop or its pixels.
struct TeachingScene: Sendable {
    let frame: CGRect
    let label: String
    let box: CGRect
    let pill: CGRect
    let tail: CGPoint
    let tip: CGPoint

    private static func bounded(_ rect: CGRect) -> Bool {
        [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].allSatisfy {
            $0.isFinite && abs($0) <= 100_000
        } && rect.size.width > 0 && rect.size.height > 0
    }

    init?(target: CGRect, label: String, textWidth: CGFloat, visible: CGRect, avoiding: [CGRect]) {
        guard Self.bounded(visible), Self.bounded(target), visible.contains(target),
              (4...640).contains(target.width), (4...300).contains(target.height),
              avoiding.count <= 32, avoiding.allSatisfy({ $0 == .zero || Self.bounded($0) }),
              (1...340).contains(textWidth), label.utf8.count <= 100, (1...48).contains(label.count),
              label.first?.isWhitespace == false, label.last?.isWhitespace == false,
              label.unicodeScalars.allSatisfy({ !$0.properties.isDefaultIgnorableCodePoint &&
                  !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) })
        else { return nil }

        let area = visible.insetBy(dx: 8, dy: 8)
        let outline = target.insetBy(dx: -6, dy: -6).intersection(area)
        let width = max(72, ceil(textWidth) + 34)
        let height: CGFloat = 36
        guard area.width >= width, area.height >= height, outline.width >= 8, outline.height >= 8,
              outline.contains(CGPoint(x: target.midX, y: target.midY)) else { return nil }

        let x = min(max(area.minX, outline.midX - width / 2), area.maxX - width)
        let y = min(max(area.minY, outline.midY - height / 2), area.maxY - height)
        let gap: CGFloat = 38
        let positions = [
            CGRect(x: outline.maxX + gap, y: y, width: width, height: height),
            CGRect(x: outline.minX - gap - width, y: y, width: width, height: height),
            CGRect(x: x, y: outline.minY - gap - height, width: width, height: height),
            CGRect(x: x, y: outline.maxY + gap, width: width, height: height)
        ]
        // Reserve the entire connecting corridor, including the leader arrow.
        guard let card = positions.first(where: { candidate in
            let region = candidate.union(outline).insetBy(dx: -4, dy: -4)
            return area.contains(candidate) && !avoiding.contains { !$0.isEmpty && region.intersects($0) }
        }) else { return nil }
        let bounds = card.union(outline).insetBy(dx: -8, dy: -8).intersection(visible)
        guard Self.bounded(bounds), visible.contains(bounds) else { return nil }
        func unit(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - bounds.minX) / bounds.width, y: (bounds.maxY - point.y) / bounds.height)
        }
        func unitRect(_ rect: CGRect) -> CGRect {
            CGRect(origin: unit(CGPoint(x: rect.minX, y: rect.maxY)),
                   size: CGSize(width: rect.width / bounds.width, height: rect.height / bounds.height))
        }
        let start, end: CGPoint
        if card.minX > outline.maxX || card.maxX < outline.minX {
            let right = card.minX > outline.maxX
            start = CGPoint(x: right ? card.minX : card.maxX, y: card.midY)
            end = CGPoint(x: right ? outline.maxX + 5 : outline.minX - 5, y: outline.midY)
        } else {
            let above = card.minY > outline.maxY
            start = CGPoint(x: min(max(outline.midX, card.minX + 18), card.maxX - 18),
                            y: above ? card.minY : card.maxY)
            end = CGPoint(x: outline.midX, y: above ? outline.maxY + 5 : outline.minY - 5)
        }
        self.frame = bounds
        self.label = label
        self.box = unitRect(outline)
        self.pill = unitRect(card)
        self.tail = unit(start)
        self.tip = unit(end)
        let canvas = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard canvas.contains(box), canvas.contains(pill), canvas.contains(tail), canvas.contains(tip),
              !box.intersects(pill) else { return nil }
    }
}
