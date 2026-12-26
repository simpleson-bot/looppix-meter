import AppKit
import SwiftUI

// A clear window lets each surface control its own opacity. NSPopover adds an
// independent material underneath its contents, making transparency look alike.
final class StatusPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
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
