import AppKit
import SwiftUI
import MeterCore

// Controlled native-material visual check. No account connection or preferences
// are changed. Within-window blending lets a single window capture show blur;
// the menu-bar panel uses the default behind-window mode instead.
final class SurfaceReferenceView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let colors: [NSColor] = [.systemBlue, .systemOrange, .systemPink, .systemTeal]
        for row in 0...Int(bounds.height / 60) {
            for column in 0...Int(bounds.width / 60) {
                colors[(row + column) % colors.count].setFill()
                NSRect(x: column * 60, y: row * 60, width: 60, height: 60).fill()
            }
        }
        for y in stride(from: 16, through: Int(bounds.height), by: 60) {
            ("LOOPPIX   BACKDROP   CHECK" as NSString).draw(at: NSPoint(x: 24, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .bold), .foregroundColor: NSColor.white])
        }
    }
}

@MainActor func makeSurfaceDemo(theme: String) -> NSWindow {
    if CommandLine.arguments.contains("--controls-only") {
        let preview = MeterModel(preview: true); preview.applyPreview(.green)
        preview.appearance = theme; preview.textSizeRaw = "standard"
        preview.frostTransparency = FrostTransparency.defaultValue
        let host = ClearMeterHost(rootView: FrostControls(model: preview))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "磨砂透明度 · 控件实测（模拟数据）"
        window.appearance = NSAppearance(named: theme == "light" ? .aqua : .darkAqua)
        window.contentView = host; window.isReleasedWhenClosed = false
        window.center(); window.makeKeyAndOrderFront(nil)
        return window
    }
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 522), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "Looppix Meter · 背景对照（模拟数据／窗口内材质检查）"
    window.appearance = NSAppearance(named: theme == "light" ? .aqua : .darkAqua)
    let reference = SurfaceReferenceView(frame: window.contentView!.bounds)
    window.contentView = reference
    for (index, style) in MeterBackgroundStyle.allCases.enumerated() {
        let preview = MeterModel(preview: true); preview.applyPreview(.green)
        preview.appearance = theme; preview.textSizeRaw = "standard"
        preview.backgroundRaw = style.rawValue; preview.accentHex = "#199A61"
        let host = ClearMeterHost(rootView: MeterWindowContent(model: preview).environment(\.meterBlendWithinWindow, true))
        host.frame = NSRect(x: CGFloat(24 + index * 356), y: 24, width: 340, height: host.fittingSize.height)
        reference.addSubview(host)
        let label = NSTextField(labelWithString: style.title)
        label.font = .systemFont(ofSize: 16, weight: .bold); label.textColor = .white
        label.frame = NSRect(x: CGFloat(24 + index * 356), y: 478, width: 340, height: 24)
        reference.addSubview(label)
    }
    window.isReleasedWhenClosed = false; window.center()
    window.makeKeyAndOrderFront(nil)
    return window
}
