import AppKit

let folder = URL(fileURLWithPath:CommandLine.arguments[1])
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let size = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x:CGFloat(size)/512,y:CGFloat(size)/512)
        let shape = NSBezierPath(roundedRect: NSRect(x: 42, y: 42, width: 428, height: 428),
                                 xRadius: 110, yRadius: 110)
        let ice = NSColor(srgbRed: 0.96, green: 0.99, blue: 1, alpha: 1)
        let sky = NSColor(srgbRed: 0.80, green: 0.90, blue: 1, alpha: 1)
        NSGradient(starting: ice, ending: sky)!.draw(in: shape, angle: -60)
        NSColor.white.withAlphaComponent(0.95).setStroke()
        shape.lineWidth = 4
        shape.stroke()
        // Convert the top-left origin of the mark to the bitmap's coordinates.
        let graphics = context.cgContext
        graphics.translateBy(x: 0, y: 512)
        graphics.scaleBy(x: 1, y: -1)
        graphics.addPath(WaveRibbons().path(in: CGRect(x: 98, y: 164, width: 316, height: 184)).cgPath)
        graphics.clip()
        let crest = NSColor(srgbRed: 0, green: 0.65, blue: 1, alpha: 1)
        let deep = NSColor(srgbRed: 0, green: 0.4, blue: 0.95, alpha: 1)
        NSGradient(starting: crest, ending: deep)!.draw(in: NSRect(x: 95, y: 160, width: 322, height: 192), angle: 45)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
