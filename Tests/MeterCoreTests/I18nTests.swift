import Foundation
import XCTest
@testable import MeterCore

extension QuotaTests {
    func testLanguageResolutionAndNotes() {
        let saved = I18n.current
        defer { I18n.current = saved }
        XCTAssertTrue(I18n.validResources)
        for code in ["zh", "zh-CN", "zh-SG", "zh-Hans-HK", "zh_MY"] {
            XCTAssertEqual(AppLanguage.resolve(nil, system: code), .hans)
        }
        for code in ["zh_hk", "zh-TW", "zh-MO", "zh-Hant-CN", " zh-HANT "] {
            XCTAssertEqual(AppLanguage.resolve("system", system: code), .hant)
        }
        XCTAssertEqual(AppLanguage.resolve("invalid", system: "ja-JP"), .english)
        XCTAssertEqual(AppLanguage.resolve("zh-Hant", system: "en"), .hant)
        XCTAssertEqual(AppLanguage.resolve("en", system: "zh-TW"), .english)
        let notes = " 简体\r\n\r\n --- 繁體中文 --- \r\n繁體\r--- English ---\nFirst\nSecond "
        for (language, section, url) in [(AppLanguage.hans, "简体", "zh-CN"), (.hant, "繁體", "zh-TW"), (.english, "First\nSecond", "en")] {
            I18n.current = language
            XCTAssertEqual(I18n.notes(notes), section)
            XCTAssertEqual(I18n.notes("old --- English --- inline\r\nnotes "), "old --- English --- inline\nnotes")
            XCTAssertEqual(I18n.notes("original\n--- English ---\n"), "original")
            XCTAssertEqual(I18n.current.claudeSetup, "https://code.claude.com/docs/" + url + "/setup")
            XCTAssertEqual(I18n.t("no.such.key"), "no.such.key")
            XCTAssertEqual(I18n.f("usage.orcaTitle", ["label": "{time}", "time": "12:30"]), "{time} · 12:30")
        }
    }

