import XCTest
@testable import MeterCore
#if canImport(Security)
import Security
#endif
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif
final class QuotaTests: XCTestCase {
    func testCodexDiscoveryAcrossAppLayouts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let layouts = ["Contents/Resources/codex", "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"]
        for name in ["Codex.app", "ChatGPT.app"] {
            for layout in layouts {
                let home = root.appendingPathComponent(UUID().uuidString)
                let app = home.appendingPathComponent("Applications/" + name)
                let binary = app.appendingPathComponent(layout)
                try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
                try "#!/bin/sh\nexit 0\n".write(to: binary, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
                XCTAssertEqual(CodexLocator.find(home: home.path, searchPath: "", systemApplications: []), binary.path)
                XCTAssertEqual(CodexLocator.resolve(app.path), binary.path)
                XCTAssertEqual(CodexLocator.find(custom: app.path, home: home.path, searchPath: "", systemApplications: []), binary.path)
            }
        }
        let renamed = root.appendingPathComponent("外置磁盘/我的工具/Codex 最新版.app")
        let binary = renamed.appendingPathComponent(layouts[1])
        try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\nexit 0\n".write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        XCTAssertEqual(CodexLocator.find(home: root.path, searchPath: "", systemApplications: [renamed.path]), binary.path)
        XCTAssertNil(CodexLocator.resolve(root.path))
        XCTAssertNil(CodexLocator.resolve(root.appendingPathComponent("Missing.app").path))
        let regular = root.appendingPathComponent("codex")
        try "not executable".write(to: regular, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: regular.path)
        XCTAssertNil(CodexLocator.resolve(regular.path))
    }
    func testBoundaries() {
        let cases: [(Double, MeterState)] = [(0,.red),(34.9,.red),(35,.yellow),(65,.yellow),(65.1,.green),(100,.green)]
        for (remaining, expected) in cases {
            XCTAssertEqual(MeterState.quota(remaining), expected)
        }
    }
    func testNodeManagedCodexWithoutShellPATH() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        var newest: URL!
        for version in ["v9.0.0", "v22.0.0"] {
            let file = home.appendingPathComponent(".nvm/versions/node/\(version)/bin/codex")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/sh\nexit 0\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            newest = file
        }
        XCTAssertEqual(CodexLocator.find(home: home.path, searchPath: "", systemApplications: []), newest.path)
    }
    func testLaunchFailureIsNotMissing() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try "invalid executable format".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        do { _ = try CodexRPC().fetch(path: file.path, timeout: 0.5); fatalError("Invalid executable launched") }
        catch { XCTAssertEqual(error as? ReaderError, .launchFailed) }
        do { _ = try CodexRPC().fetch(path: file.path + ".missing", timeout: 0.5); fatalError("Missing executable launched") }
        catch { XCTAssertEqual(error as? ReaderError, .missing) }
    }
    func testMultiBucketsAndTightest() {
        let data: [String: Any] = ["rateLimits": ["primary": ["usedPercent": 0]], "rateLimitsByLimitId": [
            "codex": ["primary": ["usedPercent": 10, "windowDurationMins": 300], "secondary": ["usedPercent": 66, "windowDurationMins": 10080]],
            "codex_other": ["limitName": "Other", "primary": ["usedPercent": 40]]]]
        let s = UsageParser.parse(data)
        XCTAssertEqual(s.windows.count, 3); XCTAssertEqual(s.tightest?.remaining, 34); XCTAssertEqual(s.state, .red)
        XCTAssertEqual(s.tightest?.periodText, "每周额度")
    }
    func testSingleWindowAndNullSecondary() {
        let s = UsageParser.parse(["rateLimits": ["primary": ["usedPercent": 1, "windowDurationMins": 10080], "secondary": NSNull()]])
        XCTAssertEqual(s.windows.count, 1); XCTAssertEqual(s.tightest?.remaining, 99); XCTAssertEqual(s.state, .green)
    }
    func testUnknownIsNotZeroOrGreen() {
        for bad: Any in [NSNull(), "25", true] {
            let s = UsageParser.parse(["rateLimits": ["primary": ["usedPercent": bad]]])
            XCTAssertEqual(s.state, .unavailable)
        }
        XCTAssertEqual(UsageParser.parse([:]).state, .unavailable)
        let mixed = UsageParser.parse(["rateLimits": ["primary": ["usedPercent": 10], "secondary": ["usedPercent": NSNull()]]])
        XCTAssertEqual(mixed.windows.count, 1); XCTAssertTrue(mixed.hasUnknownWindows); XCTAssertEqual(mixed.state, .unavailable)
    }
    func testClampAndMissingMetadata() {
        let s = UsageParser.parse(["rateLimits": ["primary": ["usedPercent": -7], "secondary": ["usedPercent": 120]]])
        XCTAssertEqual(s.windows.map(\.remaining), [100, 0]); XCTAssertNil(s.windows.first?.resetsAt)
        XCTAssertEqual(s.windows.first?.periodText, "额度周期未提供")
    }
    func testFreshnessAndRefreshIntervals() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let s = UsageSnapshot(windows: [], fetchedAt: now)
        XCTAssertTrue(s.isFresh(at: now.addingTimeInterval(599)))
        XCTAssertFalse(s.isFresh(at: now.addingTimeInterval(600)))
        XCTAssertTrue(RefreshPolicy.shouldRefresh(now: now, lastAttempt: nil, fetchedAt: nil))
        XCTAssertFalse(RefreshPolicy.shouldRefresh(now: now, lastAttempt: now.addingTimeInterval(-14), fetchedAt: nil, manual: true))
        XCTAssertTrue(RefreshPolicy.shouldRefresh(now: now, lastAttempt: now.addingTimeInterval(-15), fetchedAt: now, manual: true))
        XCTAssertFalse(RefreshPolicy.shouldRefresh(now: now, lastAttempt: nil, fetchedAt: now.addingTimeInterval(-59), panelOpened: true))
        XCTAssertTrue(RefreshPolicy.shouldRefresh(now: now, lastAttempt: nil, fetchedAt: now.addingTimeInterval(-60), panelOpened: true))
        XCTAssertTrue(RefreshPolicy.shouldRefresh(now: now, lastAttempt: nil, fetchedAt: now.addingTimeInterval(-300)))
        XCTAssertFalse(RefreshPolicy.shouldRefresh(now: now, lastAttempt: now.addingTimeInterval(-30), fetchedAt: now.addingTimeInterval(-1000)))
    }
    func testClockRollbackRefreshesImmediately() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(RefreshPolicy.shouldRefresh(now: now, lastAttempt: now.addingTimeInterval(3600), fetchedAt: now.addingTimeInterval(3600)))
        XCTAssertTrue(RefreshPolicy.shouldRefresh(now: now, lastAttempt: nil, fetchedAt: now.addingTimeInterval(3600), panelOpened: true))
    }
    func testSharedFixtures() throws {
        let url = Bundle.module.url(forResource: "quota-cases", withExtension: "json", subdirectory: "Fixtures")!
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        for c in cases {
            let snapshot = UsageParser.parse(c["response"] as! [String: Any])
            XCTAssertEqual(snapshot.state.rawValue, c["state"] as? String, c["name"] as? String ?? "")
        }
    }
    func testRPCFailuresAndCleanup() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let modes: [(String, ReaderError?)] = [("success", nil), ("login", .login), ("exit", .processExited), ("timeout", .timeout), ("malformed", .invalidResponse)]
        for (mode, expected) in modes {
            let file = directory.appendingPathComponent(mode)
            let action: String
            switch mode {
            case "success": action = "echo '{\"id\":2,\"result\":{\"rateLimits\":{\"primary\":{\"usedPercent\":10}}}}'"
            case "login": action = "echo '{\"id\":2,\"error\":{\"message\":\"authentication required\"}}'"
            case "malformed": action = "echo '{\"id\":2,\"result\":false}'"
            case "exit": action = "exit 1"
            default: action = "while read -r extra; do :; done"
            }
            let script = "#!/bin/sh\nread -r init\necho '{\"id\":1,\"result\":{}}'\nread -r notification\nread -r request\n" + action + "\nwhile read -r extra; do :; done\n"
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            let start = Date()
            do {
                let result = try CodexRPC().fetch(path: file.path, timeout: 0.5)
                XCTAssertNil(expected); XCTAssertEqual(result.tightest?.remaining, 90)
            } catch {
                XCTAssertEqual(error as? ReaderError, expected)
            }
            XCTAssertTrue(Date().timeIntervalSince(start) < 2)
        }
    }

    func testRPCClosedInputDuringHandshake() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let executable = folder.appendingPathComponent("codex")
        let script = "#!/bin/sh\nread -r init\nexec 0<&-\necho '{\"id\":1,\"result\":{}}'\nexec /bin/sleep 3\n"
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        do { _ = try CodexRPC().fetch(path: executable.path, timeout: 1); XCTAssertFalse(true) }
        catch { XCTAssertEqual(error as? ReaderError, .processExited) }
    }
    func testCancellationBeforeLaunch() {
        let reader = CodexRPC(); reader.cancel()
        do { _ = try reader.fetch(path: "/bin/sh", timeout: 0.2); fatalError("Cancelled reader launched") }
        catch { XCTAssertEqual(error as? ReaderError, .cancelled) }
    }

    func testCancellationDuringReadReapsProcess() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("codex"), pidFile = directory.appendingPathComponent("pid")
        let script = "#!/bin/sh\necho $$ > '" + pidFile.path + "'\nread -r init\necho '{\"id\":1,\"result\":{}}'\nwhile read -r request; do :; done\n"
        try script.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        let reader = CodexRPC(), done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { defer { done.signal() }; _ = try? reader.fetch(path: file.path) }
        let deadline = Date().addingTimeInterval(1)
        while !FileManager.default.fileExists(atPath: pidFile.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        let pid = Int32(try String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
        reader.cancel()
        XCTAssertEqual(done.wait(timeout: .now() + 2), .success)
        XCTAssertEqual(kill(pid, 0), -1)
    }

    func testResetCreditCountsAndExpiry() {
        let now = Date(timeIntervalSince1970: 1000)
        let response: [String: Any] = ["rateLimitResetCredits": ["availableCount": 3, "credits": [
            ["status": "available", "resetType": "codexRateLimits", "expiresAt": 3000],
            ["status": "available", "resetType": "codexRateLimits", "expiresAt": 2000],
            ["status": "consumed", "resetType": "codexRateLimits", "expiresAt": 1500]]]]
        let credits = UsageParser.parse(response, now: now).resetCredits
        XCTAssertEqual(credits?.availableCount, 3)
        XCTAssertEqual(credits?.earliestKnownExpiration, Date(timeIntervalSince1970: 2000))
        XCTAssertEqual(credits?.knownExpirations.count, 2)
        XCTAssertNil(UsageParser.parse([:]).resetCredits)
        XCTAssertNil(UsageParser.parse(["rateLimitResetCredits": NSNull()]).resetCredits)
        let zero = UsageParser.parse(["rateLimitResetCredits": ["availableCount": 0, "credits": []]]).resetCredits
        XCTAssertEqual(zero?.availableCount, 0)
        let onlyCount = UsageParser.parse(["rateLimitResetCredits": ["availableCount": 2, "credits": NSNull()]]).resetCredits
        XCTAssertEqual(onlyCount?.availableCount, 2); XCTAssertNil(onlyCount?.earliestKnownExpiration)
        for bad: Any in [true, "2", -1, 0.5, NSNull()] {
            XCTAssertNil(UsageParser.parse(["rateLimitResetCredits": ["availableCount": bad]]).resetCredits?.availableCount)
        }
        let unknownDate = UsageParser.parse(["rateLimitResetCredits": ["availableCount": 2, "credits": [["status": "available", "resetType": "codexRateLimits", "expiresAt": NSNull()]]]]).resetCredits
        XCTAssertEqual(unknownDate?.knownExpirations.count, 1)
        XCTAssertNil(unknownDate?.knownExpirations.first ?? nil)
    }

    func testCancellationOfProcessIgnoringTerminate() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for waitForExit in [false, true] {
            let file = directory.appendingPathComponent("codex-\(waitForExit)"), ready = directory.appendingPathComponent("ready-\(waitForExit)")
            // exec keeps the same PID and ignored TERM, with a finite lifetime even if cancellation fails.
            let script = "#!/bin/sh\ntrap '' TERM\nread -r init\necho '{\"id\":1,\"result\":{}}'\nread -r notification\nread -r request\necho $$ > '" + ready.path + "'\nexec /bin/sleep 10\n"
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            let reader = CodexRPC(), done = DispatchSemaphore(value: 0)
            DispatchQueue.global().async { defer { done.signal() }; _ = try? reader.fetch(path: file.path, timeout: 3) }
            let deadline = Date().addingTimeInterval(2)
            while !FileManager.default.fileExists(atPath: ready.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            let pid = Int32(try String(contentsOf: ready, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
            reader.cancel(waitForExit: waitForExit)
            let completed = done.wait(timeout: .now() + 2)
            XCTAssertEqual(completed, .success)
            XCTAssertEqual(kill(pid, 0), -1)
        }
    }
    func testPlusAndProWindows() {
        let plus = UsageParser.parse(["rateLimits": ["planType": "plus", "primary": ["usedPercent": 25, "windowDurationMins": 300], "secondary": ["usedPercent": 70, "windowDurationMins": 10080]]])
        let pro = UsageParser.parse(["rateLimits": ["planType": "pro", "primary": ["usedPercent": 3, "windowDurationMins": 10080], "secondary": NSNull()]])
        XCTAssertEqual(plus.windows.count, 2); XCTAssertEqual(plus.state, .red)
        XCTAssertEqual(pro.windows.count, 1); XCTAssertEqual(pro.state, .green)
        XCTAssertEqual(pro.windows[0].periodText, "每周额度")
    }
    func testTextSizesAreBoundedAndOrdered() {
        XCTAssertEqual(MeterTextSize.allCases.map(\.scale), [0.9, 1, 1.15, 1.3])
        XCTAssertEqual(MeterTextSize(rawValue: "extraLarge")?.title, "更大")
        XCTAssertNil(MeterTextSize(rawValue: "invalid"))
    }

    func testCustomAccentColorValidationAndContrast() {
        XCTAssertEqual(AccentRGB(hex: "#3478f6")?.hex, "#3478F6")
        for invalid in ["", "#fff", "FFFFFFF", "#12xx56", "#FF000080"] { XCTAssertNil(AccentRGB(hex: invalid)) }
        for hex in ["#FFFFFF", "#000000", "#199A61", "#FFFF00", "#3478F6", "#9B69E8", "#F5B029", "#F24A4F"] {
            let color = AccentRGB(hex: hex)!
            for dark in [false, true] {
                let surface = AccentRGB(hex: dark ? "#1B1C1F" : "#F8F8F5")!
                XCTAssertTrue(color.readable(dark: dark).contrast(with: surface) >= 4.5)
                let material = AccentRGB(hex: dark ? "#505053" : "#C7C7C9")!
                XCTAssertTrue(color.readable(on: material, lighten: dark).contrast(with: material) >= 4.5)
            }
        }
        XCTAssertEqual(MeterBackgroundStyle(rawValue: "frosted")?.title, "透明磨砂")
    }

    func testFrostTransparencyRangeAndMigration() {
        XCTAssertEqual(FrostTransparency.normalized(-10), 0)
        XCTAssertEqual(FrostTransparency.normalized(110), 100)
        for bad in [Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertEqual(FrostTransparency.normalized(bad), 80)
        }
        for dark in [false, true] {
            XCTAssertEqual(FrostTransparency.tintOpacity(0, dark: dark), 1)
            XCTAssertEqual(FrostTransparency.tintOpacity(100, dark: dark), 0)
            XCTAssertTrue(abs(FrostTransparency.tintOpacity(80, dark: dark) - (dark ? 0.12 : 0.045)) < 0.00001)
            let levels = (0...100).map { FrostTransparency.tintOpacity(Double($0), dark: dark) }
            XCTAssertTrue(zip(levels, levels.dropFirst()).allSatisfy { $0 >= $1 })
            XCTAssertTrue(levels.allSatisfy { $0 >= 0 && $0 <= 1 })
            XCTAssertTrue(abs(FrostTransparency.translucentOpacity(80, dark: dark) - (dark ? 0.68 : 0.76)) < 0.00001)
            let clear = (0...100).map { FrostTransparency.translucentOpacity(Double($0), dark: dark) }
            XCTAssertTrue(zip(clear, clear.dropFirst()).allSatisfy { $0 >= $1 })
            XCTAssertEqual(clear.first, 1)
        }
        XCTAssertEqual(FrostTransparency.materialOpacity(0), 1)
        XCTAssertEqual(FrostTransparency.materialOpacity(100), 0.8)
    }


    func testTaskSettlementAndCumulativeDeduplication() throws {
        var state = TaskLogState()
        func feed(_ type: String, _ payload: [String: Any]) throws {
            state.consume(try JSONSerialization.data(withJSONObject: ["type": type, "timestamp": "2026-10-24T08:00:00Z", "payload": payload], options: [.sortedKeys]))
        }
        // Production JSON puts envelope type before payload. Use the same order for the prefix filter.
        func event(_ payload: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            state.consume(Data(("{\"type\":\"event_msg\",\"payload\":" + String(decoding: data, as: UTF8.self) + "}").utf8))
        }
        try feed("session_meta", ["id": "conversation", "cwd": "/Projects/A"])
        try event(["type": "task_started", "turn_id": "one", "started_at": 100])
        try feed("turn_context", ["turn_id": "one", "cwd": "/Projects/Changed"])
        XCTAssertEqual(state.pending?.project, "/Projects/Changed")
        let counters: [String: Int] = ["input_tokens": 100, "cached_input_tokens": 80, "output_tokens": 20, "reasoning_output_tokens": 10, "total_tokens": 120]
        try event(["type": "token_count", "info": ["total_token_usage": counters, "last_token_usage": counters]])
        try event(["type": "token_count", "info": ["total_token_usage": counters, "last_token_usage": counters]])
        XCTAssertEqual(state.tasks.count, 0)
        XCTAssertEqual(state.pending?.tokens.total, 120)
        try event(["type": "task_complete", "turn_id": "one", "completed_at": 200])
        try event(["type": "task_complete", "turn_id": "one", "completed_at": 200])
        XCTAssertEqual(state.tasks.count, 1); XCTAssertEqual(state.tasks["one"]?.tokens.cached, 80)
        XCTAssertEqual(state.tasks["one"]?.partial, false)
        try event(["type": "task_started", "turn_id": "two", "started_at": 201])
        let more = ["input_tokens": 160, "cached_input_tokens": 100, "output_tokens": 40]
        try event(["type": "token_count", "info": ["total_token_usage": more]])
        try event(["type": "turn_aborted", "turn_id": "two", "completed_at": 250])
        XCTAssertEqual(state.tasks["two"]?.tokens.total, 80)
        XCTAssertEqual(state.tasks["two"]?.aborted, true)
        let tasks = Array(state.tasks.values)
        XCTAssertEqual(TaskUsageSummary.deduplicated(tasks + tasks).count, 2)
        let projects = TaskUsageSummary.projects(tasks, since: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(projects.first?.total, 200)
        XCTAssertEqual(TaskUsageSummary.share(120, of: 200), 60)
        XCTAssertEqual(TaskUsageSummary.share(0, of: 0), 0)
    }
    func testUsageIndexTailsIncompleteLinesAndTruncation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let sessions = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let log = sessions.appendingPathComponent("test.jsonl"), cache = root.appendingPathComponent("cache/index.json")
        let start = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"turn\",\"started_at\":100}}\n"
        let count = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":30,\"output_tokens\":10},\"last_token_usage\":{\"input_tokens\":30,\"output_tokens\":10}}}}\n"
        let finish = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"turn\",\"completed_at\":200}}"
        try (start + count + finish).write(to: log, atomically: false, encoding: .utf8)
        let index = UsageIndex(codexHome: root, cacheURL: cache)
        let first = index.scan(); XCTAssertEqual(first.tasks.count, 0); XCTAssertEqual(first.activeCount, 1)
        let handle = try FileHandle(forWritingTo: log); try handle.seekToEnd(); try handle.write(contentsOf: Data([10])); try handle.close()
        let second = index.scan(); XCTAssertEqual(second.tasks.first?.tokens.total, 40); XCTAssertEqual(second.activeCount, 0)
        XCTAssertTrue(second.bytesRead < first.bytesRead)
        XCTAssertEqual(UsageIndex(codexHome: root, cacheURL: cache).scan().bytesRead, 0)
        try Data().write(to: log)
        XCTAssertEqual(index.scan().tasks.count, 0)
        try FileManager.default.removeItem(at: log)
        XCTAssertEqual(index.scan().fileCount, 0)
    }
    func testMissingBaselineIsExplicitlyPartial() {
        var state = TaskLogState()
        for line in [
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"x\"}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":5000,\"output_tokens\":100},\"last_token_usage\":{\"input_tokens\":50,\"output_tokens\":10}}}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"x\"}}"
        ] { state.consume(Data(line.utf8)) }
        XCTAssertEqual(state.tasks["x"]?.tokens.total, 60); XCTAssertEqual(state.tasks["x"]?.partial, true)
    }

    func testUsageCounterResetAndNoContentCached() throws {
        var state = TaskLogState()
        let records = [
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":100,\"output_tokens\":10}}}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"reset\"}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":20,\"output_tokens\":2},\"last_token_usage\":{\"input_tokens\":20,\"output_tokens\":2}}}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"reset\",\"last_agent_message\":\"private-response-do-not-cache\"}}"
        ]
        for record in records { state.consume(Data(record.utf8)) }
        XCTAssertEqual(state.tasks["reset"]?.tokens.total, 22); XCTAssertEqual(state.tasks["reset"]?.partial, true)
        let data = try JSONEncoder().encode(state)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("private-response"))
        let complete = SettledTask(id: "reset", conversationID: "", project: "", startedAt: Date(), completedAt: Date(), tokens: TokenTally(input: 10))
        let chosen = TaskUsageSummary.deduplicated([state.tasks["reset"]!, complete])
        XCTAssertEqual(chosen.first?.partial, false); XCTAssertEqual(chosen.first?.tokens.total, 10)
    }
    func testOversizedUnrelatedRecordsAreSkippedWithoutLosingTasks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        let text = "{\"type\":\"response_item\",\"payload\":\"" + String(repeating: "x", count: 3 * 1024 * 1024) + "\"}\n" +
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"x\"}}\n" +
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"x\"}}\n"
        try text.write(to: root.appendingPathComponent("sessions/test.jsonl"), atomically: true, encoding: .utf8)
        let result = UsageIndex(codexHome: root).scan()
        XCTAssertEqual(result.tasks.count, 1); XCTAssertEqual(result.skippedRecords, 0)
        XCTAssertEqual(result.tasks.first?.partial, true)
    }

    func testInstructionAssociationAndFiltering() throws {
        var state = TaskLogState()
        func event(_ payload: [String: Any]) throws {
            state.consume(try JSONSerialization.data(withJSONObject: ["type": "event_msg", "payload": payload], options: [.sortedKeys]))
        }
        func user(_ text: String, turn: String?, role: String = "user", stringMetadata: Bool = false) throws {
            let metadata: [String: Any] = turn.map { ["turn_id": $0] } ?? [:]
            let meta: Any = stringMetadata ? String(decoding: try JSONSerialization.data(withJSONObject: metadata), as: UTF8.self) : metadata
            let payload: [String: Any] = ["type": "message", "role": role, "content": [["type": "input_text", "text": text]], "internal_chat_message_metadata_passthrough": meta]
            // Vary JSON field ordering; long content may precede the role field.
            state.consume(try JSONSerialization.data(withJSONObject: ["type": "response_item", "payload": payload], options: [.sortedKeys]))
        }
        try user("帮我修复 Codex 自动识别", turn: "one")
        try event(["type": "task_started", "turn_id": "one"])
        XCTAssertEqual(state.pending?.instruction?.title, "修复 Codex 识别")
        try user("# AGENTS.md instructions\n不要作为任务名", turn: "one")
        try user("wrong-name", turn: "one", role: "assistant")
        try user("wrong-turn", turn: "other")
        try user("missing-ID", turn: nil)
        XCTAssertFalse(state.pending!.instruction!.text.contains("wrong"))
        XCTAssertFalse(state.pending!.instruction!.text.contains("不要作为"))
        try event(["type": "task_complete", "turn_id": "one"])
        try user("补充检查中文目录", turn: "one", stringMetadata: true)
        XCTAssertTrue(state.tasks["one"]!.instruction!.text.contains("补充检查中文目录"))
        try event(["type": "task_started", "turn_id": "two"])
        XCTAssertNil(state.pending?.instruction)
        try user(String(repeating: "具体任务", count: 300), turn: "two")
        XCTAssertEqual(state.pending?.instruction?.text.count, 1200)
        XCTAssertEqual(state.pending?.instruction?.truncated, false)
        let duplicate = SettledTask(id: "one", conversationID: "", project: "", startedAt: Date(), completedAt: Date(), tokens: TokenTally(), partial: true)
        XCTAssertTrue(TaskUsageSummary.deduplicated([duplicate, state.tasks["one"]!]).first?.instruction != nil)
    }
    func testInstructionExcerptPrivacyAndRequestSections() {
        // Generate a synthetic credential for the redaction test.
        let fakeKey = "sk-" + "testSECRET" + String(repeating: "0", count: 9)
        let raw = "<in-app-browser-context>不要取界面上下文</in-app-browser-context>\n## My request:\n请调整磨砂透明度，保持绿色清晰。\napi_key=\(fakeKey) password=hidden-secret https://example.com/?token=private"
        let instruction = TaskInstruction(raw)!
        XCTAssertTrue(instruction.title.hasPrefix("调整磨砂透明度"))
        XCTAssertFalse(instruction.text.contains("不要取界面上下文"))
        XCTAssertFalse(instruction.text.contains("SECRET"))
        XCTAssertFalse(instruction.text.contains("hidden-secret"))
        XCTAssertFalse(instruction.text.contains("token=private"))
        XCTAssertNil(TaskInstruction("<external_codex_apps_open_page>{}</external_codex_apps_open_page>"))
        XCTAssertNil(TaskInstruction("<environment_context>cwd=/tmp</environment_context>"))
        let reply = TaskInstruction("<send_user_message_question_reply>[{\"answer\":\"已唤醒并解锁\"}]</send_user_message_question_reply>")
        XCTAssertEqual(reply?.title, "补充确认：已唤醒并解锁")
        let contextual = TaskInstruction("<send_user_message_question_reply>[{\"question\":\"测试休眠唤醒后是否恢复？\",\"answer\":\"已唤醒并解锁\"}]</send_user_message_question_reply>")
        XCTAssertTrue(contextual?.title.contains("测试休眠唤醒") == true)
        XCTAssertTrue(contextual?.text.contains("已唤醒并解锁") == true)
        let long = TaskInstruction(String(repeating: "调节字体大小", count: 400))!
        XCTAssertEqual(long.text.count, 1200); XCTAssertTrue(long.truncated)
        XCTAssertTrue(long.title.count <= 37)
        XCTAssertTrue(TaskInstruction("不要自动启动软件")!.title.hasPrefix("不要"))
        XCTAssertEqual(TaskInstruction("？")?.title, "")
        XCTAssertEqual(TaskInstruction("[@Figma](plugin://figma@sample)\n请制作横条排名")?.title, "制作横条排名")
        XCTAssertEqual(TaskInstruction("重置机会的2次可以大一点，现在不够明显，还有字体大小")?.title, "调整重置次数显示")
        XCTAssertEqual(TaskInstruction("透明磨砂能不能再透明一点")?.title, "调整磨砂透明度")
        XCTAssertEqual(TaskInstruction("能不能在外观设置里面加一个透明度滑块，让用户自己调节磨砂背景的透明程度？")?.title, "添加透明度滑块")
        XCTAssertEqual(TaskInstruction("帮我修复 Codex 自动识别，并检查新旧安装位置")?.title, "修复 Codex 识别")
        XCTAssertEqual(TaskInstruction("不要修复 Codex 识别，先检查日志")?.title, "不要修复 Codex 识别")
        XCTAssertEqual(TaskInstruction("请检查 Codex 自动识别，先不要修改")?.title, "检查 Codex 识别")
        XCTAssertEqual(TaskInstruction("请介绍磨砂透明度")?.title, "介绍磨砂透明度")
        XCTAssertEqual(TaskInstruction("先别调整磨砂透明度")?.title, "先别调整磨砂透明度")
        XCTAssertEqual(TaskInstruction("请调整磨砂透明度，保持绿色清晰")?.text, "请调整磨砂透明度，保持绿色清晰")
        XCTAssertTrue(TaskInstruction("请制作品牌首页与响应式布局，检查交互")!.title.count <= 21)
    }

    func testUsageIndexRetriesPendingCacheWrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let sessions = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let log = sessions.appendingPathComponent("retry.jsonl")
        let cache = root.appendingPathComponent("index.json")
        let lines = [
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"r1\",\"started_at\":100}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":50,\"output_tokens\":10},\"last_token_usage\":{\"input_tokens\":50,\"output_tokens\":10}}}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"r1\",\"completed_at\":200}}"
        ].joined(separator: "\n") + "\n"
        try lines.write(to: log, atomically: true, encoding: .utf8)
        // A directory at cacheURL blocks atomic rename.
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try "block".write(to: cache.appendingPathComponent("holder"), atomically: true, encoding: .utf8)
        let index = UsageIndex(codexHome: root, cacheURL: cache)
        let first = index.scan()
        XCTAssertEqual(first.tasks.count, 1)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".tmp") }) ?? []
        XCTAssertTrue(leftovers.isEmpty, "failed cache write must clean up temp file")
        try FileManager.default.removeItem(at: cache)
        // Next scan has zero new log bytes, yet must flush the pending cache.
        let retry = index.scan()
        XCTAssertEqual(retry.bytesRead, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cache.path))
        XCTAssertEqual(UsageIndex(codexHome: root, cacheURL: cache).scan().bytesRead, 0)
    }

    func testAntigravitySharedFixturesAndIncompleteState() throws {
        let url = Bundle.module.url(forResource: "antigravity-quota-cases", withExtension: "json", subdirectory: "Fixtures")!
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for c in cases {
            let name = c["name"] as? String ?? "unnamed"
            let expectedState = (c["state"] as? String ?? "").lowercased()
            let expectedCount = c["windowCount"] as? Int ?? 0
            let actualState: MeterState
            var actualCount = 0
            var actualTightest: Double?
            do {
                let parsed = try AntigravityQuotaParser.parse(c["response"] as! [String: Any], now: now)
                actualState = parsed.state
                actualCount = parsed.windows.count
                actualTightest = parsed.tightest?.remaining
                if name == "missing-reset-time" {
                    XCTAssertTrue(parsed.windows.allSatisfy { $0.resetsAt == nil }, name)
                }
                if name == "unknown-group-window-and-extra-fields" {
                    XCTAssertNil(parsed.windows.first?.durationMinutes)
                    XCTAssertEqual(parsed.windows.first?.periodText, "额度周期未提供", name)
                }
                if let expectedIncomplete = c["incomplete"] as? Bool {
                    XCTAssertEqual(parsed.incomplete, expectedIncomplete, name)
                }
            } catch let error as AntigravityReaderError {
                actualState = error.meterState
            }
            XCTAssertEqual(actualState.rawValue.lowercased(), expectedState, name)
            XCTAssertEqual(actualCount, expectedCount, name)
            if let expectedRem = c["tightestRemaining"] as? Double {
                XCTAssertTrue(actualTightest.map { abs($0 - expectedRem) < 0.0001 } == true, name)
            }
        }
        XCTAssertEqual(MeterState.incomplete.title(for: .antigravity), "额度资料不全")
        XCTAssertEqual(MeterState.missing.title(for: .antigravity), "未找到 Antigravity")
        XCTAssertEqual(MeterState.login.title(for: .antigravity), "请先登录 Antigravity")
        XCTAssertEqual(MeterState.updateRequired.title(for: .antigravity), "需要更新 Antigravity")
        XCTAssertFalse(MeterState.incomplete.isQuota)
    }

    func testAntigravityLocatorAndVersion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home")
        let official = home.appendingPathComponent(".local/bin/agy")
        let globalDir = root.appendingPathComponent("global/bin")
        let globalExe = globalDir.appendingPathComponent("agy")
        let pathDir = root.appendingPathComponent("path dir")
        let pathExe = pathDir.appendingPathComponent("agy")
        let customDir = root.appendingPathComponent("自定义 目录")
        let customExe = customDir.appendingPathComponent("agy")
        let nonExe = customDir.appendingPathComponent("readme")
        for file in [official, globalExe, pathExe, customExe, nonExe] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/sh\nexit 0\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: file == nonExe ? 0o600 : 0o700], ofItemAtPath: file.path)
        }
        // Priority: custom > ~/.local/bin/agy > injectable globalPaths > PATH (independent of host Mac installs)
        XCTAssertEqual(AntigravityLocator.find(custom: customExe.path, home: home.path, globalPaths: [globalExe.path], searchPath: pathDir.path), customExe.path)
        XCTAssertNil(AntigravityLocator.find(custom: nonExe.path, home: home.path, globalPaths: [globalExe.path], searchPath: pathDir.path))
        XCTAssertEqual(AntigravityLocator.find(home: home.path, globalPaths: [globalExe.path], searchPath: pathDir.path), official.path)
        try FileManager.default.removeItem(at: official)
        XCTAssertEqual(AntigravityLocator.find(home: home.path, globalPaths: [globalExe.path], searchPath: pathDir.path), globalExe.path)
        XCTAssertEqual(AntigravityLocator.find(home: home.path, globalPaths: [], searchPath: "relative:" + pathDir.path, isRemotePath: { _ in false }), pathExe.path)
        XCTAssertNil(AntigravityLocator.find(home: home.path, globalPaths: [], searchPath: pathDir.path, isRemotePath: { _ in true }))
        XCTAssertNil(AntigravityLocator.find(home: home.path, globalPaths: [], searchPath: "relative/dir"))
        XCTAssertTrue(AntigravityVersion.parse("1.5.22").map(AntigravityVersion.isSupported) == true)
        XCTAssertTrue(AntigravityVersion.parse("1.5.21").map(AntigravityVersion.isSupported) == false)
        XCTAssertTrue(AntigravityVersion.parse("agy version 1.6.4").map(AntigravityVersion.isSupported) == true)
        XCTAssertNil(AntigravityVersion.parse("not-a-version"))
    }

    func testAntigravityClientSubprocessAndCaching() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let mock = dir.appendingPathComponent("mock_agy.py")
        let script = #"""
