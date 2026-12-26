import AppKit
import Foundation

@main struct AppChecks {
    @MainActor static func main() async {
        let model = MeterModel(); model.applyPreview(.green)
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
        check(usage.selectedProject == nil, "time filter must synchronously clear project before a main-panel drilldown")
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
        check(distribution.help.contains("近 7 天") && distribution.help.contains("不是会员额度"), "distribution scope and metric explicit")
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
            let live = MeterModel(executableResolver: { missing ? nil : executable.path })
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
            live.stop()
            check(started && stopPID > 0 && kill(stopPID, 0) != 0 && !live.isRefreshing, "quit during refresh reaps owned subprocess")
            let stoppedCount = requests(); live.networkChanged(true); live.wake(); live.refresh(manual: true)
            check(requests() == stoppedCount && !live.isRefreshing, "stopped model ignores late wake and network callbacks")
        } catch { check(false, "lifecycle integration failed: \(error)") }
        if !failures.isEmpty {
            print("FAIL: \(failures.count)/\(count) background/color checks; first: \(failures[0])")
            exit(1)
        }
        print("PASS: \(count) app model color/state/settings checks; preview mode does not save settings")
    }
}
