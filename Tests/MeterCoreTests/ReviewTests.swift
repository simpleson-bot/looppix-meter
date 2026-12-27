import XCTest
@testable import MeterCore

extension QuotaTests {
    func reviewRows(_ name: String) throws -> [[Any]] {
        let url = Bundle.module.url(forResource: "review-rules", withExtension: "json", subdirectory: "Fixtures")!
        let rules = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        return rules[name] as! [[Any]]
    }

    private func reading(_ tool: QuotaToolId, _ date: Date, _ value: Double, _ reset: Date? = nil,
                         state: MeterState? = nil, duration: Double = 300) -> QuotaToolStatus {
        let w = QuotaWindow(id: "w", bucket: "test", label: "", remaining: value, durationMinutes: duration, resetsAt: reset)
        let snap = UsageSnapshot(windows: [w], fetchedAt: date)
        return QuotaToolStatus(id: tool, name: tool.displayName, enabled: true, busy: false,
                               state: state ?? snap.state, snapshot: snap, statusTitle: "", statusDetail: "")
    }
    func testAlertCyclesAndDrift() throws {
        let start = Date(timeIntervalSince1970: 100000)
        func minute(_ n: Int) -> Date { start.addingTimeInterval(Double(n) * 60) }
        var now = start
        let monitor = QuotaMonitor { now }
        monitor.configure(lowEnabled: true, recoveryEnabled: true)
        func check(_ m: Int, _ value: Int, _ reset: Int?, _ expected: String?) {
            now = minute(m)
            let result = monitor.observe([reading(.claude, now, Double(value), reset.map(minute))])
            XCTAssertEqual(result.map { $0.kind.rawValue }, expected.map { [$0] } ?? [])
        }
        for row in try reviewRows("cycles") {
            monitor.forget(.claude)
            check(0, 40, 5, nil)
            let previous = row[0] as! Int
            check(2, previous, 5, previous <= 5 ? "Critical" : (previous <= 20 ? "Low" : nil))
            check(6, row[1] as! Int, 305, row[2] as? String)
            check(7, row[1] as! Int, 305, nil)
        }
        for row in try reviewRows("drift") {
            monitor.forget(.claude)
            for r in row[1] as! [[Any]] { check(r[0] as! Int, r[1] as! Int, r[2] as? Int, r[3] as? String) }
        }
    }
    func testEstimatesAndDelivery() {
        var now = Date(timeIntervalSince1970: 100000)
        let monitor = QuotaMonitor { now }
        monitor.configure(lowEnabled: true, recoveryEnabled: true)
        for i in 0...3 {
            _ = monitor.observe([reading(.codex, now, 23 - Double(i))])
            if i < 3 {
                XCTAssertNil(monitor.estimate(.codex, windowID: "w"))
                now.addTimeInterval(300)
            }
        }
        XCTAssertEqual(monitor.estimate(.codex, windowID: "w")?.runsOutAt, now.addingTimeInterval(6000))
        XCTAssertTrue(monitor.observe([reading(.codex, now, 20)]).isEmpty)
        for (m, text) in [(59, "约 59 分钟后用完"), (60, "约 1 小时后用完"), (75, "约 1.5 小时后用完")] {
            let estimate = QuotaEstimate(sampledAt: now, runsOutAt: now.addingTimeInterval(Double(m * 60)), percentPerMinute: 1)
            XCTAssertEqual(estimate.runsOutText(now: now), text)
        }
        now.addTimeInterval(600)
        XCTAssertNil(monitor.estimate(.codex, windowID: "w"))
        for id in QuotaToolId.allCases {
            monitor.forget(id)
            XCTAssertTrue(monitor.observe([reading(id, now, 40)]).isEmpty)
            now.addTimeInterval(60)
            XCTAssertTrue(monitor.observe([reading(id, now, 5)], preview: true).isEmpty)
            let alerts = monitor.observe([reading(id, now, 5)])
            XCTAssertEqual(alerts.first?.kind, .critical)
            monitor.deliveryFailed(alerts)
            now.addTimeInterval(60)
            XCTAssertTrue(monitor.observe([reading(id, now, 50)]).isEmpty)
            monitor.pause()
            now.addTimeInterval(60)
            XCTAssertTrue(monitor.observe([reading(id, now, 4)]).isEmpty)
        }
    }
    func testFirstToolAndRefresh() {
        let d = Date()
        let a = reading(.antigravity, d, 20), c = reading(.claude, d, 20)
        let missing = reading(.codex, d, 20, state: .missing)
        XCTAssertEqual(FirstTool.pick([a,c,reading(.codex, d, 20, state: .login)], searching: true), .codex)
        XCTAssertNil(FirstTool.pick([a,c,missing], searching: true))
        XCTAssertEqual(FirstTool.pick([a,c,missing], searching: false), .claude)
        XCTAssertEqual(FirstTool.pick([a,reading(.claude, d, 20, state: .paused),missing], searching: false), .antigravity)
        XCTAssertEqual(QuotaSummary.selectTrayTool([a,c,reading(.codex, d, 20)])?.id, .codex)
        XCTAssertEqual(QuotaSummary.selectTrayTool([a,c])?.id, .claude)
        XCTAssertEqual(MeterState.paused.title(for: .claude), "已暂停自动读取")
        XCTAssertEqual(MeterState.unavailable.title(for: .claude), "暂时读不到")
        XCTAssertEqual(MeterState.stale.detail, "这是之前的数据，点 ↻ 重新读取。")
        XCTAssertEqual(RefreshPolicy.waitSeconds(now: d.addingTimeInterval(14.8), lastAttempt: d), 1)
        XCTAssertEqual(RefreshPolicy.waitSeconds(now: d, lastAttempt: d.addingTimeInterval(1)), 0)
        for t in [59.0,60,1199,1200,1799,1800] {
            let at = d.addingTimeInterval(t)
            XCTAssertEqual(RefreshPolicy.shouldRefreshWithBackoff(now: at, lastAttempt: d, fetchedAt: nil,
                consecutiveFailures: 3, panelOpened: true, signedOut: true), t >= 60)
            for n in [2,3] {
                XCTAssertEqual(RefreshPolicy.shouldRefreshWithBackoff(now: at, lastAttempt: d, fetchedAt: nil,
                    consecutiveFailures: n, panelOpened: true), t >= Double(n * 600))
            }
        }
    }
    func testOrcaExtractionAndIndexMigration() throws {
        let prefix = "You are working inside Orca.\n" + String(repeating: "x", count: 1300)
        let sent = prefix + "\r\n=== TASK ===\r\n## 我的请求：\n检查布局\n## My request:\n其他"
        XCTAssertEqual(TaskInstruction(sent)?.title, "检查布局")
        XCTAssertEqual(TaskInstruction("## My request:\n" + sent)?.title, "检查布局")
        XCTAssertEqual(TaskInstruction(prefix)?.text, OrcaTask.unknown)
        XCTAssertEqual(TaskInstruction(prefix)?.merging(TaskInstruction(sent)!).title, "检查布局")
        XCTAssertEqual(TaskInstruction("普通文字\n=== TASK ===\n其他")?.title, "普通文字")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let sessions = dir.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let cache = dir.appendingPathComponent("index")
        try "{}\n".write(to: sessions.appendingPathComponent("x.jsonl"), atomically: true, encoding: .utf8)
        func read() -> UInt64 { UsageIndex(codexHome: dir, cacheURL: cache).scan().bytesRead }
        XCTAssertEqual(read(), 3)
        var old = try JSONSerialization.jsonObject(with: Data(contentsOf: cache)) as! [String: Any]
        old["version"] = 4
        try JSONSerialization.data(withJSONObject: old).write(to: cache)
        XCTAssertEqual(read(), 3)
        XCTAssertEqual(read(), 0)
        for row in try reviewRows("projects") {
            XCTAssertEqual(TaskUsageSummary.projectName(row[0] as! String), row[1] as! String)
        }
    }
    func testPrivateFilesAndPaths() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("index.tmp")
        // Even where new files are open to everyone by default.
        let mask = umask(0)
        defer { umask(mask) }
        try UsageIndex.writePrivate(Data("one".utf8), to: file)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)
        var refused = false
        do { try UsageIndex.writePrivate(Data("two".utf8), to: file) } catch { refused = true }
        XCTAssertTrue(refused)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "one")

        // Only on the Mac, so these are not among the cases shared with Windows.
        for (path, name) in [("/Volumes/Demo/Users/Example", "用户目录"), ("/Volumes/Demo/Backup/Disk/Users/Example/", "用户目录"),
                             ("/Volumes/Demo/Users/Example/demo", "demo"), ("/Volumes/Users/demo", "demo"), ("/Volumes/Demo", "Demo")] {
            XCTAssertEqual(TaskUsageSummary.projectName(path), name, path)
        }
        let home = "/Users/example"
        for (path, short) in [("/Users/example", "~"), ("/Users/Example/demo", "~/demo"), ("/Users/example2/demo", "/Users/example2/demo"), ("/tmp/demo", "/tmp/demo")] {
            XCTAssertEqual(TaskUsageSummary.shortPath(path, home: home), short, path)
        }
        XCTAssertEqual(TaskUsageSummary.shortPaths(in: "看 /Users/example/a 和“/Users/example”，不是 /Users/example2/b。在 /Users/example.", home: home),
                       "看 ~/a 和“~”，不是 /Users/example2/b。在 ~.")
    }
    func testOneRuleForTheSameProject() {
        XCTAssertTrue(ClaudeUsageSummary.sameProject("/demo/a", "/Demo/A/"))
        XCTAssertTrue(ClaudeUsageSummary.sameProject("C:\\Demo\\a", "c:/demo/a"))
        XCTAssertFalse(ClaudeUsageSummary.sameProject("/demo/a", "/demo/ab"))
        let rows = ["/demo/a", "/demo/a/"].map { ClaudeProjectDay(day: Date(timeIntervalSince1970: 0), project: $0, tokens: ClaudeTokens(output: 1), messages: 1) }
        let projects = ClaudeUsageSummary.projects(rows)
        XCTAssertEqual(projects.count, 1)
        XCTAssertTrue(rows.allSatisfy { ClaudeUsageSummary.sameProject($0.project, projects[0].id) })
    }
}
