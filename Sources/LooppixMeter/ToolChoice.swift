import Foundation
import MeterCore

// Which tools have a page, which one is on show, and what to say while there is none. Same rules as ToolChoice.cs.
extension MeterModel {
    // Never switched by the user and not there: something else than switched off.
    var antigravityUnfound: Bool {
        guard antigravityEnabledPreference == nil else { return false }
        return !antigravity.enabled || antigravity.state == .missing
    }
    // A program the user chose keeps its page even when it is gone, so that the page can say so.
    var claudeVisible: Bool {
        claude.enabled && (claude.state != .missing || claudePath != nil)
    }
    var toolPages: [QuotaToolStatus] {
        tools.filter { $0.id != .antigravity || ($0.enabled && $0.state != .missing) }
    }
    var trayTools: [QuotaToolStatus] {
        tools.filter { $0.id != .antigravity || !antigravityUnfound }
    }
    // Without a second usable tool the panel stays exactly the Codex panel it always was.
    var toolTabsVisible: Bool { toolPages.count > 1 }
    var searchingTools: Bool {
        (claudeEnabledPreference == nil && claudeSearching) || (antigravityEnabledPreference == nil && antigravitySearching)
    }
    // Before the mark was saved, any page but Codex could only come from a click.
    var toolChosen: Bool { toolChosenSaved || selectedTool != .codex }

    var visibleTool: QuotaToolId {
        let pages = toolPages
        if toolChosen, pages.contains(where: { $0.id == selectedTool }) { return selectedTool }
        // Picked once and then kept while it has a page, so that the panel does not jump.
        if let kept = automaticTool, pages.contains(where: { $0.id == kept && $0.state != .missing }) { return kept }
        automaticTool = FirstTool.pick(pages, searching: searchingTools)
        return automaticTool ?? .codex
    }
    // Antigravity keeps no records; Codex stands in for it, or Claude where there is nothing of Codex.
    var analysisTool: QuotaToolId {
        let shown = visibleTool
        guard shown == .antigravity else { return shown }
        return claudeVisible && state == .missing && codexFileCount == 0 ? .claude : .codex
    }
    // Codex is missing and so is everything else. A tool the user switched off is no reason to ask for it.
    private var onlyMissing: Bool {
        state == .missing && claudeEnabledPreference != false && antigravityEnabledPreference != false
            && !toolPages.contains(where: { FirstTool.found($0) })
    }
    var nothingFound: Bool { onlyMissing && !searchingTools }
    var stillLooking: Bool { onlyMissing && searchingTools }
    static var nothingFoundText: String { I18n.t("panel.empty.noneBody") }

    // Why there is nothing of Claude to show, in the same words everywhere. Nil when these days have figures.
    func claudeUsageGap(days: Int, now: Date = Date()) -> String? {
        claudeUsage.gap(days: days, now: now, enabled: claude.enabled,
                        disabledByUser: claudeEnabledPreference == false, searching: claudeSearching)
    }
}

// The one line under a quota that runs out before its reset. Always yellow, whatever is left now.
struct QuotaForecast: Equatable {
    let brief: String
    let full: String
    var help: String { full + I18n.t("mac.forecast.help") }

    init?(_ estimate: QuotaEstimate?, window: QuotaWindow, live: Bool, now: Date = Date()) {
        guard live, let estimate, estimate.runsOutAt > now else { return nil }
        brief = estimate.runsOutText(now: now)
        full = window.resetsAt == nil ? brief : brief + I18n.t("mac.forecast.early")
    }
}

enum RefreshText {
    static func help(_ tool: QuotaToolId, busy: Bool, wait: Int) -> String {
        if busy { return I18n.f("panel.refresh.busy", ["tool": tool.displayName]) }
        if wait > 0 { return I18n.plural("panel.refresh.wait", wait, ["n": wait]) }
        return I18n.f("panel.refresh.tip", ["tool": tool.displayName])
    }
}
