import AppKit
import Foundation

// Checks of everything that came with three tools. Compiled into the same program as AppChecks.swift.
// No real program, record, notice, clipboard or setting is touched: all of them are handed in from here.
@MainActor final class PanelChecks {
    private(set) var failures: [String] = []
    private(set) var count = 0
    private func check(_ valid: Bool, _ message: String) { count += 1; if !valid { failures.append(message) } }

    func run() async {
        launch()
        languageSwitch()
        samples()
        order()
        choice()
        await network()
        forecast()
        notices()
        await pause()
        await alerts()
        await foreignPrograms()
        distribution()
        analysis()
        weekly()
        await comparison()
        settings()
        await folder()
        await previewKey()
        paths()
        await quitting()
        await blockedPauseWrite()
        await codexExit()
    }

    // MARK: Helpers

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var time: Date
        private var answers: [Result<UsageSnapshot, AntigravityReaderError>] = []
        private var reads = 0
        init(_ time: Date) { self.time = time }
        var now: Date { lock.lock(); defer { lock.unlock() }; return time }
        var count: Int { lock.lock(); defer { lock.unlock() }; return reads }
        func advance(_ seconds: TimeInterval) { lock.lock(); time = time.addingTimeInterval(seconds); lock.unlock() }
        func queue(_ answer: Result<UsageSnapshot, AntigravityReaderError>) { lock.lock(); answers.append(answer); lock.unlock() }
        func next() throws -> UsageSnapshot {
            lock.lock()
            reads += 1
            let answer = answers.isEmpty ? Result<UsageSnapshot, AntigravityReaderError>.failure(.unavailable) : answers.removeFirst()
            lock.unlock()
            return try answer.get()
        }
    }
    private final class FakeNotifier: QuotaNotifier {
        var onOpen: ((QuotaToolId) -> Void)?
        var state = NoticeAccess.undecided
        var works = true
        var asked = 0
        var sent: [(QuotaNotice, QuotaToolId)] = []
        func access() async -> NoticeAccess { state }
        func deliver(_ notice: QuotaNotice, tool: QuotaToolId) async -> Bool {
            if state == .undecided { asked += 1; state = works ? .allowed : .denied }
            sent.append((notice, tool))
            return works
        }
    }
    private final class FakeNetwork: NetworkSource {
        var changed: (@Sendable (Bool, String?) -> Void)?
        var cancelled = false
        func start(_ changed: @escaping @Sendable (Bool, String?) -> Void) { self.changed = changed }
        func cancel() { cancelled = true }
    }
    private final class FakeOutlet: WeeklyOutlet {
        var copied: [Data] = [], saved: [(Data, String)] = []
        var failure: Error?
        var cancelled = false
        func copy(_ png: Data) throws { if let failure { throw failure }; copied.append(png) }
        func save(_ png: Data, name: String) throws -> Bool {
            if let failure { throw failure }
            if cancelled { return false }
            saved.append((png, name))
            return true
        }
    }
    private func session(_ remaining: Double, at time: Date) -> UsageSnapshot {
        UsageSnapshot(windows: [
            QuotaWindow(id: "claude:session", bucket: "Claude", label: "Claude", remaining: remaining, durationMinutes: 300, resetsAt: time.addingTimeInterval(9_000)),
            QuotaWindow(id: "claude:week:all models", bucket: "all models", label: "all models", remaining: 95, durationMinutes: 10080, resetsAt: time.addingTimeInterval(400_000))
        ], fetchedAt: time)
    }
    private func until(_ done: () -> Bool) async -> Bool {
        for _ in 0..<300 {
            if done() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return done()
    }
    private func settle() async { try? await Task.sleep(nanoseconds: 60_000_000) }

    // Everything one test needs, on settings and a folder of its own.
    private struct Bench {
        let suite: String
        let defaults: UserDefaults
        let folder: URL
        let box: Box
        let claude: ClaudeService
        func clean() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
    }
    private func bench(start: Date = Date(), enabled: Bool = true) -> Bench {
        let suite = "studio.looppix.meter.tests." + UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let box = Box(start)
        let service = ClaudeService(resolver: { "/mock/claude" }, fetcher: { _, _ in try box.next() }, enabled: enabled,
                                    clock: { box.now }, pauseStore: ClaudePauseStore(directory: folder))
        let defaults = UserDefaults(suiteName: suite)!
        if enabled { defaults.set(true, forKey: "claudeEnabled") }
        return Bench(suite: suite, defaults: defaults, folder: folder, box: box, claude: service)
    }
    private func model(_ bench: Bench, notifier: QuotaNotifier? = nil, probe: (@Sendable (String?) -> String?)? = nil, network: NetworkSource? = nil) -> MeterModel {
        MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false),
                   purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()), claudeService: bench.claude,
                   claudeProbe: probe, notifier: notifier, networkSource: network, defaults: bench.defaults, allowAntigravityAutoStart: false)
    }

    private func languageSwitch() {
        let saved = I18n.current
        I18n.current = .hans
        let b = bench()
        defer { b.clean(); I18n.current = saved }
        let meter = model(b)
        check(meter.language == "system" && b.defaults.object(forKey: "language") == nil, "old preferences default to the system")
        let reads = b.box.count
        var changes = 0
        meter.onLanguageChange = { changes += 1 }
        meter.language = "en"
        check(I18n.current == .english && b.defaults.string(forKey: "language") == "en", "manual choice persists")
        check(MeterModel.languageChoice(b.defaults) == "en", "reopening keeps the choice")
        meter.language = "system"
        check(I18n.current == AppLanguage.resolve(nil) && changes == 2, "return to system")
        check(b.box.count == reads && !meter.updates.busy, "changing language does not refresh tools or check updates")
        b.defaults.set("bad", forKey: "language")
        check(MeterModel.languageChoice(b.defaults) == "system", "unknown preference falls back")

        I18n.current = .hans
        let sample = CompareScene.open.model()
        let before = sample.comparisonItems
        let score = sample.purityResult?.score
        let report = WeeklyScene.all.model(dark: false)
        let records = report.records
        let update = UpdateService(version: "1.0.0", build: 1, preview: true)
        _ = update.simulate(.current)
        for code in ["en", "zh-Hant", "zh-Hans"] {
            sample.language = code
            check(sample.comparisonItems == before && sample.purityResult?.score == score, "results stay in memory")
            check(sample.comparisonItems.contains { $0.displayName == "公司备用线路" }, "custom names are untouched")
            check(update.message == I18n.t("update.msg.current"), "last update message follows current language")
            report.update(records, dark: false)
            check(report.report?.projects.first?.label == I18n.t("weekly.anon.0"), "language invalidates the weekly picture")
            check(report.picture?.width == 1080 && report.picture?.height == 1350, "localized weekly picture")
        }
    }

    // MARK: Previews stay away from real data

    private func launch() {
        func mode(_ options: String) -> LaunchMode { LaunchMode.of(["LooppixMeter"] + options.split(separator: " ").map(String.init)) }
        func refused(_ options: String) -> Bool { if case .refused = mode(options) { return true }; return false }
        check(mode("") == .app && mode("--show") == .app, "an ordinary start")
        check(mode("--preview green --scene claude --show") == .preview && mode("--render-previews out") == .preview, "previews with their options")
        check(mode("--check") == .diagnostic && mode("--check-usage") == .diagnostic, "a check of the real data on its own")
        for preview in ["--preview green", "--render-previews out", "--surface-demo", "--analysis-demo"] {
            check(refused(preview + " --check") && refused("--check-usage " + preview), "no real check together with a preview: \(preview)")
        }
        check(refused("--scene claude") && refused("--scene claude --check"), "a scene without a preview would start the real app")
    }

    private func samples() {
        let real = UsageAnalysisModel.defaultCache
        defer { UsageAnalysisModel.defaultCache = real }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var asked = 0
        UsageAnalysisModel.defaultCache = { asked += 1; return folder.appendingPathComponent("index.json") }
        _ = UsageAnalysisModel.sample()
        _ = UsageAnalysisModel.sample(empty: true)
        _ = UsageDistribution.sample
        for scene in AnalysisScene.allCases { _ = scene.models() }
        for scene in WeeklyScene.allCases { _ = scene.records() }
        for scene in PanelScene.allCases { _ = scene.model() }
        check(asked == 0, "samples never ask for the real index: \(asked)")
        _ = UsageAnalysisModel(home: folder)
        check(asked == 1, "the real window does")
    }

    private func network() async {
        let bench = self.bench(enabled: false)
        defer { bench.clean() }
        let source = FakeNetwork()
        let model = self.model(bench, network: source)
        model.start()
        check(source.changed != nil && model.state == .missing, "the model listens to the source it was given")
        source.changed?(false, nil)
        let offline = await until { model.state == .offline }
        check(offline, "a lost connection arrives")
        source.changed?(true, "en0|1")
        let online = await until { model.state == .missing }
        check(online, "so does a new one")
        model.stop()
        check(source.cancelled, "stopping ends the listening")
    }

    // MARK: 1 · Three tools

    private func order() {
        let three = PanelScene.claude.model()
        let expected: [QuotaToolId] = [.claude, .antigravity, .codex]
        check(three.tools.map(\.id) == expected && three.toolPages.map(\.id) == expected && three.trayTools.map(\.id) == expected, "one order for tabs, menu bar and settings")
        check(three.trayTool?.id == .claude && three.trayState == .yellow, "the icon follows the tool with the least left")
        let lines = three.trayTooltip.split(separator: "\n").map(String.init)
        check(lines.count == 4 && lines[1].hasPrefix("Claude：38.0%") && lines[2].hasPrefix("Antigravity：") && lines[3].hasPrefix("Codex："), "menu bar text in the same order")
        check(three.panelWidth == 340, "three tabs do not widen the panel")

        let gone = MeterModel.demo(claude: ClaudeService(demo: nil, enabled: true, state: .missing))
        gone.applyPreview(.green)
        // Antigravity has a group with Claude in its name, so only a line of its own counts.
        let ownLine = gone.trayTooltip.split(separator: "\n").contains { $0.hasPrefix("Claude：") }
        check(!gone.claudeVisible && !gone.toolPages.contains { $0.id == .claude } && !ownLine, "a tool that was not found takes no tab")
        check(PanelScene.missing.model().claudeVisible, "a chosen program that is gone keeps its page")
        let off = MeterModel.demo(claude: ClaudeService(demo: nil, enabled: false))
        check(off.claudeStatusText.contains("没有找到 Claude Code"), "not found is named as such")
        off.setClaudeEnabled(false)
        check(off.claudeStatusText == "当前状态：已关闭", "switched off by the user is something else: \(off.claudeStatusText)")
    }

    private func choice() {
        let bench = self.bench(enabled: false)
        defer { bench.clean() }
        let model = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: UsageSnapshot.sampleAntigravity()),
                               purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()),
                               claudeService: ClaudeService(demo: UsageSnapshot.sampleClaude()), defaults: bench.defaults, allowAntigravityAutoStart: false)
        defer { model.stop() }
        check(model.visibleTool == .codex, "nothing is picked while Codex is still being looked for")
        model.refresh()
        check(model.state == .missing && model.visibleTool == .claude, "without Codex the first usable tool is shown")
        model.snapshot = session(90, at: Date()); model.state = .green
        check(model.visibleTool == .claude, "the picked page does not jump away")
        check(bench.defaults.object(forKey: "selectedTool") == nil && !bench.defaults.bool(forKey: "toolChosen"), "an automatic pick is never saved")
        model.selectTool(.codex)
        check(model.visibleTool == .codex && bench.defaults.bool(forKey: "toolChosen"), "a click is saved")
        model.state = .missing
        check(model.visibleTool == .codex, "the user's own choice stays, even when it is missing")

        let nothing = PanelScene.nothing.model(), looking = PanelScene.searching.model()
        check(nothing.nothingFound && !nothing.stillLooking && !nothing.toolTabsVisible, "one hint when nothing is there")
        check(looking.stillLooking && !looking.nothingFound, "while searching nothing is called missing")
        nothing.setClaudeEnabled(false)
        check(!nothing.nothingFound, "a tool the user switched off is no reason for that hint")
    }

    // MARK: 4 · Forecast and refresh texts

    private func forecast() {
        let now = Date()
        let window = QuotaWindow(id: "w", bucket: "Claude", label: "Claude", remaining: 38, durationMinutes: 300, resetsAt: now.addingTimeInterval(9_000))
        let estimate = QuotaEstimate(sampledAt: now, runsOutAt: now.addingTimeInterval(1_800), percentPerMinute: 1)
        let shown = QuotaForecast(estimate, window: window, live: true, now: now)
        check(shown?.full == "约 30 分钟后用完，等不到重置" && shown?.brief == "约 30 分钟后用完", "forecast in a long and a short form")
        check(QuotaForecast(estimate, window: window, live: false, now: now) == nil && QuotaForecast(nil, window: window, live: true, now: now) == nil, "old figures get no forecast")
        check(QuotaForecast(estimate, window: window, live: true, now: now.addingTimeInterval(1_800)) == nil, "a passed forecast is gone")
        check(RefreshText.help(.claude, busy: false, wait: 12) == "刚刚读过，12 秒后可再刷新", "the wait is explained")
        let waiting = PanelScene.cooldown.model()
        check(waiting.refreshWait(.claude) == 12 && !waiting.isBusy(.claude), "the preview shows the wait")
    }

    // MARK: 3 · A pause is lifted by the user alone

    private func pause() async {
        let bench = self.bench()
        defer { bench.clean() }
        bench.box.queue(.failure(.paused))
        let model = self.model(bench)
        defer { model.stop() }
        _ = await bench.claude.refresh()?.value
        check(bench.claude.paused && bench.box.count == 1, "a reported charge pauses Claude")
        bench.box.advance(3_600)
        model.refresh()
        check(model.visibleTool == .claude && model.toolState(.claude) == .paused, "the paused page is the one on show")
        // Everything that happens without the user's click on this very button.
        model.refreshAll(panelOpened: true)
        model.refreshAll(manual: true)
        model.networkChanged(false); model.networkChanged(true)
        model.sleep(); model.wake()
        model.start()
        _ = bench.claude.refresh()
        await settle()
        check(bench.box.count == 1 && bench.claude.paused, "opening, automatic choice, network, wake and timer read nothing while paused")

        // The button was drawn for Claude, but another page is on show by now.
        model.selectTool(.codex)
        var redrawn = 0
        model.onChange = { redrawn += 1 }
        model.refreshTool(.claude)
        await settle()
        check(bench.box.count == 1 && bench.claude.paused && redrawn > 0, "a late click is dropped and the panel drawn again")
        // The other way round: a click meant for Codex must not reach Claude.
        model.selectTool(.claude)
        model.refreshTool(.codex)
        await settle()
        check(bench.box.count == 1 && bench.claude.paused, "a click for another tool never lifts the pause")

        bench.box.queue(.success(session(60, at: bench.box.now)))
        model.refreshTool(.claude)
        let back = await until { !bench.claude.busy && bench.box.count == 2 }
        check(back && !bench.claude.paused && model.refreshWait(.claude) > 0, "the user's click on the visible page lifts it")
        model.refreshTool(.claude)
        await settle()
        check(bench.box.count == 2, "a second click within 15 seconds does nothing")
        await bench.claude.stopAndWait()
        check(ClaudePauseStore(directory: bench.folder).paused == false, "the end of the pause is saved")
    }

    // MARK: 5 · Notices

    private func notices() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 12))!
        let window = QuotaWindow(id: "claude:session", bucket: "Claude", label: "Claude", remaining: 18, durationMinutes: 300, resetsAt: now.addingTimeInterval(7_200))
        let estimate = QuotaEstimate(sampledAt: now, runsOutAt: now.addingTimeInterval(1_800), percentPerMinute: 1)
        func text(_ kind: QuotaAlertKind, _ estimate: QuotaEstimate? = nil) -> QuotaNotice? {
            QuotaNotice.format([QuotaAlert(tool: .claude, window: window, kind: kind, estimate: estimate)], now: now, calendar: calendar)
        }
        check(text(.low) == QuotaNotice(title: "Claude 5 小时额度剩 18%", body: "请留意剩余额度。今天 14:00 重置。"), "low notice")
        check(text(.low, estimate)?.body == "照现在的速度，约 30 分钟后用完。今天 14:00 重置。", "low notice with a forecast")
        check(text(.critical)?.body == "快用完了。今天 14:00 重置。", "critical notice")
        check(text(.recovered) == QuotaNotice(title: "Claude 5 小时额度已恢复", body: "现在可以继续用了。"), "recovery notice")
        let two = [QuotaAlert(tool: .claude, window: window, kind: .low, estimate: nil), QuotaAlert(tool: .codex, window: QuotaWindow(id: "codex:primary", bucket: "codex", label: "Codex", remaining: 4.5, durationMinutes: 300, resetsAt: nil), kind: .critical, estimate: nil)]
        check(QuotaNotice.format(two, now: now, calendar: calendar) == QuotaNotice(title: "有 2 条额度提醒", body: "Claude 5 小时额度剩 18%\nCodex 5 小时额度剩 4.5%"), "several notices go out as one")
        check(QuotaNotice.format([], now: now, calendar: calendar) == nil, "nothing to say, nothing sent")
    }

    private func alerts() async {
        for works in [true, false] {
            let start = Date().addingTimeInterval(-300)
            let bench = self.bench(start: start)
            defer { bench.clean() }
            let notifier = FakeNotifier()
            notifier.works = works
            let model = self.model(bench, notifier: notifier)
            defer { model.stop() }
            check(model.lowQuotaAlerts && model.recoveryAlerts && bench.defaults.object(forKey: "lowQuotaAlerts") == nil, "without a saved setting both notices are on")
            model.refresh()
            func read(_ remaining: Double) async {
                bench.box.advance(16)
                let expected = bench.box.count + 1
                bench.box.queue(.success(session(remaining, at: bench.box.now)))
                _ = await bench.claude.refresh(manual: true)?.value
                _ = await until { bench.box.count == expected && !bench.claude.busy }
                await settle()
            }
            await read(50)
            check(notifier.asked == 0 && notifier.sent.isEmpty, "the first reading asks for nothing and says nothing")
            await read(18)
            let arrived = await until { !notifier.sent.isEmpty }
            check(arrived && notifier.asked == 1 && notifier.sent.count == 1 && notifier.sent.first?.1 == .claude, "permission is asked for with the first real notice")
            await settle()
            check(model.notificationsDenied == !works, "a refusal is shown in the settings")
            await read(17)
            check(notifier.sent.count == 1, "the same limit is not announced twice")
            await read(80)
            // Nobody saw the first notice if it did not go out, so there is no recovery to announce either.
            check(notifier.sent.count == (works ? 2 : 1), "recovery follows only a notice that went out")
            if works { check(notifier.sent.last?.0.title.hasSuffix("已恢复") == true, "recovery text") }

            var opened = 0
            model.onOpenPanel = { opened += 1 }
            model.selectTool(.codex); model.openPurityPage()
            notifier.onOpen?(.claude)
            check(opened == 1 && model.visibleTool == .claude && !model.purityPageVisible, "a click on the notice opens the panel at its tool")

            model.setQuotaAlerts(low: false, recovery: true)
            check(!model.recoveryAlerts && (bench.defaults.object(forKey: "recoveryAlerts") as? Bool) == false, "recovery goes off with the first notice")
            let before = notifier.sent.count
            await read(70); await read(3)
            check(notifier.sent.count == before, "switched off means silent")
            let next = self.model(bench, notifier: FakeNotifier())
            check(!next.lowQuotaAlerts && !next.recoveryAlerts, "the choice is kept")
            next.stop()
        }
        let preview = MeterModel(notifier: FakeNotifier(), preview: true)
        await preview.refreshNotificationAccess()
        check(!preview.notificationsDenied, "a preview has no notices at all")
    }

    // MARK: Nothing real by default

    private func foreignPrograms() async {
        let bench = self.bench(enabled: false)
        defer { bench.clean() }
        let plain = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false),
                               purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()), defaults: bench.defaults, allowAntigravityAutoStart: false)
        plain.start(); plain.refreshAll(manual: true); plain.wake()
        await settle()
        check(!plain.claude.enabled && !plain.claude.busy && plain.claudeUsage.result == nil && !plain.claudeUsage.busy, "a model that is not live never reads the real Claude")
        plain.stop()

        // A first start: found in the background, switched on, and not saved as the user's choice.
        bench.box.queue(.success(session(60, at: bench.box.now)))
        let model = self.model(bench, probe: { _ in "/mock/claude" })
        await model.probeClaude(customPath: nil).value
        let read = await until { bench.claude.state == .yellow }
        check(read && model.claudeVisible && bench.defaults.object(forKey: "claudeEnabled") == nil, "the automatic search switches Claude on without saving that")
        model.setClaudeEnabled(false)
        check(!model.claudeVisible && (bench.defaults.object(forKey: "claudeEnabled") as? Bool) == false, "the user's own choice is saved")
        model.stop()
    }

    // MARK: 2 · Token distribution of Claude

    private func distribution() {
        let ready = PanelScene.claude.model().claudeDistribution
        check(ready.total > 0 && ready.projects.count == 4 && ready.projects.last?.isOther == true && ready.tasks.isEmpty, "Claude by project, the tail folded together")
        check(ready.projects.first?.title == "Looppix Meter" && ready.projects.reduce(0) { $0 + $1.tokens } == ready.total, "shares add up to the whole")
        check(PanelScene.recordsQuiet.model().claudeDistribution.message == "近 7 天没有用量", "nothing in seven days")
        check(PanelScene.recordsNone.model().claudeDistribution.message == "没有找到 Claude Code 记录", "no records")
        check(PanelScene.recordsUnreadable.model().claudeDistribution.message == "Claude Code 记录暂时读不到", "unreadable records")
        check(PanelScene.recordsPartial.model().statusNote(.claude).contains("只统计了已知用量"), "missing records are named")
        check(PanelScene.partly.model().quotaPartlyRead(.claude), "a partly read quota is named")
        check(PanelScene.codexPartial.model().statusNote(.codex).contains("只统计了已知用量"), "incomplete Codex records are named in the panel")
    }

    // MARK: 6 · Usage analysis

    private func analysis() {
        let analysis = UsageAnalysisModel.sample()
        // From the panel: the project counts at once, before any record was read.
        analysis.open(.claude, project: "/Projects/内部工具")
        check(analysis.tool == .claude && analysis.selectedProject == "/Projects/内部工具" && analysis.days == 7, "the first click already selects the project")
        let usage = ClaudeUsageState.sample()
        func page(_ days: Int) -> ClaudeAnalysis {
            ClaudeAnalysis(usage: usage, enabled: true, gap: usage.gap(days: days), days: days, project: analysis.selectedProject)
        }
        check(page(7).shownProject == "/Projects/内部工具" && page(7).idleProject == nil && page(7).days.count == 7, "seven days of one project")
        check(page(7).days.first?.title.hasPrefix("今天 · ") == true && page(7).projects.count == 5, "newest day first, all projects stay listed")
        analysis.days = 30
        check(analysis.selectedProject == "/Projects/内部工具", "another range keeps the project")

        let folder = "/Users/sample/.claude"
        analysis.checkClaudeProject(usage, folder: folder)
        check(analysis.selectedProject != nil, "a known project stays")
        analysis.selectedProject = "/Projects/旧项目"
        check(page(7).idleProject == "/Projects/旧项目" && page(7).gap == ProjectChoice.nothing, "a project without usage is kept and says so")
        analysis.checkClaudeProject(ClaudeUsageState(result: ClaudeUsageResult(rows: usage.result!.rows, unreadable: 1)), folder: folder)
        check(analysis.selectedProject != nil, "unreadable files are no proof that a project is gone")
        analysis.checkClaudeProject(ClaudeUsageState(busy: true), folder: folder)
        check(analysis.selectedProject != nil, "neither is a scan that still runs")
        analysis.checkClaudeProject(usage, folder: folder)
        check(analysis.selectedProject == nil, "gone from complete records means gone")
        analysis.selectedProject = "/Projects/内部工具"
        analysis.checkClaudeProject(usage, folder: "/Users/sample/other")
        check(analysis.selectedProject == nil, "another folder is another set of projects")

        // One folder written in two ways is one project everywhere.
        let today = Calendar.current.startOfDay(for: Date())
        let spellings: [(String, Int64)] = [("/demo/a", 10), ("/Demo/a/", 20)]
        let rows = spellings.map { ClaudeProjectDay(day: today, project: $0.0, tokens: ClaudeTokens(output: $0.1), messages: 1) }
        let twice = ClaudeUsageState(result: ClaudeUsageResult(rows: rows), indexedAt: Date())
        for path in ["/demo/a", "/Demo/a/", "/DEMO/A"] {
            let one = ClaudeAnalysis(usage: twice, enabled: true, gap: nil, days: 7, project: path)
            check(one.projects.count == 1 && one.projects.first?.tokens == 30 && one.summary.hasPrefix("30 Token") && one.idleProject == nil
                  && one.shownProject == one.projects.first?.id, "the list and the opened project agree: \(path)")
            analysis.checkClaudeProject(twice, folder: folder)
            analysis.selectedProject = path
            analysis.checkClaudeProject(twice, folder: folder + "/")
            check(analysis.selectedProject == path, "neither the spelling of the project nor of the source drops the choice: \(path)")
        }

        analysis.tool = .codex
        analysis.selectedProject = "/Projects/旧项目"
        check(analysis.idleProject == "/Projects/旧项目" && analysis.emptyText == ProjectChoice.nothing, "Codex keeps an idle project too")
        analysis.unreadableFiles = 1
        analysis.checkCodexProject()
        check(analysis.selectedProject != nil, "not while files cannot be read")
        analysis.unreadableFiles = 0
        analysis.checkCodexProject()
        check(analysis.selectedProject == nil, "complete records decide for Codex as well")
        analysis.selectedProject = "/Projects/品牌官网"
        analysis.tool = .claude
        check(analysis.selectedProject == nil, "the project belongs to its tool")
        let binding = ProjectChoice.binding(analysis, shown: nil)
        check(binding.wrappedValue == ProjectChoice.all, "all projects is the first row")
        binding.wrappedValue = ProjectChoice.tag("/Projects/内部工具")
        check(analysis.selectedProject == "/Projects/内部工具", "the list sets the project")
        check(TaskUsageSummary.projectName("/") == "磁盘根目录", "the root folder has a name: \(TaskUsageSummary.projectName("/"))")
    }

    // MARK: 7 · Weekly picture

    private func names(in png: Data) -> [String] {
        let bytes = [UInt8](png)
        var at = 8, found: [String] = []
        while at + 12 <= bytes.count {
            var length = 0
            for index in 0..<4 { length = length << 8 | Int(bytes[at + index]) }
            found.append(String(decoding: bytes[(at + 4)..<(at + 8)], as: UTF8.self))
            at += 12 + length
        }
        return found
    }
    private func weekly() {
        let outlet = FakeOutlet()
        let share = WeeklyScene.all.model(dark: false, outlet: outlet)
        check(share.shown == .all && share.usable.count == 3 && share.report?.sourceName == "Claude 和 Codex", "both tools together by default")
        check(share.hideNames && share.report?.projectNamesShown == false && share.report?.projects.contains { $0.label.contains("Looppix") } == false, "names are hidden by default")
        check(share.picture?.width == 1080 && share.picture?.height == 1350, "the picture always has the same size")
        share.copy()
        let kept: Set<String> = ["IHDR", "PLTE", "sRGB", "IDAT", "IEND"]
        let parts = outlet.copied.first.map { names(in: $0) } ?? []
        check(outlet.copied.count == 1 && share.status == "已复制" && parts.first == "IHDR" && parts.last == "IEND" && Set(parts).isSubset(of: kept), "the copied PNG carries nothing but the picture: \(parts)")
        share.save()
        check(outlet.saved.count == 1 && outlet.saved.first?.1.hasPrefix("looppix-claude-codex-weekly-") == true && share.status == "已保存", "saved under a neutral name")
        outlet.cancelled = true
        share.save()
        check(outlet.saved.count == 1 && share.status.isEmpty && !share.failed, "a closed dialog is no failure")
        outlet.cancelled = false
        outlet.failure = CocoaError(.fileWriteNoPermission)
        share.save()
        check(share.failed && share.status == "没有权限写到这里，请换个位置", "the reason of a failed save")
        share.copy()
        check(share.failed && share.status == "没能复制，请重试", "a failed copy is said")

        share.setHidden(false)
        check(share.report?.projects.contains { $0.label == "Looppix Meter" } == true, "names on request")
        share.choose(.codex)
        check(share.report?.sources == [.codex] && share.report?.taskCount == 6, "Codex alone, with its tasks")
        share.choose(.claude)
        check(share.report?.sources == [.claude] && share.report?.taskCount == nil, "Claude alone, without a made-up number of tasks")
        share.reset()
        share.update(WeeklyScene.all.records(), dark: true)
        check(share.hideNames && share.shown == .all && share.pictureDark && share.status.isEmpty, "every opening starts over")
        check(WeeklyScene.incomplete.model(dark: false).hint.contains("只统计了已知用量"), "incomplete records are named")
        let single = WeeklyScene.sparse.model(dark: false)
        check(single.shown == .claude && single.reason(.codex)?.hasPrefix("Codex：") == true && single.reason(.all) != nil, "a source without figures says why")
        check(WeeklyScene.empty.model(dark: false).picture == nil && WeeklyScene.reading.model(dark: false).emptyText.contains("正在整理"), "no picture without figures")
        check(WeeklyPicture.clean(Data("not a picture".utf8)) == nil, "anything else is refused")

        // Closing the window, and Claude switched off or read from elsewhere, leave no names behind.
        let closed = WeeklyScene.all.model(dark: false)
        closed.setHidden(false)
        check(closed.picture != nil && closed.report?.projectNamesShown == true, "a picture with names")
        closed.reset()
        check(closed.picture == nil && closed.report == nil && closed.shown == nil && closed.usable.isEmpty && closed.records == WeeklyRecords() && closed.hideNames, "closing drops records, report and picture")
        closed.follow(claude: "/Users/sample/.claude")
        closed.update(WeeklyScene.all.records(), dark: false)
        check(closed.picture != nil && closed.report?.projectNamesShown == false, "the next opening starts without names")
        closed.follow(claude: "/Users/sample/.claude/")
        check(closed.picture != nil, "the same folder changes nothing")
        for source in [nil, "/Users/sample/other"] as [String?] {
            closed.follow(claude: source)
            check(closed.picture == nil && closed.report == nil && closed.records == WeeklyRecords(), "another source drops what was read before: \(source ?? "off")")
            closed.update(WeeklyScene.all.records(), dark: false)
        }

        let nowhere = WeeklyScene.all.model(dark: false)
        nowhere.copy()
        check(nowhere.failed, "without an outlet nothing leaves the window")
    }

    // MARK: 8 · Comparison

    private func comparison() async {
        let bench = self.bench(enabled: false)
        defer { bench.clean() }
        let line = Box(Date())
        let service = PurityService(checker: { _, _, at in
            _ = try? line.next()
            return (.ready, PurityResult(ip: "203.0.113.\(10 + line.count)", checkedAt: at, proxyCountryCode: "JP", provider: "示例宽带", networkType: "Residential",
                                         proxy: false, vpn: false, tor: false, hosting: false, compromised: false, warp: false))
        }, keyStore: MemoryPurityKeyStore(), clock: { line.now })
        let model = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false), purityService: service,
                               defaults: bench.defaults, allowAntigravityAutoStart: false)
        defer { model.stop() }
        await model.checkPurity()
        check(model.comparisonItems.count == 1 && !model.comparisonOpen, "a finished check is added, the list stays folded")
        await model.checkPurity()
        check(model.comparisonItems.count == 1, "a click within the wait adds nothing")
        line.advance(20)
        await model.checkPurity()
        check(model.comparisonItems.count == 2, "another exit is another line")
        model.toggleComparison()
        let first = model.comparisonItems[0]
        model.beginRename(first)
        model.endRename(save: true)
        check(model.comparison.items.allSatisfy { !$0.hasCustomName }, "unchanged text is no name of the user's own")
        model.beginRename(first); model.renameText = "家里"
        model.endRename(save: false)
        check(model.comparison.items.allSatisfy { !$0.hasCustomName }, "Esc keeps the old name")
        model.beginRename(first); model.renameText = "家里"
        model.panelClosed()
        check(model.comparisonItems.contains { $0.displayName == "家里" } && model.renamingID == nil, "leaving the panel saves the name")
        model.removeComparison(first.id)
        check(model.comparisonItems.count == 1, "one line removed")
        model.clearComparison()
        check(model.comparisonItems.isEmpty, "all lines removed")

        let open = CompareScene.open.model()
        var spoken = open.comparisonItems.map { CompareText.spoken($0) + CompareText.sites($0) + CompareText.result($0) + $0.displayName }
        spoken.append(CompareText.summary(open.comparisonItems, open: false))
        check(open.comparisonItems.count == 5 && !spoken.contains { $0.contains("203.0") }, "no exit address, not even masked, on screen or read out")
        check(open.comparisonItems.filter(\.isCleanest).count == 1 && CompareText.best(open.comparisonItems)?.isCleanest == true, "one line is the cleanest")
        check(!CompareScene.folded.model().comparisonOpen, "folded at first")
    }

    // MARK: 9 · Settings

    private func settings() {
        let model = PanelScene.claude.model()
        model.settingsOpened(fromPanel: true)
        check(model.settingsFromPanel && model.settingsOpenings == 1 && model.settingsReveal == .top && model.openAdvanced.isEmpty, "settings open at the top with everything folded")
        model.settingsReveal = nil
        UpdateScene.available.apply(to: model)
        model.settingsOpened(fromPanel: true)
        check(model.settingsReveal == .top && model.updateNotice != nil, "a new version does not move the page, it only adds a line on top")
        model.showSettings(at: .claude)
        model.settingsOpened(fromPanel: false)
        check(model.settingsReveal == .claude && model.openAdvanced.contains(.claude), "a link leads to its own group")

        let gone = PanelScene.missing.model()
        gone.settingsOpened(fromPanel: false)
        check(gone.openAdvanced.contains(.claude) && gone.claudeProgramProblem?.contains("恢复自动查找") == true, "trouble unfolds the choices")
        gone.openAdvanced = []
        gone.settingsOpened(fromPanel: false)
        check(!gone.openAdvanced.contains(.claude), "once folded by the user they stay folded")

        gone.claudeProgramValid = { _ in false }
        let before = gone.claudePath
        gone.setClaudePath("/nowhere/claude")
        check(gone.claudePath == before && gone.claudePathError?.contains("设置没有改") == true, "an unusable program changes nothing")
        gone.claudeFolderValid = { _ in false }
        gone.setClaudeFolder("/nowhere")
        check(gone.claudeFolder == nil && gone.claudeFolderError?.contains("设置没有改") == true, "an unusable folder changes nothing")
        check(PanelScene.paused.model().claudeStatusText.contains("已暂停自动读取。"), "the pause is explained in the settings")
        check(!AboutText.text.contains("一定不消耗") && AboutText.text.contains("Anthropic"), "no promise about costs")
        model.textSizeRaw = MeterTextSize.extraLarge.rawValue
        check(model.scaled(10) == 13, "one text size for all windows")
    }

    // Drawing the settings only reads the last answer. The disk is asked once per opening and never on the main thread.
    private func folder() async {
        let bench = self.bench()
        defer { bench.clean() }
        let model = self.model(bench)
        defer { model.stop() }
        let asked = Box(Date())
        model.claudeFolder = "/nowhere/claude"
        // Says "usable" only on the main thread, where it must not be called from the settings.
        model.claudeFolderValid = { _ in _ = try? asked.next(); return Thread.isMainThread }
        for _ in 0..<20 { _ = model.claudeFolderProblem; _ = model.hasTrouble(.claude) }
        check(asked.count == 0 && model.claudeFolderProblem == nil, "drawing asks no disk")
        model.settingsOpened(fromPanel: false)
        let told = await until { !model.claudeFolderUsable }
        for _ in 0..<20 { _ = model.claudeFolderProblem; _ = model.hasTrouble(.claude) }
        check(told && asked.count == 1, "one look per opening, in the background: \(asked.count)")
        check(model.claudeFolderProblem?.contains("恢复默认位置") == true && model.openAdvanced.contains(.claude), "a folder that is gone is said and unfolds the choices")
        model.setClaudeFolder(nil)
        check(model.claudeFolder == nil && model.claudeFolderProblem == nil, "back to the default place")
    }

    private func previewKey() async {
        let model = PanelScene.claude.model()
        let before = model.purityKeyState
        let form = PurityKeyForm(model: model)
        form.input = "sample-key"
        await form.save()
        await form.clear()
        check(form.notice == nil && form.input == "sample-key" && model.purityKeyState == before, "a preview takes no key and claims no saving")
    }

    private func paths() {
        let home = NSHomeDirectory()
        let day = Calendar.current.startOfDay(for: Date())
        let row = ClaudeProjectDay(day: day, project: home + "/demo", tokens: ClaudeTokens(output: 10), messages: 1)
        let claude = UsageDistribution.make(claude: ClaudeUsageState(result: ClaudeUsageResult(rows: [row])), gap: nil, now: Date())
        check(claude.projects.first?.help.hasPrefix("~/demo\n") == true && claude.projects.first?.id == row.project, "the tooltip shortens the home folder, the choice keeps the whole path")
        let task = SettledTask(id: "t", conversationID: "c", project: home + "/demo", startedAt: Date(), completedAt: Date(), tokens: TokenTally(input: 10),
                               instruction: TaskInstruction("请检查 " + home + "/demo/a.txt 的内容"))
        let codex = UsageDistribution.make(tasks: [task], titles: [:], now: Date(), fileCount: 1)
        let help = (codex.projects + codex.tasks).map(\.help).joined()
        check(help.contains("~/demo") && !help.contains(home), "nor does an instruction in a tooltip name it")
    }

    // MARK: 11 · Quitting

    private func quitting() async {
        let entered = Box(Date()), release = DispatchSemaphore(value: 0)
        let suite = self.bench(enabled: false)
        defer { suite.clean() }
        let stuck = ClaudeService(resolver: { "/mock/claude" }, fetcher: { _, _ in
            _ = try? entered.next()
            // Ignores that it was told to stop.
            _ = release.wait(timeout: .now() + 6)
            throw AntigravityReaderError.cancelled
        }, pauseStore: ClaudePauseStore(directory: suite.folder))
        let model = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false),
                               purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()), claudeService: stuck, defaults: suite.defaults, allowAntigravityAutoStart: false)
        _ = stuck.refresh(manual: true)
        _ = await until { entered.count == 1 }
        var ticks = 0
        let ticking = Task { @MainActor in
            while !Task.isCancelled { ticks += 1; try? await Task.sleep(nanoseconds: 10_000_000) }
        }
        let start = Date()
        await model.shutDown(limit: 0.5)
        let took = Date().timeIntervalSince(start)
        ticking.cancel()
        release.signal()
        check(took < 1.5, "quitting has an end even if a program hangs: \(took)")
        check(ticks > 5, "the main thread stays free while quitting waits")
        model.refreshAll(manual: true)
        await settle()
        check(entered.count == 1, "nothing starts again after quitting")

        let quick = Date()
        await ExitWait.run([{ }, { }], limit: 5)
        check(Date().timeIntervalSince(quick) < 1, "nothing to wait for, no waiting")
    }

    private func blockedPauseWrite() async {
        let suite = bench()
        defer { suite.clean() }
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let store = ClaudePauseStore(directory: suite.folder) { data, url in
            if (try JSONDecoder().decode([String: Bool].self, from: data))["paused"] == true {
                entered.signal()
                _ = release.wait(timeout: .now() + 5)
            }
            try ClaudeStorage.write(data, to: url)
        }
        let time = suite.box
        let service = ClaudeService(resolver: { "/mock" }, fetcher: { _, _ in try time.next() },
                                    clock: { time.now }, pauseStore: store)
        let model = MeterModel(executableResolver: { nil }, antigravityService: AntigravityService(demo: nil, enabled: false),
                               purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()),
                               claudeService: service, defaults: suite.defaults, allowAntigravityAutoStart: false)
        time.queue(.failure(.paused))
        let start = Date()
        await service.refresh()?.value
        let blocked = await until { entered.wait(timeout: .now()) == .success }
        service.retryPauseSave()
        check(blocked && service.status.state == .paused && store.paused && service.refresh() == nil,
              "a blocked write cannot delay the pause or allow a new automatic read")
        time.advance(60)
        time.queue(.success(session(90, at: time.now)))
        await service.refresh(manual: true)?.value
        check(!store.paused && store.pendingWrite && !service.paused, "manual recovery takes effect before either write finishes")
        var replies = 0, ticks = 0
        let deadline = DispatchTime.now() + .milliseconds(300)
        let reply = ExitWait.Reply(deadline: deadline) { replies += 1 }
        let ticker = Task { @MainActor in
            while !Task.isCancelled { ticks += 1; try? await Task.sleep(nanoseconds: 10_000_000) }
        }
        await model.shutDown(until: deadline)
        ticker.cancel()
        reply.finish()
        release.signal()
        check(ticks > 5 && Date().timeIntervalSince(start) < 2, "disk stall leaves the main thread free and quit bounded")
        await service.stopAndWait()
        await settle()
        check(!store.pendingWrite && !ClaudePauseStore(directory: suite.folder).paused, "last queued pause value wins")
        check(replies == 1, "timeout and cleanup give just one reply")
        var early = 0
        let quick = ExitWait.Reply(deadline: .now() + .milliseconds(20)) { early += 1 }
        quick.finish()
        await settle()
        check(early == 1, "a deadline after successful cleanup gives no second reply")
    }

    private func codexExit() async {
        let suite = bench(enabled: false)
        defer { suite.clean() }
        let exe = suite.folder.appendingPathComponent("mock")
        let ready = suite.folder.appendingPathComponent("mock.ready")
        let fm = FileManager.default
        func install(_ script: String) throws {
            try ("#!/bin/sh\n" + script).write(to: exe, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        }
        func pid() -> Int32 {
            let text = (try? String(contentsOf: ready, encoding: .utf8)) ?? ""
            return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        }
        do {
            try install("trap '' TERM\necho $$ > \"$0.ready\"\nexec /bin/sleep 10\n")
            let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
            let reader = CodexRPC(afterSpawn: { _ in
                entered.signal()
                _ = release.wait(timeout: .now() + 5)
            })
            let reading = Task.detached { () -> ReaderError? in
                do { _ = try reader.fetch(path: exe.path); return nil }
                catch { return error as? ReaderError }
            }
            let launched = await until { entered.wait(timeout: .now()) == .success }
            let running = await until { pid() > 0 }
            let first = pid()
            let start = Date()
            reader.cancel()
            let took = Date().timeIntervalSince(start)
            release.signal()
            let error = await reading.value
            check(launched && running && took < 0.5 && error == .cancelled, "cancel while launch is stalled returns at once")
            check(first > 0 && kill(first, 0) != 0, "a cancelled launch reaps its group before returning")
            try fm.removeItem(at: ready)

            try install("trap '' TERM\n/bin/sleep 10 &\necho $! > \"$0.ready\"\nexit 0\n")
            let parent = await Task.detached { () -> ReaderError? in
                do { _ = try CodexRPC().fetch(path: exe.path, timeout: 3); return nil }
                catch { return error as? ReaderError }
            }.value
            let child = pid()
            let gone = await until { child > 0 && kill(child, 0) != 0 }
            check(parent == .processExited && gone, "a wrapper exiting first cannot leave a child holding the pipe")

            try fm.removeItem(at: ready)
            try install("trap '' TERM\nread -r init\necho $$ > \"$0.ready\"\nexec /bin/sleep 10\n")
            let model = MeterModel(executableResolver: { exe.path }, antigravityService: AntigravityService(demo: nil, enabled: false),
                                   purityService: PurityService(demo: nil, keyStore: MemoryPurityKeyStore()),
                                   defaults: suite.defaults, allowAntigravityAutoStart: false)
            model.refresh()
            let started = await until { pid() > 0 }
            let old = pid()
            model.reconnect()
            model.reconnect()
            await model.shutDown()
            check(started && old > 0 && kill(old, 0) != 0 && pid() == old, "quit joins the old TERM-ignoring reader before returning")
        } catch { check(false, "mock Codex shutdown checks failed: \(error)") }
    }
}
