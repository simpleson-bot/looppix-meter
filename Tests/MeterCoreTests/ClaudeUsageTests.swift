import Foundation
import XCTest
@testable import MeterCore

private func usageRecord(_ id: String, _ input: Int = 10, hour: String = "10", project: String = "/tmp/Demo") -> String {
    """
    {"type":"assistant","cwd":"\(project)","timestamp":"2026-01-05T\(hour):00:00Z","message":{"id":"hidden-\(id)","content":"hidden-body","usage":{"input_tokens":\(input),"cache_creation_input_tokens":2,"cache_read_input_tokens":3,"output_tokens":4}}}

    """
}

extension QuotaTests {
    func testClaudeUsageCases() throws {
        let url = Bundle.module.url(forResource: "claude-usage-cases", withExtension: "json", subdirectory: "Fixtures")!
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        let fm = FileManager.default
        for c in cases {
            let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? fm.removeItem(at: dir) }
            let logs = dir.appendingPathComponent("projects/a/subagents")
            try fm.createDirectory(at: logs, withIntermediateDirectories: true)
            let files = c["files"] as! [[[String: Any]]]
            for (i, rows) in files.enumerated() {
                var data = Data()
                for r in rows { data.append(try JSONSerialization.data(withJSONObject: r)); data.append(10) }
                try data.write(to: logs.appendingPathComponent("\(i).jsonl"))
            }
            let index = ClaudeUsageIndex(configDirectory: dir)
            let result = try index.scan(now: Date(timeIntervalSince1970: 1800000000))
            let tokens = ClaudeUsageSummary.sum(result.rows)
            XCTAssertEqual(result.messages, c["messages"] as! Int)
            XCTAssertEqual(result.skipped, c["skipped"] as! Int)
            XCTAssertEqual([tokens.uncached,tokens.cacheCreation,tokens.cacheRead,tokens.output], c["tokens"] as! [Int64])
            let next = try index.scan(now: Date(timeIntervalSince1970: 1800000001))
            XCTAssertEqual(next.bytesRead, 0)
            XCTAssertEqual(next.rows, result.rows)
        }
    }

    func testClaudeUsageIncrementalAndRecovery() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let logs = dir.appendingPathComponent("projects")
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent("é.JSONL"), cache = dir.appendingPathComponent("cache")
        let now = TaskLogState.date("2026-01-05T11:00:00Z")!
        let data = usageRecord("a") + usageRecord("a", 80, hour: "12")
        try data.write(to: file, atomically: false, encoding: .utf8)
        let reader = ClaudeUsageIndex(configDirectory: dir, cacheURL: cache, uptime: { 1 })
        let first = try reader.scan(now: now)
        XCTAssertEqual(first.messages, 1)
        XCTAssertEqual(first.rows.first?.tokens.total, 19)
        let before = try Data(contentsOf: cache)
        XCTAssertFalse(String(decoding: before, as: UTF8.self).contains("hidden-"))
        let attrs = try fm.attributesOfItem(atPath: cache.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let restart = ClaudeUsageIndex(configDirectory: dir, cacheURL: cache)
        let later = try restart.scan(now: now.addingTimeInterval(3600))
        XCTAssertEqual(later.bytesRead, 0)
        XCTAssertEqual(later.rows.first?.tokens.uncached, 80)
        XCTAssertEqual(try restart.scan(now: now).rows, first.rows)
        func append(_ text: String) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        }
        let extra = usageRecord("b", 20)
        try append(String(extra.dropLast()))
        XCTAssertEqual(try reader.scan(now: now).messages, 1)
        try append("\n")
        let grown = try reader.scan(now: now)
        XCTAssertEqual(grown.bytesRead, Int64(extra.utf8.count))
        XCTAssertEqual(grown.messages, 2)
        XCTAssertTrue(reader.pendingWrite)
        let cancelled = ClaudeCancelToken()
        cancelled.cancel()
        do { try reader.flush(cancelToken: cancelled); XCTAssertTrue(false) } catch is CancellationError {}
        do { _ = try reader.scan(cancelToken: cancelled); XCTAssertTrue(false) } catch is CancellationError {}
        XCTAssertEqual(try Data(contentsOf: cache), before)
        try reader.flush()
        XCTAssertEqual(try ClaudeUsageIndex(configDirectory: dir, cacheURL: cache).scan(now: now).bytesRead, 0)
        let modified = usageRecord("a", 52) + extra + usageRecord("c") + usageRecord("d")
        try modified.write(to: file, atomically: false, encoding: .utf8)
        let replaced = try reader.scan(now: now)
        XCTAssertEqual(replaced.bytesRead, Int64(modified.utf8.count))
        XCTAssertEqual(ClaudeUsageSummary.sum(replaced.rows).uncached, 92)
        let copy = logs.appendingPathComponent("copy.jsonl")
        try usageRecord("a", 88).write(to: copy, atomically: true, encoding: .utf8)
        XCTAssertEqual(ClaudeUsageSummary.sum(try reader.scan(now: now).rows).uncached, 128)
        try fm.removeItem(at: copy)
        XCTAssertEqual(ClaudeUsageSummary.sum(try reader.scan(now: now).rows).uncached, 92)
        let hard = dir.appendingPathComponent("hard")
        try fm.linkItem(at: file, to: hard)
        let blocked = try reader.scan(now: now)
        XCTAssertTrue(blocked.incomplete && blocked.messages == 4)
        try fm.removeItem(at: hard)
        XCTAssertFalse(try reader.scan(now: now).incomplete)
        try reader.flush()
        let old = try String(contentsOf: cache, encoding: .utf8).replacingOccurrences(of: "fingerprint", with: "old")
        try old.write(to: cache, atomically: true, encoding: .utf8)
        let fresh = ClaudeUsageIndex(configDirectory: dir, cacheURL: cache)
        XCTAssertTrue(try fresh.scan(now: now).bytesRead > 0)
        try "broken".write(to: cache, atomically: true, encoding: .utf8)
        XCTAssertTrue(try ClaudeUsageIndex(configDirectory: dir, cacheURL: cache).scan(now: now).bytesRead > 0)
        try fm.removeItem(at: file)
        XCTAssertEqual(try reader.scan(now: now).messages, 0)
    }

    func testClaudeBoundedLinesAndWriteRetry() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let project = dir.appendingPathComponent("projects")
        let cache = dir.appendingPathComponent("blocked")
        for path in [project, cache] { try fm.createDirectory(at: path, withIntermediateDirectories: true) }
        let file = project.appendingPathComponent("data.jsonl")
        let large = usageRecord("1").replacingOccurrences(of: "hidden-body", with: String(repeating: "x", count: 150000))
        var data = Data(large.utf8)
        data.append(Data(repeating: 65, count: 16 * 1024 * 1024 + 1))
        data.append(Data(("\nbad\n" + usageRecord("2")).utf8))
        try data.write(to: file)
        let index = ClaudeUsageIndex(configDirectory: dir, cacheURL: cache)
        let now = Date(timeIntervalSince1970: 1800000000)
        let read = try index.scan(now: now)
        XCTAssertTrue(read.messages == 2 && read.skipped == 2 && index.pendingWrite)
        try fm.removeItem(at: cache)
        XCTAssertEqual(try index.scan(now: now).bytesRead, 0)
        XCTAssertFalse(index.pendingWrite)
        let restarted = ClaudeUsageIndex(configDirectory: dir, cacheURL: cache)
        XCTAssertEqual(try restarted.scan(now: now).bytesRead, 0)
        try usageRecord("one", 33).write(to: file, atomically: false, encoding: .utf8)
        XCTAssertEqual(try index.scan(now: now).messages, 1)
        try usageRecord("one", 44).write(to: file, atomically: false, encoding: .utf8)
        try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        XCTAssertEqual(try index.scan(now: now).rows.first?.tokens.uncached, 44)
    }

    func testClaudeRootsGroupingAndStop() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let home = dir.appendingPathComponent("config"), alias = dir.appendingPathComponent("alias")
        let logs = dir.appendingPathComponent("real"), other = dir.appendingPathComponent("other")
        for folder in [home, logs, other] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        try fm.createSymbolicLink(at: alias, withDestinationURL: home)
        let link = home.appendingPathComponent("projects")
        try fm.createSymbolicLink(at: link, withDestinationURL: logs)
        let outside = other.appendingPathComponent("outside.jsonl")
        try usageRecord("outside").write(to: outside, atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: logs.appendingPathComponent("below"), withDestinationURL: other)
        try fm.createSymbolicLink(at: logs.appendingPathComponent("linked.jsonl"), withDestinationURL: outside)
        let rows = usageRecord("1", project: "/Test/É") + usageRecord("2", project: "/test/e\u{301}")
        try rows.write(to: logs.appendingPathComponent("main.jsonl"), atomically: true, encoding: .utf8)
        let now = Date(timeIntervalSince1970: 1800000000)
        let index = ClaudeUsageIndex(configDirectory: alias)
        let first = try index.scan(now: now)
        XCTAssertTrue(first.files == 1 && first.messages == 2 && !first.incomplete)
        let projects = ClaudeUsageSummary.projects(first.rows)
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects.first?.tokens.cachedShare, TaskUsageSummary.share(6, of: 38))
        XCTAssertEqual(projects.first?.tokens.cacheReadShare, TaskUsageSummary.share(6, of: 30))
        XCTAssertNil(ClaudeTokens().cacheReadShare)
        XCTAssertEqual(ClaudeUsageSummary.daily(first.rows).count, 1)
        XCTAssertEqual(ClaudeUsageSummary.filter(first.rows, days: 7, now: now).count, 0)
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: other)
        XCTAssertEqual(try index.scan(now: now).messages, 1)
        let ready = DispatchSemaphore(value: 0)
        let monitor = ClaudeUsageMonitor(cacheURL: dir.appendingPathComponent("cache"), clock: { now }) { ready.signal() }
        monitor.select(alias)
        monitor.select(nil)
        monitor.select(home)
        for _ in 0..<4 where monitor.state.busy { _ = ready.wait(timeout: .now() + 1) }
        XCTAssertEqual(monitor.state.result?.messages, 1)
        XCTAssertTrue(monitor.stop())
        XCTAssertNil(monitor.state.result)
        try fm.removeItem(at: link)
        XCTAssertEqual(try index.scan(now: now).files, 0)
    }
}