#!/usr/bin/python3
import sys, os, json, time
mode = sys.argv[1]
marker = sys.argv[2]
args = sys.argv[3:]
if '--version' in args:
    with open(marker + '.ver', 'a', encoding='utf-8') as f: f.write('v\n')
    if mode == 'oldver': print('1.5.21'); sys.exit(0)
    if mode == 'badver': print('nope'); sys.exit(0)
    print('1.6.4'); sys.exit(0)
with open(marker + '.usage', 'a', encoding='utf-8') as f:
    f.write(os.environ.get('AGY_CLI_DISABLE_AUTO_UPDATE', '') + '|' + sys.stdin.read() + '\n')
if mode == 'ok':
    print(json.dumps({'status':'SUCCESS','command':{'data':{'groups':[{'name':'Gemini Models','buckets':[{'id':'gemini-5h','window':'5h','remaining_fraction':0.75}]}]}}}))
    sys.exit(0)
if mode == 'badjson':
    print('{bad'); sys.exit(0)
if mode == 'exit1':
    sys.stderr.write('unexpected failure'); sys.exit(1)
if mode == 'login':
    sys.stderr.write('authentication required'); sys.exit(1)
if mode == 'oversize':
    sys.stdout.write('x' * (600 * 1024)); sys.stdout.flush(); sys.exit(0)
