import AppKit
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let data = try Data(contentsOf: root.appendingPathComponent("Assets/mark-paths.json"))
let paths = try JSONSerialization.jsonObject(with: data) as! [[[Double]]]
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for (name, pixels) in [("icon_16x16",16),("icon_16x16@2x",32),("icon_32x32",32),("icon_32x32@2x",64),("icon_128x128",128),("icon_128x128@2x",256),("icon_256x256",256),("icon_256x256@2x",512),("icon_512x512",512),("icon_512x512@2x",1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.translateBy(x: 0, y: CGFloat(pixels)); c.scaleBy(x: CGFloat(pixels)/1024, y: -CGFloat(pixels)/1024)
    c.setFillColor(NSColor(srgbRed: 0.065, green: 0.07, blue: 0.075, alpha: 1).cgColor)
    c.addPath(CGPath(roundedRect: CGRect(x: 65, y: 65, width: 894, height: 894), cornerWidth: 205, cornerHeight: 205, transform: nil));c.fillPath()
    c.translateBy(x: 303, y: 170); c.scaleBy(x: 1.67, y: 1.67)
    c.setFillColor(NSColor.white.cgColor)
    let p = CGMutablePath()
    for polygon in paths {
        for (i, point) in polygon.enumerated() {
            let q = CGPoint(x: point[0], y: point[1])
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        };p.closeSubpath()
    }
    c.addPath(p);c.drawPath(using: .eoFill)
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name+".png"))
}
