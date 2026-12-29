import SwiftUI
import MeterCore

// Kept inside the main window: native drag, buttons and keyboard all share
// the same event target rather than a second transient popover window.
struct FrostControls: View {
    @ObservedObject var model: MeterModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    private var disabled: Bool { reduceTransparency || model.backgroundStyle == .solid }
    private var hint: String {
        if reduceTransparency { return I18n.t("mac.frost.reduced") }
        if model.backgroundStyle == .solid { return I18n.t("mac.frost.solid") }
        return model.backgroundStyle == .frosted ? I18n.t("mac.frost.light") : I18n.t("mac.frost.clear")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(I18n.t("mac.frost.title")).font(.system(size: model.scaled(13), weight: .semibold))
                Spacer()
                Button { model.frostControlsVisible = false } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 22)
                }.buttonStyle(MeterActionStyle()).accessibilityLabel(I18n.t("mac.frost.close"))
            }.frame(height: 22)
            Picker(I18n.t("settings.appearance.background"), selection: $model.backgroundRaw) {
                ForEach(MeterBackgroundStyle.allCases, id: \.rawValue) { style in Text(style.title).tag(style.rawValue) }
            }.pickerStyle(.segmented).font(.system(size: model.scaled(11))).frame(height: 28).disabled(reduceTransparency)
            HStack {
                Text(I18n.t("mac.frost.level")).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                Spacer()
                Text("\(Int(model.frostTransparency.rounded()))%")
                    .font(.system(size: model.scaled(12), weight: .medium)).monospacedDigit().foregroundStyle(MeterInk.secondary(scheme))
            }.frame(height: 20)
            HStack(spacing: 8) {
                Button { model.frostTransparency -= 5 } label: { Image(systemName: "minus").frame(width: 20, height: 22) }
                    .buttonStyle(MeterActionStyle()).accessibilityLabel(I18n.t("mac.frost.less")).disabled(disabled || model.frostTransparency <= 0)
                Slider(value: $model.frostTransparency, in: 0...100) { Text(I18n.t("settings.appearance.transparency")) }
                    .labelsHidden().disabled(disabled)
                    .accessibilityValue(I18n.f("mac.frost.spoken", ["n": Int(model.frostTransparency.rounded())]))
                    .accessibilityHint(I18n.t("mac.frost.help"))
                Button { model.frostTransparency += 5 } label: { Image(systemName: "plus").frame(width: 20, height: 22) }
                    .buttonStyle(MeterActionStyle()).accessibilityLabel(I18n.t("mac.frost.more")).disabled(disabled || model.frostTransparency >= 100)
            }.frame(height: 28)
            HStack { Text(I18n.t("settings.appearance.moreSolid")); Spacer(); Text(I18n.t("settings.appearance.moreClear")) }
                .font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme)).frame(minHeight: 14)
            HStack {
                Text(hint).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Button(I18n.t("mac.frost.default")) {
                    model.backgroundRaw = "frosted"; model.frostTransparency = FrostTransparency.defaultValue
                }.buttonStyle(MeterActionStyle()).font(.system(size: model.scaled(10))).disabled(reduceTransparency)
            }.frame(minHeight: 24)
        }.padding(14).frame(width: 296).frame(minHeight: 208)
         .environment(\.locale, I18n.current.locale)
         .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
}
