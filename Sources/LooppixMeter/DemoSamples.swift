import Foundation
import MeterCore

// Invented numbers for previews and checks. 203.0.113.0/24 is reserved for documentation.
extension UsageSnapshot {
    static func sampleAntigravity(now: Date = Date()) -> UsageSnapshot {
        let gemini = "Gemini Models", other = "Claude and GPT models"
        return UsageSnapshot(windows: [
            QuotaWindow(id: "gemini-weekly", bucket: gemini, label: gemini, remaining: 88, durationMinutes: 10080, resetsAt: now.addingTimeInterval(432_000)),
            QuotaWindow(id: "gemini-5h", bucket: gemini, label: gemini, remaining: 100, durationMinutes: 300, resetsAt: nil),
            QuotaWindow(id: "3p-weekly", bucket: other, label: other, remaining: 61.5, durationMinutes: 10080, resetsAt: now.addingTimeInterval(345_600)),
            QuotaWindow(id: "3p-5h", bucket: other, label: other, remaining: 46, durationMinutes: 300, resetsAt: now.addingTimeInterval(7200))
        ], fetchedAt: now)
    }
}

extension UsageSnapshot {
    static func sampleClaude(now: Date = Date(), groups: Bool = false, incomplete: Bool = false) -> UsageSnapshot {
        func week(_ group: String, _ remaining: Double) -> QuotaWindow {
            QuotaWindow(id: "claude:week:" + group, bucket: group, label: group, remaining: remaining, durationMinutes: 10080, resetsAt: now.addingTimeInterval(388_800))
        }
        var windows = [
            QuotaWindow(id: "claude:session", bucket: "Claude", label: "Claude", remaining: 38, durationMinutes: 300, resetsAt: now.addingTimeInterval(9_000)),
            week("all models", 88)
        ]
        if groups { windows += [week("Opus only", 64), week("Sonnet only", 91)] }
        return UsageSnapshot(windows: windows, fetchedAt: now, incomplete: incomplete)
    }
}

extension ClaudeUsageState {
    // More than two weeks, so that the weekly report has something to compare with.
    static func sample(now: Date = Date(), days: Int = 16, skipped: Int = 0) -> ClaudeUsageState {
        let projects: [(String, Int64)] = [
            ("/Projects/Looppix Meter", 41), (I18n.t("mac.demo.tools"), 26), (I18n.t("mac.demo.site"), 17),
            (I18n.t("mac.demo.long"), 9), (I18n.t("mac.demo.docs"), 7)
        ]
        let weights: [Int64] = [60, 100, 45, 80, 30, 70, 55]
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        var rows: [ClaudeProjectDay] = []
        for back in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            for (project, share) in projects {
                let part = weights[back % 7] * share * (back < 7 ? 1_200 : 1_000)
                let tokens = ClaudeTokens(uncached: part, cacheCreation: part * 2, cacheRead: part * 16, output: part)
                rows.append(ClaudeProjectDay(day: day, project: project, tokens: tokens, messages: Int(share) + back))
            }
        }
        return ClaudeUsageState(result: ClaudeUsageResult(rows: rows, files: 12, skipped: skipped), indexedAt: now)
    }
}

