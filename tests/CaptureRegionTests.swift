import Foundation
import CoreGraphics

func checkCaptureRegion() {
    for origin in [CGPoint.zero, CGPoint(x: -1920, y: -224), CGPoint(x: 300, y: -1080),
                   CGPoint(x: 2400, y: 300), CGPoint(x: -128, y: 1000)] {
        let display = CGRect(origin: origin, size: CGSize(width: 1920, height: 1080))
        let window = CGRect(x: origin.x - 32, y: origin.y + 24, width: 1536, height: 768)
        let region = CGRect(x: origin.x + 24.25, y: origin.y + 42.75, width: 400.5, height: 53.25)
        for scale: CGFloat in [1, 1.25, 1.5, 2, 3, 4] {
            guard let mapped = CaptureRegion.make(region: region, window: window, display: display, scale: scale) else {
                check(false, "visible toolbar on a window spanning displays")
                continue
            }
            check(region.contains(mapped.global), "no pixels outside the verified toolbar")
            check(mapped.source.offsetBy(dx: origin.x, dy: origin.y) == mapped.global, "round trip across display origin")
            check(mapped.width == Int(floor(424.75 * scale) - ceil(24.25 * scale)), "inward horizontal crop")
            check(mapped.height == Int(floor(96 * scale) - ceil(42.75 * scale)), "inward vertical crop")
            check(mapped.source.minX == ceil(24.25 * scale) / scale &&
                  mapped.source.minY == ceil(42.75 * scale) / scale, "no menu bar offset or second Y flip")
        }
    }

    let display = CGRect(x: -6000, y: -400, width: 6000, height: 1600)
    let region = CGRect(x: -6000, y: -400, width: 2400, height: 96)
    func make(_ rect: CGRect, _ scale: CGFloat = 2) -> CaptureRegion? {
        CaptureRegion.make(region: rect, window: display, display: display, scale: scale)
    }
    let retina = make(region)
    check(retina?.width == 4800 && retina?.height == 192 && retina?.source.origin == .zero, "Retina left edge")
    check(make(region, 1)?.width == 2400, "standard display has no artificial upscaling")
    check(make(region.offsetBy(dx: 3600, dy: 1504)) != nil, "exact bottom right edge")
    check(make(CGRect(x: -5000, y: 0, width: 2400, height: 192))?.height == 384, "maximum safe buffer")
    check(make(region, 4) == nil, "over-wide buffer")
    check(make(CGRect(x: -5000, y: 0, width: 32, height: 193)) == nil, "over-tall buffer")
    check(make(CGRect(x: -30.4, y: 0, width: 0.1, height: 5)) == nil, "no whole pixels")
    check(CaptureRegion.make(region: region, window: display, display: display.offsetBy(dx: 0.1, dy: 0), scale: 2) == nil,
          "cross-display crop cannot be silently clipped")
    check(CaptureRegion.make(region: region, window: display.offsetBy(dx: 1, dy: 0), display: display, scale: 2) == nil,
          "crop outside window")
    for scale: CGFloat in [0, -1, 0.5, 4.1, .nan, .infinity, .greatestFiniteMagnitude] {
        check(make(region, scale) == nil, "invalid display scale")
    }
    for rect in [CGRect.zero, .infinite, .null, CGRect(x: -200, y: 20, width: -1, height: 3),
                 CGRect(x: CGFloat.nan, y: 0, width: 10, height: 5),
                 CGRect(x: -100, y: 0, width: CGFloat.greatestFiniteMagnitude, height: 10)] {
        check(make(rect) == nil, "invalid capture region")
        check(CaptureRegion.make(region: region, window: rect, display: display, scale: 2) == nil, "invalid window")
        check(CaptureRegion.make(region: region, window: display, display: rect, scale: 2) == nil, "invalid display")
    }
}