if mode == 'stderr_flood':
    end = time.monotonic() + 5
    while time.monotonic() < end:
        os.write(2, b'x' * 65536)
    sys.exit(1)
if mode == 'timeout':
    time.sleep(10); sys.exit(0)
"""#
        try script.write(to: mock, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mock.path)

        let client = AntigravityClient()
        let mOk = dir.appendingPathComponent("ok").path
        let snap1 = try client.fetch(path: mock.path, prefixArguments: ["ok", mOk])
        XCTAssertEqual(snap1.tightest?.remaining, 75)
        XCTAssertTrue((try String(contentsOfFile: mOk + ".usage", encoding: .utf8)).hasPrefix("true|"))
        let snap2 = try client.fetch(path: mock.path, prefixArguments: ["ok", mOk])
        XCTAssertEqual(snap2.tightest?.remaining, 75)
        XCTAssertEqual((try String(contentsOfFile: mOk + ".ver", encoding: .utf8)).split(separator: "\n").count, 1)

        let errorModes: [(String, AntigravityReaderError)] = [
            ("oldver", .updateRequired),
            ("badver", .unavailable),
            ("badjson", .unavailable),
            ("exit1", .unavailable),
            ("login", .login),
            ("oversize", .unavailable),
            ("timeout", .unavailable)
        ]
        for (mode, expected) in errorModes {
            let c = AntigravityClient()
            let mk = dir.appendingPathComponent("m_" + mode).path
            do {
                _ = try c.fetch(path: mock.path, versionTimeout: 0.8, usageTimeout: 0.4, prefixArguments: [mode, mk])
                XCTAssertFalse(true, "expected failure for " + mode)
            } catch {
                XCTAssertEqual(error as? AntigravityReaderError, expected, mode)
            }
            if mode == "oldver" {
                XCTAssertFalse(FileManager.default.fileExists(atPath: mk + ".usage"), "old version must never run usage")
            }
        }
        let floodMarker = dir.appendingPathComponent("flood").path
        let floodStart = Date()
        do {
            _ = try client.fetch(path: mock.path, usageTimeout: 1.5, prefixArguments: ["stderr_flood", floodMarker])
            XCTAssertFalse(true, "continuous stderr must time out")
        } catch {
            XCTAssertEqual(error as? AntigravityReaderError, .unavailable)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: floodMarker + ".usage"))
        XCTAssertTrue(Date().timeIntervalSince(floodStart) < 4, "stderr must not starve the deadline")
        // Pre-cancelled token never starts process
        let preCancel = AntigravityCancelToken(); preCancel.cancel()
        let mkCancel = dir.appendingPathComponent("m_precancel").path
        do {
            _ = try AntigravityClient().fetch(path: mock.path, prefixArguments: ["ok", mkCancel], cancelToken: preCancel)
            XCTAssertFalse(true, "pre-cancel must throw")
        } catch {
            XCTAssertEqual(error as? AntigravityReaderError, .cancelled)
            XCTAssertFalse(FileManager.default.fileExists(atPath: mkCancel + ".ver"))
        }
    }

    func testAntigravityProcessGroupAndGrandchildCleanup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let mock = dir.appendingPathComponent("mock_agy_pg.py")
        let script = #"""
