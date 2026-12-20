import Foundation
import CoreGraphics

/// Quartz coordinates have a top-left origin. Keep display-local points for
/// ScreenCaptureKit and global points for Vision results and AX hit tests.
struct CaptureRegion: Equatable, Sendable {
    let global: CGRect
    let source: CGRect
    let width: Int
    let height: Int

    private static func valid(_ rect: CGRect) -> Bool {
        let limit = CGFloat(Int32.max)
        return rect.size.width > 0 && rect.size.height > 0 &&
            [rect.origin.x, rect.origin.y, rect.maxX, rect.maxY].allSatisfy {
                $0.isFinite && abs($0) <= limit
            } && rect.maxX > rect.minX && rect.maxY > rect.minY
    }

    static func make(region: CGRect, window: CGRect, display: CGRect, scale: CGFloat) -> Self? {
        guard scale.isFinite, (1...4).contains(scale),
              valid(region), valid(window), valid(display),
              window.contains(region), display.contains(region) else { return nil }

        // Align both edges inward to this display's physical pixel grid.
        // Rounding width alone could include a neighbouring field.
        let local = region.offsetBy(dx: -display.minX, dy: -display.minY)
        let left = ceil(local.minX * scale)
        let top = ceil(local.minY * scale)
        let width = floor(local.maxX * scale) - left
        let height = floor(local.maxY * scale) - top
        guard (1...4800).contains(width), (1...384).contains(height) else { return nil }

        let source = CGRect(x: left / scale, y: top / scale, width: width / scale, height: height / scale)
        let global = source.offsetBy(dx: display.minX, dy: display.minY)
        guard local.contains(source), region.contains(global) else { return nil }
        return Self(global: global, source: source, width: Int(width), height: Int(height))
    }
}
