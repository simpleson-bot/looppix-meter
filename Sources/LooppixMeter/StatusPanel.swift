import AppKit
import SwiftUI

// A clear window lets each surface control its own opacity. NSPopover adds an
// independent material underneath its contents, making transparency look alike.
final class StatusPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    // The purity cards hold little to tab to, so a small screen needs the keys. Controls with their own use for them come first.
    override func keyDown(with event: NSEvent) {
        if !scroll(by: event) { super.keyDown(with: event) }
    }
    private func scroll(by event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let root = contentView, let view = StatusPanel.scrollable(in: root), let document = view.documentView else { return false }
        let clip = view.contentView
        let page = clip.bounds.height * 0.85
        let bottom = document.frame.height - clip.bounds.height
        // Distance from the top, whichever way the document counts.
        var offset = document.isFlipped ? clip.bounds.origin.y : bottom - clip.bounds.origin.y
        switch event.keyCode {
        case 125: offset += 40
        case 126: offset -= 40
        case 121: offset += page
        case 116: offset -= page
        case 115: offset = 0
        case 119: offset = bottom
        default: return false
        }
        offset = min(max(offset, 0), bottom)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: document.isFlipped ? offset : bottom - offset))
        view.reflectScrolledClipView(clip)
        return true
    }
    private static func scrollable(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, let document = scroll.documentView,
           document.frame.height > scroll.contentView.bounds.height + 1 { return scroll }
        for child in view.subviews {
            if let found = scrollable(in: child) { return found }
        }
        return nil
    }
}

final class ClearMeterHost<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }
}

struct MeterWindowContent: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        MeterPanel(model: model)
            .accessibilityHidden(model.frostControlsVisible)
            .overlay {
                if model.frostControlsVisible {
                    ZStack(alignment: .bottom) {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { model.frostControlsVisible = false }
                            .accessibilityHidden(true)
                        FrostControls(model: model)
                            .background(MeterInk.surface(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme), lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.22), radius: 16, y: 5)
                            .padding(.bottom, 48)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.12 : 0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
            .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
}