#!/usr/bin/python3
import sys, os, json, time, signal, subprocess
mode = sys.argv[1]
marker = sys.argv[2]
args = sys.argv[3:]
if '--version' in args:
    print('1.6.4', flush=True)
    sys.exit(0)
gc_code = 'import signal,time,os,sys; signal.signal(signal.SIGTERM, signal.SIG_IGN); f=open(sys.argv[1],"w"); f.write(str(os.getpid())); f.close(); time.sleep(30)'
if mode == 'grandchild_pipe':
    gc_path = marker + '.gc'
    subprocess.Popen([sys.executable, '-c', gc_code, gc_path])
    deadline = time.time() + 2.0
    while time.time() < deadline:
        if os.path.exists(gc_path) and os.path.getsize(gc_path) > 0:
            break
        time.sleep(0.01)
    print(json.dumps({'status':'SUCCESS','command':{'data':{'groups':[{'name':'Gemini Models','buckets':[{'id':'gemini-5h','window':'5h','remaining_fraction':0.75}]}]}}}), flush=True)
    sys.exit(0)
if mode == 'grandchild_cancel':
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    open(marker + '.parent', 'w').write(str(os.getpid()))
    gc_path = marker + '.gc'
    subprocess.Popen([sys.executable, '-c', gc_code, gc_path])
    time.sleep(30)
    sys.exit(0)
