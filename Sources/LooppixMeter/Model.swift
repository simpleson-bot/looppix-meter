import AppKit
import Combine
import Foundation
import MeterCore
import ServiceManagement

@MainActor final class MeterModel: NSObject, ObservableObject {
    @Published var language = "system" {
        didSet {
            guard oldValue != language else { return }
            I18n.current = AppLanguage.resolve(language)
            if !isPreview { defaults.set(language, forKey: "language") }
            if claudePathError != nil { claudePathError = I18n.t("mac.path.badClaude") }
            if claudeFolderError != nil { claudeFolderError = I18n.t("mac.path.badFolder") }
            if antigravityPathError != nil { antigravityPathError = I18n.t("mac.path.badAgy") }
            if codexPathError != nil { codexPathError = I18n.t("mac.path.badCodex") }
            if loginError != nil { loginError = loginProblem }
            if settingError != nil { settingError = loginProblem }
            switch colorTarget {
            case .quota: ownedColorPanel?.title = I18n.t("mac.color.good")
            case .usage(let index): ownedColorPanel?.title = I18n.f("settings.appearance.tokenColorTitle", ["n": index + 1])
            }
            onLanguageChange?()
        }
    }
    var onLanguageChange: (() -> Void)?
    private var loginNeedsApproval = false
    private var loginProblem: String {
        loginNeedsApproval ? I18n.t("mac.login.allow") : I18n.t("mac.login.failed")
    }
    static func languageChoice(_ defaults: UserDefaults) -> String {
        guard let value = defaults.string(forKey: "language")?.trimmingCharacters(in: .whitespacesAndNewlines),
              let choice = AppLanguage(rawValue: value) else { return "system" }
        return choice.rawValue
    }