extension PurityResult {
    static func sample(_ grade: PurityGrade, now: Date = Date()) -> PurityResult {
        var sample = PurityResult(ip: "203.0.113.24", checkedAt: now, proxyCountryCode: "JP",
                                  region: "Tokyo", city: "Tokyo", provider: I18n.t("demo.isp.broadband"), networkType: "Residential",
                                  proxy: false, vpn: false, tor: false, hosting: false, compromised: false, warp: false)
        switch grade {
        case .aPlus: break
        case .a: sample.warp = true
        case .b: sample.hosting = true
        case .c: sample.vpn = true
        case .d: sample.vpn = true; sample.hosting = true
        case .f: sample.tor = true; sample.vpn = true; sample.hosting = true
        case .unknown: sample.tor = nil
        }
        return sample.withSites()
    }
    // One clean line in the given country, unless a flag says otherwise.
    static func sample(country: String, region: String?, city: String?, network: String = "Residential", vpn: Bool = false, hosting: Bool = false) -> PurityResult {
        PurityResult(ip: "203.0.113.24", checkedAt: Date(), proxyCountryCode: country, region: region, city: city,
                     provider: hosting ? I18n.t("demo.isp.host") : I18n.t("demo.isp.broadband"), networkType: network,
                     proxy: false, vpn: vpn, tor: false, hosting: hosting, compromised: false, warp: false)
    }
    // Sites listed in silent never answered; seen replaces the country they report. Follows the rules of a real check.
    func withSites(silent: Set<Int> = [], seen: String? = nil) -> PurityResult {
        let code = seen ?? countryCode
        let status: PuritySiteStatus = PurityEvaluator.supported(code) == false ? .unsupported : .same
        var filled = self
        filled.sites = PurityClient.targets.enumerated().map { index, target in
            if silent.contains(index) { return PuritySite(name: target.name, latencyMs: nil, countryCode: nil, status: .silent, targetIndex: index) }
            return PuritySite(name: target.name, latencyMs: 65 + index * 10, countryCode: code, status: status, sameExit: true, targetIndex: index)
        }
        return PurityEvaluator.checkPlace(filled)
    }
}

// The purity page in every state worth looking at, for the preview images and the checks.
enum PurityScene: String, CaseIterable {
    case idle, city
    case longCity = "long-city"
    case mismatch, unsupported
    case needsKey = "needs-key"
    case checking, partial, silent, previous, offline

    @MainActor func model() -> MeterModel {
        let newYork = PurityResult.sample(country: "US", region: "New York", city: "New York")
        switch self {
        case .idle: return MeterModel.demo(purity: nil)
        case .city: return MeterModel.demo(purity: newYork.withSites())
        case .longCity:
            // One of the longest place names there is, in a single word.
            let village = "Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch"
            return MeterModel.demo(purity: PurityResult.sample(country: "GB", region: "Wales", city: village).withSites())
        case .mismatch:
            // The sites see another country than proxycheck, so its city is not shown.
            return MeterModel.demo(purity: newYork.withSites(seen: "DE"))
        case .unsupported:
            return MeterModel.demo(purity: PurityResult.sample(country: "HK", region: nil, city: nil, network: "Hosting", vpn: true, hosting: true).withSites())
        case .needsKey:
            let unmarked = PurityResult(ip: "203.0.113.61", checkedAt: Date(), proxyCountryCode: "US", warp: false)
            return MeterModel.demo(purity: unmarked.withSites(), state: .needsKey)
        case .checking: return MeterModel.demo(purity: PurityResult.sample(.a), progress: PurityScene.halfway)
        case .partial: return MeterModel.demo(purity: PurityResult.sample(.c).withSites(silent: [3, 5]))
        case .silent:
            let none = PurityResult(ip: nil, checkedAt: Date(), exitCount: 0)
            return MeterModel.demo(purity: none.withSites(silent: [0, 1, 2, 3, 4, 5]))
        case .previous: return MeterModel.demo(purity: PurityResult.sample(.a), previous: true)
        case .offline: return MeterModel.demo(purity: PurityResult.sample(.a), state: .offline, previous: true)
        }
    }
    static var halfway: [PurityStep] {
        PurityClient.targets.enumerated().map { index, target in
            switch index {
            case 0, 4: return PurityStep(name: target.name, state: .answered, latencyMs: 65 + index * 10, countryCode: "JP", targetIndex: index)
            case 3: return PurityStep(name: target.name, state: .silent, targetIndex: index)
            default: return PurityStep(name: target.name, targetIndex: index)
            }
        }
    }
}

// The software update group in every state, for --update, the preview images and the checks.
enum UpdateScene: String, CaseIterable {
    case available, long, later, current, failed, checking, cancelled, disabled

    @MainActor func apply(to model: MeterModel) {
        model.expandUpdate()
        model.previewUpdateNotes = nil
        switch self {
        case .available: model.updates.simulate(.available)
        case .long:
            let lines = (1...24).map { I18n.f("mac.demo.notes", ["n": $0]) }
            // Must stay plain text: neither bold nor a link.
            model.previewUpdateNotes = I18n.t("mac.demo.literal") + lines.joined(separator: "\n")
            model.updates.simulate(.available)
        case .later:
            model.updates.simulate(.available)
            model.collapseUpdate()
        case .current: model.updates.simulate(.current)
        case .failed: model.updates.simulate(.failed)
        case .checking: model.updates.simulate(.checking)
        case .cancelled: model.updates.simulate(.cancelled)
        case .disabled: model.updates.simulate(.disabled)
        }
    }
}

