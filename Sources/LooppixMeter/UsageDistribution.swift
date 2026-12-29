import Foundation
import MeterCore

enum UsageGrouping: String, CaseIterable {
    case projects, tasks
    var title: String { self == .projects ? I18n.t("panel.tokens.byProject") : I18n.t("panel.tokens.byTask") }
}

/// Fixed seven-calendar-day composition, independent of the analysis window filters.
struct UsageDistribution: Equatable {
    struct Part: Identifiable, Equatable {
        let id: String
        let title: String
        let tokens: Int64
        let help: String
        var isOther = false
    }
    var projects: [Part] = []
    var tasks: [Part] = []
    var total: Int64 = 0
    var message = ""
    var partial = false
    var isClaude = false
    static var loading: UsageDistribution { UsageDistribution(message: I18n.t("panel.tokens.indexing")) }
    static var empty: UsageDistribution { UsageDistribution(message: I18n.t("panel.tokens.noRecentTasks")) }
    static var unavailable: UsageDistribution { UsageDistribution(message: I18n.t("panel.tokens.noFiles")) }
    func parts(_ grouping: UsageGrouping) -> [Part] { grouping == .projects ? projects : tasks }
    var help: String {
        if isClaude {
            return I18n.t("panel.tokens.claudeHelp")
        }
        let text = I18n.t("panel.tokens.codexHelp")
        return text + (partial ? I18n.t("analysis.footer.claudePartial") : "")
    }
    private static func compact(_ parts: [Part]) -> [Part] {
        guard parts.count > 4 else { return parts }
        let rest = parts.dropFirst(3)
        let tokens = rest.reduce(Int64(0)) { $0 + $1.tokens }
        return Array(parts.prefix(3)) + [Part(id: "other", title: I18n.plural("usage.other", rest.count, ["n": rest.count]), tokens: tokens, help: I18n.t("mac.ranking"), isOther: true)]
    }
    // Claude Code writes down no tasks, only folders and days.
    @MainActor static func make(claude: ClaudeUsageState, gap: String?, now: Date) -> UsageDistribution {
        var result = UsageDistribution(message: gap ?? "", partial: claude.incomplete, isClaude: true)
        guard gap == nil, let rows = claude.result?.rows else { return result }
        let recent = ClaudeUsageSummary.filter(rows, days: 7, now: now)
        let parts = ClaudeUsageSummary.projects(recent).filter { $0.total > 0 }.map { project in
            Part(id: project.id, title: project.name, tokens: project.total,
                 help: TaskUsageSummary.shortPath(project.id) + "\n" + I18n.plural("analysis.replies", project.messages, ["n": UsageAnalysisModel.amount(Int64(project.messages))]))
        }
        result.projects = compact(parts)
        result.total = parts.reduce(Int64(0)) { $0 + $1.tokens }
        return result
    }
    @MainActor static func make(tasks: [SettledTask], titles: [String: String], now: Date, fileCount: Int, recordsMissing: Bool = false, calendar: Calendar = .current) -> UsageDistribution {
        let since = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? .distantPast
        let windowTasks = tasks.filter { $0.completedAt >= since && $0.completedAt <= now }
        let recent = windowTasks.filter { $0.tokens.total > 0 }
        let total = recent.reduce(Int64(0)) { $0 + $1.tokens.total }
        let partial = recordsMissing || windowTasks.contains(where: \.partial)
        guard total > 0 else {
            var nothing = fileCount == 0 ? UsageDistribution.unavailable : UsageDistribution.empty
            nothing.partial = partial
            return nothing
        }
        let projects = TaskUsageSummary.projects(recent, since: since).map { project in
            Part(id: project.id, title: project.name, tokens: project.total, help: (project.id.isEmpty ? I18n.t("mac.noProject") : TaskUsageSummary.shortPath(project.id)) + I18n.plural("mac.task.finished", project.tasks.count, ["n": project.tasks.count]))
        }
        let ranked = recent.sorted { $0.tokens.total == $1.tokens.total ? $0.id < $1.id : $0.tokens.total > $1.tokens.total }.map { task in
            let project = TaskUsageSummary.projectName(task.project)
            let instruction = task.instruction.map { $0.displayText + ($0.truncated ? I18n.t("analysis.detail.truncated") : "") } ?? I18n.t("panel.tokens.oldNoInstruction")
            let title = titles[task.conversationID] ?? I18n.t("analysis.unnamedConversation")
            let conversation = title == OrcaTask.unknown ? I18n.t("usage.orcaUnknown") : TaskInstruction.showRedacted(title)
            let help = project + " · " + conversation + "\n" + I18n.dateTime(task.completedAt) + "\n" + instruction
            return Part(id: task.id, title: task.title, tokens: task.tokens.total, help: TaskUsageSummary.shortPaths(in: help))
        }
        return UsageDistribution(projects: compact(projects), tasks: compact(ranked), total: total, partial: partial)
    }
    @MainActor static var sample: UsageDistribution {
        let sample = UsageAnalysisModel.sample()
        return make(tasks: sample.tasks, titles: sample.titles, now: Date(), fileCount: 3)
    }
}
