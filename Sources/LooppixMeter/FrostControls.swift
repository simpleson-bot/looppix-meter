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
        if reduceTransparency { return "系统已开启“减少透明度”" }
        if model.backgroundStyle == .solid { return "纯色背景无需调节透明度" }
        return model.backgroundStyle == .frosted ? "轻磨砂，即时预览" : "透出背景，不添加模糊"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("背景与透明度").font(.system(size: model.scaled(13), weight: .semibold))
                Spacer()
                Button { model.frostControlsVisible = false } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 22)
                }.buttonStyle(MeterActionStyle()).accessibilityLabel("关闭背景设置")
            }.frame(height: 22)
            Picker("背景效果", selection: $model.backgroundRaw) {
                ForEach(MeterBackgroundStyle.allCases, id: \.rawValue) { style in Text(style.title).tag(style.rawValue) }
            }.pickerStyle(.segmented).font(.system(size: model.scaled(11))).frame(height: 28).disabled(reduceTransparency)
            HStack {
                Text("透明度").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                Spacer()
                Text("\(Int(model.frostTransparency.rounded()))%")
                    .font(.system(size: model.scaled(12), weight: .medium)).monospacedDigit().foregroundStyle(MeterInk.secondary(scheme))
            }.frame(height: 20)
            HStack(spacing: 8) {
                Button { model.frostTransparency -= 5 } label: { Image(systemName: "minus").frame(width: 20, height: 22) }
                    .buttonStyle(MeterActionStyle()).accessibilityLabel("降低背景透明度").disabled(disabled || model.frostTransparency <= 0)
                Slider(value: $model.frostTransparency, in: 0...100) { Text("背景透明度") }
                    .labelsHidden().disabled(disabled)
                    .accessibilityValue("\(Int(model.frostTransparency.rounded()))%，越高越透明")
                    .accessibilityHint("可用左右方向键微调，也可以点击两侧按钮")
                Button { model.frostTransparency += 5 } label: { Image(systemName: "plus").frame(width: 20, height: 22) }
                    .buttonStyle(MeterActionStyle()).accessibilityLabel("提高背景透明度").disabled(disabled || model.frostTransparency >= 100)
            }.frame(height: 28)
            HStack { Text("更厚实"); Spacer(); Text("更通透") }
                .font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme)).frame(height: 14)
            HStack {
                Text(hint).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1)
                Spacer(minLength: 2)
                Button("恢复默认") {
                    model.backgroundRaw = "frosted"; model.frostTransparency = FrostTransparency.defaultValue
                }.buttonStyle(MeterActionStyle()).font(.system(size: model.scaled(10))).disabled(reduceTransparency)
            }.frame(height: 24)
        }.padding(14).frame(width: 296, height: 208)
         .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
}
