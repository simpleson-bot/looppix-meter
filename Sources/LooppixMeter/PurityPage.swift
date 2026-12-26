import AppKit
import SwiftUI
import MeterCore

extension MeterModel {
    func purityColor(_ grade: PurityGrade, dark: Bool) -> NSColor {
        let hex: String
        switch grade {
        // Always greens, whatever colour the user picked for a sufficient quota.
        case .veryClean: hex = "#199A61"
        case .clean: hex = "#5FA02E"
        case .moderate: return interfaceColor(.yellow, dark: dark)
        case .elevated: hex = "#FF6410"
        case .highRisk: return interfaceColor(.red, dark: dark)
        case .unknown: return .secondaryLabelColor
        }
        let rgb = AccentRGB(hex: hex)!.readable(dark: dark)
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
    var purityCheckTitle: String {
        if purityBusy { return "检测中…" }
        let wait = Int(purityRetryAfter.rounded(.up))
        if wait > 0 { return "\(wait) 秒后可再次检测" }
        return purityState == .idle ? "检测" : "重新检测"
    }
    var purityCheckEnabled: Bool { !purityBusy && purityRetryAfter <= 0 }
    var purityNeedsSettings: Bool {
        switch purityState {
        case .needsKey, .invalidKey, .quotaExhausted, .keyUnreadable: return true
        case .idle, .checking, .ready, .offline, .rateLimited, .denied, .failed: return false
        }
    }
}

// Network purity lives inside the same 340-point panel. Nothing here sends a request except the check button.
struct PurityPage: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme
    private var current: PurityResult? { model.purityResultIsPrevious ? nil : model.purityResult }

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 10) {
                hero
                actions
                if let result = model.purityResult {
                    if model.purityResultIsPrevious { previousHeading(result) }
                    facts(result)
                }
                Text("结果仅供参考，不代表 AI 平台的判断；用分流规则时，测到的是访问检测网站的线路。")
                    .font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(.horizontal, 22).padding(.top, 2).padding(.bottom, 14)
        }
    }
    private var header: some View {
        HStack(spacing: 6) {
            Button { model.closePurityPage() } label: {
                Image(systemName: "chevron.left").font(.system(size: model.scaled(12), weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).modifier(MeterHover()).help("返回额度页（Esc）").accessibilityLabel("返回额度页")
            Text("网络纯净度").font(.system(size: model.scaled(14), weight: .semibold))
            Spacer()
            if model.isPreview { Text("设计预览").font(.system(size: model.scaled(9))).foregroundStyle(MeterInk.muted(scheme)) }
        }.padding(.leading, 14).padding(.trailing, 22).frame(height: MeterLayout.headerHeight)
    }
    private var headline: some View {
        Text(PurityText.pageTitle(model.purityState, result: model.purityResult, previous: model.purityResultIsPrevious))
            .font(.system(size: model.scaled(24), weight: .semibold)).lineLimit(1)
    }
    private var hero: some View {
        let flagged = current.map { PurityText.foundFlags($0) != nil } ?? false
        return VStack(alignment: .leading, spacing: current == nil ? 4 : 8) {
            if let result = current { verdict(result) } else { headline }
            Text(PurityText.pageDetail(model.purityState, result: model.purityResult, previous: model.purityResultIsPrevious))
                .font(.system(size: model.scaled(12), weight: flagged ? .semibold : .regular))
                .foregroundStyle(flagged ? Color.primary : MeterInk.secondary(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    // Grade on the left, purity number on the right; PurityEvaluator keeps the two in step.
    private func verdict(_ result: PurityResult) -> some View {
        let color = Color(nsColor: model.purityColor(result.grade, dark: scheme == .dark))
        let score = result.score
        return VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Circle().fill(color).frame(width: 10, height: 10)
                    .alignmentGuide(.firstTextBaseline) { dimensions in dimensions[.bottom] + 4 }
                headline.foregroundStyle(color)
                Spacer(minLength: 8)
                if score == nil {
                    Text(PurityText.score(score)).font(.system(size: model.scaled(12))).foregroundStyle(MeterInk.secondary(scheme))
                } else {
                    Text(PurityText.score(score)).font(.system(size: model.scaled(30), weight: .semibold, design: .rounded))
                        .monospacedDigit().foregroundStyle(color)
                }
            }
            HStack {
                Text("参考等级")
                Spacer(minLength: 8)
                if score != nil { Text("纯净度 · 越高越干净") }
            }.font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("参考等级 " + PurityText.gradeTitle(result.grade) + "，" + PurityText.scoreSpoken(score))
    }
    private var actions: some View {
        VStack(spacing: 8) {
            if model.purityNeedsSettings {
                Button { model.onShowToolSettings?() } label: {
                    Text("去设置填写密钥").font(.system(size: model.scaled(12), weight: .medium)).frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).controlSize(.large)
            }
            // Only the label changes each second, so the button keeps its place and keyboard focus.
            TimelineView(.periodic(from: Date(), by: 1)) { _ in
                Button { Task { await model.checkPurity() } } label: {
                    Text(model.purityCheckTitle).font(.system(size: model.scaled(12), weight: .medium)).monospacedDigit().frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).controlSize(.large).disabled(!model.purityCheckEnabled)
            }
        }
    }
    private func previousHeading(_ result: PurityResult) -> some View {
        HStack {
            Text("上次结果").font(.system(size: model.scaled(11), weight: .semibold))
            Spacer()
            Text(time(result.checkedAt)).font(.system(size: model.scaled(10.5))).foregroundStyle(MeterInk.secondary(scheme))
        }
    }
    private func facts(_ result: PurityResult) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if model.purityResultIsPrevious {
                fact("参考等级", PurityText.gradeTitle(result.grade))
                if let marks = PurityText.foundFlags(result) { fact("查到标记", marks) }
            }
            fact("出口地区", PurityText.place(result))
            fact("网络类型", PurityText.networkType(result.networkType))
            if model.purityResultIsPrevious { fact("纯净度", PurityText.score(result.score)) }
            Button { model.togglePurityDetails() } label: {
                HStack(spacing: 4) {
                    Text(model.purityDetailsVisible ? "收起详情" : "查看详情").font(.system(size: model.scaled(11), weight: .medium))
                    Image(systemName: model.purityDetailsVisible ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold)).accessibilityHidden(true)
                }.frame(minHeight: 20).contentShape(Rectangle())
            }.buttonStyle(.plain).modifier(MeterHover())
            if model.purityDetailsVisible { details(result) }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
         .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
         .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
    }
    private func details(_ result: PurityResult) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            addressRow(result)
            fact("运营商", result.provider ?? "未知")
            fact("识别为 VPN", PurityText.flag(result.vpn))
            fact("识别为代理", PurityText.flag(result.proxy))
            fact("识别为 Tor", PurityText.flag(result.tor))
            if let other = PurityText.otherFlags(result) { fact("其他标记", other) }
            fact("网站风险分", PurityText.risk(result.risk))
            fact("检测时间", time(result.checkedAt))
        }
    }
    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme)).fixedSize()
            Spacer(minLength: 14)
            Text(value).font(.system(size: model.scaled(11), weight: .semibold)).multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
    private func addressRow(_ result: PurityResult) -> some View {
        let shown = model.purityAddressVisible
        return HStack(spacing: 4) {
            Text("出口地址").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
            Spacer(minLength: 14)
            Text(shown ? result.ip : result.maskedIp).font(.system(size: model.scaled(11), weight: .semibold)).monospacedDigit()
            Button { model.togglePurityAddress() } label: {
                Image(systemName: shown ? "eye.slash" : "eye").font(.system(size: model.scaled(11))).frame(width: 24, height: 18).contentShape(Rectangle())
            }.buttonStyle(.plain).help(shown ? "隐藏完整地址" : "显示完整地址").accessibilityLabel(shown ? "隐藏完整地址" : "显示完整地址")
        }
    }
    private func time(_ date: Date) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "zh_CN"); formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}