extension MeterModel {
    // Preview only: simulated quota and purity, no agy, no network, no Keychain.
    static func demo(
        purity: PurityResult? = PurityResult.sample(.c), state: PurityState? = nil,
        previous: Bool = false, progress: [PurityStep]? = nil, claude: ClaudeService? = nil, antigravity: AntigravityService? = nil
    ) -> MeterModel {
        MeterModel(
            antigravityService: antigravity ?? AntigravityService(demo: UsageSnapshot.sampleAntigravity()),
            purityService: PurityService(demo: purity, demoState: state, demoPrevious: previous, demoProgress: progress),
            purityKeyStore: MemoryPurityKeyStore(),
            claudeService: claude,
            preview: true
        )
    }
}

// The panel with Claude in it and everything else that came with three tools.
enum PanelScene: String, CaseIterable {
    case claude, codex
    case groups = "claude-groups", paused = "claude-paused", login = "claude-login", missing = "claude-missing"
    case unavailable = "claude-unavailable", stale = "claude-stale", incomplete = "claude-incomplete", partly = "claude-partly"
    case loading = "claude-loading", offline = "claude-offline"
    case recordsPartial = "claude-records-partial", recordsNone = "claude-records-none", recordsQuiet = "claude-records-quiet"
    case recordsBusy = "claude-records-busy", recordsUnreadable = "claude-records-unreadable"
    case forecast, forecastShort = "forecast-short", cooldown
    case codexPartial = "codex-partial", nothing = "nothing-found", searching

    @MainActor func model() -> MeterModel {
        let now = Date()
        var quota: UsageSnapshot? = UsageSnapshot.sampleClaude(now: now), state: MeterState?
        var records = ClaudeUsageState.sample(now: now)
        switch self {
        case .groups: quota = UsageSnapshot.sampleClaude(now: now, groups: true)
        case .paused: quota = nil; state = .paused
        case .login: quota = nil; state = .login
        case .missing: quota = nil; state = .missing
        case .unavailable: state = .unavailable
        case .stale: quota = UsageSnapshot.sampleClaude(now: now.addingTimeInterval(-3600)); state = .stale
        case .incomplete:
            quota = UsageSnapshot(windows: Array(UsageSnapshot.sampleClaude(now: now).windows.prefix(1)), fetchedAt: now, incomplete: true)
            state = .incomplete
        case .partly: quota = UsageSnapshot.sampleClaude(now: now, incomplete: true); state = .yellow
        case .loading: quota = nil; state = .loading; records = ClaudeUsageState(busy: true)
        case .offline: state = .offline
        case .recordsPartial: records = ClaudeUsageState.sample(now: now, skipped: 2)
        case .recordsNone: records = ClaudeUsageState(result: ClaudeUsageResult(rows: []), indexedAt: now)
        case .recordsQuiet: records = PanelScene.quiet(now)
        case .recordsBusy: records = ClaudeUsageState(busy: true)
        case .recordsUnreadable: records = ClaudeUsageState(result: ClaudeUsageResult(rows: [], unreadable: 1), indexedAt: now)
        case .nothing, .searching:
            return PanelScene.empty(searching: self == .searching)
        default: break
        }
        let model = MeterModel.demo(claude: ClaudeService(demo: quota, enabled: true, state: state))
        model.applyPreview(.green)
        model.claudeUsage = records
        // Only with a path of its own does a program that is gone keep its page.
        if self == .missing { model.claudePath = I18n.t("mac.demo.binary") }
        switch self {
        case .codex: model.selectTool(.codex)
        case .codexPartial: model.usageDistribution.partial = true; model.selectTool(.codex)
        case .cooldown: model.previewWait = 12; model.selectTool(.claude)
        case .forecast, .forecastShort:
            model.previewEstimates["claude|claude:session"] = QuotaEstimate(sampledAt: now, runsOutAt: now.addingTimeInterval(4_800), percentPerMinute: 0.475)
            if self == .forecastShort { model.textSizeRaw = MeterTextSize.extraLarge.rawValue }
            model.selectTool(.claude)
        default: model.selectTool(.claude)
        }
        return model
    }
    // Something from last month, nothing in the last seven days.
    private static func quiet(_ now: Date) -> ClaudeUsageState {
        let day = Calendar.current.date(byAdding: .day, value: -20, to: Calendar.current.startOfDay(for: now)) ?? now
        let row = ClaudeProjectDay(day: day, project: I18n.t("mac.demo.docs"), tokens: ClaudeTokens(uncached: 1_000, output: 500), messages: 3)
        return ClaudeUsageState(result: ClaudeUsageResult(rows: [row], files: 1), indexedAt: now)
    }
    @MainActor private static func empty(searching: Bool) -> MeterModel {
        let model = MeterModel.demo(antigravity: AntigravityService(demo: nil, enabled: false))
        model.applyPreview(.missing)
        model.applyPreviewSettings(searching: searching)
        return model
    }
}

