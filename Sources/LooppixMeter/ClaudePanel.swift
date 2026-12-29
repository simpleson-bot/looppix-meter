import SwiftUI
import MeterCore

// The page of Claude in the panel: quota from Claude Code's /usage, tokens from its records on this Mac.
extension MeterPanel {
    func claudeSections(stretch: Bool) -> some View {
        let status = model.claude.status
        return VStack(alignment: .leading, spacing: 0) {
            if status.state.isQuota, let quota = status.snapshot?.tightest {
                hero(quota, state: status.state, caption: I18n.t("mac.focus") + ClaudeGroups.title(quota))
            } else {
                emptyHero(status.state, tool: .claude, detail: status.statusDetail, busy: status.busy)
            }
            if let snapshot = status.snapshot, !snapshot.windows.isEmpty {
                if stretch { Spacer(minLength: 0) }
                claudeCard(snapshot, live: status.state.isQuota || status.state == .incomplete).padding(.top, 8)
            }
            if stretch { Spacer(minLength: 0) }
            DistributionCard(model: model, tool: .claude, distribution: model.claudeDistribution).padding(.top, 6)
        }.frame(maxHeight: stretch ? CGFloat.infinity : nil, alignment: .top)
    }
    private func claudeCard(_ snapshot: UsageSnapshot, live: Bool) -> some View {
        let windows = ClaudeGroups.arrange(snapshot)
        // Up to three limits have room for a line between them.
        let roomy = windows.count <= 3
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(I18n.t("panel.limits.heading")).font(.system(size: model.scaled(10), weight: .medium)).foregroundStyle(MeterInk.secondary(scheme))
                Spacer()
                Text(live ? I18n.t("panel.limits.remainingCol") : I18n.t("panel.limits.previous")).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            }.frame(height: 18).padding(.bottom, 6)
            VStack(spacing: roomy ? 12 : 8) {
                ForEach(windows) { quota in
                    quotaRow(quota, tool: .claude, title: ClaudeGroups.title(quota), live: live, reset: resetText(quota))
                        .overlay(alignment: .bottom) {
                            if roomy && quota.id != windows.last?.id {
                                Rectangle().fill(MeterInk.separator(scheme)).frame(height: 0.5).offset(y: 6)
                            }
                        }
                }
            }.padding(10).background(card).clipShape(RoundedRectangle(cornerRadius: 12))
             .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
        }
    }
}

extension MeterModel {
    var claudeDistribution: UsageDistribution {
        UsageDistribution.make(claude: claudeUsage, gap: claudeUsageGap(days: 7), now: Date())
    }
}
