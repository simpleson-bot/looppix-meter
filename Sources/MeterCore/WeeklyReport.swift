import Foundation

public enum WeeklyNumbers {
    public static func split(_ value: Int64) -> (number: String, unit: String) {
        func rounded(_ step: Int64) -> Int64 { value / step + (value % step >= step / 2 ? 1 : 0) }
        func tenths(_ n: Int64) -> String { n % 10 == 0 ? String(n / 10) : "\(n / 10).\(n % 10)" }
        if value <= 0 { return ("0", "") }
        if value < 1000 { return (String(value), "") }
        if I18n.current == .english {
            if value < 100_000 { return (tenths(rounded(100)), "K") }
            if value < 999_500 { return (String(rounded(1000)), "K") }
            if value < 100_000_000 { return (tenths(rounded(100_000)), "M") }
            if value < 999_500_000 { return (String(rounded(1_000_000)), "M") }
            if value < 100_000_000_000 { return (tenths(rounded(100_000_000)), "B") }
            return (String(rounded(1_000_000_000)), "B")
        }
        if value < 10000 { return ("\(value / 1000)," + String(format: "%03d", Int(value % 1000)), "") }
        if value < 1_000_000 { return (tenths(rounded(1000)), I18n.t("weekly.scale.wan")) }
        if value < 99_995_000 { return (String(rounded(10_000)), I18n.t("weekly.scale.wan")) }
        if value < 10_000_000_000 { return (tenths(rounded(10_000_000)), I18n.t("weekly.scale.yi")) }
        return (String(rounded(100_000_000)), I18n.t("weekly.scale.yi"))
    }
    public static func format(_ value: Int64) -> String {
        let pair = split(value)
        return pair.unit.isEmpty ? pair.number : pair.number + " " + pair.unit
    }
}

public struct WeeklyReportDay: Equatable, Sendable {
    public let date: Date
    public let weekdayLabel: String
    public let tokens: Int64
    public let isPeak: Bool
    public var tokensText: String { WeeklyNumbers.format(tokens) }
}

public struct WeeklyReportProject: Equatable, Sendable {
    public let label: String
    public let tokens: Int64
    public let sharePercent: Double
    public let otherCount: Int
    public var isOther: Bool { otherCount > 0 }
    public var percentageText: String {
        tokens > 0 && sharePercent < 0.1 ? "<0.1%" : String(format: "%.1f%%", sharePercent)
    }
    public var roundedPercentageText: String { "\(Int(sharePercent.rounded()))%" }
}

public struct WeeklyComparison: Equatable, Sendable {
    public let previousTokens: Int64
    public let changePercent: Double
    public var roundedPercent: Int { Int(exactly: changePercent.rounded()) ?? Int.max }
    public var summaryText: String {
        let n = roundedPercent
        if n == 0 { return I18n.t("weekly.compare.flat") }
        return n > 0 ? I18n.f("weekly.compare.up", ["n": n]) : I18n.f("weekly.compare.down", ["n": abs(n)])
    }
}

/// Only the requested display labels survive aggregation. No task IDs, excerpts or full paths.
public struct WeeklyReport: Sendable {
    public let sources: [QuotaToolId]
    public let startDate: Date, endDate: Date
    public let dateRangeText: String
    public let totalTokens: Int64, inputTokens: Int64, cachedTokens: Int64, outputTokens: Int64
    public let taskCount: Int?
    public let activeDays: Int
    public let days: [WeeklyReportDay]
    public let peakDay: WeeklyReportDay
    public let cachedSharePercent: Double
    public let projects: [WeeklyReportProject]
    public let comparison: WeeklyComparison?
    public let isIncomplete: Bool
    public let projectNamesShown: Bool
    public var isSparse: Bool { (taskCount.map { $0 < 3 } ?? false) || activeDays <= 1 }
    public var source: QuotaToolId { sources[0] }
    public var sourceName: String { sources.map(\.displayName).joined(separator: I18n.t("common.and")) }
    public var recordsName: String { sources.map { $0 == .claude ? "Claude Code" : $0.displayName }.joined(separator: I18n.t("common.and")) }
    public var incompleteText: String { sources == [.codex] ? I18n.t("weekly.incomplete.codex") : I18n.t("weekly.incomplete.general") }
    public var heroNumber: (number: String, unit: String) { WeeklyNumbers.split(totalTokens) }
    public var totalTokensText: String { WeeklyNumbers.format(totalTokens) }
    public var cachedShareText: String { "\(Int(cachedSharePercent.rounded()))%" }
}

