import Foundation
import XCTest
@testable import MeterCore

extension QuotaTests {
    private func weeklyIndex(_ tasks: [SettledTask], unreadable: Bool = false) -> UsageIndexResult {
        UsageIndexResult(tasks: tasks, activeCount: 0, fileCount: 1, skippedRecords: 0, unreadableFiles: unreadable ? 1 : 0, bytesRead: 0)
    }
    func testWeeklySharedCases() throws {
        let url = Bundle.module.url(forResource: "weekly-report-cases", withExtension: "json", subdirectory: "Fixtures")!
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for f in root["numberFormats"] as! [[String: Any]] {
            let n = f["value"] as! Int64
            XCTAssertEqual(WeeklyNumbers.format(n), f["text"] as! String)
            XCTAssertEqual(WeeklyNumbers.split(n).number, f["number"] as! String)
            XCTAssertEqual(WeeklyNumbers.split(n).unit, f["unit"] as! String)
        }
        for c in root["cases"] as! [[String: Any]] {
            let name = c["name"] as! String
            let now = TaskLogState.date(c["now"])!
            let zone = TimeZone(secondsFromGMT: (c["utcOffsetMinutes"] as! Int) * 60)!
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = zone
            format.dateFormat = "yyyy-MM-dd"
            let sources = c["sources"] as? [String] ?? ["codex"]
            var tasks: [SettledTask] = []
            for t in c["tasks"] as! [[String: Any]] {
                let end = TaskLogState.date(t["completed"])!
                let tally = TokenTally(input: t["input"] as! Int64, cached: t["cached"] as! Int64, output: t["output"] as! Int64)
                tasks.append(SettledTask(id: t["id"] as! String, conversationID: "hidden-conversation", project: t["project"] as! String,
                                         startedAt: end, completedAt: end, tokens: tally, partial: t["partial"] as? Bool ?? false,
                                         instruction: TaskInstruction("hidden-instruction")))
            }
            var rows: [ClaudeProjectDay] = []
            for d in c["claudeDays"] as? [[String: Any]] ?? [] {
                let tokens = ClaudeTokens(uncached: d["uncached"] as! Int64, cacheCreation: d["cacheCreation"] as! Int64,
                                          cacheRead: d["cacheRead"] as! Int64, output: d["output"] as! Int64)
                rows.append(ClaudeProjectDay(day: format.date(from: d["day"] as! String)!, project: d["project"] as! String,
                                             tokens: tokens, messages: d["messages"] as! Int))
            }
            let claude = ClaudeUsageResult(rows: rows, skipped: (c["claudeIncomplete"] as? Bool) == true ? 1 : 0)
            let report = WeeklyReportBuilder.build(claude: sources.contains("claude") ? claude : nil,
                                                   codex: sources.contains("codex") ? weeklyIndex(tasks) : nil,
                                                   showProjectNames: c["showProjectNames"] as! Bool, now: now, timeZone: zone)
            let e = c["expected"] as! [String: Any]
            XCTAssertEqual(report == nil ? "noData" : "ready", e["status"] as! String, name)
            guard let r = report else { continue }
            XCTAssertEqual(format.string(from: r.startDate), e["startDate"] as! String, name)
            XCTAssertEqual(format.string(from: r.endDate), e["endDate"] as! String, name)
            XCTAssertEqual(r.dateRangeText, e["dateRangeText"] as! String, name)
            XCTAssertEqual(r.totalTokens, e["totalTokens"] as! Int64, name)
            XCTAssertEqual(r.taskCount, e["taskCount"] as? Int, name)
            XCTAssertEqual(r.activeDays, e["activeDays"] as! Int, name)
            XCTAssertEqual(r.days.map(\.tokens), e["dailyTokens"] as! [Int64], name)
            XCTAssertEqual(format.string(from: r.peakDay.date), e["peakDate"] as! String, name)
            XCTAssertEqual(r.days.filter(\.isPeak).count, 1)
            XCTAssertEqual(Int(r.cachedSharePercent.rounded()), e["cachedShareRounded"] as! Int, name)
            XCTAssertEqual(r.projects.map(\.label), e["projectLabels"] as! [String], name)
            XCTAssertEqual(r.projects.first(where: { $0.isOther })?.otherCount ?? 0, e["otherCount"] as! Int, name)
            XCTAssertEqual(r.comparison?.summaryText, e["comparisonSummary"] as? String, name)
            XCTAssertEqual(r.isIncomplete, e["isIncomplete"] as! Bool, name)
            XCTAssertEqual(r.isSparse, e["isSparse"] as! Bool, name)
            XCTAssertEqual(r.sourceName, e["sourceName"] as? String ?? "Codex", name)
            XCTAssertEqual(r.sources.map(\.rawValue), sources, name)
            XCTAssertFalse(String(describing: r).contains("hidden-"))
        }
    }

    func testWeeklyReviewRules() throws {
        let now = Date(timeIntervalSince1970: 20 * 86400)
        let utc = TimeZone(secondsFromGMT: 0)!
        func task(_ days: Int, _ amount: Int64, _ partial: Bool = false, _ project: String = "/demo") -> SettledTask {
            let time = now.addingTimeInterval(Double(-days * 86400))
            return SettledTask(id: project + String(days), conversationID: "", project: project, startedAt: time,
                               completedAt: time, tokens: TokenTally(input: amount), partial: partial)
        }
        for row in try reviewRows("weeks") {
            let tasks = [task(15,1), task(8,10,row[0] as! Bool), task(0,100,row[1] as! Bool)]
            let index = weeklyIndex(tasks, unreadable: row[2] as! Bool)
            let report = WeeklyReportBuilder.build(codex: index, now: now, timeZone: utc)!
            XCTAssertEqual(report.comparison != nil, row[3] as! Bool)
            XCTAssertEqual(report.isIncomplete, row[4] as! Bool)
        }
        let projects = try reviewRows("projects")
        for i in stride(from: 0, to: projects.count, by: 4) {
            let group = projects.dropFirst(i).prefix(4)
            let tasks = group.enumerated().map { task(0, Int64(10 - $0.offset), false, $0.element[0] as! String) }
            let report = WeeklyReportBuilder.build(codex: weeklyIndex(tasks), showProjectNames: true, now: now, timeZone: utc)!
            XCTAssertEqual(report.projects.map(\.label), group.map { $0[1] as! String })
            let anonymous = WeeklyReportBuilder.build(codex: weeklyIndex(tasks), now: now, timeZone: utc)!
            XCTAssertEqual(anonymous.projects.map(\.label), ["项目 A","项目 B","项目 C","项目 D"])
        }
    }
}
