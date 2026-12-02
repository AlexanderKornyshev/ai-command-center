import AppKit
let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
let graphics = NSGraphicsContext(bitmapImageRep:bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
let plate = NSBezierPath(roundedRect:NSRect(x:60,y:60,width:904,height:904),xRadius:205,yRadius:205)
NSGradient(starting:NSColor(srgbRed:0.11,green:0.17,blue:0.25,alpha:1),ending:NSColor(srgbRed:0.02,green:0.035,blue:0.075,alpha:1))!.draw(in:plate,angle:120)
NSColor(srgbRed:0.23,green:0.74,blue:0.84,alpha:0.64).setStroke()
plate.lineWidth = 8
plate.stroke()
let cyan = NSColor(srgbRed:0.32,green:0.93,blue:0.96,alpha:1)
cyan.setStroke()
for (start,end) in [(16,74),(106,164),(196,254),(286,344)] {
    let arc = NSBezierPath()
    arc.appendArc(withCenter:NSPoint(x:512,y:512),radius:238,startAngle:CGFloat(start),endAngle:CGFloat(end))
    arc.lineWidth = 35
    arc.lineCapStyle = .round
    arc.stroke()
}
for (x,y) in [(0,1),(0,-1),(1,0),(-1,0)] {
    let line = NSBezierPath()
    line.move(to:NSPoint(x:512+158*x,y:512+158*y))
    line.line(to:NSPoint(x:512+284*x,y:512+284*y))
    line.lineWidth = 26
    line.lineCapStyle = .round
    line.stroke()
}
cyan.setFill()
NSBezierPath(ovalIn:NSRect(x:457,y:457,width:110,height:110)).fill()
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))