public enum WeeklyReportBuilder {
    /// nil excludes the source. An empty included source blocks the previous-week comparison.
    public static func build(claude: ClaudeUsageResult? = nil, codex: UsageIndexResult? = nil,
                             showProjectNames: Bool = false, now: Date = Date(), timeZone: TimeZone = .current) -> WeeklyReport? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func day(_ offset: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: now) ?? now)
        }
        let start = day(-6), end = day(0), previous = day(-13)
        var sources: [QuotaToolId] = []
        var input: Int64 = 0, cached: Int64 = 0, output: Int64 = 0, previousTotal: Int64 = 0
        var dayTotals: [Date: Int64] = [:]
        var projectTotals: [String: Int64] = [:]
        var incomplete = false, compare = true
        var count = 0

        func add(_ date: Date, _ project: String, _ inCount: Int64, _ hits: Int64, _ outCount: Int64) {
            guard date >= previous && date <= end else { return }
            let amount = inCount + outCount
            if date < start { previousTotal += amount; return }
            input += inCount
            cached += min(hits, inCount)
            output += outCount
            dayTotals[date, default: 0] += amount
            if amount > 0 { projectTotals[project, default: 0] += amount }
        }
        if let claude {
            sources.append(.claude)
            incomplete = claude.incomplete
            compare = !incomplete && claude.rows.contains { $0.day < previous }
            for row in claude.rows {
                add(calendar.startOfDay(for: row.day), row.project, row.tokens.input, row.tokens.cacheRead, row.tokens.output)
            }
        }
        if let codex {
            sources.append(.codex)
            if codex.unreadableFiles > 0 || codex.skippedRecords > 0 { incomplete = true; compare = false }
            var coversStart = false
            for task in TaskUsageSummary.deduplicated(codex.tasks) where task.completedAt <= now {
                if task.completedAt <= previous { coversStart = true }
                let date = calendar.startOfDay(for: task.completedAt)
                if date >= start {
                    count += 1
                    if task.partial { incomplete = true }
                } else if date >= previous && task.partial { compare = false }
                add(date, task.project, task.tokens.input, task.tokens.cached, task.tokens.output)
            }
            if !coversStart { compare = false }
        }
        let total = input + output
        guard total > 0 else { return nil }
        let dates = (-6...0).map(day)
        let peak = dates.max { (dayTotals[$0] ?? 0) < (dayTotals[$1] ?? 0) } ?? start
        let labels = [I18n.t("weekly.weekday.0"), I18n.t("weekly.weekday.1"), I18n.t("weekly.weekday.2"), I18n.t("weekly.weekday.3"), I18n.t("weekly.weekday.4"), I18n.t("weekly.weekday.5"), I18n.t("weekly.weekday.6")]
        let days = dates.map { date in
            WeeklyReportDay(date: date, weekdayLabel: labels[calendar.component(.weekday, from: date) - 1],
                            tokens: dayTotals[date] ?? 0, isPeak: date == peak)
        }
        let comparison: WeeklyComparison?
        if compare && previousTotal > 0 {
            let change = Double(total - previousTotal) / Double(previousTotal) * 100
            comparison = WeeklyComparison(previousTokens: previousTotal, changePercent: change)
        } else { comparison = nil }
        let projects = ranking(projectTotals, total: total, exact: claude == nil, named: showProjectNames)
        return WeeklyReport(sources: sources, startDate: start, endDate: end, dateRangeText: range(start, end, calendar),
                            totalTokens: total, inputTokens: input, cachedTokens: cached, outputTokens: output,
                            taskCount: claude == nil ? count : nil, activeDays: days.filter { $0.tokens > 0 }.count,
                            days: days, peakDay: days.first(where: { $0.isPeak }) ?? days[0],
                            cachedSharePercent: TaskUsageSummary.share(cached, of: total), projects: projects,
                            comparison: comparison, isIncomplete: incomplete, projectNamesShown: showProjectNames)
    }

    private static func ranking(_ totals: [String: Int64], total: Int64, exact: Bool, named: Bool) -> [WeeklyReportProject] {
        func sorted(_ dict: [String: Int64]) -> [(key: String, value: Int64)] {
            dict.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        }
        var spellings: [String: String] = [:]
        var grouped: [String: Int64] = [:]
        for (path, amount) in sorted(totals) {
            let key = exact ? path : ClaudeUsageSummary.folder(path)
            let display = spellings[key] ?? path
            spellings[key] = display
            grouped[display, default: 0] += amount
        }
        let order = sorted(grouped)
        let anonymous = [I18n.t("weekly.anon.0"), I18n.t("weekly.anon.1"), I18n.t("weekly.anon.2"), I18n.t("weekly.anon.3")]
        var result: [WeeklyReportProject] = []
        for (i, item) in order.enumerated() {
            let other = i == 3 && order.count > 4
            let amount = other ? order.dropFirst(3).reduce(Int64(0)) { $0 + $1.value } : item.value
            let label = other ? I18n.t("weekly.other") : (named ? TaskUsageSummary.projectName(item.key) : anonymous[i])
            result.append(WeeklyReportProject(label: label, tokens: amount, sharePercent: TaskUsageSummary.share(amount, of: total),
                                              otherCount: other ? order.count - 3 : 0))
            if other { break }
        }
        return result
    }
    private static func range(_ a: Date, _ b: Date, _ calendar: Calendar) -> String {
        let y = calendar.component(.year, from: a), z = calendar.component(.year, from: b)
        let m = calendar.component(.month, from: a), n = calendar.component(.month, from: b)
        let d = calendar.component(.day, from: a), e = calendar.component(.day, from: b)
        if y != z { return I18n.f("weekly.range.diffYear", ["startYear": y, "startMonth": I18n.month(m), "startDay": d, "endYear": z, "endMonth": I18n.month(n), "endDay": e]) }
        if m != n { return I18n.f("weekly.range.diffMonth", ["startMonth": I18n.month(m), "startDay": d, "endMonth": I18n.month(n), "endDay": e]) }
        return I18n.f("weekly.range.sameMonth", ["startMonth": I18n.month(m), "startDay": d, "endDay": e])
    }
}
