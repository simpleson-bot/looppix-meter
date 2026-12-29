import AppKit
import SwiftUI
import MeterCore

extension MeterModel {
    // Only ever called from a button.
    func openGuide(_ tool: QuotaToolId) {
        let address: String
        switch tool {
        case .claude: address = I18n.current.claudeSetup
        case .antigravity: address = "https://antigravity.google/docs/install/"
        case .codex: address = "https://developers.openai.com/codex/app/"
        }
        if let url = URL(string: address) { openURL(url) }
    }
}

// Pages that are not on show still hold their height, but nothing in them can be seen, pressed or read out.
struct PageShown: ViewModifier {
    let shown: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if shown { content } else { content.hidden().accessibilityHidden(true).allowsHitTesting(false) }
    }
}

// The countdown redraws this button alone, once a second. "tool" is the page it was drawn for.
struct RefreshButton: View {
    @ObservedObject var model: MeterModel
    let tool: QuotaToolId

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { _ in button }
    }
    private var button: some View {
        let busy = model.isBusy(tool)
        let wait = busy ? 0 : model.refreshWait(tool)
        let help = RefreshText.help(tool, busy: busy, wait: wait)
        return Button { model.refreshTool(tool) } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: model.scaled(12), weight: .medium))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(busy || wait > 0).opacity(busy || wait > 0 ? 0.4 : 1).help(help)
         .accessibilityLabel(I18n.f("panel.refresh.name", ["tool": tool.displayName])).accessibilityHint(help)
         .keyboardShortcut("r", modifiers: .command)
    }
}

// On the sign-in page. The same read as ↻, with the same wait.
struct LoginRetryButton: View {
    @ObservedObject var model: MeterModel
    let tool: QuotaToolId

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { _ in button }
    }
    private var button: some View {
        let busy = model.isBusy(tool)
        let wait = busy ? 0 : model.refreshWait(tool)
        return Button { model.refreshTool(tool) } label: {
            Text(busy ? I18n.t("panel.empty.rereading") : I18n.t("panel.empty.signedIn")).font(.system(size: model.scaled(12), weight: .semibold))
        }.controlSize(.regular).disabled(busy || wait > 0).help(RefreshText.help(tool, busy: busy, wait: wait))
    }
}

// What the figures cover on the left, how old they are on the right. The time moves to a second line if it has to.
struct PanelStatusLine: View {
    @ObservedObject var model: MeterModel
    let tool: QuotaToolId
    @Environment(\.colorScheme) private var scheme

    private var state: MeterState { model.toolState(tool) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.quotaPartlyRead(tool) { Text(I18n.t("panel.footer.claudePartialLimits")).fixedSize(horizontal: false, vertical: true) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(model.statusNote(tool)).lineLimit(1).fixedSize()
                    Spacer(minLength: 4)
                    time
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.statusNote(tool)).fixedSize(horizontal: false, vertical: true)
                    HStack { Spacer(minLength: 0); time }
                }
            }.frame(minHeight: 18)
        }.font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme)).padding(.top, 6)
    }
    private var time: some View {
        HStack(spacing: 4) {
            Circle().fill(dot).frame(width: 4, height: 4).accessibilityHidden(true)
            Text(model.updateText(tool)).lineLimit(1).fixedSize()
        }.help(I18n.t("mac.refresh.note"))
    }
    private var dot: Color {
        state.isQuota ? Color(nsColor: model.interfaceColor(state, dark: scheme == .dark)) : Color.secondary
    }
}

extension MeterModel {
    func toolState(_ tool: QuotaToolId) -> MeterState {
        switch tool {
        case .codex: return displayedState
        case .antigravity: return antigravity.state
        case .claude: return claude.state
        }
    }
    func toolSnapshot(_ tool: QuotaToolId) -> UsageSnapshot? {
        switch tool {
        case .codex: return snapshot
        case .antigravity: return antigravity.snapshot
        case .claude: return claude.snapshot
        }
    }
    func statusNote(_ tool: QuotaToolId) -> String {
        switch tool {
        case .codex: return usageDistribution.partial ? I18n.t("panel.footer.partialUsage") : I18n.t("panel.footer.codexNote")
        case .antigravity: return I18n.t("panel.footer.agyNote")
        case .claude: return claudeUsage.incomplete ? I18n.t("panel.footer.partialUsage") : I18n.t("panel.footer.claudeNote")
        }
    }
    func quotaPartlyRead(_ tool: QuotaToolId) -> Bool {
        tool == .claude && claude.state.isQuota && claude.snapshot?.incomplete == true
    }
    func updateText(_ tool: QuotaToolId) -> String {
        guard let date = toolSnapshot(tool)?.fetchedAt else { return I18n.t("panel.footer.noQuota") }
        let state = toolState(tool)
        let live = state.isQuota || state == .incomplete
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return (live ? I18n.t("mac.updated") : I18n.t("mac.previous")) + formatter.string(from: date)
    }
}

