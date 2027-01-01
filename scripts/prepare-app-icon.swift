import AppKit
// Normalize the generated tile to a clean system icon silhouette at every size.
let source = NSImage(contentsOfFile: "Assets/MarkNote-rounded.png")!
let sizes = [16,32,128,256,512]
for size in sizes {
    for scale in [1,2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        let factor = CGFloat(pixels)/1024
        let tile = NSRect(x:100*factor,y:100*factor,width:824*factor,height:824*factor)
        NSBezierPath(roundedRect:tile,xRadius:180*factor,yRadius:180*factor).addClip()
        source.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels),from:.zero,operation:.sourceOver,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Assets/MarkNote.iconset/icon_\(size)x\(size)\(suffix).png"))
    }
}
