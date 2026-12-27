import SwiftUI
import AppKit
import MeterCore

extension MeterState {
    var nsColor: NSColor {
        switch self {
        case .green: return NSColor(srgbRed: 0.10, green: 0.70, blue: 0.43, alpha: 1)
        case .yellow: return NSColor(srgbRed: 0.96, green: 0.69, blue: 0.16, alpha: 1)
        case .red: return NSColor(srgbRed: 0.95, green: 0.29, blue: 0.31, alpha: 1)
        default: return .secondaryLabelColor
        }
    }
}

struct LogoMark: Shape {
    func path(in rect: CGRect) -> Path {
        let polygons = BrandGeometry.paths
        let scale = min(rect.width / 250, rect.height / 407)
        let x = rect.midX - 125 * scale, y = rect.midY - 203.5 * scale
        var p = Path()
        for polygon in polygons {
            for (i, point) in polygon.enumerated() {
                let q = CGPoint(x: x + point[0] * scale, y: y + point[1] * scale)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
        }
        return p
    }
}

struct MeterPanel: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme
    private var state: MeterState { model.displayedState }
    private var card: Color {
        if model.backgroundStyle != .solid { return scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.48) }
        return scheme == .dark ? Color.white.opacity(0.045) : .white
    }
    private func tint(_ state: MeterState) -> Color { Color(nsColor: model.interfaceColor(state, dark: scheme == .dark)) }
    var body: some View {
        VStack(spacing: 0) {
            if model.purityPageVisible { PurityPage(model: model) } else { quotaPage }
        }
        .frame(width: model.panelWidth)
        .background(MeterBackdrop(style: model.backgroundStyle, transparency: model.frostTransparency))
        .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
    private var quotaPage: some View {
        VStack(spacing: 0) {
            header
            if model.toolTabsVisible { toolTabs }
            VStack(alignment: .leading, spacing: 0) {
                toolContent
                statusLine
            }.padding(.horizontal, 22).padding(.bottom, 10)
            footer
        }
    }
    // While both tools show a quota, each gets the height of the taller one, so switching never moves the panel.
    // Sign-in, missing and error pages carry different content and keep their own height.
    private var sharesHeight: Bool {
        model.toolTabsVisible && state.isQuota && model.antigravity.status.state.isQuota
    }
    @ViewBuilder private var toolContent: some View {
        if sharesHeight {
            ZStack(alignment: .top) {
                if model.visibleTool == .codex {
                    antigravitySections(stretch: true).hidden()
                    codexSections(stretch: true)
                } else {
                    codexSections(stretch: true).hidden()
                    antigravitySections(stretch: true)
                }
            }.fixedSize(horizontal: false, vertical: true)
        } else if model.visibleTool == .codex {
            codexSections(stretch: false)
        } else {
            antigravitySections(stretch: false)
        }
    }
    private func codexSections(stretch: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.isQuota, let quota = model.snapshot?.tightest {
                hero(quota, state: state, caption: "当前关注 · \(quota.label) · \(quota.periodText)")
            } else { emptyHero(state, tool: .codex, busy: model.isRefreshing).frame(height: 144, alignment: .top) }
            if let snapshot = model.snapshot, !snapshot.windows.isEmpty {
                if stretch { Spacer(minLength: 0) }
                quotaList(snapshot).padding(.top, 8)
            }
            if let snapshot = model.snapshot {
                if stretch { Spacer(minLength: 0) }
                resetCredits(snapshot).padding(.top, 6)
            }
            if stretch { Spacer(minLength: 0) }
            usageDistributionCard.padding(.top, 6)
        }.frame(maxHeight: stretch ? CGFloat.infinity : nil, alignment: .top)
    }
    // Quota only: reset credits and the token distribution belong to Codex.
    private func antigravitySections(stretch: Bool) -> some View {
        let status = model.antigravity.status
        return VStack(alignment: .leading, spacing: 0) {
            if status.state.isQuota, let quota = status.snapshot?.tightest {
                hero(quota, state: status.state, caption: AntigravityGroups.displayName(quota.bucket) + " · " + quota.periodText)
            } else { emptyHero(status.state, tool: .antigravity, busy: status.busy).frame(height: 144, alignment: .top) }
            if let snapshot = status.snapshot, !snapshot.windows.isEmpty {
                antigravityGroups(snapshot, live: status.state.isQuota || status.state == .incomplete, stretch: stretch)
            }
        }.frame(maxHeight: stretch ? CGFloat.infinity : nil, alignment: .top)
    }
    private func antigravityGroups(_ snapshot: UsageSnapshot, live: Bool, stretch: Bool) -> some View {
        let groups = AntigravityGroups.arrange(snapshot)
        return ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
            if stretch { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(group.title).font(.system(size: model.scaled(10.5), weight: .medium)).foregroundStyle(MeterInk.secondary(scheme))
                    Spacer()
                    if index == 0 {
                        Text(live ? "剩余" : "上次读取 · 仅供参考").font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
                    }
                }.frame(height: 18).padding(.bottom, 6)
                VStack(spacing: 8) {
                    ForEach(group.windows) { quota in
                        quotaRow(quota, live: live, showsLabel: false, reset: quota.resetsAt == nil ? "尚未开始计时" : resetText(quota))
                    }
                }.padding(10).background(card).clipShape(RoundedRectangle(cornerRadius: 12))
                 .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
            }.padding(.top, index == 0 ? 8 : 6)
        }
    }
    private var toolTabs: some View {
        HStack(spacing: 0) {
            ForEach(model.tools, id: \.id) { tool in toolTab(tool) }
        }.padding(2).background(Color.primary.opacity(0.045)).clipShape(RoundedRectangle(cornerRadius: 8))
         .padding(.horizontal, 22).padding(.bottom, 10)
    }
    private func toolTab(_ tool: QuotaToolStatus) -> some View {
        let selected = tool.id == model.visibleTool
        var status = tool.statusTitle
        if tool.state.isQuota, let quota = tool.snapshot?.tightest { status += "，最低剩余 " + quota.percentageText + "%" }
        return Button { model.selectTool(tool.id) } label: {
            HStack(spacing: 7) {
                Circle().fill(tool.state.isQuota ? tint(tool.state) : Color.secondary).frame(width: 6, height: 6).accessibilityHidden(true)
                Text(tool.name).font(.system(size: model.scaled(11), weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.primary : MeterInk.secondary(scheme))
            }.frame(maxWidth: .infinity).frame(height: 26)
             .background(selected ? Color.primary.opacity(0.1) : Color.clear)
             .clipShape(RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tool.name + "：" + status)
         .accessibilityLabel(tool.name + "，" + status).accessibilityValue(selected ? "已选中" : "未选中")
    }
    private var statusLine: some View {
        let codex = model.visibleTool == .codex
        let agy = model.antigravity.status
        let shown = codex ? state : agy.state
        let live = shown.isQuota || (!codex && shown == .incomplete)
        return HStack(spacing: 8) {
            Text(codex ? "用量 · 近 7 天" : "只读额度，不统计 Token").font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Circle().fill(shown.isQuota ? tint(shown) : Color.secondary).frame(width: 4, height: 4).accessibilityHidden(true)
                Text(updateText(codex ? model.snapshot : agy.snapshot, live: live)).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            }.help("额度每 5 分钟刷新；展开时超过 1 分钟会重新读取。")
        }.frame(height: 18).padding(.top, 6)
    }
    private func distributionInk(_ index: Int, text: Bool = false) -> Color {
        UsagePalette.color(index: index, scheme: scheme, palette: model.usagePalette, custom: model.usageCustomColors, text: text)
    }
    private var usageDistributionCard: some View {
        let distribution = model.usageDistribution
        let parts = distribution.parts(model.usageGrouping)
        return VStack(spacing: 4) {
            HStack {
                Button { model.onShowUsagePart?(model.usageGrouping, nil) } label: {
                    HStack(spacing: 4) {
                        Text("Token 分布").font(.system(size: model.scaled(11), weight: .medium))
                        Image(systemName: "chevron.right").font(.system(size: 7, weight: .semibold)).accessibilityHidden(true)
                    }
                }.buttonStyle(.plain).modifier(MeterHover()).help(distribution.help + "点击查看全部排名。")
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    ForEach(UsageGrouping.allCases, id: \.rawValue) { grouping in
                        Button { model.usageGrouping = grouping } label: {
                            Text(grouping.title).font(.system(size: model.scaled(10), weight: model.usageGrouping == grouping ? .semibold : .regular))
                                .frame(width: 35, height: 20)
                                .background(model.usageGrouping == grouping ? Color.primary.opacity(0.1) : .clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain).accessibilityLabel("按" + grouping.title + "查看用量分布")
                         .accessibilityValue(model.usageGrouping == grouping ? "已选中" : "未选中")
                    }
                }.background(Color.primary.opacity(0.035)).clipShape(RoundedRectangle(cornerRadius: 5))
            }.frame(height: 20)
            VStack(alignment: .leading, spacing: 4) {
                if distribution.total > 0 {
                    GeometryReader { geometry in
                        HStack(spacing: 0) {
                            ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                                Rectangle().fill(distributionInk(index))
                                    .frame(width: geometry.size.width * TaskUsageSummary.share(part.tokens, of: distribution.total) / 100)
                                    .overlay(alignment: .trailing) { Rectangle().fill(MeterInk.surface(scheme)).frame(width: 0.5) }
                            }
                        }.clipShape(Capsule())
                    }.frame(height: 3).accessibilityHidden(true)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 0) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                            distributionRow(part, index: index, distribution: distribution)
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        Text(distribution.message).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                        Button("查看用量分析 ›") { model.onShowUsagePart?(model.usageGrouping, nil) }
                            .font(.system(size: model.scaled(10.5))).buttonStyle(.plain)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }.padding(.horizontal, 8).padding(.vertical, 6).frame(height: 55, alignment: .top)
             .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 10))
             .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
        }
    }
    private func distributionRow(_ part: UsageDistribution.Part, index: Int, distribution: UsageDistribution) -> some View {
        let percentage = UsageAnalysisModel.percentage(part.tokens, of: distribution.total)
        return Button { model.onShowUsagePart?(model.usageGrouping, part) } label: {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(distributionInk(index)).frame(width: 6, height: 6)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)).accessibilityHidden(true)
                Text(part.title).font(.system(size: model.scaled(10.5))).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(percentage).font(.system(size: model.scaled(12), weight: .semibold)).monospacedDigit().fixedSize().foregroundStyle(distributionInk(index, text: true))
            }.frame(height: 18).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(MeterHover())
         .help(part.title + "\n" + part.help + "\n" + UsageAnalysisModel.amount(part.tokens) + " Token\n" + distribution.help)
         .accessibilityLabel(part.title + "，" + percentage)
    }
    private var header: some View {
        HStack(spacing: 9) {
            LogoMark().fill(.primary, style: FillStyle(eoFill: true)).frame(width: 15, height: 25)
            VStack(alignment: .leading, spacing: 1) {
                Text("LOOPPIX").font(.system(size: model.scaled(10.5), weight: .heavy)).tracking(2)
                Text("Meter").font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            }
            Spacer()
            HStack(spacing: 6) {
                if !model.toolTabsVisible {
                    Text("CODEX").font(.system(size: model.scaled(9.5), weight: .semibold)).tracking(1)
                        .foregroundStyle(MeterInk.secondary(scheme)).fixedSize()
                }
                Button { model.openPurityPage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "shield").font(.system(size: model.scaled(10.5), weight: .medium)).accessibilityHidden(true)
                        Text("网络").font(.system(size: model.scaled(11)))
                    }.fixedSize().padding(.horizontal, 7).frame(height: 22)
                     .background(Color.primary.opacity(0.055)).clipShape(Capsule()).contentShape(Rectangle())
                }.buttonStyle(.plain).help("网络纯净度").accessibilityLabel("网络纯净度")
                Button { model.refreshVisibleTool() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: model.scaled(12), weight: .medium)).frame(width: 28, height: 28)
                }.buttonStyle(.plain).disabled(model.visibleToolBusy).help("刷新 " + model.visibleTool.displayName + " 额度（最短间隔 15 秒）")
                 .accessibilityLabel("刷新额度").keyboardShortcut("r", modifiers: .command)
            }
        }.padding(.horizontal, 22).frame(height: MeterLayout.headerHeight)
    }
    private func hero(_ quota: QuotaWindow, state: MeterState, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Circle().fill(tint(state)).frame(width: 5, height: 5)
                    Text(state.title).font(.system(size: model.scaled(11), weight: .medium))
                }.foregroundStyle(tint(state)).padding(.horizontal, 7).frame(height: 20)
                 .background { MeterInk.surface(scheme).overlay(tint(state).opacity(0.09)) }.clipShape(Capsule())
                Spacer()
                if model.isPreview { Text("设计预览").font(.system(size: model.scaled(9))).foregroundStyle(MeterInk.muted(scheme)) }
            }.frame(height: 18)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(quota.percentageText).font(.system(size: MeterLayout.amountSize(for: model.textSize), weight: .light, design: .rounded)).tracking(-1.5).monospacedDigit()
                Text("%").font(.system(size: model.scaled(25), weight: .light)).foregroundStyle(MeterInk.secondary(scheme))
                Spacer()
                Text("剩余").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme)).padding(.bottom, 4)
            }.frame(height: 78).padding(.top, 2)
            Text(caption)
                .font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1).frame(height: 20, alignment: .leading).padding(.top, 1)
                .help(caption)
        }.frame(height: MeterLayout.heroHeight, alignment: .top).accessibilityElement(children: .combine)
    }
    private func stateSymbol(_ state: MeterState) -> String {
        switch state {
        case .loading: return "ellipsis.circle"
        case .login: return "person.crop.circle.badge.exclamationmark"
        case .offline: return "wifi.slash"
        case .missing: return "app.badge"
        case .unavailable: return "exclamationmark.circle"
        case .stale: return "clock.arrow.circlepath"
        default: return "chart.pie"
        }
    }
    private func emptyHero(_ state: MeterState, tool: QuotaToolId, busy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: stateSymbol(state)).font(.system(size: model.scaled(25), weight: .light)).foregroundStyle(MeterInk.secondary(scheme)).accessibilityHidden(true)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            Text(state.title(for: tool)).font(.system(size: model.scaled(22), weight: .medium))
            Text(state.detail(for: tool)).font(.system(size: model.scaled(12))).foregroundStyle(MeterInk.secondary(scheme)).fixedSize(horizontal: false, vertical: true).lineSpacing(1)
            if tool == .antigravity {
                if state == .login || state == .updateRequired {
                    Button("安装与登录说明 ↗") {
                        if let url = URL(string: "https://antigravity.google/docs/install/") { NSWorkspace.shared.open(url) }
                    }.buttonStyle(.plain).font(.system(size: model.scaled(12), weight: .medium)).padding(.top, 3)
                }
            } else if state == .missing || state == .login {
                Button(state == .missing ? "安装或打开 Codex ↗" : "打开 Codex 登录 ↗") { model.openCodex() }
                    .buttonStyle(.plain).font(.system(size: model.scaled(12), weight: .medium)).padding(.top, 3)
            }
        }.padding(.bottom, 6)
    }
    private func quotaList(_ snapshot: UsageSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(state.isQuota ? "额度明细" : "上次读取 · 仅供参考").font(.system(size: model.scaled(10), weight: .medium)).foregroundStyle(MeterInk.secondary(scheme))
                Spacer()
                Text("剩余").font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.muted(scheme))
            }.frame(height: 18).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(snapshot.windows) { quota in
                        quotaRow(quota, live: state.isQuota, showsLabel: quota.bucket != "codex", reset: resetText(quota))
                            .overlay(alignment: .bottom) {
                                if quota.id != snapshot.windows.last?.id {
                                    Rectangle().fill(MeterInk.separator(scheme)).frame(height: 0.5).offset(y: 6)
                                }
                            }
                    }
                }.padding(10)
            }.scrollIndicators(.hidden).frame(height: MeterLayout.quotaCardHeight(windowCount: snapshot.windows.count))
             .background(card).clipShape(RoundedRectangle(cornerRadius: 12))
             .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
        }
    }
    private func quotaRow(_ quota: QuotaWindow, live: Bool, showsLabel: Bool, reset: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(quota.periodText).font(.system(size: model.scaled(11), weight: .medium)).lineLimit(1).help(quota.periodText)
                if showsLabel { Text(quota.label).font(.system(size: model.scaled(9))).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1) }
                Spacer(minLength: 2)
                Text("\(quota.percentageText)%").font(.system(size: model.scaled(11), weight: .medium)).monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.06))
                    Capsule().fill(live ? tint(MeterState.quota(quota.remaining)) : Color.secondary.opacity(0.5))
                        .frame(width: max(0, geometry.size.width * quota.remaining / 100))
                }
            }.frame(height: 3)
            Text(reset).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1)
        }.frame(height: MeterLayout.rowHeight, alignment: .top).accessibilityElement(children: .combine)
    }
    private func resetCredits(_ snapshot: UsageSnapshot) -> some View {
        Button { model.resetDetailsVisible.toggle() } label: {
            HStack(spacing: 7) {
                Text("重置机会").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                Spacer()
                if let count = snapshot.resetCredits?.availableCount {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(count)").font(.system(size: model.scaled(26), weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("次").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                    }
                } else {
                    Text("暂未提供").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                }
            }.frame(height: MeterLayout.resetHeight).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(state.isQuota ? Color.primary : Color.secondary)
        .help(resetExpiryText(snapshot))
        .accessibilityLabel("重置机会")
        .accessibilityValue(snapshot.resetCredits?.availableCount.map { "\($0) 次" } ?? "暂未提供")
        .popover(isPresented: $model.resetDetailsVisible) {
            VStack(alignment: .leading, spacing: 9) {
                Text("重置机会").font(.system(size: model.scaled(12), weight: .semibold))
                Text(resetExpiryText(model.snapshot ?? snapshot))
                    .font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(16).frame(width: 245, alignment: .leading)
        }
    }
    private func resetExpiryText(_ snapshot: UsageSnapshot) -> String {
        let prefix = state.isQuota ? "" : "上次读取 · "
        if snapshot.resetCredits?.availableCount == 0 { return prefix + "当前没有可用重置" }
        guard let credits = snapshot.resetCredits else { return prefix + "账号暂未提供重置机会信息" }
        guard !credits.knownExpirations.isEmpty else { return prefix + "到期时间未提供" }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "zh_CN"); formatter.dateFormat = "M月d日 HH:mm"
        var lines = credits.knownExpirations.prefix(8).enumerated().map { index, date -> String in
            guard let date else { return "第\(index + 1)次 · 到期时间未提供" }
            return "第\(index + 1)次 · " + formatter.string(from: date) + (date <= Date() ? " 已到期，请刷新核对" : " 到期")
        }
        if let count = credits.availableCount, count > credits.knownExpirations.count { lines.append("其余机会的到期时间未提供") }
        if credits.knownExpirations.count > 8 { lines.append("仅显示前 8 项到期详情") }
        return prefix + lines.joined(separator: "\n")
    }
    private var footer: some View {
        HStack(spacing: 0) {
            Menu {
                Menu("外观设置") {
                    Picker("文字大小", selection: $model.textSizeRaw) {
                        ForEach(MeterTextSize.allCases, id: \.rawValue) { size in
                            Text(size.title).tag(size.rawValue)
                        }
                    }
                    Menu("充足状态颜色") {
                        Picker("预设颜色", selection: $model.accentHex) {
                            Text("Looppix 绿").tag("#199A61")
                            Text("海蓝").tag("#3478F6")
                            Text("青色").tag("#00A6B0")
                            Text("紫色").tag("#9B69E8")
                        }.pickerStyle(.inline)
                        Button("自定义颜色…") { model.chooseAccent() }
                    }
                    Menu("Token 分布配色") {
                        Picker("配色方案", selection: $model.usagePaletteRaw) {
                            ForEach(UsageColorScheme.allCases, id: \.rawValue) { palette in
                                Text(palette.title).tag(palette.rawValue)
                            }
                        }.pickerStyle(.inline)
                        Divider()
                        ForEach(0..<4, id: \.self) { index in
                            Button("自定义第\(index + 1)项颜色…") { model.chooseUsageColor(index: index) }
                        }
                        Divider()
                        Button("恢复默认绿色") { model.resetUsageColors() }
                    }
                    Button("背景与透明度…") {
                        model.resetDetailsVisible = false
                        DispatchQueue.main.async { model.frostControlsVisible = true }
                    }.help("统一设置背景材质与透明程度")
                    Picker("深浅模式", selection: $model.appearance) {
                        Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark")
                    }
                }
                Toggle("菜单栏显示百分比", isOn: $model.showPercentage)
                Toggle("登录时启动", isOn: Binding(get: { model.launchAtLogin }, set: { model.toggleLogin($0) }))
                Divider()
                Button("用量分析…") { model.onShowAnalysis?() }
                Button("更多设置…") { model.onShowToolSettings?() }
                if let version = model.updateNotice {
                    Button { model.showUpdate() } label: { Text(verbatim: "有新版本 " + version + "…") }
                }
                Button("选择 Codex 应用或命令…") { model.chooseExecutable() }
                Button("恢复自动查找 Codex") {
                    UserDefaults.standard.removeObject(forKey: "codexPath"); model.reconnect()
                }
            } label: { Label("设置", systemImage: "slider.horizontal.3").font(.system(size: model.scaled(10.5))) }
              .menuStyle(.borderlessButton).fixedSize().frame(minHeight: 28).modifier(MeterHover()).modifier(UpdateNoticeDot(model: model))
            Spacer()
            Button("关于") { showAbout() }.buttonStyle(MeterActionStyle()).modifier(MeterHover()).font(.system(size: model.scaled(10.5))).foregroundStyle(MeterInk.secondary(scheme))
            Text("·").foregroundStyle(MeterInk.muted(scheme)).padding(.horizontal, 10)
            Button("退出") { NSApplication.shared.terminate(nil) }.buttonStyle(MeterActionStyle()).modifier(MeterHover()).font(.system(size: model.scaled(10.5))).foregroundStyle(MeterInk.secondary(scheme))
                .keyboardShortcut("q", modifiers: .command)
        }.padding(.horizontal, 22).frame(height: 38)
         .background(Color.primary.opacity(0.025))
         .overlay(alignment: .top) { Rectangle().fill(MeterInk.separator(scheme)).frame(height: 0.5) }
         .alert("设置提示", isPresented: Binding(get: { model.settingError != nil }, set: { if !$0 { model.settingError = nil } })) {
             Button("知道了") { model.settingError = nil }
         } message: { Text(model.settingError ?? "") }
    }
    private func updateText(_ snapshot: UsageSnapshot?, live: Bool) -> String {
        guard let date = snapshot?.fetchedAt else { return "尚未获取额度" }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "HH:mm"
        return "\(live ? "更新于" : "上次更新") \(f.string(from: date))"
    }
    private func resetText(_ quota: QuotaWindow) -> String {
        guard let date = quota.resetsAt else { return "重置时间未提供" }
        if date <= Date() { return "重置时间已到 · 等待服务器更新" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = Calendar.current.isDateInToday(date) ? "今天 HH:mm" : "M月d日 HH:mm"
        return "\(f.string(from: date)) 重置"
    }
    private func showAbout() {
        let alert = NSAlert(); alert.messageText = "Looppix Meter"
        alert.window.appearance = model.preferredAppearance
        alert.informativeText = MeterVersion.name + " 测试版 · LOOPPIX STUDIO\n\n读取 Codex 和 Antigravity 的剩余额度，每五分钟更新。Antigravity 可在设置里关闭。\nToken 分布只统计本机 Codex。\n网络纯净度只在你点“检测”时联网，会访问 6 个 AI 相关网站，再把出口地址发给 proxycheck.io 查询，结果不保存。\n启动后和每天各访问一次 GitHub 检查新版本，可在“更多设置”里关闭。\n\n本软件不是 OpenAI、Google 官方产品。\n统计仅在本机保存任务用量元数据。\n不上传对话，不读取登录凭据。\n此测试版尚未完成 Developer ID 公证。"
        alert.addButton(withTitle: "知道了"); alert.runModal()
    }
}
