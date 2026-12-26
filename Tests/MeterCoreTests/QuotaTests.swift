import XCTest
@testable import MeterCore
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
            let script = "#!/bin/sh\ntrap '' TERM\nread -r init\necho '{\"id\":1,\"result\":{}}'\nread -r notification\nread -r request\necho $$ > '" + ready.path + "'\nwhile :; do :; done\n"
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            let reader = CodexRPC(), done = DispatchSemaphore(value: 0)
            DispatchQueue.global().async { defer { done.signal() }; _ = try? reader.fetch(path: file.path, timeout: 3) }
            let deadline = Date().addingTimeInterval(2)
            while !FileManager.default.fileExists(atPath: ready.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            let pid = Int32(try String(contentsOf: ready, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
            defer { if kill(pid, 0) == 0 { kill(pid, SIGKILL) } }
            reader.cancel(waitForExit: waitForExit)
            let completed = done.wait(timeout: .now() + 2)
            // Clean up even on the pre-fix failure, so the reproduction leaves no child.
            if completed != .success { kill(pid, SIGKILL); _ = done.wait(timeout: .now() + 2) }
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
}
