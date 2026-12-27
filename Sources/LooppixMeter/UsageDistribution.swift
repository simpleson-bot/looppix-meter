import Foundation
import MeterCore

enum UsageGrouping: String, CaseIterable {
    case projects, tasks
    var title: String { self == .projects ? "项目" : "任务" }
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
    static let loading = UsageDistribution(message: "正在整理本机任务记录…")
    static let empty = UsageDistribution(message: "近 7 天没有已结束的任务")
    static let unavailable = UsageDistribution(message: "暂未找到可读取的任务记录")
    func parts(_ grouping: UsageGrouping) -> [Part] { grouping == .projects ? projects : tasks }
    var help: String {
        if isClaude {
            return "近 7 天 · 本机 Claude Code 记录，不等于会员额度。\n总量＝输入＋缓存写入＋缓存读取＋输出，网页版和其他电脑不算。"
        }
        let text = "近 7 天 · 本机输入＋输出 Token（含缓存），不等于会员额度扣减。"
        return text + (partial ? "部分记录读不到，只统计了已知用量。" : "")
    }
    private static func compact(_ parts: [Part]) -> [Part] {
        guard parts.count > 4 else { return parts }
        let rest = parts.dropFirst(3)
        let tokens = rest.reduce(Int64(0)) { $0 + $1.tokens }
        return Array(parts.prefix(3)) + [Part(id: "other", title: "其他（\(rest.count) 项）", tokens: tokens, help: "点击查看全部排名。", isOther: true)]
    }
    // Claude Code writes down no tasks, only folders and days.
    @MainActor static func make(claude: ClaudeUsageState, gap: String?, now: Date) -> UsageDistribution {
        var result = UsageDistribution(message: gap ?? "", partial: claude.incomplete, isClaude: true)
        guard gap == nil, let rows = claude.result?.rows else { return result }
        let recent = ClaudeUsageSummary.filter(rows, days: 7, now: now)
        let parts = ClaudeUsageSummary.projects(recent).filter { $0.total > 0 }.map { project in
            Part(id: project.id, title: project.name, tokens: project.total,
                 help: TaskUsageSummary.shortPath(project.id) + "\n" + UsageAnalysisModel.amount(Int64(project.messages)) + " 条回复")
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
            Part(id: project.id, title: project.name, tokens: project.total, help: (project.id.isEmpty ? "未记录项目目录" : TaskUsageSummary.shortPath(project.id)) + "\n\(project.tasks.count) 次任务已结束")
        }
        let ranked = recent.sorted { $0.tokens.total == $1.tokens.total ? $0.id < $1.id : $0.tokens.total > $1.tokens.total }.map { task in
            let project = TaskUsageSummary.projectName(task.project)
            let instruction = task.instruction.map { $0.text + ($0.truncated ? "\n（仅保留前 1200 字）" : "") } ?? "这条旧记录没有可靠关联的指令。"
            let help = project + " · " + (titles[task.conversationID] ?? "未命名对话") + "\n" + task.completedAt.formatted(.dateTime.month().day().hour().minute()) + "\n" + instruction
            return Part(id: task.id, title: task.title, tokens: task.tokens.total, help: TaskUsageSummary.shortPaths(in: help))
        }
        return UsageDistribution(projects: compact(projects), tasks: compact(ranked), total: total, partial: partial)
    }
    @MainActor static var sample: UsageDistribution {
        let sample = UsageAnalysisModel.sample()
        return make(tasks: sample.tasks, titles: sample.titles, now: Date(), fileCount: 3)
    }
}
