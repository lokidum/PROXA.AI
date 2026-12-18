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
        let shape = NSBezierPath(roundedRect:NSRect(x:42,y:42,width:428,height:428),xRadius:103,yRadius:103)
        let mint = NSColor(srgbRed:0.47,green:0.95,blue:0.83,alpha:1)
        let blue = NSColor(srgbRed:0.44,green:0.64,blue:1,alpha:1)
        NSGradient(starting:mint,ending:blue)!.draw(in:shape,angle:-50)
        NSColor(srgbRed:0.065,green:0.085,blue:0.12,alpha:1).setFill()
        for (i,h) in [77,165,270,129,204,85].enumerated() {
            NSBezierPath(roundedRect:NSRect(x:120+i*48,y:256-h/2,width:32,height:h),xRadius:16,yRadius:16).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