    @Published var usageGrouping: UsageGrouping = .projects
    @Published var usageDistribution: UsageDistribution = .loading
    @Published var snapshot: UsageSnapshot?
    @Published var state: MeterState = .loading
    @Published var isRefreshing = false
    @Published var resetDetailsVisible = false
    @Published var frostControlsVisible = false
    // The purity page replaces the quota page inside the same panel. None of these flags sends a request.
    @Published private(set) var purityPageVisible = false
    @Published private(set) var purityAddressVisible = false
    // Room below the menu bar. A purity page that is taller than this scrolls.
    @Published var panelRoom: CGFloat = .infinity
    // Settings opened in place of the panel: going back to it is no new opening and reads nothing.
    @Published var settingsFromPanel = false
    // Counts every opening of the settings window, which then starts at the top.
    @Published var settingsOpenings = 0
    // Where the settings window should scroll to instead. Cleared by the page once it is there.
    @Published var settingsReveal: SettingsGroup?
    @Published var openAdvanced: Set<QuotaToolId> = []
    // Tools whose trouble already unfolded their "高级" once; the user may fold it again.
    var troubleShown: Set<QuotaToolId> = []
    @Published var showPercentage: Bool = UserDefaults.standard.bool(forKey: "showPercentage") {
        didSet { if !isPreview { UserDefaults.standard.set(showPercentage, forKey: "showPercentage") }; onChange?() }
    }
    @Published var appearance: String = UserDefaults.standard.string(forKey: "appearance") ?? "system" {
        didSet {
            if !isPreview { UserDefaults.standard.set(appearance, forKey: "appearance") }
            if let panel = ownedColorPanel {
                // AppKit can send the existing action while reconfiguring its
                // shared color panel; only a user's edit should save a color.
                panel.setTarget(nil); panel.setAction(nil)
                panel.appearance = preferredAppearance
                panel.setTarget(self); panel.setAction(#selector(selectedColorChanged(_:)))
            }
            onChange?()
        }
    }
    var preferredAppearance: NSAppearance? {
        switch appearance {
        case "dark": return NSAppearance(named: .darkAqua)
        case "light": return NSAppearance(named: .aqua)
        default: return nil
        }
    }
    var usesDarkPalette: Bool {
        (preferredAppearance ?? NSApp?.effectiveAppearance)?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    @Published var textSizeRaw: String = UserDefaults.standard.string(forKey: "textSize") ?? "standard" {
        didSet { if !isPreview { UserDefaults.standard.set(textSizeRaw, forKey: "textSize") }; onChange?() }
    }
    var textSize: MeterTextSize { MeterTextSize(rawValue: textSizeRaw) ?? .standard }
    func scaled(_ size: CGFloat) -> CGFloat { size * textSize.scale }
    var panelWidth: CGFloat { MeterLayout.width }
    @Published var accentHex: String = UserDefaults.standard.string(forKey: "accentHex") ?? "#199A61" {
        didSet { if !isPreview { UserDefaults.standard.set(accentHex, forKey: "accentHex") }; onChange?() }
    }
    @Published var usagePaletteRaw: String = UserDefaults.standard.string(forKey: "usagePalette") ?? "green" {
        didSet { if !isPreview { UserDefaults.standard.set(usagePaletteRaw, forKey: "usagePalette") } }
    }
    @Published var usageCustomColors: [String] = UsagePalette.normalizedCustom(UserDefaults.standard.stringArray(forKey: "usageCustomColors") ?? []) {
        didSet { if !isPreview { UserDefaults.standard.set(UsagePalette.normalizedCustom(usageCustomColors), forKey: "usageCustomColors") } }
    }
    var usagePalette: UsageColorScheme { UsageColorScheme(rawValue: usagePaletteRaw) ?? .green }
    func setUsageColor(_ hex: String, index: Int) {
        guard (0..<4).contains(index), let color = AccentRGB(hex: hex) else { return }
        var colors = UsagePalette.normalizedCustom(usagePalette == .custom ? usageCustomColors : UsagePalette.colors(palette: usagePalette, dark: usesDarkPalette))
        colors[index] = color.hex
        usageCustomColors = colors; usagePaletteRaw = "custom"
    }
    func resetUsageColors() { usageCustomColors = UsagePalette.greenLight; usagePaletteRaw = "green" }
    @Published var backgroundRaw: String = UserDefaults.standard.string(forKey: "backgroundStyle") ?? "frosted" {
        didSet { if !isPreview { UserDefaults.standard.set(backgroundRaw, forKey: "backgroundStyle") }; onChange?() }
    }
    @Published var frostTransparency: Double = FrostTransparency.normalized(UserDefaults.standard.object(forKey: "frostTransparency") as? Double ?? FrostTransparency.defaultValue) {
        didSet {
            let value = FrostTransparency.normalized(frostTransparency)
            if value != frostTransparency { frostTransparency = value }
            if !isPreview { UserDefaults.standard.set(value, forKey: "frostTransparency") }
            // SwiftUI redraws the backdrop directly; dragging does not require
            // rebuilding the status icon or measuring/repositioning the panel.
        }
    }
    var accent: AccentRGB { AccentRGB(hex: accentHex) ?? AccentRGB(hex: "#199A61")! }
    var backgroundStyle: MeterBackgroundStyle { MeterBackgroundStyle(rawValue: backgroundRaw) ?? .solid }
    func interfaceColor(_ state: MeterState, dark: Bool) -> NSColor {
        guard state.isQuota else { return state.nsColor }
        let base = state == .green ? accent : AccentRGB(hex: state == .yellow ? "#F5B029" : "#F24A4F")!
        // Surface transparency must never recolor the status. Small status text
        // has its own stable backing; only the light/dark theme affects ink.
        let rgb = base.readable(dark: dark)
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
    func menuBarColor(_ state: MeterState) -> NSColor {
        guard state == .green else { return state.nsColor }
        return NSColor(srgbRed: accent.red, green: accent.green, blue: accent.blue, alpha: 1)
    }
    private enum ColorTarget { case quota, usage(Int) }
    private var colorTarget: ColorTarget = .quota
    private var ownedColorPanel: NSColorPanel?
    func chooseAccent() {
        colorTarget = .quota
        showColorPicker(title: I18n.t("mac.color.good"), color: menuBarColor(.green))
    }
    func beginUsageColorEdit(index: Int) -> NSColor? {
        guard (0..<4).contains(index) else { return nil }
        let colors = UsagePalette.colors(palette: usagePalette, dark: usesDarkPalette, custom: usageCustomColors)
        colorTarget = .usage(index)
        let rgb = AccentRGB(hex: colors[index])!
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
    func chooseUsageColor(index: Int) {
        guard let color = beginUsageColorEdit(index: index) else { return }
        showColorPicker(title: I18n.f("settings.appearance.tokenColorTitle", ["n": index + 1]), color: color)
    }
    private func showColorPicker(title: String, color: NSColor) {
        onShowColorPicker?()
        let panel = NSColorPanel.shared
        panel.setTarget(nil); panel.setAction(nil)
        ownedColorPanel = panel; panel.appearance = preferredAppearance
        panel.title = title; panel.showsAlpha = false; panel.isContinuous = true
        panel.color = color; panel.setTarget(self); panel.setAction(#selector(selectedColorChanged(_:)))
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }
    @objc private func selectedColorChanged(_ sender: NSColorPanel) {
        guard let color = sender.color.usingColorSpace(.sRGB) else { return }
        let hex = String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()), Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
        applyPickedColor(hex)
    }
    func applyPickedColor(_ hex: String) {
        guard AccentRGB(hex: hex) != nil else { return }
        switch colorTarget {
        case .quota: accentHex = hex
        case let .usage(index):
            let visible = UsagePalette.colors(palette: usagePalette, dark: usesDarkPalette, custom: usageCustomColors)
            guard AccentRGB(hex: hex)?.hex != visible[index] else { return }
            setUsageColor(hex, index: index)
        }
    }
    // Mac 界面已接入 Antigravity。正式启动会在后台查找并读取 agy；
    // 用户在设置里关闭后不再运行。检查可用初始化参数关掉。
    nonisolated static let antigravityAutoStartEnabled = true

    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var settingError: String?
    @Published var loginError: String?
    @Published var codexPathError: String?
    @Published var antigravityPathError: String?
    @Published private(set) var antigravitySearching = false
    @Published var claudePathError: String?
    @Published var claudeFolderError: String?
    @Published private(set) var claudeSearching = false
    @Published var selectedToolRaw: String = "codex" {
        didSet {
            if QuotaToolId(rawValue: selectedToolRaw) == nil { selectedToolRaw = "codex"; return }
            if !isPreview { defaults.set(selectedToolRaw, forKey: "selectedTool") }
            onChange?()
        }
    }
    var selectedTool: QuotaToolId { QuotaToolId(rawValue: selectedToolRaw) ?? .codex }
    // False until the user picks a tab. Older versions saved no such mark; see toolChosen in ToolChoice.swift.
    var toolChosenSaved = false {
        didSet { if !isPreview { defaults.set(toolChosenSaved, forKey: "toolChosen") } }
    }
    // The page picked for a user who never chose one. Kept, so that it does not change under their eyes. Never saved.
    var automaticTool: QuotaToolId?
    var visibleToolBusy: Bool { isBusy(visibleTool) }
    // Both notices are on for everyone who never switched them off.
    @Published private(set) var lowQuotaAlerts = true
    @Published private(set) var recoveryAlerts = true
    @Published private(set) var notificationsDenied = false
    // Read by the services on threads of their own.
    private final class PathBox: @unchecked Sendable {
        private let lock = NSLock()
        private var path: String?
        init(_ initial: String?) { self.path = initial }
        var value: String? {
            get { lock.lock(); defer { lock.unlock() }; return path }
            set { lock.lock(); path = newValue; lock.unlock() }
        }
    }
    var antigravityPath: String? {
        get { storedAntigravityPath.value }
        set {
            storedAntigravityPath.value = newValue
            if !isPreview {
                if let newValue { defaults.set(newValue, forKey: "antigravityPath") }
                else { defaults.removeObject(forKey: "antigravityPath") }
            }
        }
    }
    var antigravityEnabledPreference: Bool? {
        get { storedAntigravityEnabled }
        set {
            storedAntigravityEnabled = newValue
            if !isPreview {
                if let newValue { defaults.set(newValue, forKey: "antigravityEnabled") }
                else { defaults.removeObject(forKey: "antigravityEnabled") }
            }
        }
    }
    var claudePath: String? {
        get { storedClaudePath.value }
        set { storedClaudePath.value = newValue; store(newValue, forKey: "claudePath") }
    }
    var claudeFolder: String? {
        get { storedClaudeFolder.value }
        set { storedClaudeFolder.value = newValue; store(newValue, forKey: "claudeConfigDirectory") }
    }
    private(set) var claudeEnabledPreference: Bool? {
        didSet { if !isPreview { defaults.set(claudeEnabledPreference, forKey: "claudeEnabled") } }
    }
    private func store(_ value: String?, forKey key: String) {
        guard !isPreview else { return }
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
    let defaults: UserDefaults
    private let allowAntigravityAutoStart: Bool
    private let storedClaudePath: PathBox
    private let storedClaudeFolder: PathBox
    let claude: ClaudeService
    // Off unless this model reads Claude for real or a check hands in its own service.
    private let claudeManaged: Bool
    private let claudeProbe: @Sendable (String?) -> String?
    private var claudeProbeGeneration = 0
    private var claudeProbeTask: Task<Void, Never>?
    // Checks the folder without opening it. Previews use made-up paths that do not exist.
    var claudeFolderValid: @Sendable (String?) -> Bool = { ClaudeLocator.validConfigDirectory($0) }
    // What the last look at the chosen folder said. The settings only read this, so a disk that hangs cannot hold them up.
    @Published private(set) var claudeFolderUsable = true
    private var folderCheck = 0
    // One look at a time: behind a disk that hangs, further ones wait here instead of each taking a thread.
    private let folderQueue = DispatchQueue(label: "studio.looppix.meter.claude-folder", qos: .utility)
    private var claudeMonitor: ClaudeUsageMonitor?
    @Published var claudeUsage = ClaudeUsageState()
    // Set by the scan of the Codex records.
    @Published var codexFileCount: Int?
    private let quotaMonitor = QuotaMonitor()
    private let notifier: QuotaNotifier?
    // Made-up forecasts for the preview, which takes no samples.
    var previewEstimates: [String: QuotaEstimate] = [:]
    // Seconds shown on the refresh button of the preview, which reads nothing.
    var previewWait: Int?
    private let storedAntigravityPath: PathBox
    private var storedAntigravityEnabled: Bool?
    let antigravity: AntigravityService
    let purity: PurityService
    // The order used everywhere: tabs, menu bar text and settings. Claude is left out while it has no page.
    var tools: [QuotaToolStatus] {
        let codexState = displayedState
        let codexStatus = QuotaToolStatus(
            id: .codex,
            name: QuotaToolId.codex.displayName,
            enabled: true,
            busy: isRefreshing,
            state: codexState,
            snapshot: snapshot,
            statusTitle: codexState.title(for: .codex),
            statusDetail: codexState.detail(for: .codex)
        )
        let rest = [antigravity.status, codexStatus]
        return claudeVisible ? [claude.status] + rest : rest
    }
    var trayTool: QuotaToolStatus? { QuotaSummary.selectTrayTool(trayTools) }
    var trayState: MeterState { QuotaSummary.trayState(trayTools) }
    var trayTooltip: String { "Looppix Meter\n" + QuotaSummary.trayText(trayTools) }
    var purityState: PurityState { purity.state }
    var purityResult: PurityResult? { purity.result }
    var purityProgress: [PurityStep]? { purity.progress }
    var purityBusy: Bool { purity.busy }
    var purityResultIsPrevious: Bool { purity.resultIsPrevious }
    var purityRetryAfter: TimeInterval { purity.retryAfter }
    var hasPurityKey: Bool { purity.hasKey }
    var canClearPurityKey: Bool { purity.canClearKey }
    var purityKeyState: PurityKeyState { purity.keyState }
    // This run's exits, only in memory. See PurityCompare.swift.
    let comparison = PurityComparison()
    @Published var comparisonItems: [PurityComparisonItem] = []
    @Published var comparisonOpen = false
    // A name being typed lives here, so that a refresh of the panel does not lose it.
    @Published var renamingID: String?
    @Published var renameText = ""
    var onChange: (() -> Void)?
    var onShowColorPicker: (() -> Void)?
    var onShowAnalysis: (() -> Void)?
    var onShowWeekly: (() -> Void)?
    var onOpenPanel: (() -> Void)?
    var onShowToolSettings: (() -> Void)?
    var onLeaveToolSettings: (() -> Void)?
    var onShowUsagePart: ((QuotaToolId, UsageGrouping, UsageDistribution.Part?) -> Void)?
    // Read out for VoiceOver once a check the user asked for has ended.
    var onAnnounceUpdate: ((String) -> Void)?
    // Only ever called from a button. Replaced in checks, so that no browser opens there.
    var openURL: @MainActor (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) }
    static let releasesPage = URL(string: "https://github.com/simpleson-bot/looppix-meter/releases")!
    let updates: UpdateService
    // "以后再说" folds this one version away; a newer one unfolds by itself.
    @Published private(set) var collapsedUpdateBuild: Int?
    var updateRevealPending: Bool { settingsReveal == .update }
    // The simulated release always has the same short notes; previews may show others.
    var previewUpdateNotes: String?
    private var awaitingUpdateResult = false
    var isPreview = false
    private var reader = CodexRPC()
    private var timer: Timer?
    private let monitor: NetworkSource
    private var lastRouteSignature: String?
    private var online = true, sleeping = false, stopped = false
    private var lastAttempt: Date?
    private var codexFailures = 0
    private var job: Task<Void, Never>?
    private var generation = 0
    private var agyProbeGeneration = 0
    private var agyProbeTask: Task<Void, Never>?
    private let agyProbe: @Sendable (String?) -> String?
    private let agyProbeTimeout: TimeInterval
    private let executableResolver: (() -> String?)?
    init(
        executableResolver: (() -> String?)? = nil,
        antigravityService: AntigravityService? = nil,
        antigravityProbe: (@Sendable (String?) -> String?)? = nil,
        antigravityProbeTimeout: TimeInterval = 5,
        purityService: PurityService? = nil,
        purityKeyStore: PurityKeyStore? = nil,
        updateService: UpdateService? = nil,
        claudeService: ClaudeService? = nil,
        claudeProbe: (@Sendable (String?) -> String?)? = nil,
        claudeUsageCache: URL? = nil,
        notifier: QuotaNotifier? = nil,
        networkSource: NetworkSource? = nil,
        live: Bool = false,
        defaults: UserDefaults = .standard,
        allowAntigravityAutoStart: Bool = MeterModel.antigravityAutoStartEnabled,
        preview: Bool = false
    ) {
        self.executableResolver = executableResolver
        self.agyProbe = antigravityProbe ?? { custom in AntigravityLocator.find(custom: custom) }
        self.agyProbeTimeout = antigravityProbeTimeout
        self.defaults = defaults
        self.allowAntigravityAutoStart = allowAntigravityAutoStart
        self.isPreview = preview
        _language = Published(initialValue: preview ? I18n.current.rawValue : Self.languageChoice(defaults))
        if let networkSource { self.monitor = networkSource }
        else if live && !preview { self.monitor = SystemNetworkSource() }
        else { self.monitor = SilentNetworkSource() }
        let savedTool = defaults.string(forKey: "selectedTool").flatMap { QuotaToolId(rawValue: $0) }
        _selectedToolRaw = Published(initialValue: preview ? "codex" : (savedTool ?? .codex).rawValue)
        toolChosenSaved = !preview && defaults.bool(forKey: "toolChosen")
        if preview { self.notifier = nil }
        else if let notifier { self.notifier = notifier }
        else if live { self.notifier = SystemQuotaNotifier() }
        else { self.notifier = nil }
        let low = preview ? true : (defaults.object(forKey: "lowQuotaAlerts") as? Bool ?? true)
        let recovery = preview ? true : (defaults.object(forKey: "recoveryAlerts") as? Bool ?? true)
        _lowQuotaAlerts = Published(initialValue: low)
        _recoveryAlerts = Published(initialValue: low && recovery)
        // Claude: a check that hands in nothing gets a tool that is not there, never the real one of this Mac.
        let claudeBox = PathBox(preview ? nil : defaults.string(forKey: "claudePath"))
        let folderBox = PathBox(preview ? nil : defaults.string(forKey: "claudeConfigDirectory"))
        let claudeChoice = preview ? nil : (defaults.object(forKey: "claudeEnabled") as? Bool)
        self.storedClaudePath = claudeBox
        self.storedClaudeFolder = folderBox
        self.claudeEnabledPreference = claudeChoice
        self.claudeManaged = !preview && (live || claudeService != nil)
        self.claudeProbe = claudeProbe ?? { custom in live ? ClaudeLocator.find(custom: custom) : nil }
        if let claudeService {
            self.claude = claudeService
        } else if live && !preview {
            self.claude = ClaudeService(
                resolver: { ClaudeLocator.find(custom: claudeBox.value) },
                fetcher: { path, token in try ClaudeClient().fetch(path: path, configDir: folderBox.value, cancelToken: token) },
                enabled: claudeChoice == true
            )
        } else {
            self.claude = ClaudeService(demo: nil, enabled: false)
        }
        let initialPath = preview ? nil : defaults.string(forKey: "antigravityPath")
        let initialEnabled = preview ? nil : (defaults.object(forKey: "antigravityEnabled") as? Bool)
        let pathBox = PathBox(initialPath)
        self.storedAntigravityPath = pathBox
        self.storedAntigravityEnabled = initialEnabled
        if let antigravityService {
            self.antigravity = antigravityService
        } else if preview {
            self.antigravity = AntigravityService(demo: nil, enabled: false)
        } else {
            let probe = self.agyProbe
            // Never probe agy synchronously on the main actor; default-off until auto-start is enabled and probe finds it.
            self.antigravity = AntigravityService(
                resolver: { probe(pathBox.value) },
                enabled: allowAntigravityAutoStart && initialEnabled == true
            )
        }
        if let purityService {
            self.purity = purityService
        } else if preview {
            self.purity = PurityService(demo: nil, keyStore: purityKeyStore ?? MemoryPurityKeyStore())
        } else {
            #if canImport(Security)
            let store: PurityKeyStore = purityKeyStore ?? KeychainPurityKeyStore()
            #else
            let store: PurityKeyStore = purityKeyStore ?? MemoryPurityKeyStore()
            #endif
            self.purity = PurityService(client: PurityClient(), keyStore: store)
        }
        if let updateService {
            self.updates = updateService
        } else if preview {
            // Any valid build will do: a preview service never compares, connects or saves.
            self.updates = UpdateService(version: MeterVersion.name, build: 1, preview: true)
        } else {
            self.updates = UpdateService(version: MeterVersion.bundled, build: MeterVersion.build)
        }
        super.init()
        quotaMonitor.configure(lowEnabled: lowQuotaAlerts, recoveryEnabled: recoveryAlerts)
        let usageCache = claudeUsageCache ?? (live ? ClaudeUsageIndex.defaultCacheURL : nil)
        if !preview, let usageCache {
            claudeMonitor = ClaudeUsageMonitor(cacheURL: usageCache, changed: { [weak self] in
                Task<Void, Never> { @MainActor [weak self] in self?.claudeUsageChanged() }
            })
        }
        self.notifier?.onOpen = { [weak self] tool in self?.openFromNotice(tool) }
        self.claude.onChange = { [weak self] in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped else { return }
                self.syncClaudeUsage()
                self.quotaChanged()
            }
        }
        self.updates.onChange = { [weak self] in self?.updateChanged() }
        self.antigravity.onChange = { [weak self] in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped else { return }
                self.quotaChanged()
            }
        }
        self.purity.onProgress = { [weak self] in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped, self.purityBusy else { return }
                self.objectWillChange.send()
                // A very long country name can add a line; the panel is measured again.
                self.onChange?()
            }
        }
        self.purity.onChange = { [weak self] in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped else { return }
                self.objectWillChange.send()
                self.onChange?()
            }
        }
    }
    var codexPath: String? {
        if let executableResolver { return executableResolver() }
        return CodexApplications.find(custom: defaults.string(forKey: "codexPath"))
    }
    var displayedState: MeterState {
        if state.isQuota, let snapshot, !snapshot.isFresh(at: Date()) { return .stale }
        return state
    }
    func start() {
        guard !isPreview, !stopped else { return }
        monitor.start { [weak self] available, signature in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self else { return }
                self.handleNetworkPath(available: available, signature: signature)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped else { return }
                if self.state.isQuota, let s = self.snapshot, !s.isFresh(at: Date()) { self.state = .stale; self.onChange?() }
                self.claude.retryPauseSave()
                self.refresh()
                if self.allowAntigravityAutoStart {
                    _ = self.antigravity.refresh()
                }
                if self.claudeManaged { _ = self.claude.refresh() }
                // Also catches a figure that has just become too old.
                self.quotaChanged()
            }
        }
        updates.start(online: online)
        refresh()
        syncClaudeUsage()
        if claudeManaged {
            if claudeEnabledPreference == nil {
                probeClaude(customPath: claudePath)
            } else {
                _ = claude.refresh()
            }
        }
        if allowAntigravityAutoStart {
            if antigravityEnabledPreference == nil {
                probeAntigravity(customPath: antigravityPath)
            } else {
                _ = antigravity.refresh()
            }
        }
    }
    private func handleNetworkPath(available: Bool, signature: String?) {
        guard !stopped, !isPreview else { return }
        if available != online {
            lastRouteSignature = signature
            networkChanged(available)
            return
        }
        if available, let signature {
            if let previous = lastRouteSignature, previous != signature {
                networkAddressChanged()
            }
            lastRouteSignature = signature
        }
    }
    func networkChanged(_ available: Bool) {
        guard !stopped, !isPreview else { return }
        let previous = online; online = available
        quotaMonitor.pause()
        if allowAntigravityAutoStart {
            antigravity.network(available)
        }
        if claudeManaged { claude.network(available) }
        purity.network(available)
        updates.network(available)
        if !online { interrupt(); state = .offline; onChange?() }
        else if !previous { forgetCodexAttempts(); refresh() }
    }
    func networkAddressChanged() {
        guard !stopped, !isPreview else { return }
        purity.networkChanged()
    }
    func refreshAll(manual: Bool = false, panelOpened: Bool = false) {
        guard !isPreview, !stopped else { return }
        refresh(manual: manual, panelOpened: panelOpened)
        _ = antigravity.refresh(manual: manual, panelOpened: panelOpened)
        // Only the user's own click on the visible page may lift a pause, so this never counts as one.
        if claudeManaged { _ = claude.refresh(manual: manual && !claude.paused, panelOpened: panelOpened) }
    }
    func checkPurity() async {
        guard !isPreview, !stopped, !sleeping else { return }
        purityAddressVisible = false
        let epoch = comparison.epoch
        let before = purity.result?.checkedAt
        await purity.check()
        // Only what this very check found: a stopped check brings the earlier result back.
        guard !stopped, purity.state == .ready, !purity.resultIsPrevious, let result = purity.result, result.checkedAt != before else { return }
        comparison.record(result, expectedEpoch: epoch)
        comparisonChanged()
    }
    func refreshPurityKeyState() async {
        guard !isPreview, !stopped else { return }
        await purity.refreshKeyState()
    }
    func savePurityKey(_ key: String?) async throws {
        try await purity.saveKey(key)
    }
    func clearPurityKey() async throws {
        try await purity.clearKey()
    }
    // Only from the user's click on a tab: this choice is saved.
    func selectTool(_ tool: QuotaToolId) {
        resetDetailsVisible = false
        toolChosenSaved = true
        selectedToolRaw = tool.rawValue
    }
    // "tool" is the page the button was drawn for. If another one has come up since, the click is dropped and the
    // panel is drawn again. Otherwise a page that changed by itself could lift the pause of Claude.
    func refreshTool(_ tool: QuotaToolId) {
        guard !stopped else { return }
        guard tool == visibleTool, toolPages.contains(where: { $0.id == tool }) else {
            objectWillChange.send()
            onChange?()
            return
        }
        guard !isPreview, !isBusy(tool), refreshWait(tool) == 0 else { return }
        switch tool {
        case .codex: refresh(manual: true)
        case .antigravity: _ = antigravity.refresh(manual: true)
        case .claude: _ = claude.refresh(manual: true)
        }
        objectWillChange.send()
    }
    func isBusy(_ tool: QuotaToolId) -> Bool {
        switch tool {
        case .codex: return isRefreshing
        case .antigravity: return antigravity.busy
        case .claude: return claude.busy
        }
    }
    // Whole seconds until ↻ does something again.
    func refreshWait(_ tool: QuotaToolId) -> Int {
        if isPreview { return previewWait ?? 0 }
        switch tool {
        case .codex: return RefreshPolicy.waitSeconds(now: Date(), lastAttempt: lastAttempt)
        case .antigravity: return antigravity.waitSeconds
        case .claude: return claude.waitSeconds
        }
    }
    func openPurityPage() {
        resetDetailsVisible = false; frostControlsVisible = false
        purityAddressVisible = false
        purityPageVisible = true
        onChange?()
    }
    // A running check goes on, so its result is there when the page is opened again.
    func closePurityPage() {
        endRename(save: true)
        purityAddressVisible = false
        purityPageVisible = false
        onChange?()
    }
    func togglePurityAddress() {
        purityAddressVisible.toggle()
        onChange?()
    }
    // Hiding the panel masks the address again but keeps the page and a running check.
    func panelClosed() {
        endRename(save: true)
        resetDetailsVisible = false; frostControlsVisible = false
        purityAddressVisible = false
    }
    private func updateChanged() {
        guard !stopped else { return }
        objectWillChange.send()
        if awaitingUpdateResult && updates.state != .checking {
            awaitingUpdateResult = false
            onAnnounceUpdate?(updateSpokenResult)
        }
        onChange?()
    }
    func checkUpdates() {
        collapsedUpdateBuild = nil
        // An automatic check that is already running stays silent, as it would without the press.
        guard updates.enabled, !updates.busy else { return }
        awaitingUpdateResult = true
        updates.check()
    }
    func collapseUpdate() { collapsedUpdateBuild = updates.release?.build }
    func expandUpdate() { collapsedUpdateBuild = nil }
    func showUpdate() {
        collapsedUpdateBuild = nil
        showSettings(at: .update)
    }
    func showSettings(at group: SettingsGroup? = nil) {
        settingsReveal = group
        onShowToolSettings?()
    }
    // The address always comes from the verified release. A preview has none and shows the general page instead.
    func openUpdatePage() {
        if let url = updates.downloadURL { openURL(url) }
        else if isPreview { openReleasesPage() }
    }
    func openReleasesPage() { openURL(MeterModel.releasesPage) }
    // Existence only. A state learned from a real read says more than this query, so keep it.
    func prepareToolSettings() async {
        guard purityKeyState != .ready, purityKeyState != .unreadable else { return }
        await refreshPurityKeyState()
    }
    func setAntigravityEnabled(_ enabled: Bool) {
        agyProbeGeneration += 1
        agyProbeTask?.cancel()
        agyProbeTask = nil
        antigravitySearching = false
        antigravityEnabledPreference = enabled
        quotaMonitor.pause(.antigravity)
        if !isPreview {
            antigravity.setEnabled(enabled)
        }
        objectWillChange.send()
        onChange?()
    }
    func setAntigravityPath(_ path: String?) {
        let automatic = antigravityEnabledPreference == nil
        agyProbeGeneration += 1
        agyProbeTask?.cancel()
        agyProbeTask = nil
        antigravitySearching = false
        antigravityPathError = nil
        antigravityPath = path
        quotaMonitor.forget(.antigravity)
        if !isPreview {
            if automatic {
                antigravity.awaitPath()
                probeAntigravity(customPath: path)
            } else {
                antigravity.reconnect()
            }
        }
        objectWillChange.send()
        onChange?()
    }
    func setClaudeEnabled(_ enabled: Bool) {
        endClaudeProbe()
        claudeEnabledPreference = enabled
        quotaMonitor.pause(.claude)
        // Switched on again by the user: the one way besides ↻ out of a pause.
        claude.setEnabled(enabled)
        claudeSettingChanged()
    }
    // Nil goes back to looking for it. A file that cannot be used changes nothing.
    func setClaudePath(_ path: String?) {
        if let path, !claudeProgramValid(path) {
            claudePathError = I18n.t("mac.path.badClaude")
            return
        }
        claudePathError = nil
        let automatic = claudeEnabledPreference == nil
        endClaudeProbe()
        quotaMonitor.forget(.claude)
        // The old read ends before the new place is known, so that nothing runs with half of each.
        if claudeManaged { claude.awaitPath() }
        claudePath = path
        if claudeManaged {
            if automatic { probeClaude(customPath: path) } else { claude.reconnect() }
        }
        claudeSettingChanged()
    }
    func setClaudeFolder(_ path: String?) {
        guard claudeFolderValid(path) else {
            claudeFolderError = I18n.t("mac.path.badFolder")
            return
        }
        claudeFolderError = nil
        quotaMonitor.forget(.claude)
        let waiting = claudeSearching
        if claudeManaged { claude.awaitPath() }
        claudeFolder = path
        folderCheck += 1
        claudeFolderUsable = true
        // While the first lookup still runs, it starts the read itself.
        if claudeManaged && !waiting { claude.reconnect() }
        claudeSettingChanged()
    }
    // When the settings open. A chosen folder may have been moved away since the last time.
    @discardableResult
    func checkClaudeFolder() -> Task<Void, Never> {
        guard !isPreview, !stopped else { return Task<Void, Never> {} }
        folderCheck += 1
        guard let folder = claudeFolder else { claudeFolderUsable = true; return Task<Void, Never> {} }
        let turn = folderCheck
        let valid = claudeFolderValid, queue = folderQueue
        return Task<Void, Never> { [weak self] in
            let usable = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                queue.async { continuation.resume(returning: valid(folder)) }
            }
            guard let self, !self.stopped, self.folderCheck == turn, self.claudeFolderUsable != usable else { return }
            self.claudeFolderUsable = usable
            self.openAdvancedOnTrouble()
        }
    }
    // Replaced in previews, whose paths are made up.
    var claudeProgramValid: (String) -> Bool = { ClaudeLocator.find(custom: $0) != nil }
    private func claudeSettingChanged() {
        syncClaudeUsage()
        objectWillChange.send()
        onChange?()
    }
    private func endClaudeProbe() {
        claudeProbeGeneration += 1
        claudeProbeTask?.cancel()
        claudeProbeTask = nil
        claudeSearching = false
    }
    @discardableResult
    func probeClaude(customPath: String?) -> Task<Void, Never> {
        guard claudeManaged, !stopped else { return Task<Void, Never> {} }
        endClaudeProbe()
        let generation = claudeProbeGeneration
        claudeSearching = true
        let probe = claudeProbe
        let timeout = agyProbeTimeout
        let task = Task<Void, Never> { [weak self] in
            let found = await Self.runBoundedProbe(probe: probe, customPath: customPath, timeout: timeout)
            guard let self, !self.stopped, !Task.isCancelled, self.claudeProbeGeneration == generation else { return }
            self.claudeSearching = false
            guard self.claudeEnabledPreference == nil else { return }
            if found != nil && self.claude.enabled {
                self.claude.reconnect()
            } else {
                // A chosen program that is gone keeps its page, which says so. None of this is the user's click.
                self.claude.setEnabled(found != nil || customPath != nil, userAction: false)
            }
            self.claudeSettingChanged()
        }
        claudeProbeTask = task
        return task
    }
    // The records are only read while Claude is switched on and the Mac is awake. A pause does not stop them.
    private func syncClaudeUsage() {
        guard let claudeMonitor, !stopped else { return }
        // Told that it is a folder, the URL does not ask the disk.
        let folder = URL(fileURLWithPath: ClaudeLocator.configDirectory(claudeFolder), isDirectory: true)
        claudeMonitor.select(claude.enabled && !sleeping ? folder : nil)
        claudeUsage = claudeMonitor.state
    }
    private func claudeUsageChanged() {
        guard !stopped, let claudeMonitor else { return }
        claudeUsage = claudeMonitor.state
        onChange?()
    }
    func setQuotaAlerts(low: Bool, recovery: Bool) {
        lowQuotaAlerts = low
        // Without the first notice there is nothing to recover from.
        recoveryAlerts = low && recovery
        if !isPreview {
            defaults.set(lowQuotaAlerts, forKey: "lowQuotaAlerts")
            defaults.set(recoveryAlerts, forKey: "recoveryAlerts")
        }
        quotaMonitor.configure(lowEnabled: lowQuotaAlerts, recoveryEnabled: recoveryAlerts)
    }
    func refreshNotificationAccess() async {
        guard let notifier else { return }
        let access = await notifier.access()
        notificationsDenied = access == .denied
    }
    func estimate(_ tool: QuotaToolId, window: QuotaWindow) -> QuotaEstimate? {
        if isPreview { return previewEstimates[tool.rawValue + "|" + window.id] }
        return quotaMonitor.estimate(tool, windowID: window.id)
    }
    // Something about a quota changed. Notices wait until the last reader is done and then go out together.
    private func quotaChanged() {
        objectWillChange.send()
        onChange?()
        guard !isPreview, !stopped, !sleeping, !isRefreshing, !antigravity.busy, !claude.busy else { return }
        let alerts = quotaMonitor.observe(tools)
        guard let first = alerts.first, let notice = QuotaNotice.format(alerts) else { return }
        guard let notifier else { quotaMonitor.deliveryFailed(alerts); return }
        Task<Void, Never> { @MainActor [weak self] in
            let sent = await notifier.deliver(notice, tool: first.tool)
            guard let self else { return }
            if !sent { self.quotaMonitor.deliveryFailed(alerts) }
            await self.refreshNotificationAccess()
        }
    }
    private func openFromNotice(_ tool: QuotaToolId) {
        guard !stopped else { return }
        closePurityPage()
        if toolPages.contains(where: { $0.id == tool }) { selectTool(tool) }
        onOpenPanel?()
    }
    @discardableResult
    func probeAntigravity(customPath: String?) -> Task<Void, Never> {
        guard !isPreview, !stopped else { return Task<Void, Never> {} }
        agyProbeGeneration += 1
        let gen = agyProbeGeneration
        agyProbeTask?.cancel()
        antigravitySearching = true
        let probe = self.agyProbe
        let timeout = self.agyProbeTimeout
        let task = Task<Void, Never> { [weak self] in
            let found = await Self.runBoundedProbe(probe: probe, customPath: customPath, timeout: timeout)
            guard let self, !self.stopped, !Task.isCancelled else { return }
            guard self.agyProbeGeneration == gen else { return }
            self.antigravitySearching = false
            guard self.antigravityEnabledPreference == nil else { return }
            if found != nil && self.antigravity.enabled {
                self.antigravity.reconnect()
            } else {
                self.antigravity.setEnabled(found != nil)
            }
            self.quotaChanged()
        }
        agyProbeTask = task
        return task
    }
    private final class ProbeBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<String?, Never>?
        private var finished = false
        func attach(_ continuation: CheckedContinuation<String?, Never>) {
            lock.lock()
            if finished {
                lock.unlock()
                continuation.resume(returning: nil)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }
        func finish(_ value: String?) {
            lock.lock()
            finished = true
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(returning: value)
        }
    }
    private static func runBoundedProbe(probe: @escaping @Sendable (String?) -> String?, customPath: String?, timeout: TimeInterval) async -> String? {
        let box = ProbeBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.attach(continuation)
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                    box.finish(nil)
                }
                DispatchQueue.global(qos: .utility).async {
                    let result = probe(customPath)
                    box.finish(result)
                }
            }
        } onCancel: {
            box.finish(nil)
        }
    }
    // Codex follows the same rules as the other two: 15 seconds between clicks, longer pauses after failures.
    private func shouldReadCodex(manual: Bool, panelOpened: Bool) -> Bool {
        RefreshPolicy.shouldRefreshWithBackoff(
            now: Date(),
            lastAttempt: lastAttempt,
            fetchedAt: snapshot?.fetchedAt,
            consecutiveFailures: codexFailures,
            panelOpened: panelOpened,
            manual: manual,
            signedOut: state == .login
        )
    }
    private func forgetCodexAttempts() { lastAttempt = nil; codexFailures = 0 }
    func refresh(manual: Bool = false, panelOpened: Bool = false) {
        guard !isPreview, !stopped, !sleeping, online, !isRefreshing,
              shouldReadCodex(manual: manual, panelOpened: panelOpened) else { return }
        lastAttempt = Date()
        // Looking for the program only checks a few files, so not finding it does not count as a failed read.
        guard let path = codexPath else { state = .missing; quotaChanged(); return }
        isRefreshing = true
        if snapshot == nil { state = .loading }
        generation += 1; let requestGeneration = generation
        let previousJob = job
        let reader = CodexRPC(); self.reader = reader
        job = Task<Void, Never> { [weak self] in
            // Wait for any cancelled previous request to finish cleaning up its subprocess before starting a new one.
            if let previousJob { await previousJob.value }
            guard let self, self.generation == requestGeneration, !self.stopped else { return }
            let result = await Task.detached(priority: .utility) { () -> Result<UsageSnapshot, Error> in
                Result { try reader.fetch(path: path) }
            }.value
            guard self.generation == requestGeneration, !self.stopped else { return }
            self.isRefreshing = false
            switch result {
            case .success(let snapshot):
                self.snapshot = snapshot
                self.state = snapshot.state
                let readable = snapshot.state.isQuota || snapshot.state == .incomplete
                self.codexFailures = readable ? 0 : self.codexFailures + 1
            case .failure(let error):
                if let readerError = error as? ReaderError, readerError == .cancelled { return }
                self.codexFailures += 1
                switch error as? ReaderError {
                case .login: self.state = .login
                case .missing: self.state = .missing
                default: self.state = .unavailable
                }
            }
            self.quotaChanged()
        }
    }
    private func interrupt() {
        generation += 1; reader.cancel(); job?.cancel(); isRefreshing = false
    }
    func reconnect() {
        guard !isPreview, !stopped else { return }
        quotaMonitor.forget(.codex)
        interrupt(); forgetCodexAttempts()
        refresh()
    }
    func sleep() {
        guard !stopped else { return }
        sleeping = true; interrupt(); state = .stale
        quotaMonitor.pause()
        if !isPreview {
            antigravity.sleep()
            if claudeManaged { claude.sleep() }
            syncClaudeUsage()
            purity.networkChanged()
            updates.sleep(true)
        }
        onChange?()
    }
    func wake() {
        guard !stopped, !isPreview else { return }
        sleeping = false; forgetCodexAttempts()
        quotaMonitor.pause()
        if allowAntigravityAutoStart {
            antigravity.wake()
        }
        if claudeManaged { claude.wake() }
        syncClaudeUsage()
        purity.networkChanged()
        updates.sleep(false)
        if !online { state = .offline; onChange?(); return }
        refresh()
    }
    // Tells everything to end and returns at once. Quitting also waits, see shutDown.
    func stop() {
        guard !stopped else { return }
        stopped = true
        agyProbeGeneration += 1
        agyProbeTask?.cancel(); agyProbeTask = nil
        endClaudeProbe()
        timer?.invalidate()
        monitor.cancel()
        antigravity.stop()
        claude.stop()
        purity.stop()
        updates.stop()
        interrupt()
        // Keep the last job. It awaits every replaced reader before checking cancellation.
    }
    func shutDown(limit: TimeInterval = 4) async {
        await shutDown(until: .now() + limit)
    }
    func shutDown(until deadline: DispatchTime) async {
        stop()
        let agy = antigravity, claudeQuota = claude, records = claudeMonitor
        let now = DispatchTime.now().uptimeNanoseconds
        let remaining = Double(max(now, deadline.uptimeNanoseconds) - now) / 1_000_000_000
        await ExitWait.run([
            { agy.stop(waitUpTo: remaining) },
            { claudeQuota.stop(waitUpTo: remaining) },
            { _ = records?.stop(waitUpTo: remaining) }
        ], job: job, deadline: deadline)
    }
    func chooseClaudeExecutable() {
        let picker = NSOpenPanel()
        picker.title = I18n.t("mac.path.claude")
        picker.message = I18n.t("mac.path.pickClaude")
        picker.canChooseFiles = true; picker.canChooseDirectories = false; picker.showsHiddenFiles = true
        picker.treatsFilePackagesAsDirectories = false
        // Keep a link as it is: npm needs the folder it stands in.
        picker.resolvesAliases = false
        if picker.runModal() == .OK, let path = picker.url?.path { setClaudePath(path) }
    }
    func chooseClaudeFolder() {
        let picker = NSOpenPanel()
        picker.title = I18n.t("settings.claude.folderPickTitle")
        picker.message = I18n.t("mac.path.folder")
        picker.canChooseFiles = false; picker.canChooseDirectories = true; picker.showsHiddenFiles = true
        if picker.runModal() == .OK, let path = picker.url?.path { setClaudeFolder(path) }
    }
    func chooseAntigravityExecutable() {
        let picker = NSOpenPanel()
        picker.title = I18n.t("mac.path.agy")
        picker.message = I18n.t("mac.path.pickAgy")
        picker.canChooseFiles = true; picker.canChooseDirectories = false; picker.showsHiddenFiles = true
        picker.treatsFilePackagesAsDirectories = false
        if picker.runModal() == .OK, let path = picker.url?.path {
            guard AntigravityLocator.resolve(path) != nil else {
                antigravityPathError = I18n.t("mac.path.badAgy")
                return
            }
            setAntigravityPath(path)
        }
    }
    // The panel shows a problem as a dialog, the settings window right below the switch.
    func toggleLogin(_ enabled: Bool, inSettings: Bool = false) {
        guard !isPreview else { return }
        var problem: String?
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval { loginNeedsApproval = true; problem = loginProblem }
        } catch { loginNeedsApproval = false; problem = loginProblem }
        if inSettings { loginError = problem } else { settingError = problem }
    }
    func chooseExecutable() {
        let picker = NSOpenPanel()
        picker.title = I18n.t("mac.path.codex"); picker.message = I18n.t("mac.path.pickCodex")
        picker.canChooseFiles = true; picker.canChooseDirectories = false; picker.showsHiddenFiles = true
        picker.treatsFilePackagesAsDirectories = false
        if picker.runModal() == .OK, let path = picker.url?.path {
            guard CodexLocator.resolve(path) != nil else { codexPathError = I18n.t("mac.path.badCodex"); return }
            setCodexPath(path)
        }
    }
    var savedCodexPath: String? { isPreview ? nil : defaults.string(forKey: "codexPath") }
    func setCodexPath(_ path: String?) {
        codexPathError = nil
        store(path, forKey: "codexPath")
        objectWillChange.send()
        reconnect()
    }
    func openCodex() {
        guard !isPreview else { return }
        for path in CodexApplications.paths {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url); return }
        }
        NSWorkspace.shared.open(URL(string: "https://developers.openai.com/codex/app/")!)
    }
    // States of the settings and the search that a preview cannot get into by itself.
    func applyPreviewSettings(searching: Bool = false, notificationsDenied denied: Bool = false, folderUsable: Bool = true) {
        guard isPreview else { return }
        claudeSearching = searching; antigravitySearching = searching
        notificationsDenied = denied
        claudeFolderUsable = folderUsable
    }
    func applyPreview(_ state: MeterState) {
        isPreview = true; self.state = state
        usagePaletteRaw = "green"; usageCustomColors = UsagePalette.greenLight
        usageDistribution = state == .loading ? .loading : .sample
        if state.isQuota || state == .offline || state == .stale {
            let remaining: Double = state == .yellow ? 52.4 : state == .red ? 24.8 : 86.2
            snapshot = UsageSnapshot(windows: [
                QuotaWindow(id: "codex:primary", bucket: "codex", label: "Codex", remaining: remaining, durationMinutes: 300, resetsAt: Date().addingTimeInterval(7200)),
                QuotaWindow(id: "codex:secondary", bucket: "codex", label: "Codex", remaining: min(99, remaining + 8), durationMinutes: 10080, resetsAt: Date().addingTimeInterval(259200))
            ], fetchedAt: Date(), resetCredits: ResetCredits(availableCount: 2, earliestKnownExpiration: Date().addingTimeInterval(604800)))
        } else { snapshot = nil }
    }
}
