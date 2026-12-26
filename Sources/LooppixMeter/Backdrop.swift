import AppKit
import SwiftUI
import MeterCore

private struct BackdropBlendKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var meterBlendWithinWindow: Bool {
        get { self[BackdropBlendKey.self] }
        set { self[BackdropBlendKey.self] = newValue }
    }
}

struct NativeFrostedView: NSViewRepresentable {
    let withinWindow: Bool
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = withinWindow ? .withinWindow : .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = .hudWindow; view.blendingMode = withinWindow ? .withinWindow : .behindWindow; view.state = .active
    }
}

struct MeterBackdrop: View {
    let style: MeterBackgroundStyle
    var transparency: Double = FrostTransparency.defaultValue
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.meterBlendWithinWindow) private var withinWindow
    private var base: Color { MeterInk.surface(scheme) }
    @ViewBuilder var body: some View {
        if reduceTransparency || style == .solid {
            base
        } else if style == .frosted {
            ZStack {
                NativeFrostedView(withinWindow: withinWindow)
                    .opacity(FrostTransparency.materialOpacity(transparency))
                base.opacity(FrostTransparency.tintOpacity(transparency, dark: scheme == .dark))
                LinearGradient(colors: [.white.opacity((scheme == .dark ? 0.015 : 0.045) * min(1, FrostTransparency.normalized(transparency) / 80)), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        } else {
            base.opacity(FrostTransparency.translucentOpacity(transparency, dark: scheme == .dark))
        }
    }
}