"""#
        try script.write(to: mock, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mock.path)

        // 1. Parent exits early while grandchild ignores SIGTERM and holds stdout open:
        //    must finish read in bounded time and SIGKILL the grandchild via its dedicated process group.
        let mPipe = dir.appendingPathComponent("pipe").path
        let start1 = Date()
        let snap = try AntigravityClient().fetch(path: mock.path, versionTimeout: 2, usageTimeout: 5, prefixArguments: ["grandchild_pipe", mPipe])
        let elapsed1 = Date().timeIntervalSince(start1)
        let gcPipePid = Int32((try? String(contentsOfFile: mPipe + ".gc", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)) ?? "") ?? 0
        XCTAssertEqual(snap.tightest?.remaining, 75, "parent stdout must be preserved even when grandchild holds pipe")
        XCTAssertTrue(elapsed1 < 2.5, "must finish in bounded time instead of hanging until timeout")
        XCTAssertTrue(gcPipePid > 0, "grandchild should have started")
        XCTAssertEqual(kill(gcPipePid, 0), -1, "grandchild ignoring SIGTERM must be cleaned up with process group")

        // 2. Cancellation while both parent and grandchild ignore SIGTERM: both must be reaped/killed promptly.
        let mCancel = dir.appendingPathComponent("cancel").path
        let cancelToken = AntigravityCancelToken()
        let done = DispatchSemaphore(value: 0)
        var capturedError: AntigravityReaderError?
        let client2 = AntigravityClient()
        let start2 = Date()
        DispatchQueue.global().async {
            defer { done.signal() }
            do {
                _ = try client2.fetch(path: mock.path, versionTimeout: 2, usageTimeout: 10, prefixArguments: ["grandchild_cancel", mCancel], cancelToken: cancelToken)
            } catch let error as AntigravityReaderError {
                capturedError = error
            } catch {}
        }
        let waitDeadline = Date().addingTimeInterval(2)
        while Date() < waitDeadline {
            if let text = try? String(contentsOfFile: mCancel + ".gc", encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                break
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        let parentPid = Int32((try? String(contentsOfFile: mCancel + ".parent", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)) ?? "") ?? 0
        let gcCancelPid = Int32((try? String(contentsOfFile: mCancel + ".gc", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)) ?? "") ?? 0
        cancelToken.cancel()
        let finished = done.wait(timeout: .now() + 3)
        let elapsed2 = Date().timeIntervalSince(start2)
        XCTAssertEqual(finished, .success, "cancelled fetch must return promptly")
        XCTAssertEqual(capturedError, .cancelled)
        XCTAssertTrue(elapsed2 < 2.5, "cancel cleanup must stay bounded")
        XCTAssertTrue(parentPid > 0 && gcCancelPid > 0, "both parent and grandchild should have started")
        XCTAssertEqual(kill(parentPid, 0), -1, "parent ignoring SIGTERM must be killed")
        XCTAssertEqual(kill(gcCancelPid, 0), -1, "grandchild ignoring SIGTERM must be killed")
    }

    func testAntigravityBackoffIncompleteAndTraySummary() {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(RefreshPolicy.backoffInterval(consecutiveFailures: 0), 300)
        XCTAssertEqual(RefreshPolicy.backoffInterval(consecutiveFailures: 1), 600)
        XCTAssertEqual(RefreshPolicy.backoffInterval(consecutiveFailures: 2), 1200)
        XCTAssertEqual(RefreshPolicy.backoffInterval(consecutiveFailures: 3), 1800)
        XCTAssertFalse(RefreshPolicy.shouldRefreshWithBackoff(now: now.addingTimeInterval(599), lastAttempt: now, fetchedAt: nil, consecutiveFailures: 1))
        XCTAssertTrue(RefreshPolicy.shouldRefreshWithBackoff(now: now.addingTimeInterval(600), lastAttempt: now, fetchedAt: nil, consecutiveFailures: 1))
        XCTAssertTrue(RefreshPolicy.shouldRefreshWithBackoff(now: now.addingTimeInterval(20), lastAttempt: now, fetchedAt: nil, consecutiveFailures: 3, manual: true))

        let incompleteSnap = UsageSnapshot(
            windows: [QuotaWindow(id: "g5", bucket: "Gemini Models", label: "Gemini Models", remaining: 82, durationMinutes: 300, resetsAt: nil)],
            fetchedAt: now,
            incomplete: true
        )
        XCTAssertEqual(incompleteSnap.state, .incomplete)
        let agyInc = AntigravityService(demo: incompleteSnap)
        let codexOk = QuotaToolStatus(
            id: .codex, name: "Codex", enabled: true, busy: false, state: .green,
            snapshot: UsageSnapshot(windows: [QuotaWindow(id: "c", bucket: "codex", label: "Codex", remaining: 72, durationMinutes: 300, resetsAt: nil)], fetchedAt: now),
            statusTitle: "额度充足", statusDetail: ""
        )
        XCTAssertEqual(QuotaSummary.selectTrayTool([codexOk, agyInc.status])?.id, .codex)
        XCTAssertNil(QuotaSummary.selectTrayTool([agyInc.status]))
        XCTAssertEqual(QuotaSummary.trayState([agyInc.status]), .unavailable)
        XCTAssertTrue(QuotaSummary.trayText([codexOk, agyInc.status]).contains("Antigravity：额度资料不全"))
        now = now.addingTimeInterval(1)
        _ = now
    }

    private func purity(_ risk: Double?, proxy: Bool? = false, vpn: Bool? = false, tor: Bool? = false, hosting: Bool? = false, compromised: Bool? = false, scraper: Bool? = false, anonymous: Bool? = false, country: String? = nil, code: String? = nil) -> PurityResult {
        PurityResult(ip: "93.184.216.34", country: country, region: nil, city: nil, provider: nil, networkType: nil, proxy: proxy, vpn: vpn, tor: tor, hosting: hosting, compromised: compromised, scraper: scraper, anonymous: anonymous, risk: risk, confidence: nil, checkedAt: Date(timeIntervalSince1970: 0), countryCode: code)
    }

    func testPurityFiveGradesFollowTheDisplayedNumber() {
        // Both ends of every band, plus rounding with .5 away from zero.
        let bands: [(Double, Int, PurityGrade)] = [
            (0, 100, .veryClean), (8, 92, .veryClean), (10, 90, .veryClean), (10.5, 90, .veryClean),
            (10.6, 89, .clean), (11, 89, .clean), (24.5, 76, .clean), (25, 75, .clean), (25.4, 75, .clean), (25.5, 75, .clean),
            (25.6, 74, .moderate), (26, 74, .moderate), (42.5, 58, .moderate), (50, 50, .moderate), (50.5, 50, .moderate),
            (50.6, 49, .elevated), (51, 49, .elevated), (75, 25, .elevated), (75.4, 25, .elevated), (75.5, 25, .elevated),
            (75.6, 24, .highRisk), (76, 24, .highRisk), (92, 8, .highRisk), (100, 0, .highRisk)
        ]
        for (risk, score, grade) in bands {
            XCTAssertEqual(purity(risk).score, score, "risk \(risk)")
            XCTAssertEqual(purity(risk).grade, grade, "risk \(risk)")
        }
        // Each flag on its own: the cap, and the conservative grade that stays when the score is missing.
        let high: [(Double?) -> PurityResult] = [{ self.purity($0, proxy: true) }, { self.purity($0, tor: true) }, { self.purity($0, compromised: true) }]
        let medium: [(Double?) -> PurityResult] = [{ self.purity($0, vpn: true) }, { self.purity($0, hosting: true) }, { self.purity($0, scraper: true) }, { self.purity($0, anonymous: true) }]
        for make in high {
            XCTAssertEqual(make(0).score, 24); XCTAssertEqual(make(0).grade, .highRisk)
            XCTAssertNil(make(nil).score); XCTAssertEqual(make(nil).grade, .highRisk)
            XCTAssertEqual(make(90).score, 10)
        }
        for make in medium {
            XCTAssertEqual(make(0).score, 74); XCTAssertEqual(make(0).grade, .moderate)
            XCTAssertNil(make(nil).score); XCTAssertEqual(make(nil).grade, .moderate)
            XCTAssertEqual(make(60).score, 40); XCTAssertEqual(make(60).grade, .elevated)
            XCTAssertEqual(make(80).score, 20); XCTAssertEqual(make(80).grade, .highRisk)
        }
        // Any single missing flag keeps a result out of both clean grades, but not out of the lower ones.
        let missing: [(Double?) -> PurityResult] = [
            { self.purity($0, proxy: nil) }, { self.purity($0, vpn: nil) }, { self.purity($0, tor: nil) }, { self.purity($0, hosting: nil) },
            { self.purity($0, compromised: nil) }, { self.purity($0, scraper: nil) }, { self.purity($0, anonymous: nil) }
        ]
        for make in missing {
            for risk in [0.0, 20, 25.4] {
                XCTAssertNil(make(risk).score); XCTAssertEqual(make(risk).grade, .unknown)
            }
            XCTAssertEqual(make(26).score, 74); XCTAssertEqual(make(26).grade, .moderate)
            XCTAssertEqual(make(60).grade, .elevated); XCTAssertEqual(make(90).grade, .highRisk)
        }
        XCTAssertNil(purity(nil).score); XCTAssertEqual(purity(nil).grade, .unknown)
        XCTAssertNil(purity(Double.nan).score); XCTAssertEqual(purity(Double.nan).grade, .unknown)
        // Every possible number stays inside the band of its grade.
        for step in 0...1000 {
            let risk = Double(step) / 10
            for result in [purity(risk), purity(risk, vpn: true), purity(risk, proxy: true)] {
                let band: ClosedRange<Int>
                switch result.grade {
                case .veryClean: band = 90...100
                case .clean: band = 75...89
                case .moderate: band = 50...74
                case .elevated: band = 25...49
                case .highRisk: band = 0...24
                case .unknown: band = -1...(-1)
                }
                XCTAssertTrue(result.score.map { band.contains($0) } ?? false, "risk \(risk)")
            }
        }
    }

    func testPurityWordingGivesTheActualReason() {
        let grades: [PurityGrade] = [.veryClean, .clean, .moderate, .elevated, .highRisk, .unknown]
        XCTAssertEqual(grades.map { PurityText.gradeTitle($0) }, ["很干净", "较干净", "一般", "风险偏高", "高风险", "无法判断"])
        let reasons: [(PurityResult, String)] = [
            (purity(0), "没有查到风险标记，网站风险分很低。"),
            (purity(20), "没有查到风险标记，网站风险分略高。"),
            (purity(40), "网站风险分偏高，但没有查到风险标记。"),
            (purity(60), "网站风险分较高，但没有查到风险标记。"),
            (purity(90), "网站风险分很高，但没有查到风险标记。"),
            (purity(60, vpn: nil), "网站风险分较高，部分标记没有结果。"),
            (purity(0, vpn: true), "查到这些标记：VPN"),
            (purity(60, vpn: true), "查到这些标记：VPN；网站风险分也较高"),
            (purity(90, vpn: true), "查到这些标记：VPN；网站风险分也很高"),
            (purity(90, proxy: true), "查到这些标记：代理"),
            (purity(nil, vpn: true), "查到这些标记：VPN"),
            (purity(0, proxy: true, vpn: true, tor: true, hosting: true), "查到这些标记：VPN、代理、Tor、机房"),
            (purity(nil), "缺少部分信息，给不出可靠等级。")
        ]
        for (result, text) in reasons { XCTAssertEqual(PurityText.resultDetail(result), text) }
        XCTAssertEqual(PurityText.score(92), "92")
        XCTAssertEqual(PurityText.score(nil), "数值未知")
        XCTAssertEqual(PurityText.scoreSpoken(92), "纯净度 92，满分 100，越高越干净")
        XCTAssertEqual(PurityText.flag(nil), "未知")
        XCTAssertEqual(PurityText.flag(true), "是")
        XCTAssertEqual(PurityText.flag(false), "否")
        XCTAssertEqual(PurityText.pageTitle(.ready, result: purity(0), previous: true), "需要重新检测")
        XCTAssertEqual(PurityText.pageTitle(.ready, result: purity(0), previous: false), "很干净")
        XCTAssertEqual(PurityText.pageDetail(.failed, result: purity(0), previous: true), PurityText.detail(.failed))
        // Country names: known code in Chinese, unknown or missing code unchanged.
        XCTAssertEqual(PurityText.place(purity(0, country: "Germany", code: "DE")), "德国")
        XCTAssertEqual(PurityText.place(purity(0, country: "Exampleland")), "Exampleland")
        XCTAssertEqual(PurityText.place(purity(0, country: "Exampleland", code: "Z9!")), "Exampleland")
        XCTAssertEqual(PurityText.place(purity(0, code: "DE")), "未知")
    }

    func testPurityKeyWordingForEveryState() {
        let states: [PurityKeyState] = [.unknown, .missing, .presentUnverified, .ready, .unreadable]
        XCTAssertEqual(states.map { PurityText.keyStatus($0) }, ["尚未确认", "未填写", "已保存，尚未读取", "已保存，可以读取", "已保存，但读不出来"])
        XCTAssertEqual(states.map { PurityText.keySaveTitle($0) }, ["保存", "保存", "替换", "替换", "替换"])
        XCTAssertEqual(Set(states.map { PurityText.keyDetail($0) }).count, 5)
        for text in [PurityText.keyStatus(.unknown), PurityText.keyDetail(.unknown)] {
            XCTAssertFalse(text.contains("没有密钥") || text.contains("未填写"), "unknown must not claim that no key exists")
        }
        XCTAssertTrue(PurityText.keyFailure(PurityKeyStoreError.busy, clearing: false).contains("没有生效"))
        XCTAssertTrue(PurityText.keyFailure(PurityKeyStoreError.saveFailed(-1), clearing: false).contains("没能保存"))
        XCTAssertTrue(PurityText.keyFailure(PurityKeyStoreError.clearFailed(-1), clearing: true).contains("没能清除"))
    }

    func testPuritySharedFixturesValidatorGradesAndKeychainStore() throws {
        let url = Bundle.module.url(forResource: "purity-cases", withExtension: "json", subdirectory: "Fixtures")!
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for c in cases {
            let name = c["name"] as? String ?? "unnamed"
            let ip = c["ip"] as! String
            let code = c["httpStatus"] as? Int ?? 200
            let body = try JSONSerialization.data(withJSONObject: c["response"]!)
            let expectedState = (c["serviceState"] as? String ?? "").lowercased()
            let hasKey = c["hasKey"] as? Bool ?? false
            let parsed = PurityParser.parseProxyCheck(requestedIp: ip, statusCode: code, body: body, checkedAt: now, hasKey: hasKey)
            XCTAssertEqual(parsed.state.rawValue.lowercased(), expectedState, name)
            if let expectedGrade = c["grade"] as? String {
                XCTAssertEqual(parsed.result?.grade.rawValue.lowercased(), expectedGrade.lowercased(), name)
            }
            if name == "missing-flag-is-unknown" {
                XCTAssertNil(parsed.result?.tor)
            }
        }
        // IPv4 validation & masking
        XCTAssertEqual(IpAddressValidator.parsePublicIPv4("93.184.216.34"), "93.184.216.34")
        for bad in ["10.0.0.1", "127.0.0.1", "172.16.0.1", "192.168.1.1", "169.254.1.1", "100.64.0.1", "192.0.2.1", "198.51.100.10", "203.0.113.1", "0.0.0.0", "224.0.0.1", "255.255.255.255", "::1", "01.2.3.4", "bad", ""] {
            XCTAssertNil(IpAddressValidator.parsePublicIPv4(bad), bad)
        }
        XCTAssertEqual(IpAddressValidator.maskIPv4("198.51.100.42"), "198.51.*.*")
        XCTAssertEqual(IpAddressValidator.maskIPv4("invalid"), "*.*.*.*")

        // Grade boundaries 25, 26, 75, 76
        XCTAssertEqual(PurityEvaluator.grade(proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 25), .clean)
        XCTAssertEqual(PurityEvaluator.grade(proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 26), .moderate)
        XCTAssertEqual(PurityEvaluator.grade(proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 75), .elevated)
        XCTAssertEqual(PurityEvaluator.grade(proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 76), .highRisk)
        XCTAssertEqual(PurityEvaluator.grade(proxy: false, vpn: false, tor: nil, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 0), .unknown)

        // Session configuration checks: ephemeral, no cache, no cookies, no connection reuse header
        let config = PurityClient.makeSessionConfiguration(timeout: 20)
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalAndRemoteCacheData)

        #if canImport(Security)
        let fakeKC = FakePurityKeychain()
        let kcStore = KeychainPurityKeyStore(backend: fakeKC)
        XCTAssertEqual(kcStore.probeState(), .missing)
        XCTAssertNil(fakeKC.lastQuery[kSecReturnData as String])
        XCTAssertEqual((fakeKC.lastQuery[kSecReturnAttributes as String] as? NSNumber)?.boolValue, true)
        #if canImport(LocalAuthentication)
        XCTAssertEqual((fakeKC.lastQuery[kSecUseAuthenticationContext as String] as? LAContext)?.interactionNotAllowed, true, "passive probe must disallow interaction")
        #endif
        // First save tries SecItemUpdate first, then SecItemAdd on errSecItemNotFound (never deletes first).
        try kcStore.save("pc-key-sample")
        XCTAssertEqual(fakeKC.updateCalls, 1)
        XCTAssertEqual(fakeKC.addCalls, 1)
        XCTAssertEqual(fakeKC.deleteCalls, 0)
        XCTAssertEqual(kcStore.probeState(), .presentUnverified)
        XCTAssertNil(kcStore.read(allowInteraction: false).key)
        XCTAssertNil(fakeKC.lastQuery[kSecReturnData as String])
        let interactiveRead = kcStore.read(allowInteraction: true)
        XCTAssertEqual((fakeKC.lastQuery[kSecReturnData as String] as? NSNumber)?.boolValue, true)
        XCTAssertEqual(interactiveRead.state, .ready)
        XCTAssertEqual(interactiveRead.key, "pc-key-sample")
        #if canImport(LocalAuthentication)
        XCTAssertNil(fakeKC.lastQuery[kSecUseAuthenticationContext as String], "interactive read must allow Keychain authorization prompt")
        #endif
        XCTAssertEqual((fakeKC.lastAdded[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue, false)
        XCTAssertEqual(fakeKC.lastAdded[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)

        // Replacing an existing key updates in place without deleting; update failure preserves the original key.
        try kcStore.save("pc-key-updated")
        XCTAssertEqual(fakeKC.updateCalls, 2)
        XCTAssertEqual(fakeKC.addCalls, 1)
        XCTAssertEqual(fakeKC.deleteCalls, 0)
        XCTAssertEqual(kcStore.read(allowInteraction: true).key, "pc-key-updated")

        fakeKC.forcedUpdateStatus = errSecIO
        do { try kcStore.save("pc-key-broken"); XCTAssertFalse(true, "update failure must throw") }
        catch { XCTAssertEqual(error as? PurityKeyStoreError, .saveFailed(errSecIO)) }
        XCTAssertEqual(fakeKC.deleteCalls, 0, "failed update must never delete the existing key")
        fakeKC.forcedUpdateStatus = nil
        XCTAssertEqual(kcStore.read(allowInteraction: true).key, "pc-key-updated", "original key must remain intact after failed update")

        // An inaccessible metadata query says nothing about existence or readability.
        fakeKC.forcedReadStatus = errSecInteractionNotAllowed
        XCTAssertEqual(kcStore.probeState(), .unknown)
        fakeKC.forcedReadStatus = errSecUserCanceled
        XCTAssertEqual(kcStore.read(allowInteraction: true).state, .unreadable)
        fakeKC.forcedReadStatus = nil

        fakeKC.forcedDeleteStatus = errSecIO
        do { try kcStore.clear(); XCTAssertFalse(true, "clear failure must throw") }
        catch { XCTAssertEqual(error as? PurityKeyStoreError, .clearFailed(errSecIO)) }
        fakeKC.forcedDeleteStatus = nil
        try kcStore.clear()
        XCTAssertEqual(kcStore.probeState(), .missing)
        #endif
    }
}

#if canImport(Security)
private final class FakePurityKeychain: KeychainBackend, @unchecked Sendable {
    var stored: Data?
    var lastAdded: [String: Any] = [:]
    var lastQuery: [String: Any] = [:]
    var updateCalls = 0
    var addCalls = 0
    var deleteCalls = 0
    var forcedReadStatus: OSStatus?
    var forcedUpdateStatus: OSStatus?
    var forcedDeleteStatus: OSStatus?
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        lastQuery = query
        if let forcedReadStatus { return (forcedReadStatus, nil) }
        guard let stored else { return (errSecItemNotFound, nil) }
        let wantsData = (query[kSecReturnData as String] as? NSNumber)?.boolValue == true
        return (errSecSuccess, wantsData ? stored : nil)
    }
    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        updateCalls += 1
        lastQuery = query
        if let forcedUpdateStatus { return forcedUpdateStatus }
        guard stored != nil else { return errSecItemNotFound }
        stored = attributesToUpdate[kSecValueData as String] as? Data
        return errSecSuccess
    }
    func add(_ attributes: [String: Any]) -> OSStatus {
        addCalls += 1
        lastAdded = attributes
        stored = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }
    func delete(_ query: [String: Any]) -> OSStatus {
        deleteCalls += 1
        if let forcedDeleteStatus { return forcedDeleteStatus }
        if stored == nil { return errSecItemNotFound }
        stored = nil
        return errSecSuccess
    }
}
#endif
