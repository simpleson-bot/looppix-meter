import SwiftUI
import MeterCore

// The list on the left of the analysis window, the same for both tools.
enum ProjectChoice {
    static let all = "all"
    static var nothing: String { I18n.t("analysis.nothingThen") }
    static func tag(_ project: String) -> String { "p:" + project }

    // "shown" is the spelling used in the list, which for Claude may differ from the chosen one in case or a last slash.
    @MainActor static func binding(_ analysis: UsageAnalysisModel, shown: String?) -> Binding<String?> {
        Binding<String?>(
            get: { shown.map { ProjectChoice.tag($0) } ?? ProjectChoice.all },
            set: { value in
                let next = value.flatMap { $0.hasPrefix("p:") ? String($0.dropFirst(2)) : nil }
                if next != shown { analysis.selectedProject = next }
            }
        )
    }
}

struct ProjectRow: View {
    @ObservedObject var meter: MeterModel
    let name: String
    let detail: String
    let tokens: Int64?
    var share: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).font(.system(size: meter.scaled(12), weight: .medium))
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let share { Text(share).monospacedDigit().font(.system(size: meter.scaled(10.5))).fixedSize() }
            }
            Text(detail).lineLimit(1).foregroundStyle(MeterInk.secondary(scheme))
            if let tokens, tokens > 0 {
                Text(I18n.f("analysis.tokensCount", ["tokens": UsageAnalysisModel.amount(tokens)])).monospacedDigit().foregroundStyle(MeterInk.secondary(scheme)).lineLimit(1)
            }
        }.font(.system(size: meter.scaled(10.5))).padding(.vertical, 8).accessibilityElement(children: .combine)
    }
}

// What the Claude side of the window shows, worked out from one state of the records and without any view.
struct ClaudeAnalysis {
    struct Day: Identifiable {
        let id: Date
        let title: String
        let percentage: String
        let share: Double
        let amount: String
        let cached: String
        var spoken: String { [title, percentage, amount, cached].joined(separator: I18n.t("purity.detail.deductionSep")) }
    }
    struct Project: Identifiable {
        let id: String
        let name: String
        let replies: String
        let tokens: Int64
        let percentage: String
    }
    let title: String
    let summary: String
    let gap: String?
    let total: Int64
    let projects: [Project]
    // The chosen project as the list spells it. Nil: all projects.
    let shownProject: String?
    // Chosen, but without usage in these days.
    let idleProject: String?
    let days: [Day]

    static func same(_ a: String, _ b: String) -> Bool { ClaudeUsageSummary.sameProject(a, b) }
    static func replies(_ rows: [ClaudeProjectDay]) -> String {
        let count = rows.reduce(0) { $0 + $1.messages }
        return I18n.plural("analysis.replies", count, ["n": count.formatted(.number.grouping(.automatic))])
    }
    static func label(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        let weekdays = [I18n.t("weekday.short.0"), I18n.t("weekday.short.1"), I18n.t("weekday.short.2"),
                        I18n.t("weekday.short.3"), I18n.t("weekday.short.4"), I18n.t("weekday.short.5"), I18n.t("weekday.short.6")]
        var text = ""
        if calendar.isDate(day, inSameDayAs: now) { text = I18n.t("time.todayPrefix") }
        else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) { text = I18n.t("time.yesterdayPrefix") }
        let weekday = weekdays[((parts.weekday ?? 1) - 1) % 7]
        let month = I18n.month(parts.month ?? 0)
        if parts.year != calendar.component(.year, from: now) {
            return I18n.f("time.dayHeadingDiffYear", ["prefix": text, "year": parts.year ?? 0, "month": month, "day": parts.day ?? 0, "weekday": weekday])
        }
        return I18n.f("time.dayHeadingSameYear", ["prefix": text, "month": month, "day": parts.day ?? 0, "weekday": weekday])
    }

    @MainActor init(usage: ClaudeUsageState, enabled: Bool, gap reason: String?, days range: Int, project: String?, now: Date = Date()) {
        let recent = ClaudeUsageSummary.filter(usage.result?.rows ?? [], days: range, now: now)
        let everything = ClaudeUsageSummary.sum(recent).total
        let parts = ClaudeUsageSummary.projects(recent)
        let chosen = project.map { name in recent.filter { ClaudeAnalysis.same($0.project, name) } } ?? recent
        let sum = ClaudeUsageSummary.sum(chosen)
        let found = project.flatMap { name in parts.first { ClaudeAnalysis.same($0.id, name) } }

        if project != nil, sum.total == 0, enabled, (usage.result?.messages ?? 0) > 0 { gap = ProjectChoice.nothing }
        else { gap = reason }
        total = everything
        idleProject = found == nil ? project : nil
        shownProject = found?.id ?? project
        title = project.map { found?.name ?? TaskUsageSummary.projectName($0) } ?? I18n.t("analysis.allProjects")
        let amount = I18n.f("analysis.tokensCount", ["tokens": UsageAnalysisModel.amount(sum.total)]) + " · " + ClaudeAnalysis.replies(chosen)
        summary = amount + " · " + ClaudeAnalysis.cached(sum)
        projects = parts.map { part in
            Project(id: part.id, name: part.name, replies: I18n.plural("analysis.replies", part.messages, ["n": UsageAnalysisModel.amount(Int64(part.messages))]),
                    tokens: part.total, percentage: UsageAnalysisModel.percentage(part.total, of: everything))
        }
        let grouped = Dictionary(grouping: chosen, by: \.day)
        var list: [Day] = []
        for day in grouped.keys.sorted(by: >) {
            let rows = grouped[day] ?? []
            let tokens = ClaudeUsageSummary.sum(rows)
            list.append(Day(
                id: day,
                title: ClaudeAnalysis.label(day, now: now),
                percentage: UsageAnalysisModel.percentage(tokens.total, of: sum.total),
                share: TaskUsageSummary.share(tokens.total, of: sum.total),
                amount: I18n.f("analysis.tokensCount", ["tokens": UsageAnalysisModel.amount(tokens.total)]) + " · " + ClaudeAnalysis.replies(rows),
                cached: ClaudeAnalysis.cached(tokens)
            ))
        }
        days = list
    }
    private static func cached(_ tokens: ClaudeTokens) -> String { I18n.t("mac.cached") + String(format: "%.0f%%", tokens.cachedShare) }
}

