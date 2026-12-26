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
    static let loading = UsageDistribution(message: "正在整理本机任务记录…")
    static let empty = UsageDistribution(message: "近 7 天暂无已结算用量")
    static let unavailable = UsageDistribution(message: "暂未找到可读取的任务记录")
    func parts(_ grouping: UsageGrouping) -> [Part] { grouping == .projects ? projects : tasks }
    var help: String { "近 7 天 · 本机已结算任务的输入与输出 Token（含缓存输入）。不是会员额度扣减比例。" + (partial ? "部分记录不完整，仅统计已知用量。" : "") }
    @MainActor static func make(tasks: [SettledTask], titles: [String: String], now: Date, fileCount: Int, calendar: Calendar = .current) -> UsageDistribution {
        let since = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? .distantPast
        let windowTasks = tasks.filter { $0.completedAt >= since && $0.completedAt <= now }
        let recent = windowTasks.filter { $0.tokens.total > 0 }
        let total = recent.reduce(Int64(0)) { $0 + $1.tokens.total }
        guard total > 0 else { return fileCount == 0 ? .unavailable : .empty }
        func compact(_ parts: [Part]) -> [Part] {
            guard parts.count > 4 else { return parts }
            let rest = parts.dropFirst(3)
            return Array(parts.prefix(3)) + [Part(id: "other", title: "其他（\(rest.count) 项）", tokens: rest.reduce(0) { $0 + $1.tokens }, help: "点击查看全部排名。", isOther: true)]
        }
        let projects = TaskUsageSummary.projects(recent, since: since).map { project in
            Part(id: project.id, title: project.name, tokens: project.total, help: (project.id.isEmpty ? "未记录项目目录" : project.id) + "\n\(project.tasks.count) 次已结算任务")
        }
        let ranked = recent.sorted { $0.tokens.total == $1.tokens.total ? $0.id < $1.id : $0.tokens.total > $1.tokens.total }.map { task in
            let title = task.instruction.flatMap { $0.title.isEmpty ? nil : $0.title } ?? "任务指令不可用"
            let project = task.project.isEmpty ? "未记录项目" : URL(fileURLWithPath: task.project).lastPathComponent
            let instruction = task.instruction.map { $0.text + ($0.truncated ? "\n（仅保留前 1200 字）" : "") } ?? "这条旧记录没有可靠关联的指令。"
            return Part(id: task.id, title: title, tokens: task.tokens.total, help: project + " · " + (titles[task.conversationID] ?? "未命名对话") + "\n" + task.completedAt.formatted(.dateTime.month().day().hour().minute()) + "\n" + instruction)
        }
        return UsageDistribution(projects: compact(projects), tasks: compact(ranked), total: total, partial: windowTasks.contains(where: \.partial))
    }
    @MainActor static var sample: UsageDistribution {
        let sample = UsageAnalysisModel.sample()
        return make(tasks: sample.tasks, titles: sample.titles, now: Date(), fileCount: 3)
    }
}
