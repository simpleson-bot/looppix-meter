import AppKit
import Foundation

@main struct AppChecks {
    @MainActor static func main() async {
        let originalAgyEnabled = UserDefaults.standard.object(forKey: "antigravityEnabled") as? Bool
        let originalAgyPath = UserDefaults.standard.string(forKey: "antigravityPath")
        let model = MeterModel(preview: true); model.applyPreview(.green)
        model.appearance = "light"
        var failures: [String] = []; var count = 0
        func check(_ valid: Bool, _ message: String) { count += 1; if !valid { failures.append(message) } }
        for hex in ["#199A61", "#3478F6", "#FFFFFF", "#000000"] {
            model.accentHex = hex
            for dark in [false, true] {
                for state in [MeterState.green, .yellow, .red] {
                    model.backgroundRaw = "solid"
                    let expected = model.interfaceColor(state, dark: dark)
                    for style in MeterBackgroundStyle.allCases {
                        model.backgroundRaw = style.rawValue
                        for transparency in [0.0, 50, 80, 100] {
                            model.frostTransparency = transparency
                            count += 1
                            if model.interfaceColor(state, dark: dark) != expected {
                                failures.append("status color changed: \(hex), dark=\(dark), \(state), \(style), \(transparency)")
                            }
                        }
                    }
                }
            }
        }
        for dark in [false, true] {
            let surface = AccentRGB(hex: dark ? "#1B1C1F" : "#F8F8F5")!
            let colors = (0..<4).map { UsagePalette.rgb(index: $0, dark: dark) }
            check(Set(colors.map(\.hex)).count == 4, "four distribution categories remain distinguishable")
            for color in colors {
                check(color.contrast(with: surface) >= 4.5, "percentage ink contrast on semantic chart surface")
                check(color.contrast(with: UsagePalette.surfaceRGB(dark: dark)) >= 4.5, "percentage ink contrast on opaque chart card")
            }
            check(UsagePalette.rgb(index: -1, dark: dark) == colors[0], "palette clamps negative rank")
            check(UsagePalette.rgb(index: 99, dark: dark) == colors[3], "palette clamps tail rank")
        }
        let originalPalettePreference = UserDefaults.standard.string(forKey: "usagePalette")
        let originalCustomPreference = UserDefaults.standard.stringArray(forKey: "usageCustomColors")
        check(model.usagePalette == .green, "preview defaults to layered greens")
        for palette in UsageColorScheme.allCases {
            for dark in [false, true] {
                let colors = (0..<4).map { UsagePalette.swatch(index: $0, dark: dark, palette: palette) }
                check(Set(colors.map(\.hex)).count == 4, "preset and custom fallback have four shades")
                for index in 0..<4 {
                    let text = UsagePalette.rgb(index: index, dark: dark, palette: palette)
                    check(text.contrast(with: UsagePalette.surfaceRGB(dark: dark)) >= 4.5, "each scheme keeps percentage text legible")
                }
                if palette == .green {
                    check(colors.allSatisfy { $0.green > $0.red && $0.green > $0.blue }, "default palette remains green")
                    check(colors[0].green < colors[1].green && colors[1].green < colors[2].green && colors[2].green < colors[3].green, "greens increase in brightness by rank")
                }
            }
        }
        check(UsagePalette.normalizedCustom(["bad", "#123456"]) == [UsagePalette.greenLight[0], "#123456", UsagePalette.greenLight[2], UsagePalette.greenLight[3]], "malformed or missing saved custom colors fall back per slot")
        let quotaBefore = model.accentHex
        model.usagePaletteRaw = "colorful"
        let colorfulBase = UsagePalette.colors(palette: .colorful, dark: false)
        model.setUsageColor("#123456", index: 2)
        check(model.usagePalette == .custom && model.usageCustomColors[2] == "#123456", "editing one color selects custom")
        check(model.usageCustomColors[0] == colorfulBase[0] && model.usageCustomColors[3] == colorfulBase[3], "first custom edit preserves other colors from current scheme")
        let unchangedColors = model.usageCustomColors
        model.setUsageColor("invalid", index: 1); model.setUsageColor("#112233", index: 5)
        check(model.usageCustomColors == unchangedColors && model.accentHex == quotaBefore, "invalid edits ignored and quota accent stays separate")
        for hex in ["#FFFFFF", "#000000", "#FFFF00", "#FF0000"] {
            for dark in [false, true] {
                check(UsagePalette.rgb(index: 0, dark: dark, palette: .custom, custom: [hex]).contrast(with: UsagePalette.surfaceRGB(dark: dark)) >= 4.5, "extreme custom colors adapt percentage contrast")
                check(UsagePalette.swatch(index: 0, dark: dark, palette: .custom, custom: [hex]).hex == hex, "custom segment retains chosen base color")
            }
        }
        model.usagePaletteRaw = "green"
        _ = model.beginUsageColorEdit(index: 0)
        model.usagePaletteRaw = "colorful"
        model.applyPickedColor("#123456")
        check(model.usageCustomColors[1] == colorfulBase[1], "editing after changing preset must preserve current scheme instead of stale picker snapshot")
        model.resetUsageColors()
        check(model.usagePalette == .green && model.usageCustomColors == UsagePalette.greenLight, "reset restores default green scheme")
        for theme in ["light", "dark"] {
            model.appearance = theme
            check(model.preferredAppearance?.bestMatch(from: [.darkAqua, .aqua]) == (theme == "dark" ? .darkAqua : .aqua), "native auxiliary windows use the selected theme")
            for palette in [UsageColorScheme.green, .colorful] {
                model.usagePaletteRaw = palette.rawValue
                let visible = UsagePalette.colors(palette: palette, dark: theme == "dark")
                let picked = model.beginUsageColorEdit(index: 1)?.usingColorSpace(.sRGB)
                let expected = AccentRGB(hex: visible[1])!
                check(picked.map { abs($0.redComponent - expected.red) < 0.0001 && abs($0.greenComponent - expected.green) < 0.0001 && abs($0.blueComponent - expected.blue) < 0.0001 } == true, "picker must open on the visible \(theme) \(palette) color")
                let savedCustom = model.usageCustomColors
                model.applyPickedColor(visible[1])
                check(model.usagePalette == palette && model.usageCustomColors == savedCustom, "initial picker color must not switch preset or overwrite saved custom colors")
                model.applyPickedColor("#123456")
                check(model.usageCustomColors == [visible[0], "#123456", visible[2], visible[3]], "editing one \(theme) color preserves every other visible shade")
            }
        }
        model.appearance = "dark"; model.usagePaletteRaw = "green"
        _ = model.beginUsageColorEdit(index: 0)
        model.appearance = "light"; model.usagePaletteRaw = "colorful"
        model.applyPickedColor("#123456")
        check(model.usageCustomColors[1] == colorfulBase[1], "picker commits against the current theme and scheme after both change")
        model.appearance = "light"; model.resetUsageColors()
        model.appearance = "system"
        check(model.preferredAppearance == nil, "system mode leaves native windows following macOS")
        model.appearance = "light"
        check(UserDefaults.standard.string(forKey: "usagePalette") == originalPalettePreference && UserDefaults.standard.stringArray(forKey: "usageCustomColors") == originalCustomPreference, "preview tests do not overwrite user's color preferences")
        let fresh = UsageSnapshot(windows: [QuotaWindow(id: "test", bucket: "codex", label: "Codex", remaining: 90, durationMinutes: 300, resetsAt: nil)], fetchedAt: Date())
        model.snapshot = fresh; model.state = .green
        check(model.displayedState == .green, "fresh quota should be green")
        model.snapshot = UsageSnapshot(windows: fresh.windows, fetchedAt: Date().addingTimeInterval(-601))
        check(model.displayedState == .stale, "expired quota must be gray")
        model.snapshot = fresh
        for state in [MeterState.offline, .login, .unavailable, .missing] {
            model.state = state
            check(model.displayedState == state && model.snapshot == fresh, "error should retain but not promote last data")
        }
        for value in [-50.0, 500, .nan, .infinity] {
            model.frostTransparency = value
            check(model.frostTransparency == FrostTransparency.normalized(value), "invalid transparency not normalized")
        }
        let usage = UsageAnalysisModel.sample()
        check(usage.total == 1_100_000, "sample total should include all projects")
        check(usage.projects.count == 3 && usage.projects.first?.total == 680_000, "projects should rank by settled tokens")
        check(usage.ranks.count == 6 && usage.ranks.first?.tokens.total == 420_000, "tasks should rank by settled tokens")
        usage.selectedProject = "/Projects/品牌官网"
        check(usage.selectionTotal == 320_000 && usage.ranks.count == 2, "project selection must change denominator")
        check(TaskUsageSummary.share(usage.ranks[0].tokens.total, of: usage.selectionTotal) == 62.5, "selected project shares")
        usage.byConversation = true
        check(usage.ranks.count == 1 && usage.ranks[0].tokens.total == 320_000, "conversation grouping must preserve total")
        check(UsageAnalysisModel.percentage(1, of: 100_000) == "<0.1%", "nonzero usage must not read as zero")
        check(UsageAnalysisModel.sample(empty: true).total == 0, "empty index should not invent usage")
        usage.selectedProject = "/Projects/品牌官网"
        usage.days = 30
        check(usage.selectedProject == "/Projects/品牌官网" && usage.idleProject == nil, "another time range keeps the project")
        usage.days = 7; usage.selectedProject = "/Projects/品牌官网"
        check(usage.selectionTitle == "品牌官网", "explicit project after changing days must survive")
        let unchangedDays = usage.days; usage.days = unchangedDays
        check(usage.selectionTitle == "品牌官网", "selecting the existing time range must keep current project")
        usage.selectedProject = nil
        let future = SettledTask(id: "future-count", conversationID: "future", project: "/Projects/Future", startedAt: Date().addingTimeInterval(3600), completedAt: Date().addingTimeInterval(3600), tokens: TokenTally(input: 9_000_000))
        usage.tasks.append(future)
        check(usage.total == 1_100_000 && usage.selectionTotal == 1_100_000 && !usage.ranks.contains(where: { $0.id == future.id }), "detail must exclude future timestamps just like the main card")
        usage.tasks.removeAll { $0.id == future.id }
        let distribution = UsageDistribution.make(tasks: usage.tasks, titles: usage.titles, now: Date(), fileCount: 3)
        check(distribution.total == 1_100_000 && distribution.projects.first?.tokens == 680_000, "distribution uses all projects independently of detail filters")
        check(distribution.tasks.first?.title == "修复 Codex 识别" && distribution.tasks.first?.tokens == 420_000, "task distribution uses concise action labels")
        check(distribution.tasks.count == 4 && distribution.tasks.last?.isOther == true, "more than four tasks fold tail into other")
        check(distribution.tasks.reduce(0) { $0 + $1.tokens } == distribution.total, "other preserves all task tokens")
        check(distribution.projects.reduce(0) { $0 + $1.tokens } == distribution.total, "project segments sum to the same denominator")
        check(distribution.help.contains("近 7 天") && distribution.help.contains("不等于会员额度"), "distribution scope and metric explicit")
        check(UsageDistribution.make(tasks: [], titles: [:], now: Date(), fileCount: 1) == .empty, "empty records do not imply zero usage")
        check(UsageDistribution.make(tasks: [], titles: [:], now: Date(), fileCount: 0) == .unavailable, "missing records state")
        let oldTask = SettledTask(id: "old", conversationID: "old", project: "", startedAt: Date().addingTimeInterval(-900_000), completedAt: Date().addingTimeInterval(-900_000), tokens: TokenTally(input: 9_000_000))
        check(UsageDistribution.make(tasks: usage.tasks + [oldTask], titles: usage.titles, now: Date(), fileCount: 3) == distribution, "seven-day distribution excludes old tasks")
        var futureTask = oldTask; futureTask.completedAt = Date().addingTimeInterval(3600)
        check(UsageDistribution.make(tasks: usage.tasks + [futureTask], titles: usage.titles, now: Date(), fileCount: 3) == distribution, "future timestamps excluded")
        let single = UsageDistribution.make(tasks: [usage.tasks[0]], titles: [:], now: Date(), fileCount: 1)
        check(single.tasks.count == 1 && TaskUsageSummary.share(single.tasks[0].tokens, of: single.total) == 100, "single task fills the distribution")
        check(distribution.tasks.first?.help.contains("新旧安装位置") == true, "full instruction retained in distribution tooltip")
        let manyProjects = (1...6).map { index in SettledTask(id: "project-\(index)", conversationID: "c", project: "/Projects/\(index)", startedAt: Date(), completedAt: Date(), tokens: TokenTally(input: Int64(index * 100))) }
        let manyDistribution = UsageDistribution.make(tasks: manyProjects, titles: [:], now: Date(), fileCount: 6)
        check(manyDistribution.projects.count == 4 && manyDistribution.projects.last?.isOther == true, "many projects compact into three plus other")
        check(manyDistribution.projects.reduce(0) { $0 + $1.tokens } == 2100, "grouped project shares preserve full total")
        check(abs(manyDistribution.projects.reduce(0.0) { $0 + TaskUsageSummary.share($1.tokens, of: manyDistribution.total) } - 100) < 0.0001, "bar proportions sum to 100 before display rounding")
        usage.byConversation = false; usage.selectedProject = nil
        check(usage.ranks.first?.title.contains("修复 Codex") == true, "task title should come from this task's instruction")
        check(Set(usage.ranks.filter { $0.detail.contains("优化透明磨砂") }.map(\.title)).count == 3, "same conversation must show distinct task names")
        usage.toggleDetail(usage.ranks[0].id)
        check(usage.detailRank?.instruction?.text.contains("新旧安装位置") == true, "click detail must use the selected task's instruction")
        usage.selectedProject = "/Projects/品牌官网"
        check(usage.detailRank == nil, "changing project must clear stale instruction detail")
        usage.selectedProject = nil
        // Exercise the real worker and published model using isolated append-only records.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("sessions"), withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let log = folder.appendingPathComponent("sessions/live.jsonl")
            let complete = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"second\",\"completed_at\":1000}}\n"
            let contents = [
                "{\"type\":\"session_meta\",\"payload\":{\"id\":\"conversation\",\"cwd\":\"/Projects/Test\"}}",
                "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"first\"}}",
                "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":80,\"output_tokens\":20},\"last_token_usage\":{\"input_tokens\":80,\"output_tokens\":20}}}}",
                "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"first\",\"completed_at\":900}}",
                "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"second\"}}",
                "{\"type\":\"response_item\",\"payload\":{\"role\":\"user\",\"content\":[{\"type\":\"input_text\",\"text\":\"请测试断网恢复\"}],\"internal_chat_message_metadata_passthrough\":{\"turn_id\":\"second\"}}}",
                "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":320,\"output_tokens\":80}}}}"
            ].joined(separator: "\n") + "\n"
            try contents.write(to: log, atomically: true, encoding: .utf8)
            let live = UsageAnalysisModel(home: folder, cache: folder.appendingPathComponent("index.json")); live.days = 0
            live.refresh()
            for _ in 0..<200 { if !live.scanning { break }; try await Task.sleep(nanoseconds: 10_000_000) }
            check(!live.scanning && live.tasks.count == 1 && live.total == 100 && live.activeCount == 1, "active task excluded until completion")
            let handle = try FileHandle(forWritingTo: log); try handle.seekToEnd(); try handle.write(contentsOf: Data(complete.utf8)); try handle.close()
            live.refresh()
            for _ in 0..<200 { if !live.scanning { break }; try await Task.sleep(nanoseconds: 10_000_000) }
            check(!live.scanning && live.tasks.count == 2 && live.total == 400 && live.activeCount == 0, "appended completion must publish settled usage")
            check(live.ranks.first?.id == "second" && UsageAnalysisModel.percentage(live.ranks.first!.tokens.total, of: live.selectionTotal) == "75.0%", "ranking and shares update after completion")
            live.refresh()
            for _ in 0..<200 { if !live.scanning { break }; try await Task.sleep(nanoseconds: 10_000_000) }
            check(live.total == 400, "polling unchanged data must not add usage")
            let liveDistribution = UsageDistribution.make(tasks: live.tasks, titles: [:], now: Date(timeIntervalSince1970: 1001), fileCount: 1)
            check(liveDistribution.total == 400 && liveDistribution.tasks.first?.tokens == 300, "main distribution updates after task settlement")
            check(live.ranks.first?.title == "测试断网恢复", "completed task instruction must survive background indexing and publication")
            let unknown = live.tasks.first { $0.id == "first" }!
            check(live.title(for: unknown).contains("指令不可用"), "missing input must not reuse the whole conversation name")
        } catch { check(false, "isolated worker integration failed: \(error)") }
        // Run the real RPC reader and production lifecycle methods against an
        // isolated executable. No real network or login preferences are changed.
        let lifecycleFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: lifecycleFolder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: lifecycleFolder) }
            let executable = lifecycleFolder.appendingPathComponent("codex")
            let modeFile = lifecycleFolder.appendingPathComponent("mode")
            let requestFile = lifecycleFolder.appendingPathComponent("requests")
            let pidFile = lifecycleFolder.appendingPathComponent("pid")
            let mock = #"""
            #!/usr/bin/python3
            import json,sys,time,os
            from pathlib import Path
            folder=Path(__file__).parent
            (folder/'pid').write_text(str(os.getpid()))
            for line in sys.stdin:
                msg=json.loads(line)
                if msg.get('id')==1 and (folder/'mode').read_text()=='closed':
                    os.close(0)
                    print(json.dumps({'id':1,'result':{}}),flush=True)
                    time.sleep(3)
                    sys.exit(0)
                if msg.get('id')==1: print(json.dumps({'id':1,'result':{}}),flush=True)
                if msg.get('id')!=2: continue
                with (folder/'requests').open('a') as f:f.write('request\n')
                mode=(folder/'mode').read_text()
                if mode=='hang':time.sleep(120)
                if mode=='exit':sys.exit(1)
                if mode=='login': print(json.dumps({'id':2,'error':{'message':'Unauthorized: login expired'}}),flush=True)
                else: print(json.dumps({'id':2,'result':{'rateLimits':{'primary':{'usedPercent':10,'windowDurationMins':300}}}}),flush=True)
            """#
            try mock.write(to: executable, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            var missing = false
            let liveSuiteName = "studio.looppix.meter.tests." + UUID().uuidString
            let liveDefaults = UserDefaults(suiteName: liveSuiteName)!
            defer { liveDefaults.removePersistentDomain(forName: liveSuiteName) }
            let live = MeterModel(
                executableResolver: { missing ? nil : executable.path },
                antigravityService: AntigravityService(demo: nil, enabled: false),
                purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()),
                purityKeyStore: MemoryPurityKeyStore(),
                defaults: liveDefaults
            )
            defer { live.stop() }
            func mode(_ name: String) throws { try name.write(to: modeFile, atomically: true, encoding: .utf8) }
            func requests() -> Int { ((try? String(contentsOf: requestFile, encoding: .utf8)) ?? "").split(separator: "\n").count }
            func eventually(_ predicate: () -> Bool) async -> Bool {
                for _ in 0..<400 { if predicate() { return true }; try? await Task.sleep(nanoseconds: 10_000_000) }
                return predicate()
            }
            try mode("ok"); live.refresh()
            let initial = await eventually { !live.isRefreshing }
            check(initial && live.state == .green && live.snapshot?.tightest?.remaining == 90, "live lifecycle baseline through real subprocess")
            let snapshot = live.snapshot; let initialCount = requests()
            live.refresh(manual: true); live.refresh(panelOpened: true)
            check(!live.isRefreshing && requests() == initialCount, "manual minimum interval and no duplicate requests")
            live.networkChanged(false); live.refresh(manual: true)
            check(live.state == .offline && live.snapshot == snapshot && requests() == initialCount, "offline retains data and suppresses queries")
            live.networkChanged(true)
            let recovered = await eventually { !live.isRefreshing }
            check(recovered && live.state == .green && requests() == initialCount + 1, "network restoration refreshes immediately without rate-limit lockout")
            try mode("hang"); let beforeHang = requests(); live.reconnect()
            let hanging = await eventually { requests() > beforeHang }
            let hangPID = Int32((try? String(contentsOf: pidFile, encoding: .utf8)) ?? "") ?? 0
            live.networkChanged(false)
            let cancelled = await eventually { hangPID > 0 && kill(hangPID, 0) != 0 }
            check(hanging && cancelled && live.state == .offline && !live.isRefreshing, "offline cancellation reaps in-flight subprocess and stale result cannot win")
            live.sleep(); let sleepCount = requests(); live.refresh(manual: true)
            check(!live.isRefreshing && requests() == sleepCount, "sleep suppresses queries")
            try mode("ok"); live.networkChanged(true); live.wake()
            let awake = await eventually { !live.isRefreshing }
            check(awake && live.state == .green && requests() == sleepCount + 1, "wake refreshes and restores quota state")
            try mode("login"); live.reconnect()
            let login = await eventually { !live.isRefreshing }
            check(login && live.state == .login && live.snapshot != nil, "expired login maps to login state with previous data")
            try mode("exit"); live.reconnect()
            let exited = await eventually { !live.isRefreshing }
            check(exited && live.state == .unavailable && live.snapshot != nil, "unexpected subprocess exit cannot leave a spinner")
            try mode("closed"); live.reconnect()
            let closedInput = await eventually { !live.isRefreshing }
            check(closedInput && live.state == .unavailable && live.snapshot != nil, "closed stdin during handshake reports unavailable instead of SIGPIPE crash")
            missing = true; live.reconnect()
            check(live.state == .missing && !live.isRefreshing, "missing executable maps to missing state")
            missing = false; try mode("hang"); let beforeStop = requests(); live.reconnect()
            let started = await eventually { requests() > beforeStop }
            let stopPID = Int32((try? String(contentsOf: pidFile, encoding: .utf8)) ?? "") ?? 0
            await live.shutDown()
            check(started && stopPID > 0 && kill(stopPID, 0) != 0 && !live.isRefreshing, "quit during refresh reaps owned subprocess")
            let stoppedCount = requests(); live.networkChanged(true); live.wake(); live.refresh(manual: true)
            check(requests() == stoppedCount && !live.isRefreshing, "stopped model ignores late wake and network callbacks")
        } catch { check(false, "lifecycle integration failed: \(error)") }

        // Multi-tool Antigravity + Purity controller wiring checks (isolated, no network, no real Keychain)
        do {
            final class CallCounter: @unchecked Sendable {
                private let lock = NSLock()
                private var count = 0
                func increment() -> Int { lock.lock(); defer { lock.unlock() }; count += 1; return count }
                var value: Int { lock.lock(); defer { lock.unlock() }; return count }
            }
            final class TestClock: @unchecked Sendable {
                private let lock = NSLock()
                private var current: Date
                init(_ start: Date) { self.current = start }
                var now: Date { lock.lock(); defer { lock.unlock() }; return current }
                func advance(_ seconds: TimeInterval) { lock.lock(); current = current.addingTimeInterval(seconds); lock.unlock() }
            }
            final class FlagBox: @unchecked Sendable {
                private let lock = NSLock()
                private var flag = false
                func set() { lock.lock(); flag = true; lock.unlock() }
                var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
            }
            final class AsyncGate: @unchecked Sendable {
                private let lock = NSLock()
                private var opened = false
                private var waiters: [CheckedContinuation<Void, Never>] = []
                func wait() async {
                    await withCheckedContinuation { cont in
                        lock.lock()
                        if opened {
                            lock.unlock()
                            cont.resume()
                        } else {
                            waiters.append(cont)
                            lock.unlock()
                        }
                    }
                }
                func open() {
                    lock.lock()
                    opened = true
                    let pending = waiters
                    waiters.removeAll()
                    lock.unlock()
                    for waiter in pending { waiter.resume() }
                }
            }
            // KeyStore with controllable blocking gates for testing Item 6 & Item 7 races
            final class BlockingPurityKeyStore: PurityKeyStore, @unchecked Sendable {
                private let lock = NSLock()
                private var storedKey: String?
                private var _readCount = 0
                private var _probeCount = 0
                private var _lastAllowInteraction: Bool?
                var readEntered: (@Sendable () -> Void)?
                var readGate: DispatchSemaphore?
                var saveEntered: (@Sendable () -> Void)?
                var saveGate: DispatchSemaphore?
                init(initialKey: String? = nil) { self.storedKey = initialKey }
                var readCount: Int { lock.lock(); defer { lock.unlock() }; return _readCount }
                var probeCount: Int { lock.lock(); defer { lock.unlock() }; return _probeCount }
                var lastAllowInteraction: Bool? { lock.lock(); defer { lock.unlock() }; return _lastAllowInteraction }
                func probeState() -> PurityKeyState {
                    lock.lock()
                    _probeCount += 1
                    _lastAllowInteraction = false
                    let has = storedKey?.isEmpty == false
                    lock.unlock()
                    return has ? .presentUnverified : .missing
                }
                func read(allowInteraction: Bool) -> (state: PurityKeyState, key: String?) {
                    lock.lock()
                    _readCount += 1
                    _lastAllowInteraction = allowInteraction
                    let entered = readEntered
                    let gate = readGate
                    lock.unlock()
                    entered?()
                    _ = gate?.wait(timeout: .now() + 3)
                    lock.lock()
                    defer { lock.unlock() }
                    guard let k = storedKey, !k.isEmpty else { return (.missing, nil) }
                    return (.ready, k)
                }
                func save(_ key: String?) throws {
                    lock.lock()
                    let entered = saveEntered
                    let gate = saveGate
                    lock.unlock()
                    entered?()
                    _ = gate?.wait(timeout: .now() + 3)
                    lock.lock()
                    let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
                    storedKey = (trimmed?.isEmpty == false) ? trimmed : nil
                    lock.unlock()
                }
                func clear() throws {
                    lock.lock()
                    storedKey = nil
                    lock.unlock()
                }
            }

            let now = Date()
            let clock = TestClock(now)
            let multiSuite = "studio.looppix.meter.tests." + UUID().uuidString
            let multiDefaults = UserDefaults(suiteName: multiSuite)!
            defer { multiDefaults.removePersistentDomain(forName: multiSuite) }
            let agySnap = UsageSnapshot(
                windows: [QuotaWindow(id: "3p-5h", bucket: "Claude and GPT models", label: "Claude and GPT models", remaining: 46, durationMinutes: 300, resetsAt: now.addingTimeInterval(3600))],
                fetchedAt: now
            )
            let agySvc = AntigravityService(demo: agySnap)
            let memKey = MemoryPurityKeyStore()
            let purityCalls = CallCounter()
            let puritySvc = PurityService(
                checker: { _, _, at in
                    _ = purityCalls.increment()
                    return (.ready, PurityResult(ip: "203.0.113.10", checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
                },
                keyStore: memKey,
                clock: { clock.now }
            )
            let multi = MeterModel(
                executableResolver: { nil },
                antigravityService: agySvc,
                purityService: puritySvc,
                purityKeyStore: memKey,
                defaults: multiDefaults,
                preview: false
            )
            multi.snapshot = UsageSnapshot(windows: [QuotaWindow(id: "c", bucket: "codex", label: "Codex", remaining: 80, durationMinutes: 300, resetsAt: nil)], fetchedAt: now)
            multi.state = .green
            check(multi.trayTool?.id == .antigravity && multi.trayState == .yellow, "tray follows lowest enabled valid tool")
            check(multi.trayTooltip.contains("Antigravity：46.0% 剩余"), "tray tooltip uses Antigravity wording")
            check(purityCalls.value == 0 && multi.purityState == .idle, "purity sends no request automatically")
            // Item 7: cached key state does not read Keychain synchronously; passive refresh uses non-interactive probe
            let readsBeforeCacheCheck = memKey.readCount
            _ = multi.purityKeyState; _ = multi.hasPurityKey; _ = multi.canClearPurityKey
            check(memKey.readCount == readsBeforeCacheCheck, "hasKey/canClear/keyState must read cached state without touching Keychain")
            await multi.refreshPurityKeyState()
            check(memKey.probeCount == 1 && memKey.readCount == readsBeforeCacheCheck && memKey.lastAllowInteraction == false && multi.purityKeyState == .missing, "passive probe checks existence only")
            await multi.checkPurity()
            check(purityCalls.value == 1 && multi.purityState == .ready && !multi.purityResultIsPrevious && multi.purityResult?.maskedIp == "203.0.*.*", "manual purity check populates in-memory masked result")
            check(memKey.lastAllowInteraction == true, "explicit check allows Keychain interaction")
            // 15s throttle blocks immediate repeat
            clock.advance(10)
            await multi.checkPurity()
            check(purityCalls.value == 1, "purity enforces 15s cooldown")
            multi.networkAddressChanged()
            check(purityCalls.value == 1 && multi.purityResultIsPrevious, "network address change marks purity previous without auto-recheck")
            multi.wake()
            check(purityCalls.value == 1 && multi.purityResultIsPrevious, "wake marks purity previous without auto-recheck")
            // Unreadable key blocks check without calling checker
            memKey.forcedState = .unreadable
            await multi.refreshPurityKeyState()
            check(multi.purityKeyState == .presentUnverified && multi.canClearPurityKey && multi.hasPurityKey, "presence does not confirm readability")
            clock.advance(5) // Finish the 15-second cooldown from the first check.
            await multi.checkPurity()
            check(purityCalls.value == 1 && multi.purityState == .keyUnreadable && multi.purityKeyState == .unreadable && multi.canClearPurityKey && !multi.hasPurityKey, "only a manual check determines that the key is unreadable")
            // Failed clear rolls back and keeps error/cooldown state intact; retry succeeds
            memKey.failClear = true
            var clearFailed = false
            do { try await multi.clearPurityKey() } catch { clearFailed = true }
            check(clearFailed && multi.purityKeyState == .unreadable, "failed clear throws and keeps unreadable state")
            memKey.failClear = false
            try? await multi.clearPurityKey()
            check(multi.purityKeyState == .missing && multi.purityRetryAfter == 0, "successful clear resets key and cooldown")
            multi.stop()

            // Item 3: Preview mode must never launch real agy/probe on start, networkChanged, wake, refresh, refreshAll, or path change
            let previewProbeHits = CallCounter()
            let previewModel = MeterModel(
                executableResolver: { nil },
                antigravityProbe: { _ in _ = previewProbeHits.increment(); return "/bin/sh" },
                purityKeyStore: MemoryPurityKeyStore(),
                preview: true
            )
            previewModel.start()
            previewModel.networkChanged(false)
            previewModel.networkChanged(true)
            previewModel.wake()
            previewModel.refresh(manual: true)
            previewModel.refreshAll(manual: true)
            previewModel.setAntigravityPath("/bin/sh")
            _ = await previewModel.probeAntigravity(customPath: "/bin/sh").value
            await previewModel.checkPurity()
            await previewModel.refreshPurityKeyState()
            previewModel.stop()
            check(previewProbeHits.value == 0, "preview mode must never probe or launch real agy")

            // Item 9: With auto-start switched off by parameter, start/network/wake never auto-run agy
            check(MeterModel.antigravityAutoStartEnabled, "antigravityAutoStartEnabled must be on now that the Mac UI is connected")
            let flagSuite = "studio.looppix.meter.tests." + UUID().uuidString
            let flagDefaults = UserDefaults(suiteName: flagSuite)!
            defer { flagDefaults.removePersistentDomain(forName: flagSuite) }
            flagDefaults.set(true, forKey: "antigravityEnabled")
            let flagProbeHits = CallCounter()
            let startupStore = MemoryPurityKeyStore(initialKey: "stored")
            let flagModel = MeterModel(
                executableResolver: { nil },
                antigravityProbe: { _ in _ = flagProbeHits.increment(); return "/bin/sh" },
                purityService: PurityService(demo: nil, keyStore: startupStore),
                defaults: flagDefaults,
                allowAntigravityAutoStart: false,
                preview: false
            )
            flagModel.start()
            flagModel.networkChanged(false)
            flagModel.networkChanged(true)
            flagModel.wake()
            try? await Task.sleep(nanoseconds: 50_000_000)
            check(flagProbeHits.value == 0 && !flagModel.antigravity.enabled, "formal startup must not auto-run agy while feature flag is off")
            check(startupStore.probeCount == 0 && startupStore.readCount == 0 && flagModel.purityKeyState == .unknown, "startup and wake must not touch Keychain")
            flagModel.stop()

            // Auto-start on, no saved choice: one background search enables the tool, without saving a choice for the user.
            let autoSuite = "studio.looppix.meter.tests." + UUID().uuidString
            let autoDefaults = UserDefaults(suiteName: autoSuite)!
            defer { autoDefaults.removePersistentDomain(forName: autoSuite) }
            let autoProbes = CallCounter(), autoFetches = CallCounter(), autoPurityCalls = CallCounter()
            let autoStore = MemoryPurityKeyStore(initialKey: "stored")
            let autoModel = MeterModel(
                executableResolver: { nil },
                antigravityService: AntigravityService(resolver: { "/mock/agy" }, fetcher: { _, _ in
                    _ = autoFetches.increment()
                    return UsageSnapshot.sampleAntigravity()
                }, enabled: false),
                antigravityProbe: { _ in _ = autoProbes.increment(); return "/mock/agy" },
                purityService: PurityService(checker: { _, _, at in
                    _ = autoPurityCalls.increment()
                    return (.ready, PurityResult.sample(.a, now: at))
                }, keyStore: autoStore),
                defaults: autoDefaults,
                preview: false
            )
            check(!autoModel.toolTabsVisible && autoModel.visibleTool == .codex, "tabs stay hidden until agy is found")
            autoModel.start()
            for _ in 0..<300 { if autoModel.antigravity.enabled { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            check(autoProbes.value == 1 && autoModel.antigravity.enabled, "startup searches for agy once and enables it when found")
            check(autoModel.antigravityEnabledPreference == nil && autoDefaults.object(forKey: "antigravityEnabled") == nil, "an automatic search must not be saved as the user's choice")
            autoModel.networkChanged(false)
            autoModel.networkChanged(true)
            for _ in 0..<300 { if autoModel.antigravity.state.isQuota { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            check(autoFetches.value >= 1 && autoModel.antigravity.state == .yellow && autoModel.toolTabsVisible, "enabled startup reads the quota and shows the tabs")
            autoModel.wake()
            autoModel.refreshAll(panelOpened: true)
            autoModel.openPurityPage(); autoModel.togglePurityAddress(); autoModel.closePurityPage()
            try? await Task.sleep(nanoseconds: 50_000_000)
            check(autoPurityCalls.value == 0 && autoModel.purityState == .idle, "startup, wake, opening the panel and the purity page must not run a purity check")
            check(autoStore.probeCount == 0 && autoStore.readCount == 0 && autoModel.purityKeyState == .unknown, "none of these may touch the Keychain")
            await autoModel.prepareToolSettings()
            check(autoStore.probeCount == 1 && autoStore.readCount == 0 && autoModel.purityKeyState == .presentUnverified, "opening settings asks only whether a key exists")
            check(autoPurityCalls.value == 0, "opening settings must not run a purity check")
            autoModel.stop()

            // Auto-start on, switched off by the user: nothing runs.
            autoDefaults.set(false, forKey: "antigravityEnabled")
            let offProbes = CallCounter()
            let offModel = MeterModel(
                executableResolver: { nil },
                antigravityProbe: { _ in _ = offProbes.increment(); return nil },
                purityService: PurityService(demo: nil),
                defaults: autoDefaults,
                preview: false
            )
            offModel.start(); offModel.networkChanged(false); offModel.networkChanged(true); offModel.wake()
            offModel.refreshAll(manual: true)
            try? await Task.sleep(nanoseconds: 50_000_000)
            check(offProbes.value == 0 && !offModel.antigravity.enabled && !offModel.toolTabsVisible, "a tool the user switched off must never be searched or run")
            check(offModel.antigravityStatusText.contains("已关闭"), "switched off is named as such")
            offModel.stop()

            // Page and tool switching
            let pages = MeterModel.demo(purity: PurityResult.sample(.f)); pages.applyPreview(.green)
            check(pages.toolTabsVisible && pages.visibleTool == .codex, "Codex is shown first")
            pages.resetDetailsVisible = true
            pages.selectTool(.antigravity)
            check(pages.visibleTool == .antigravity && !pages.resetDetailsVisible, "switching the tool closes the Codex popover")
            pages.openPurityPage()
            check(pages.purityPageVisible && !pages.purityAddressVisible, "purity page opens masked")
            pages.togglePurityAddress()
            check(pages.purityAddressVisible, "the address opens on request")
            pages.panelClosed()
            check(pages.purityPageVisible && !pages.purityAddressVisible, "hiding the panel masks the address")
            pages.togglePurityAddress(); pages.closePurityPage()
            check(!pages.purityPageVisible && !pages.purityAddressVisible && pages.visibleTool == .antigravity, "leaving the page returns to the same tool")
            check(pages.purityResult?.score == 20 && !pages.trayTooltip.contains("纯净度"), "the purity number stays off the menu bar")
            for dark in [false, true] {
                let before = [PurityGrade.aPlus, .a].map { pages.purityColor($0, dark: dark) }
                pages.accentHex = "#9B69E8"
                check(before == [PurityGrade.aPlus, .a].map { pages.purityColor($0, dark: dark) }, "clean grades stay green whatever quota colour is chosen")
                pages.accentHex = "#199A61"
                let shades = [PurityGrade.aPlus, .a, .b, .c, .d, .f].map { pages.purityColor($0, dark: dark) }
                check(Set(shades).count == 6, "six grades keep six colours")
            }

            // City names: the table beside this program is really read, and the panel text follows it.
            check(PlaceNames.bundledURL != nil && PlaceNames.isLoaded, "the bundled place names are found and read")
            @MainActor func scene(_ kind: PurityScene) -> MeterModel { kind.model() }
            @MainActor func region(_ kind: PurityScene) -> String { scene(kind).purityResult.map { PurityText.region($0) } ?? "" }
            check(region(.city) == "美国 · 纽约 · 支持", "Chinese city name")
            check(region(.mismatch) == "美国 · 支持", "no city when the sites see another country")
            check(region(.unsupported) == "中国香港 · 不支持", "unsupported region")
            check(region(.silent) == "没查到", "no region without an exit")
            let long = scene(.longCity).purityResult!
            let whole = PurityText.region(long)
            for size in MeterTextSize.allCases {
                let points = 11 * CGFloat(size.scale)
                let room: CGFloat = 258 - PurityFormat.width("出口地区", size: points)
                let fitted = PurityFormat.region(long, size: points, width: room)
                let limit = PurityFormat.height("国A", size: points, width: room) * 2 + 2
                check(fitted.hasPrefix("英国 · Llan") && fitted.hasSuffix("… · 支持") && fitted.count < whole.count, "a long place is shortened, the country and support stay: \(fitted)")
                check(PurityFormat.height(fitted, size: points, width: room) <= limit, "a long place takes two lines at most")
                let short = scene(.city).purityResult!
                check(PurityFormat.region(short, size: points, width: room) == "美国 · 纽约 · 支持", "a short place is left alone")
            }

            // What the page says in each state.
            @MainActor func title(_ kind: PurityScene) -> String {
                let shown = scene(kind)
                return PurityText.pageTitle(shown.purityState, result: shown.purityResult, previous: shown.purityResultIsPrevious)
            }
            check(title(.needsKey) == "无法判断" && scene(.needsKey).purityNeedsSettings, "a missing key leads to settings")
            check(title(.previous) == "需要重新检测" && title(.offline) == "当前没有网络" && title(.idle) == "还没检测", "headlines without a fresh result")
            check(scene(.silent).purityResult?.score == 20 && scene(.partial).puritySpokenStatus.contains("有 2 个网站没响应"), "silent sites are named")
            let half = scene(.checking)
            check(half.purityBusy && !half.purityCheckEnabled && half.purityState == .checking && half.purityProgress?.filter { $0.state != .waiting }.count == 3, "a running check shows three of six sites")
            check(half.puritySpokenStatus == "正在检测。", "a running check does not read out an older result")
            check(scene(.city).puritySpokenStatus == "纯净等级 A+。纯净度 96，满分 96，越高越干净。没有发现问题。", "the verdict is read as whole sentences")
            let masked = PurityResult.sample(.aPlus)
            check(PurityFormat.address(masked, shown: false) == "203.0.•••.•••" && PurityFormat.address(masked, shown: true) == "203.0.113.24", "address masked and shown")
            check(PurityFormat.addressSpoken(masked, shown: false) == "出口地址，已隐藏，开头是 203.0。", "the masked address is read without its hidden part")

            // Settings take the place of the panel, on its display and inside the visible area.
            let window = NSSize(width: 420, height: 588)
            let screens: [(NSRect, NSRect, NSRect)] = [
                (NSRect(x: 1000, y: 200, width: 340, height: 600), NSRect(x: 0, y: 0, width: 1440, height: 875), NSRect(x: 920, y: 212, width: 420, height: 588)),
                (NSRect(x: 8, y: 300, width: 340, height: 400), NSRect(x: 0, y: 0, width: 1024, height: 740), NSRect(x: 0, y: 112, width: 420, height: 588)),
                (NSRect(x: -700, y: 100, width: 340, height: 500), NSRect(x: -1280, y: 60, width: 1280, height: 700), NSRect(x: -780, y: 60, width: 420, height: 588)),
                (NSRect(x: 400, y: 60, width: 340, height: 440), NSRect(x: 0, y: 40, width: 800, height: 480), NSRect(x: 320, y: 40, width: 420, height: 480))
            ]
            for (panel, visible, expected) in screens {
                let placed = SettingsPlacement.frame(size: window, panel: panel, visible: visible)
                check(placed == expected && visible.contains(placed), "settings stay beside the panel: \(placed)")
            }

            // Key form: failures and busy are never shown as success, and a saved key is never shown again.
            let formStore = MemoryPurityKeyStore()
            let formModel = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false), purityService: PurityService(demo: nil, keyStore: formStore), defaults: autoDefaults)
            let form = PurityKeyForm(model: formModel)
            form.input = "   "
            await form.save()
            check(form.noticeIsError && formModel.purityKeyState == .unknown, "empty input is refused before the store is touched")
            formStore.failSave = true; form.input = "sample-key"
            await form.save()
            check(form.noticeIsError && form.notice?.contains("没能保存") == true && form.input == "sample-key" && !form.working, "failed save is reported and keeps the input")
            formStore.failSave = false
            await form.save()
            check(!form.noticeIsError && form.input.isEmpty && formModel.purityKeyState == .presentUnverified, "saved key leaves the field empty and unverified")
            formStore.failClear = true
            await form.clear()
            check(form.noticeIsError && form.notice?.contains("没能清除") == true && formModel.canClearPurityKey, "failed clear is reported and can be retried")
            formStore.failClear = false
            await form.clear()
            check(!form.noticeIsError && formModel.purityKeyState == .missing && !formModel.canClearPurityKey, "successful clear disables the clear button")
            formModel.stop()

            let busyGate = DispatchSemaphore(value: 0)
            let busyEntered = FlagBox()
            let busyStore = BlockingPurityKeyStore()
            busyStore.saveEntered = { busyEntered.set() }
            busyStore.saveGate = busyGate
            let busyModel = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false), purityService: PurityService(demo: nil, keyStore: busyStore), defaults: autoDefaults)
            let firstForm = PurityKeyForm(model: busyModel), secondForm = PurityKeyForm(model: busyModel)
            firstForm.input = "first"; secondForm.input = "second"
            let firstSave = Task<Void, Never> { @MainActor in await firstForm.save() }
            for _ in 0..<200 { if busyEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            await secondForm.save()
            check(secondForm.noticeIsError && secondForm.notice?.contains("没有生效") == true && secondForm.input == "second", "busy is reported and not treated as saved")
            busyGate.signal()
            await firstSave.value
            check(!firstForm.noticeIsError && firstForm.input.isEmpty, "the first save still completes")
            busyModel.stop()

            // A state learned from a real read survives reopening settings.
            let readStore = MemoryPurityKeyStore(initialKey: "stored")
            let readModel = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false), purityService: PurityService(checker: { _, _, at in (.ready, PurityResult.sample(.a, now: at)) }, keyStore: readStore), defaults: autoDefaults)
            await readModel.checkPurity()
            check(readModel.purityKeyState == .ready && readModel.purityResult?.grade == .a, "manual check reads the key")
            check(!readModel.purityCheckEnabled && readModel.purityCheckTitle.contains("秒后可再次检测"), "the wait is shown on the disabled button")
            await readModel.prepareToolSettings()
            check(readStore.probeCount == 0 && readModel.purityKeyState == .ready, "reopening settings keeps the verified state")
            readModel.stop()

            // Item 6a: Concurrent double-click reads Keychain strictly once
            let dblEntered = FlagBox()
            let dblGate = DispatchSemaphore(value: 0)
            let dblStore = BlockingPurityKeyStore(initialKey: "k1")
            dblStore.readEntered = { dblEntered.set() }
            dblStore.readGate = dblGate
            let dblCheckerCalls = CallCounter()
            let dblPurity = PurityService(
                checker: { _, _, at in
                    _ = dblCheckerCalls.increment()
                    return (.ready, PurityResult(ip: "203.0.113.10", checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
                },
                keyStore: dblStore
            )
            let dblTask1 = Task<Void, Never> { await dblPurity.check() }
            for _ in 0..<200 { if dblEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            let dblTask2 = Task<Void, Never> { await dblPurity.check() }
            await dblTask2.value
            dblGate.signal()
            await dblTask1.value
            check(dblStore.readCount == 1 && dblCheckerCalls.value == 1, "rapid double-click must read Keychain only once")
            dblPurity.stop()

            // Item 6b: Key change while Keychain read is in flight invalidates request ID so old key is never sent
            let raceEntered = FlagBox()
            let raceGate = DispatchSemaphore(value: 0)
            let raceStore = BlockingPurityKeyStore(initialKey: "old-key")
            raceStore.readEntered = { raceEntered.set() }
            raceStore.readGate = raceGate
            let raceCheckerCalls = CallCounter()
            let racePurity = PurityService(
                checker: { _, _, at in
                    _ = raceCheckerCalls.increment()
                    return (.ready, PurityResult(ip: "203.0.113.10", checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
                },
                keyStore: raceStore
            )
            let raceCheckTask = Task<Void, Never> { await racePurity.check() }
            for _ in 0..<200 { if raceEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            let raceSaveTask = Task<Void, Never> { try? await racePurity.saveKey("new-key") }
            for _ in 0..<200 { if !racePurity.busy { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            raceGate.signal()
            await raceCheckTask.value
            await raceSaveTask.value
            check(raceCheckerCalls.value == 0 && !racePurity.busy && racePurity.keyState == .presentUnverified, "key change during Keychain read must abandon check without sending old key")
            racePurity.stop()

            // Item 6c: Network change while Keychain read is in flight invalidates request ID
            let netEntered = FlagBox()
            let netGate = DispatchSemaphore(value: 0)
            let netStore = BlockingPurityKeyStore(initialKey: "k-net")
            netStore.readEntered = { netEntered.set() }
            netStore.readGate = netGate
            let netCheckerCalls = CallCounter()
            let netPurity = PurityService(
                checker: { _, _, at in
                    _ = netCheckerCalls.increment()
                    return (.ready, PurityResult(ip: "203.0.113.10", checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
                },
                keyStore: netStore
            )
            let netCheckTask = Task<Void, Never> { await netPurity.check() }
            for _ in 0..<200 { if netEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            netPurity.networkChanged()
            // Queue a second check behind the first blocked read, then invalidate it too.
            let queuedTask = Task<Void, Never> { await netPurity.check() }
            for _ in 0..<200 { if netPurity.busy { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            check(netPurity.busy, "second check admitted while first read is winding down")
            netPurity.networkChanged()
            netGate.signal()
            await netCheckTask.value
            await queuedTask.value
            check(netStore.readCount == 1 && netCheckerCalls.value == 0 && !netPurity.busy, "invalidated queued check must not read Keychain or send a request")
            netPurity.stop()

            // Item 6d: Cannot start new check while a key mutation is in progress
            let mutEntered = FlagBox()
            let mutGate = DispatchSemaphore(value: 0)
            let mutStore = BlockingPurityKeyStore(initialKey: "k-old")
            mutStore.saveEntered = { mutEntered.set() }
            mutStore.saveGate = mutGate
            let mutCheckerCalls = CallCounter()
            let mutPurity = PurityService(
                checker: { _, _, at in
                    _ = mutCheckerCalls.increment()
                    return (.ready, PurityResult(ip: "203.0.113.10", checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
                },
                keyStore: mutStore
            )
            let mutSaveTask = Task<Void, Never> { try? await mutPurity.saveKey("k-new") }
            for _ in 0..<200 { if mutEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            await mutPurity.check()
            check(mutStore.readCount == 0 && mutCheckerCalls.value == 0, "new check must be blocked during key mutation")
            var secondWriteError: PurityKeyStoreError?
            do { try await mutPurity.clearKey() } catch { secondWriteError = error as? PurityKeyStoreError }
            check(mutEntered.value && secondWriteError == .busy, "a concurrent clear must report busy without reaching the store")
            mutGate.signal()
            await mutSaveTask.value
            check(mutPurity.keyState == .presentUnverified && mutStore.probeState() == .presentUnverified, "first write owns the cache and the stored item")
            await mutPurity.check()
            check(mutPurity.keyState == .ready && mutCheckerCalls.value == 1, "manual check confirms readability after save")
            mutPurity.stop()

            // SaveKey cancels in-flight purity check so old key cannot complete
            let inFlightEntered = FlagBox()
            let inFlightRelease = AsyncGate()
            let leakedAfterCancel = CallCounter()
            let keyChangeStore = MemoryPurityKeyStore(initialKey: "old-key")
            let cancellingPurity = PurityService(
                checker: { _, token, at in
                    inFlightEntered.set()
                    await inFlightRelease.wait()
                    if token.isCancelled { throw CancellationError() }
                    _ = leakedAfterCancel.increment()
                    return (.ready, PurityResult(ip: "203.0.113.10", checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
                },
                keyStore: keyChangeStore
            )
            let inFlightTask = Task<Void, Never> { await cancellingPurity.check() }
            var entered = false
            for _ in 0..<200 {
                if inFlightEntered.value { entered = true; break }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            check(entered, "in-flight purity check started")
            try? await cancellingPurity.saveKey("new-key")
            inFlightRelease.open()
            await inFlightTask.value
            check(leakedAfterCancel.value == 0 && !cancellingPurity.busy && cancellingPurity.state != .checking && cancellingPurity.retryAfter == 0, "saveKey cancels in-flight check and restores checkable state")
            cancellingPurity.stop()

            // Sleep and quit stop a check. Leaving the page or hiding the panel does not.
            for event in ["sleep", "panel", "page", "quit"] {
                let stops = event == "sleep" || event == "quit"
                let gate = AsyncGate()
                let started = FlagBox()
                let cancelled = FlagBox()
                let service = PurityService(progressChecker: { _, token, at, report in
                    report(PurityStep(name: PurityClient.targets[0].name, state: .answered, latencyMs: 7, countryCode: "JP"))
                    started.set()
                    await gate.wait()
                    if token.isCancelled { cancelled.set() }
                    report(PurityStep(name: PurityClient.targets[1].name, state: .silent))
                    return (.ready, PurityResult.sample(.aPlus, now: at))
                }, keyStore: MemoryPurityKeyStore())
                let lifecycle = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false),
                                           purityService: service, defaults: autoDefaults)
                lifecycle.openPurityPage()
                let running = Task { await lifecycle.checkPurity() }
                for _ in 0..<200 { if started.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
                check(lifecycle.purityProgress?.first?.latencyMs == 7 && lifecycle.purityResult == nil, "progress before \(event)")
                switch event {
                case "sleep": lifecycle.sleep()
                case "panel": lifecycle.panelClosed()
                case "page": lifecycle.closePurityPage()
                default: lifecycle.stop()
                }
                if stops {
                    check(!lifecycle.purityBusy && lifecycle.purityProgress == nil, "\(event) drops progress immediately")
                } else {
                    check(lifecycle.purityBusy && lifecycle.purityProgress?.first?.latencyMs == 7, "\(event) keeps the check running")
                }
                gate.open()
                await running.value
                check(cancelled.value == stops && lifecycle.purityProgress == nil && !lifecycle.purityBusy, "\(event) ends without progress")
                check((lifecycle.purityResult == nil) == stops, "\(event) keeps a finished result only if the check went on")
                if !stops {
                    // The full address was open when the user left; it is masked again on the way out.
                    lifecycle.openPurityPage()
                    lifecycle.togglePurityAddress()
                    if event == "panel" { lifecycle.panelClosed() } else { lifecycle.closePurityPage() }
                    check(!lifecycle.purityAddressVisible && lifecycle.purityResult?.grade == .aPlus && !lifecycle.purityResultIsPrevious, "\(event) masks the address and keeps the result")
                }
                if event != "quit" { lifecycle.stop() }
            }

            // Item 8: stopAndWait returns within bounded timeout even when a child fetcher ignores cancellation
            let stuckEntered = FlagBox()
            let stuckRelease = DispatchSemaphore(value: 0)
            let stuckSvc = AntigravityService(
                resolver: { "/mock/agy" },
                fetcher: { _, _ in
                    stuckEntered.set()
                    _ = stuckRelease.wait(timeout: .now() + 5)
                    return UsageSnapshot(windows: [], fetchedAt: Date())
                },
                enabled: true
            )
            _ = stuckSvc.refresh(manual: true)
            for _ in 0..<200 { if stuckEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            let stopStart = Date()
            await stuckSvc.stopAndWait(timeout: 0.3)
            let stopElapsed = Date().timeIntervalSince(stopStart)
            stuckRelease.signal()
            check(stuckEntered.value && stopElapsed < 1.2, "stopAndWait must return in bounded time even if child ignores cancellation")

            let cleanupEntered = FlagBox()
            let cleanupDone = FlagBox()
            let cleanupService = AntigravityService(resolver: { "/mock/agy" }, fetcher: { _, token in
                cleanupEntered.set()
                let limit = Date().addingTimeInterval(2)
                while !token.isCancelled && Date() < limit { Thread.sleep(forTimeInterval: 0.005) }
                Thread.sleep(forTimeInterval: 0.05)
                cleanupDone.set()
                throw AntigravityReaderError.cancelled
            })
            _ = cleanupService.refresh(manual: true)
            for _ in 0..<200 { if cleanupEntered.value { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            cleanupService.sleep()
            cleanupService.stop(waitUpTo: 0.75)
            check(cleanupEntered.value && cleanupDone.value, "quit must wait for cleanup even after sleep cleared the busy flag")

            // Background 5s Antigravity probe: non-blocking and user choice wins over late probe (uses isolated UserDefaults)
            let probeSuite = "studio.looppix.meter.tests." + UUID().uuidString
            let probeDefaults = UserDefaults(suiteName: probeSuite)!
            defer { probeDefaults.removePersistentDomain(forName: probeSuite) }
            let probeGate = DispatchSemaphore(value: 0)
            let probeEntered = FlagBox()
            let probeSvc = AntigravityService(resolver: { nil }, enabled: false)
            let probing = MeterModel(
                executableResolver: { nil },
                antigravityService: probeSvc,
                antigravityProbe: { _ in
                    probeEntered.set()
                    _ = probeGate.wait(timeout: .now() + 2)
                    return "/usr/local/bin/agy"
                },
                antigravityProbeTimeout: 2,
                purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()),
                defaults: probeDefaults,
                allowAntigravityAutoStart: true,
                preview: false
            )
            let probeTask = probing.probeAntigravity(customPath: nil)
            var probeStarted = false
            for _ in 0..<200 {
                if probeEntered.value { probeStarted = true; break }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            check(probeStarted, "background agy probe runs off main actor")
            probing.setAntigravityEnabled(false)
            probeGate.signal()
            await probeTask.value
            check(!probing.antigravity.enabled, "user choice wins over late background agy probe")
            probing.stop()

            // New version notice: the dot and the menu item both follow updateNotice.
            let savedAuto = UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool
            let savedSkip = UserDefaults.standard.object(forKey: "skippedUpdateBuild") as? Int
            func quiet() -> AntigravityService { AntigravityService(demo: nil, enabled: false) }
            let probe = UpdateProbe()
            let page = URL(string: "https://github.com/simpleson-bot/looppix-meter/releases/tag/mac-v1.2.3")!
            let newer = UpdateRelease(version: "1.2.3", build: 42, publishedAt: Date(), notes: "**一** [二](https://example.com)\n", releasePageURL: page)
            probe.next = newer
            let service = UpdateService(version: "0.9.8", build: 19, settings: probe, now: { Date() }, load: { try probe.answer() })
            let updating = MeterModel(executableResolver: { nil }, antigravityService: quiet(), purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()), updateService: service, defaults: probeDefaults, allowAntigravityAutoStart: false)
            updating.openURL = { probe.opened.append($0) }
            updating.onAnnounceUpdate = { probe.spoken.append($0) }
            func settled() async {
                for _ in 0..<200 { if !service.busy { break }; try? await Task.sleep(nanoseconds: 10_000_000) }
            }
            check(updating.updateNotice == nil && updating.settingsSpoken == "设置" && updating.settingsHelp == "设置", "no notice before a check")
            check(updating.updateStatusText == "本次启动后还没有检查", "the first status says that nothing was checked")
            updating.checkUpdates()
            check(service.state == .checking && updating.updateStatusText == "正在检查更新…" && probe.spoken.isEmpty, "a manual check is shown while it runs")
            await settled()
            check(updating.updateNotice == "1.2.3" && updating.settingsSpoken == "设置，有新版本" && updating.settingsHelp == "设置，有新版本 1.2.3", "a new version brings the notice")
            check(updating.updateStatusText.hasPrefix("上次检查：今天 ") && probe.spoken == ["有新版本 1.2.3。"], "the manual result is read out once")
            check(updating.updateNotes == "**一** [二](https://example.com)", "release notes stay literal text")
            check(probe.opened.isEmpty, "finding a version opens nothing")
            updating.openUpdatePage()
            check(probe.opened == [page], "the download button opens the address from the service")
            updating.collapseUpdate()
            check(updating.updateCollapsed && updating.updateNotice == "1.2.3", "later folds the details and keeps the notice")
            updating.expandUpdate()
            check(!updating.updateCollapsed, "the folded version can be opened again")
            updating.collapseUpdate()
            var settingsShown = 0
            updating.onShowToolSettings = { settingsShown += 1 }
            updating.showUpdate()
            check(settingsShown == 1 && updating.updateRevealPending && !updating.updateCollapsed, "the menu item opens settings at the update group")
            probe.next = nil
            updating.checkUpdates()
            await settled()
            check(service.state == .failed && updating.updateNotice == "1.2.3" && probe.spoken.last?.hasPrefix("没能检查更新。") == true, "a failed manual check is reported and keeps the known version")
            updating.openReleasesPage()
            check(probe.opened == [page, MeterModel.releasesPage], "the failure button opens the fixed page")
            updating.updates.skip()
            check(updating.updateNotice == nil && probe.skippedUpdateBuild == 42 && service.release == nil, "skipping removes the notice")
            probe.next = newer
            updating.checkUpdates()
            await settled()
            check(service.release?.build == 42 && updating.updateNotice == nil, "a skipped version can be looked up without a notice")
            updating.networkChanged(false)
            let loadsBeforeOffline = probe.loads
            updating.checkUpdates()
            check(service.state == .failed && probe.loads == loadsBeforeOffline, "the existing network state reaches the update service")
            updating.stop()
            check(probe.opened.count == 2, "links open only after a click")

            let unknown = MeterModel(executableResolver: { nil }, antigravityService: quiet(), purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()), updateService: UpdateService(version: nil, build: nil, settings: probe, now: { Date() }, load: { try probe.answer() }), defaults: probeDefaults, allowAntigravityAutoStart: false)
            let loadsBeforeDisabled = probe.loads
            unknown.checkUpdates()
            check(!unknown.updates.enabled && probe.loads == loadsBeforeDisabled && unknown.updateNotice == nil && unknown.updateStatusText.contains("已停用"), "without a version the checks are off and say so")
            unknown.stop()

            // Previews neither connect nor save, even if they are handed real settings.
            let previewProbe = UpdateProbe()
            previewProbe.next = newer
            let shown = MeterModel(updateService: UpdateService(version: "0.9.8", build: 19, settings: previewProbe, preview: true, now: { Date() }, load: { try previewProbe.answer() }), preview: true)
            shown.openURL = { previewProbe.opened.append($0) }
            shown.start()
            shown.checkUpdates()
            check(shown.updates.state == .current && shown.updateStatusText.hasPrefix("已是最新版本 · 今天 "), "a preview check ends at once")
            for scene in UpdateScene.allCases {
                scene.apply(to: shown)
                let notice = scene == .available || scene == .long || scene == .later
                check((shown.updateNotice != nil) == notice && shown.updateCollapsed == (scene == .later), "preview scene \(scene.rawValue)")
            }
            UpdateScene.available.apply(to: shown)
            check(previewProbe.opened.isEmpty, "a preview opens nothing by itself")
            shown.openUpdatePage()
            check(previewProbe.opened == [MeterModel.releasesPage], "the preview download button opens the fixed page")
            shown.updates.setAutoCheck(false)
            shown.updates.skip()
            check(shown.updateNotice == nil && previewProbe.loads == 0 && previewProbe.autoCheckUpdates && previewProbe.skippedUpdateBuild == 0, "a preview never connects or saves")
            shown.stop()

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
            func moment(_ month: Int, _ day: Int, _ hour: Int) -> Date {
                calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: 5))!
            }
            let noon = moment(3, 1, 12)
            check(UpdateFormat.when(moment(3, 1, 0), now: noon, calendar: calendar) == "今天 00:05", "time today")
            check(UpdateFormat.when(moment(2, 28, 23), now: noon, calendar: calendar) == "昨天 23:05", "time yesterday")
            check(UpdateFormat.when(moment(2, 27, 9), now: noon, calendar: calendar) == "2月27日 09:05", "earlier time")
            check((UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool) == savedAuto && (UserDefaults.standard.object(forKey: "skippedUpdateBuild") as? Int) == savedSkip, "tests must never modify the real update settings")

            // Item 3: Ensure owner's real UserDefaults antigravity keys were never modified
            check((UserDefaults.standard.object(forKey: "antigravityEnabled") as? Bool) == originalAgyEnabled, "tests must never modify real UserDefaults antigravityEnabled")
            check(UserDefaults.standard.string(forKey: "antigravityPath") == originalAgyPath, "tests must never modify real UserDefaults antigravityPath")
        }
        let panel = PanelChecks()
        await panel.run()
        count += panel.count
        failures += panel.failures
        if !failures.isEmpty {
            print("FAIL: \(failures.count)/\(count) app checks")
            for failure in failures { print("  - " + failure) }
            exit(1)
        }
        print("PASS: \(count) app model color/state/settings checks; preview mode does not save settings")
    }
}

// In-memory update settings and a fake answer, so that no check connects or saves.
@MainActor final class UpdateProbe: UpdateSettings {
    var autoCheckUpdates = true
    var skippedUpdateBuild = 0
    var next: UpdateRelease?
    var loads = 0
    var opened: [URL] = []
    var spoken: [String] = []
    func answer() throws -> UpdateRelease {
        loads += 1
        guard let next else { throw UpdateError.connection }
        return next
    }
}