    func testLocalizedTimesAndNumbers() {
        let saved = I18n.current
        defer { I18n.current = saved }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func moment(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9, minute: 7))!
        }
        func week(_ date: Date) -> WeeklyReport {
            let row = SettledTask(id: "a", conversationID: "b", project: "/Example",
                                  startedAt: date, completedAt: date, tokens: TokenTally(input: 123))
            let usage = UsageIndexResult(tasks: [row], fileCount: 1)
            return WeeklyReportBuilder.build(codex: usage, now: date, timeZone: calendar.timeZone)!
        }
        let end = moment(2026, 12, 30)
        I18n.current = .english
        XCTAssertEqual(I18n.dateTime(end, calendar: calendar), "Dec 30, 09:07")
        XCTAssertEqual(I18n.reset(end, now: end, calendar: calendar), "Resets 09:07")
        XCTAssertEqual(week(end).dateRangeText, "Dec 24 – 30")
        XCTAssertEqual(week(end).peakDay.weekdayLabel, "Wed")
        XCTAssertEqual(week(moment(2026, 3, 1)).dateRangeText, "Feb 23 – Mar 1")
        XCTAssertEqual(week(moment(2027, 1, 2)).dateRangeText, "Dec 27, 2026 – Jan 2, 2027")
        let cases: [(Int64, String)] = [
            (-1, "0"), (999, "999"), (1000, "1 K"), (1050, "1.1 K"), (99949, "99.9 K"),
            (99950, "100 K"), (999499, "999 K"), (999500, "1 M"), (1050000, "1.1 M"),
            (999499999, "999 M"), (999500000, "1 B"), (1050000000, "1.1 B"), (Int64.max, "9223372037 B")
        ]
        for (value, expected) in cases { XCTAssertEqual(WeeklyNumbers.format(value), expected) }
        I18n.current = .hant
        XCTAssertEqual(WeeklyNumbers.format(9999), "9,999")
        XCTAssertEqual(WeeklyNumbers.format(10000), "1 萬")
        XCTAssertEqual(WeeklyNumbers.format(99994999), "9999 萬")
        XCTAssertEqual(WeeklyNumbers.format(99995000), "1 億")
        XCTAssertEqual(week(end).dateRangeText, "12月24日 – 30日")
        XCTAssertEqual(week(end).projects.first?.label, "項目 A")
        XCTAssertEqual(week(end).peakDay.weekdayLabel, "三")
        XCTAssertEqual(PurityText.chineseCountry("NZ"), "紐西蘭")
    }

    func testLanguageIndependentResults() {
        let saved = I18n.current
        defer { I18n.current = saved }
        I18n.current = .hans
        let site = PuritySite(name: PurityClient.targets[0].name, latencyMs: 25, countryCode: "US",
                              status: .same, sameExit: true, targetIndex: 0)
        func line(_ index: Int, _ vpn: Bool) -> PurityResult {
            PurityResult(ip: "203.0.113.\(index)", checkedAt: Date(timeIntervalSince1970: 0),
                         proxyCountryCode: "US", city: "New York", networkType: "Residential",
                         proxy: false, vpn: vpn, tor: false, hosting: false, compromised: false, sites: [site])
        }
        let fast = line(5, false), other = line(6, true)
        let comparison = PurityComparison()
        XCTAssertTrue(comparison.record(other))
        XCTAssertTrue(comparison.record(fast))
        let ids = comparison.items.map(\.id)
        XCTAssertEqual(ids.count, 2)
        guard let last = ids.last else { return }
        XCTAssertTrue(comparison.rename(last, name: "Studio"))
        for (language, city) in [(AppLanguage.english, "New York"), (.hant, "紐約"), (.hans, "纽约")] {
            I18n.current = language
            XCTAssertEqual(fast.score, 96)
            XCTAssertEqual(other.score, 64)
            XCTAssertTrue(PurityText.matchingExits(fast))
            XCTAssertEqual(site.name, PurityClient.targets[0].name)
            XCTAssertEqual(comparison.items.first?.place, city)
            XCTAssertTrue(comparison.items.first?.displayName.contains(city) == true)
            XCTAssertEqual(comparison.items.last?.displayName, "Studio")
            XCTAssertTrue(comparison.record(other))
            XCTAssertEqual(comparison.items.map(\.id), ids)
            XCTAssertEqual(comparison.items.map(\.isCleanest), [true, false])
            XCTAssertEqual(comparison.items.last?.displayName, "Studio")
        }
    }

    func testOldInstructionMarkersAcrossLanguages() throws {
        let saved = I18n.current
        defer { I18n.current = saved }
        I18n.current = .hans
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sessions = folder.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let cache = folder.appendingPathComponent("cache/index.json")
        let log = """
        {"type":"event_msg","payload":{"type":"task_started","turn_id":"one","started_at":100}}
        {"type":"response_item","payload":{"role":"user","turn_id":"one","content":[{"type":"input_text","text":"See https://example.invalid"}]}}
        {"type":"response_item","payload":{"role":"user","turn_id":"one","content":[{"type":"input_text","text":"Again"}]}}
        {"type":"event_msg","payload":{"type":"task_complete","turn_id":"one","completed_at":200}}
        """
        try (log + "\n").write(to: sessions.appendingPathComponent("test.jsonl"), atomically: false, encoding: .utf8)
        let first = UsageIndex(codexHome: folder, cacheURL: cache).scan()
        let stored = "See [已隐藏]\n补充：Again"
        XCTAssertEqual(first.tasks.first?.instruction?.text, stored)
        I18n.current = .english
        let next = UsageIndex(codexHome: folder, cacheURL: cache).scan()
        XCTAssertEqual(next.bytesRead, 0)
        XCTAssertEqual(next.tasks.first?.instruction?.text, stored)
        XCTAssertEqual(next.tasks.first?.title, "See [redacted]")
        XCTAssertEqual(next.tasks.first?.instruction?.displayText, "See [redacted]\nFollow-up: Again")
        XCTAssertEqual(TaskInstruction("Orca 任务")?.displayText, "Orca task")
        I18n.current = .hant
        XCTAssertEqual(next.tasks.first?.instruction?.displayText, "See [已隱藏]\n補充：Again")
        XCTAssertEqual(TaskInstruction("Orca 任务")?.title, "Orca 任務")
    }
}