// Seven days of tokens as one bar and up to four parts. Codex by project or task, Claude by project only.
struct DistributionCard: View {
    @ObservedObject var model: MeterModel
    let tool: QuotaToolId
    let distribution: UsageDistribution
    @Environment(\.colorScheme) private var scheme

    private var grouping: UsageGrouping { tool == .codex ? model.usageGrouping : .projects }
    private var parts: [UsageDistribution.Part] { distribution.parts(grouping) }
    private func ink(_ index: Int, text: Bool = false) -> Color {
        UsagePalette.color(index: index, scheme: scheme, palette: model.usagePalette, custom: model.usageCustomColors, text: text)
    }
    var body: some View {
        VStack(spacing: 4) {
            heading
            VStack(alignment: .leading, spacing: 4) {
                if distribution.total > 0 {
                    bar
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 0) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in row(part, index: index) }
                    }
                } else { empty }
            }.padding(.horizontal, 8).padding(.vertical, 6).frame(height: cardHeight, alignment: .top)
             .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 10))
             .onChange(of: cardHeight) { _, _ in model.onChange?() }
             .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
        }
    }
    private var heading: some View {
        HStack {
            Button { model.onShowUsagePart?(tool, grouping, nil) } label: {
                HStack(spacing: 4) {
                    Text(I18n.t("mac.tokens")).font(.system(size: model.scaled(11), weight: .medium))
                    Image(systemName: "chevron.right").font(.system(size: 7, weight: .semibold)).accessibilityHidden(true)
                }
            }.buttonStyle(.plain).modifier(MeterHover()).help(distribution.help)
             .accessibilityLabel(I18n.t("panel.tokens.headingSpoken"))
            Spacer(minLength: 4)
            if tool == .codex { switcher } else {
                Text(I18n.t("panel.tokens.last7Days")).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            }
        }.frame(height: 20)
    }
    private var switcher: some View {
        HStack(spacing: 0) {
            ForEach(UsageGrouping.allCases, id: \.rawValue) { choice in
                Button { model.usageGrouping = choice } label: {
                    Text(choice.title).font(.system(size: model.scaled(10), weight: grouping == choice ? .semibold : .regular))
                        .padding(.horizontal, 8).fixedSize().frame(minWidth: 35, minHeight: 20)
                        .background(grouping == choice ? Color.primary.opacity(0.1) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }.buttonStyle(.plain).accessibilityLabel(I18n.f("mac.distribution", ["choice": choice.title]))
                 .accessibilityValue(grouping == choice ? I18n.t("mac.selected") : I18n.t("mac.unselected"))
            }
        }.background(Color.primary.opacity(0.035)).clipShape(RoundedRectangle(cornerRadius: 5))
    }
    private var bar: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    Rectangle().fill(ink(index))
                        .frame(width: geometry.size.width * TaskUsageSummary.share(part.tokens, of: distribution.total) / 100)
                        .overlay(alignment: .trailing) { Rectangle().fill(MeterInk.surface(scheme)).frame(width: 0.5) }
                }
            }.clipShape(Capsule())
        }.frame(height: 3).accessibilityHidden(true)
    }
    private var empty: some View {
        HStack(spacing: 6) {
            Text(distribution.message).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme)).lineLimit(2)
            Button(I18n.t("mac.analysis.link")) { model.onShowUsagePart?(tool, grouping, nil) }
                .font(.system(size: model.scaled(10.5))).buttonStyle(.plain).fixedSize()
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
    // Reserve two lines for task titles without changing height between text sizes.
    private var rowHeight: CGFloat { grouping == .tasks ? 36 : 18 }
    private var cardHeight: CGFloat { 19 + max(36, rowHeight * (parts.count > 2 ? 2 : 1)) }
    private func row(_ part: UsageDistribution.Part, index: Int) -> some View {
        let percentage = UsageAnalysisModel.percentage(part.tokens, of: distribution.total)
        let name = TaskUsageSummary.shortPaths(in: part.title)
        let details = [name, part.help, I18n.f("analysis.tokensCount", ["tokens": UsageAnalysisModel.amount(part.tokens)]), distribution.help]
        return Button { model.onShowUsagePart?(tool, grouping, part) } label: {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(ink(index)).frame(width: 6, height: 6)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)).accessibilityHidden(true)
                Text(part.title).font(.system(size: model.scaled(10.5)))
                    .lineLimit(grouping == .tasks ? 2 : 1).allowsTightening(true)
                    .minimumScaleFactor(min(1, 9.5 / model.scaled(10.5)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(percentage).padding(.leading, 4).font(.system(size: model.scaled(12), weight: .semibold)).monospacedDigit().fixedSize().foregroundStyle(ink(index, text: true))
            }.frame(height: rowHeight).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(MeterHover())
         .help(details.joined(separator: "\n"))
         .accessibilityLabel(name + I18n.t("purity.detail.deductionSep") + percentage)
    }
}
