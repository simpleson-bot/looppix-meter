import AppKit
import Foundation
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for theme in ["light", "dark"] {
    let mode = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "base"
    let detail = mode == "details"
    let surfaces = mode == "surfaces"
    let states = surfaces ? ["background-solid", "background-translucent", "background-frosted", "accent-green", "accent-blue", "accent-cyan", "accent-purple", "accent-white"] : detail ? ["font-small", "font-standard", "font-large", "font-extraLarge", "credits-none", "credits-zero", "credits-no-expiry"] : ["green", "yellow", "red", "loading", "login", "offline", "missing", "unavailable", "stale"]
    let rowHeight = 630
    let width = 1112, height = 24 + ((states.count + 2) / 3) * rowHeight
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(srgbRed: 0.88, green: 0.88, blue: 0.87, alpha: 1).setFill(); NSRect(x: 0,y: 0,width: width,height: height).fill()
    for (index, state) in states.enumerated() {
        let x = 24 + (index % 3) * 364, y = height - 24 - (index / 3) * rowHeight
        let title = "\(theme) / \(state)" as NSString
        title.draw(at: NSPoint(x: x, y: y-18), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium),.foregroundColor:NSColor.black])
        if let image = NSImage(contentsOf: directory.appendingPathComponent("\(theme)-\(state).png")) {
            let h = image.size.height * 340 / image.size.width
            image.draw(in: NSRect(x: CGFloat(x),y: CGFloat(y)-30-h,width: 340,height: h))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("contact-\(theme)\(surfaces ? "-surfaces" : detail ? "-details" : "").png"))
}
