import Foundation

public enum MeterBackgroundStyle: String, CaseIterable, Sendable {
    case solid, translucent, frosted
    public var title: String {
        switch self {
        case .solid: return I18n.t("settings.appearance.background.solid")
        case .translucent: return I18n.t("settings.appearance.background.translucent")
        case .frosted: return I18n.t("settings.appearance.background.frosted")
        }
    }
}

public enum FrostTransparency {
    public static let defaultValue: Double = 80
    public static func normalized(_ value: Double) -> Double {
        value.isFinite ? min(100, max(0, value)) : defaultValue
    }
    // Only backdrop layers change. Keep foreground ink fully opaque.
    public static func tintOpacity(_ value: Double, dark: Bool) -> Double {
        let level = normalized(value) / 100
        let existing = dark ? 0.12 : 0.045
        if level <= 0.8 { return 1 - (1 - existing) * level / 0.8 }
        return existing * (1 - level) / 0.2
    }
    public static func materialOpacity(_ value: Double) -> Double {
        1 - normalized(value) / 100 * 0.2
    }
    public static func translucentOpacity(_ value: Double, dark: Bool) -> Double {
        1 - normalized(value) / 100 * (dark ? 0.4 : 0.3)
    }
}

public struct AccentRGB: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public init?(hex: String) {
        let raw = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard raw.count == 6, raw.allSatisfy({ $0.isASCII && $0.isHexDigit }), let value = UInt32(raw, radix: 16) else { return nil }
        red = Double((value >> 16) & 255) / 255; green = Double((value >> 8) & 255) / 255; blue = Double(value & 255) / 255
    }
    private init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }
    public var hex: String { String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded())) }
    private var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
    public func contrast(with other: AccentRGB) -> Double {
        (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
    }
    // Preserve hue while keeping small status text legible on the current surface.
    public func readable(dark: Bool) -> AccentRGB {
        let background = AccentRGB(hex: dark ? "#1B1C1F" : "#F8F8F5")!
        return readable(on: background, lighten: dark)
    }
    public func readable(on background: AccentRGB, lighten: Bool) -> AccentRGB {
        if contrast(with: background) >= 4.5 { return self }
        let target = lighten ? 1.0 : 0.0
        for step in 1...20 {
            let t = Double(step) / 20
            let candidate = AccentRGB(red: red + (target - red) * t, green: green + (target - green) * t, blue: blue + (target - blue) * t)
            if candidate.contrast(with: background) >= 4.5 { return candidate }
        }
        return AccentRGB(red: target, green: target, blue: target)
    }
}

public enum MeterLayout {
    public static let width: Double = 340
    public static let headerHeight: Double = 48
    public static let heroHeight: Double = 118
    public static let rowHeight: Double = 44
    public static let resetHeight: Double = 38
    public static func quotaCardHeight(windowCount: Int) -> Double { min(188, 64 + Double(max(0, windowCount - 1)) * 56) }
    public static func amountSize(for size: MeterTextSize) -> Double { 62 + (size.scale - 1) * 34 }
}
