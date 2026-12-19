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
        let mist = NSColor(srgbRed: 245/255, green: 247/255, blue: 251/255, alpha: 1)
        NSGradient(starting: .white, ending: mist)!.draw(in: shape, angle: -60)
        NSColor.white.withAlphaComponent(0.95).setStroke()
        shape.lineWidth = 4
        shape.stroke()
        // Convert the top-left origin of the mark to the bitmap's coordinates.
        let graphics = context.cgContext
        graphics.translateBy(x: 0, y: 512)
        graphics.scaleBy(x: 1, y: -1)
        let bounds = CGRect(x: 89, y: 113, width: 334, height: 334)
        graphics.addPath(WaveRibbons().path(in: bounds).cgPath)
        graphics.setFillColor(NSColor(srgbRed: 85/255, green: 119/255, blue: 232/255, alpha: 1).cgColor)
        graphics.fillPath()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