// "本次检测对比" below the purity page.
enum CompareScene: String, CaseIterable {
    case folded, open, rename, one

    @MainActor func model() -> MeterModel {
        let model = MeterModel.demo(purity: PurityResult.sample(.aPlus))
        model.applyPreview(.green)
        let lines = CompareScene.lines()
        let shown = self == .one ? Array(lines.prefix(1)) : lines
        for line in shown { model.comparison.record(line) }
        if self != .one, let second = model.comparison.items.dropFirst().first { model.comparison.rename(second.id, name: I18n.t("mac.demo.route")) }
        model.comparisonItems = model.comparison.items
        model.comparisonOpen = self == .open || self == .rename
        if self == .rename, let first = model.comparisonItems.first { model.beginRename(first) }
        model.openPurityPage()
        return model
    }
    static func lines(now: Date = Date()) -> [PurityResult] {
        func line(_ last: Int, _ country: String, _ region: String?, _ city: String?, vpn: Bool = false, hosting: Bool = false) -> PurityResult {
            PurityResult(ip: "203.0.113.\(last)", checkedAt: now, proxyCountryCode: country, region: region, city: city,
                         provider: hosting ? I18n.t("demo.isp.host") : I18n.t("demo.isp.broadband"), networkType: hosting ? "Hosting" : "Residential",
                         proxy: false, vpn: vpn, tor: false, hosting: hosting, compromised: false, warp: false)
        }
        return [
            line(11, "JP", "Tokyo", "Tokyo").withSites(),
            line(12, "US", "New York", "New York", hosting: true).withSites(silent: [3]),
            line(13, "SG", nil, nil, vpn: true, hosting: true).withSites(),
            line(14, "HK", nil, nil, vpn: true).withSites(),
            line(15, "DE", nil, nil, vpn: true).withSites()
        ]
    }
}

// The weekly picture and its window. The outlet stays empty: nothing is copied or written.
enum WeeklyScene: String, CaseIterable {
    case all, claude, codex, named, incomplete, sparse, empty, reading

    @MainActor func model(dark: Bool, outlet: WeeklyOutlet? = nil) -> WeeklyShareModel {
        let share = WeeklyShareModel(outlet: outlet)
        share.update(records(), dark: dark)
        switch self {
        case .claude: share.choose(.claude)
        case .codex: share.choose(.codex)
        case .named: share.setHidden(false)
        default: break
        }
        return share
    }
    @MainActor func records(now: Date = Date()) -> WeeklyRecords {
        var records = WeeklyRecords()
        if self == .reading {
            records.claudeEnabled = true
            records.claudeGap = ClaudeUsageState(busy: true).gap(days: 7, now: now)
            return records
        }
        records.indexed = true
        let usage = self == .empty ? ClaudeUsageState(result: ClaudeUsageResult(rows: []), indexedAt: now)
            : ClaudeUsageState.sample(now: now, days: self == .sparse ? 1 : 16, skipped: self == .incomplete ? 2 : 0)
        records.claude = usage.result
        records.claudeEnabled = true
        records.claudeGap = usage.gap(days: 7, now: now)
        if self != .empty && self != .sparse {
            records.tasks = UsageAnalysisModel.sample().tasks
            records.files = 3
        }
        return records
    }
}