// Projects on the left as for Codex; on the right the days, newest first, because Claude Code writes down no tasks.
struct ClaudeAnalysisContent: View {
    @ObservedObject var analysis: UsageAnalysisModel
    @ObservedObject var meter: MeterModel
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { MeterInk.secondary(scheme) }

    var body: some View {
        let usage = meter.claudeUsage
        let page = ClaudeAnalysis(usage: usage, enabled: meter.claude.enabled, gap: meter.claudeUsageGap(days: analysis.days),
                                  days: analysis.days, project: analysis.selectedProject)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                projects(page).frame(width: 200)
                Divider()
                right(page).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            Divider()
            footer(usage)
        }
    }
    private func projects(_ page: ClaudeAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(I18n.t("analysis.projectsHeading")).font(.system(size: meter.scaled(11), weight: .medium)).foregroundStyle(ink).padding(.horizontal, 16).padding(.vertical, 15)
            List(selection: ProjectChoice.binding(analysis, shown: page.shownProject)) {
                ProjectRow(meter: meter, name: I18n.t("analysis.allProjects"), detail: I18n.t("analysis.claudeByCwd"), tokens: page.total).tag(ProjectChoice.all)
                if let idle = page.idleProject {
                    ProjectRow(meter: meter, name: TaskUsageSummary.projectName(idle), detail: ProjectChoice.nothing, tokens: nil)
                        .tag(ProjectChoice.tag(idle)).help(TaskUsageSummary.shortPath(idle))
                }
                ForEach(page.projects) { project in
                    ProjectRow(meter: meter, name: project.name, detail: project.replies, tokens: project.tokens, share: project.percentage)
                        .tag(ProjectChoice.tag(project.id)).help(TaskUsageSummary.shortPath(project.id))
                }
            }.listStyle(.sidebar)
        }
    }
    private func right(_ page: ClaudeAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(page.title).font(.system(size: meter.scaled(17), weight: .semibold)).lineLimit(1).help(analysis.selectedProject.map { TaskUsageSummary.shortPath($0) } ?? I18n.t("analysis.allProjects"))
                if page.gap == nil { Text(page.summary).font(.system(size: meter.scaled(11))).foregroundStyle(ink).lineLimit(1) }
            }.padding(.horizontal, 20).frame(height: 76)
            if let gap = page.gap {
                VStack(alignment: .leading, spacing: 12) {
                    Text(gap).fontWeight(.medium)
                    if !meter.claude.enabled { Button(I18n.t("panel.empty.openSettings")) { meter.showSettings(at: .claude) } }
                }.padding(.horizontal, 20)
            } else {
                dayList(page)
            }
        }
    }
    private func dayList(_ page: ClaudeAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(I18n.t("analysis.sortByDate"))
                Spacer()
                Text(analysis.selectedProject == nil ? I18n.t("analysis.shareOfAll") : I18n.t("analysis.shareOfProject"))
            }.font(.system(size: meter.scaled(10))).foregroundStyle(ink).padding(.horizontal, 20).padding(.bottom, 8)
            List(page.days) { day in
                dayRow(day).listRowSeparator(.hidden)
            }.listStyle(.plain).accessibilityLabel(I18n.t("analysis.claudeDaysListName"))
        }
    }
    private func dayRow(_ day: ClaudeAnalysis.Day) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(day.title).font(.system(size: meter.scaled(13), weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(day.percentage).font(.system(size: meter.scaled(16), weight: .semibold)).monospacedDigit().fixedSize()
            }
            HStack {
                Text(day.amount).monospacedDigit().lineLimit(1)
                Spacer(minLength: 4)
                Text(day.cached).fixedSize()
            }.font(.system(size: meter.scaled(10.5))).foregroundStyle(ink)
            GeometryReader { proxy in
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(UsagePalette.color(index: 0, scheme: scheme, palette: meter.usagePalette, custom: meter.usageCustomColors))
                    .frame(width: max(0, proxy.size.width * day.share / 100))
            }.frame(height: 3)
        }.padding(10).background(Color.primary.opacity(0.025)).clipShape(RoundedRectangle(cornerRadius: 8))
         .accessibilityElement(children: .ignore).accessibilityLabel(day.spoken)
    }
    private func footer(_ usage: ClaudeUsageState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let date = usage.indexedAt { Text(I18n.t("mac.updated") + I18n.clock(date, seconds: true)) }
                Spacer()
                Text(I18n.t("analysis.footer.claudeExcludes"))
            }
            Text(I18n.t("analysis.footer.claudeNote")).fixedSize(horizontal: false, vertical: true)
            if usage.incomplete { Text(I18n.t("analysis.footer.claudePartial")).fixedSize(horizontal: false, vertical: true) }
        }.font(.system(size: meter.scaled(10.5))).foregroundStyle(ink).padding(.horizontal, 22).padding(.vertical, 12)
    }
}
