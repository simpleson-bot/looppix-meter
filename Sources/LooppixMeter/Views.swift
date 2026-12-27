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
    // Shared with ClaudePanel.swift.
    @Environment(\.colorScheme) var scheme
    private var state: MeterState { model.displayedState }
    var card: Color {
        if model.backgroundStyle != .solid { return scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.48) }
        return scheme == .dark ? Color.white.opacity(0.045) : .white
    }
    func tint(_ state: MeterState) -> Color { Color(nsColor: model.interfaceColor(state, dark: scheme == .dark)) }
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
    // While several tools show a quota, each gets the height of the tallest, so switching never moves the panel.
    // Sign-in, missing and error pages carry different content and keep their own height.
    private var equalPages: [QuotaToolId] {
        let quotas = model.toolPages.filter { $0.state.isQuota }.map(\.id)
        return quotas.count > 1 && quotas.contains(model.visibleTool) ? quotas : [model.visibleTool]
    }
    private var toolContent: some View {
        let tools = equalPages
        return ZStack(alignment: .topLeading) {
            ForEach(tools, id: \.self) { tool in
                page(tool, stretch: tools.count > 1).modifier(PageShown(shown: tool == model.visibleTool))
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
    private var statusLine: some View {
        ZStack(alignment: .topLeading) {
            ForEach(equalPages, id: \.self) { tool in
                PanelStatusLine(model: model, tool: tool).modifier(PageShown(shown: tool == model.visibleTool))
            }
        }
    }
    @ViewBuilder private func page(_ tool: QuotaToolId, stretch: Bool) -> some View {
        switch tool {
        case .codex:
            if model.nothingFound || model.stillLooking { nothingFoundPage } else { codexSections(stretch: stretch) }
        case .antigravity: antigravitySections(stretch: stretch)
        case .claude: claudeSections(stretch: stretch)
        }
    }
    private var nothingFoundPage: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "app.badge").font(.system(size: model.scaled(25), weight: .light)).foregroundStyle(MeterInk.secondary(scheme)).accessibilityHidden(true)
                Spacer()
                if model.stillLooking { ProgressView().controlSize(.small) }
            }
            Text(model.stillLooking ? "正在查找可用的工具" : "没有找到可用的工具").font(.system(size: model.scaled(20), weight: .medium))
            explain(model.stillLooking ? "正在查找 Claude Code、Antigravity 和 Codex。" : MeterModel.nothingFoundText)
            if model.nothingFound {
                link("打开设置") { model.showSettings() }
                link("Claude Code 安装说明 ↗") { model.openGuide(.claude) }
                link("Antigravity 安装说明 ↗") { model.openGuide(.antigravity) }
                link("Codex 安装说明 ↗") { model.openGuide(.codex) }
            }
        }.frame(minHeight: 144, alignment: .top).padding(.bottom, 6)
    }
    private func explain(_ text: String) -> some View {
        Text(text).font(.system(size: model.scaled(12))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true).lineSpacing(1)
    }
    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.plain).modifier(MeterHover())
            .font(.system(size: model.scaled(12), weight: .medium)).padding(.top, 2)
    }
    private func codexSections(stretch: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.isQuota, let quota = model.snapshot?.tightest {
                hero(quota, state: state, caption: "当前关注 · \(quota.label) · \(quota.periodText)")
            } else { emptyHero(state, tool: .codex, detail: state.detail(for: .codex), busy: model.isRefreshing) }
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
            } else { emptyHero(status.state, tool: .antigravity, detail: status.statusDetail, busy: status.busy) }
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
                        quotaRow(quota, tool: .antigravity, title: quota.periodText, live: live, reset: quota.resetsAt == nil ? "尚未开始计时" : resetText(quota))
                    }
                }.padding(10).background(card).clipShape(RoundedRectangle(cornerRadius: 12))
                 .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
            }.padding(.top, index == 0 ? 8 : 6)
        }
    }
    // Antigravity is the longest name; among three it gets a little more room.
    private func tabShare(_ tool: QuotaToolId, count: Int) -> CGFloat {
        count > 2 && tool == .antigravity ? 1.25 : 1
    }
    private var toolTabs: some View {
        let pages = model.toolPages
        let whole = pages.reduce(CGFloat(0)) { $0 + tabShare($1.id, count: pages.count) }
        return GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(pages, id: \.id) { tool in
                    toolTab(tool).frame(width: geometry.size.width * tabShare(tool.id, count: pages.count) / whole)
                }
            }
        }.frame(height: 26).padding(2).background(Color.primary.opacity(0.045)).clipShape(RoundedRectangle(cornerRadius: 8))
         .padding(.horizontal, 22).padding(.bottom, 10)
    }
    private func toolTab(_ tool: QuotaToolStatus) -> some View {
        let selected = tool.id == model.visibleTool
        var status = tool.statusTitle
        if tool.state.isQuota, let quota = tool.snapshot?.tightest { status += "，最低剩余 " + quota.percentageText + "%" }
        return Button { model.selectTool(tool.id) } label: {
            HStack(spacing: 7) {
                Circle().fill(tool.state.isQuota ? tint(tool.state) : Color.secondary).frame(width: 6, height: 6).accessibilityHidden(true)
                Text(tool.name).font(.system(size: model.scaled(11), weight: selected ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(selected ? Color.primary : MeterInk.secondary(scheme))
            }.frame(maxWidth: .infinity).frame(height: 26)
             .background(selected ? Color.primary.opacity(0.1) : Color.clear)
             .clipShape(RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tool.name + "：" + status)
         .accessibilityLabel(tool.name + "，" + status).accessibilityValue(selected ? "已选中" : "未选中")
    }
    private var usageDistributionCard: some View {
        DistributionCard(model: model, tool: .codex, distribution: model.usageDistribution)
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
                    Text(verbatim: model.nothingFound || model.stillLooking ? "" : model.visibleTool.displayName.uppercased()).font(.system(size: model.scaled(9.5), weight: .semibold)).tracking(1)
                        .foregroundStyle(MeterInk.secondary(scheme)).fixedSize()
                }
                Button { model.openPurityPage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "shield").font(.system(size: model.scaled(10.5), weight: .medium)).accessibilityHidden(true)
                        Text("网络").font(.system(size: model.scaled(11)))
                    }.fixedSize().padding(.horizontal, 7).frame(height: 22)
                     .background(Color.primary.opacity(0.055)).clipShape(Capsule()).contentShape(Rectangle())
                }.buttonStyle(.plain).help("网络纯净度").accessibilityLabel("网络纯净度")
                RefreshButton(model: model, tool: model.visibleTool)
            }
        }.padding(.horizontal, 22).frame(height: MeterLayout.headerHeight)
    }
    func hero(_ quota: QuotaWindow, state: MeterState, caption: String) -> some View {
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
        case .unavailable, .incomplete: return "exclamationmark.circle"
        case .paused: return "pause.circle"
        case .updateRequired: return "arrow.down.circle"
        case .stale: return "clock.arrow.circlepath"
        default: return "chart.pie"
        }
    }
    func emptyHero(_ state: MeterState, tool: QuotaToolId, detail: String, busy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: stateSymbol(state)).font(.system(size: model.scaled(25), weight: .light)).foregroundStyle(MeterInk.secondary(scheme)).accessibilityHidden(true)
                Spacer()
                if model.isPreview { Text("设计预览").font(.system(size: model.scaled(9))).foregroundStyle(MeterInk.muted(scheme)) }
                if busy { ProgressView().controlSize(.small) }
            }
            Text(state.title(for: tool)).font(.system(size: model.scaled(22), weight: .medium)).fixedSize(horizontal: false, vertical: true)
            explain(detail)
            nextSteps(state, tool: tool)
        }.frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading).padding(.bottom, 6)
    }
    @ViewBuilder private func nextSteps(_ state: MeterState, tool: QuotaToolId) -> some View {
        switch (state, tool) {
        case (.login, .codex):
            link("打开 Codex 登录 ↗") { model.openCodex() }
        case (.missing, .codex):
            link("打开设置") { model.showSettings(at: .codex) }
            link("安装或打开 Codex ↗") { model.openCodex() }
        case (.login, _):
            LoginRetryButton(model: model, tool: tool)
            link("安装与登录说明 ↗") { model.openGuide(tool) }
        case (.missing, _):
            link("打开设置") { model.showSettings(at: tool == .claude ? .claude : .antigravity) }
            link("安装与登录说明 ↗") { model.openGuide(tool) }
        case (.updateRequired, _):
            link("安装与登录说明 ↗") { model.openGuide(tool) }
        default:
            EmptyView()
        }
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
                        quotaRow(quota, tool: .codex, title: quota.periodText, label: quota.bucket == "codex" ? nil : quota.label, live: state.isQuota, reset: resetText(quota))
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
    func quotaRow(_ quota: QuotaWindow, tool: QuotaToolId, title: String, label: String? = nil, live: Bool, reset: String) -> some View {
        let forecast = QuotaForecast(model.estimate(tool, window: quota), window: quota, live: live)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: model.scaled(11), weight: .medium)).lineLimit(1).help(title)
                if let label { Text(label).font(.system(size: model.scaled(9))).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1) }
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
            HStack(spacing: 8) {
                Text(reset).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                if let forecast { forecastText(forecast) }
            }.font(.system(size: model.scaled(10)))
        }.frame(height: MeterLayout.rowHeight, alignment: .top).accessibilityElement(children: .combine)
    }
    // Shares the line with the reset time. Without room for the whole sentence the short one stays.
    private func forecastText(_ forecast: QuotaForecast) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(forecast.full).lineLimit(1).fixedSize()
            Text(forecast.brief).lineLimit(1).fixedSize()
        }.foregroundStyle(tint(.yellow)).help(forecast.help).accessibilityLabel(forecast.full)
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
                Text("›").font(.system(size: model.scaled(13))).foregroundStyle(MeterInk.secondary(scheme))
            }.frame(height: MeterLayout.resetHeight).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(state.isQuota ? Color.primary : Color.secondary)
        .help("这里只能查看，不会使用\n" + resetExpiryText(snapshot))
        .accessibilityLabel("重置机会，" + (snapshot.resetCredits?.availableCount.map { "\($0) 次" } ?? "次数未知") + "，查看到期时间")
        .popover(isPresented: $model.resetDetailsVisible) {
            VStack(alignment: .leading, spacing: 9) {
                Text("重置机会").font(.system(size: model.scaled(12), weight: .semibold))
                Text("这里只能查看，不会使用").font(.system(size: model.scaled(11)))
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
                    Menu("额度充足时的颜色") {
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
                Button("分享周报…") { model.onShowWeekly?() }
                Button("设置…") { model.showSettings() }
                if let version = model.updateNotice {
                    Button { model.showUpdate() } label: { Text(verbatim: "有新版本 " + version + "…") }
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
    func resetText(_ quota: QuotaWindow) -> String {
        guard let date = quota.resetsAt else { return "重置时间未提供" }
        if date <= Date() { return "重置时间已到 · 等待服务器更新" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = Calendar.current.isDateInToday(date) ? "今天 HH:mm" : "M月d日 HH:mm"
        return "\(f.string(from: date)) 重置"
    }
    private func showAbout() {
        let alert = NSAlert(); alert.messageText = "Looppix Meter"
        alert.window.appearance = model.preferredAppearance
        alert.informativeText = AboutText.text
        alert.addButton(withTitle: "知道了"); alert.runModal()
    }
}

enum AboutText {
    static let text = MeterVersion.name + """
     测试版 · LOOPPIX STUDIO

    读取 Claude、Antigravity 和 Codex 的剩余额度，平时每五分钟更新一次。Claude 和 Antigravity 可在设置里关闭。
    Claude 额度通过本机 Claude Code 的 /usage 命令读取。
    Token 分布只统计本机 Claude Code 和 Codex 的记录（含缓存），不等于会员额度扣减。
    网络纯净度只在你点“检测”时联网，先访问 6 个 AI 相关网站，再把出口地址发给 proxycheck.io 查询，结果不保存。
    启动后和每天各访问一次 GitHub 检查新版本，可在设置里关闭。
    不上传对话，不读取登录凭据，不使用重置机会。

    非 OpenAI、Anthropic、Google 官方产品。
    此测试版尚未完成 Developer ID 公证。
    """
}
