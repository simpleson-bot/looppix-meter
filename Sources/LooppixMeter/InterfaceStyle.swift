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
        switch self { case .green: return "层次绿"; case .colorful: return "彩色对比"; case .custom: return "自定义" }
    }
}
