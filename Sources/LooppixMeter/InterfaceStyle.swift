import SwiftUI
import MeterCore

// Native desktop density: keep the compact geometry while making small text
// and separators readable on both opaque and glass surfaces.
enum MeterInk {
    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.105, green: 0.11, blue: 0.12) : Color(red: 0.973, green: 0.973, blue: 0.961)
    }
    static func secondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white.opacity(0.78) : .black.opacity(0.68)
    }
    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white.opacity(0.65) : .black.opacity(0.58)
    }
    static func separator(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white.opacity(0.12) : .black.opacity(0.10)
    }
}

extension Color {
    init(_ rgb: AccentRGB) { self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1) }
}

struct MeterActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minHeight: 26)
            .padding(.horizontal, 4)
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : 0))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
    }
}

// Explicit type alias selects the stable property wrapper on CLT SDKs that
// declare the newer @State macro without shipping its compiler plugin.
private typealias StoredViewState<Value> = SwiftUI.State<Value>

struct MeterHover: ViewModifier {
    @StoredViewState private var hovering = false
    func body(content: Content) -> some View {
        content.background(Color.primary.opacity(hovering ? 0.065 : 0))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .onHover { hovering = $0 }
    }
}

// Categorical chart colors are opaque and independent of the glass opacity and
// quota-status accent. Labels and values remain available without color vision.
enum UsagePalette {
    static func surfaceRGB(dark: Bool) -> AccentRGB { AccentRGB(hex: dark ? "#252629" : "#FFFFFF")! }
    static func surface(_ scheme: ColorScheme) -> Color {
        let value = surfaceRGB(dark: scheme == .dark)
        return Color(red: value.red, green: value.green, blue: value.blue)
    }
    static let greenLight = ["#17553B", "#2C8958", "#6DB98B", "#B6DCC2"]
    static let greenDark = ["#2B8A60", "#54B985", "#8DD5AA", "#CDEBD7"]
    static func normalizedCustom(_ colors: [String]) -> [String] {
        (0..<4).map { index in
            index < colors.count ? (AccentRGB(hex: colors[index])?.hex ?? greenLight[index]) : greenLight[index]
        }
    }
    static func colors(palette: UsageColorScheme, dark: Bool, custom: [String] = []) -> [String] {
        switch palette {
        case .green: return dark ? greenDark : greenLight
        case .colorful: return dark ? ["#75A4FF", "#D19AFF", "#4DD5DE", "#B2BDCF"] : ["#2863CF", "#8E43BC", "#007782", "#596A83"]
        case .custom: return normalizedCustom(custom)
        }
    }
    static func swatch(index: Int, dark: Bool, palette: UsageColorScheme = .green, custom: [String] = []) -> AccentRGB {
        AccentRGB(hex: colors(palette: palette, dark: dark, custom: custom)[min(3, max(0, index))])!
    }
    static func rgb(index: Int, dark: Bool, palette: UsageColorScheme = .green, custom: [String] = []) -> AccentRGB {
        swatch(index: index, dark: dark, palette: palette, custom: custom).readable(dark: dark).readable(on: surfaceRGB(dark: dark), lighten: dark)
    }
    static func color(index: Int, scheme: ColorScheme, palette: UsageColorScheme = .green, custom: [String] = [], text: Bool = false) -> Color {
        let value = text ? rgb(index: index, dark: scheme == .dark, palette: palette, custom: custom) : swatch(index: index, dark: scheme == .dark, palette: palette, custom: custom)
        return Color(red: value.red, green: value.green, blue: value.blue)
    }
}

enum UsageColorScheme: String, CaseIterable {
    case green, colorful, custom
    var title: String {
        switch self { case .green: return I18n.t("settings.appearance.palette.green"); case .colorful: return I18n.t("settings.appearance.palette.colorful"); case .custom: return I18n.t("settings.appearance.palette.custom") }
    }
}

// Back arrow and page title, the same on every page that has something to go back to.
struct MeterBackHeader: View {
    @ObservedObject var model: MeterModel
    let title: String
    let help: String
    let spoken: String
    var showsPreview = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 6) {
            Button(action: action) {
                Image(systemName: "chevron.left").font(.system(size: model.scaled(12), weight: .medium))
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).modifier(MeterHover()).help(help).accessibilityLabel(spoken)
            Text(title).font(.system(size: model.scaled(14), weight: .semibold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if showsPreview { Text(I18n.t("mac.design")).font(.system(size: model.scaled(9))).foregroundStyle(MeterInk.muted(scheme)) }
        }.padding(.leading, 14).padding(.trailing, 22).frame(height: MeterLayout.headerHeight)
    }
}

// As tall as its content, but never taller than the limit. Meant for one scroll view.
struct CappedHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, max(limit, 0)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}
