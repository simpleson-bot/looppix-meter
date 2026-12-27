import AppKit
import Combine
import Foundation
import MeterCore
import Network
import ServiceManagement

@MainActor final class MeterModel: NSObject, ObservableObject {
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
    // The latest way into the settings window decides what Esc does there.
    @Published var settingsFromPanel = false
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
    private var usesDarkPalette: Bool {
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
        showColorPicker(title: "额度充足的颜色", color: menuBarColor(.green))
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
        showColorPicker(title: "Token 分布 · 第\(index + 1)项颜色", color: color)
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
    @Published var antigravityPathError: String?
    @Published private(set) var antigravitySearching = false
    @Published var selectedToolRaw: String = "codex" {
        didSet {
            if selectedToolRaw != "codex" && selectedToolRaw != "antigravity" { selectedToolRaw = "codex"; return }
            if !isPreview { defaults.set(selectedToolRaw, forKey: "selectedTool") }
            onChange?()
        }
    }
    var selectedTool: QuotaToolId { QuotaToolId(rawValue: selectedToolRaw) ?? .codex }
    // Without a usable second tool the panel stays exactly the Codex panel it always was.
    var toolTabsVisible: Bool {
        let status = antigravity.status
        return status.enabled && status.state != .missing
    }
    var visibleTool: QuotaToolId { toolTabsVisible ? selectedTool : .codex }
    var visibleToolBusy: Bool { visibleTool == .codex ? isRefreshing : antigravity.busy }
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
    private let defaults: UserDefaults
    private let allowAntigravityAutoStart: Bool
    private let storedAntigravityPath: PathBox
    private var storedAntigravityEnabled: Bool?
    let antigravity: AntigravityService
    let purity: PurityService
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
        return [codexStatus, antigravity.status]
    }
    var trayTool: QuotaToolStatus? { QuotaSummary.selectTrayTool(tools) }
    var trayState: MeterState { QuotaSummary.trayState(tools) }
    var trayTooltip: String { "Looppix Meter\n" + QuotaSummary.trayText(tools) }
    var purityState: PurityState { purity.state }
    var purityResult: PurityResult? { purity.result }
    var purityProgress: [PurityStep]? { purity.progress }
    var purityBusy: Bool { purity.busy }
    var purityResultIsPrevious: Bool { purity.resultIsPrevious }
    var purityRetryAfter: TimeInterval { purity.retryAfter }
    var hasPurityKey: Bool { purity.hasKey }
    var canClearPurityKey: Bool { purity.canClearKey }
    var purityKeyState: PurityKeyState { purity.keyState }
    var onChange: (() -> Void)?
    var onShowColorPicker: (() -> Void)?
    var onShowAnalysis: (() -> Void)?
    var onShowToolSettings: (() -> Void)?
    var onLeaveToolSettings: ((_ escape: Bool) -> Void)?
    var onShowUsagePart: ((UsageGrouping, UsageDistribution.Part?) -> Void)?
    // Read out for VoiceOver once a check the user asked for has ended.
    var onAnnounceUpdate: ((String) -> Void)?
    // Only ever called from a button. Replaced in checks, so that no browser opens there.
    var openURL: @MainActor (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) }
    static let releasesPage = URL(string: "https://github.com/simpleson-bot/looppix-meter/releases")!
    let updates: UpdateService
    // "以后再说" folds this one version away; a newer one unfolds by itself.
    @Published private(set) var collapsedUpdateBuild: Int?
    // Set by the menu item, cleared by the settings page once it has scrolled there.
    @Published var updateRevealPending = false
    // The simulated release always has the same short notes; previews may show others.
    var previewUpdateNotes: String?
    private var awaitingUpdateResult = false
    var isPreview = false
    private var reader = CodexRPC()
    private var timer: Timer?
    private let monitor = NWPathMonitor()
    private var lastRouteSignature: String?
    private var online = true, sleeping = false, stopped = false
    private var lastAttempt: Date?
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
        let initialSelectedTool = preview ? "codex" : (defaults.string(forKey: "selectedTool") == "antigravity" ? "antigravity" : "codex")
        _selectedToolRaw = Published(initialValue: initialSelectedTool)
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
        self.updates.onChange = { [weak self] in self?.updateChanged() }
        self.antigravity.onChange = { [weak self] in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped else { return }
                self.objectWillChange.send()
                self.onChange?()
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
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            let signature = available ? Self.routeSignature(for: path) : nil
            Task<Void, Never> { @MainActor [weak self] in
                guard let self else { return }
                self.handleNetworkPath(available: available, signature: signature)
            }
        }
        monitor.start(queue: DispatchQueue(label: "studio.looppix.meter.network"))
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task<Void, Never> { @MainActor [weak self] in
                guard let self, !self.stopped else { return }
                if self.state.isQuota, let s = self.snapshot, !s.isFresh(at: Date()) { self.state = .stale; self.onChange?() }
                self.refresh()
                if self.allowAntigravityAutoStart {
                    _ = self.antigravity.refresh()
                }
            }
        }
        updates.start(online: online)
        refresh()
        if allowAntigravityAutoStart {
            if antigravityEnabledPreference == nil {
                probeAntigravity(customPath: antigravityPath)
            } else {
                _ = antigravity.refresh()
            }
        }
    }
    private nonisolated static func routeSignature(for path: NWPath) -> String {
        let interfaces = path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
        let gateways = path.gateways.map { "\($0)" }.sorted().joined(separator: ",")
        return "\(interfaces)|\(gateways)"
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
        if allowAntigravityAutoStart {
            antigravity.network(available)
        }
        purity.network(available)
        updates.network(available)
        if !online { interrupt(); state = .offline; onChange?() }
        else if !previous { lastAttempt = nil; refresh(manual: true) }
    }
    func networkAddressChanged() {
        guard !stopped, !isPreview else { return }
        purity.networkChanged()
    }
    func refreshAll(manual: Bool = false, panelOpened: Bool = false) {
        guard !isPreview, !stopped else { return }
        refresh(manual: manual, panelOpened: panelOpened)
        _ = antigravity.refresh(manual: manual, panelOpened: panelOpened)
    }
    func checkPurity() async {
        guard !isPreview, !stopped, !sleeping else { return }
        purityAddressVisible = false
        await purity.check()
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
    func selectTool(_ tool: QuotaToolId) {
        resetDetailsVisible = false
        selectedToolRaw = tool.rawValue
    }
    func refreshVisibleTool() {
        guard !isPreview, !stopped else { return }
        if visibleTool == .codex { refresh(manual: true) }
        else { _ = antigravity.refresh(manual: true) }
    }
    func openPurityPage() {
        resetDetailsVisible = false; frostControlsVisible = false
        purityAddressVisible = false
        purityPageVisible = true
        onChange?()
    }
    // A running check goes on, so its result is there when the page is opened again.
    func closePurityPage() {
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
        updateRevealPending = true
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
    // An automatic search that found nothing is not the same as a tool the user switched off.
    var antigravityStatusText: String {
        let status = antigravity.status
        if !status.enabled && antigravityEnabledPreference == nil && !isPreview {
            if antigravitySearching { return "正在查找 agy…" }
            return antigravityPath == nil
                ? "没有自动找到 agy，暂不读取。已安装的话，请选择 agy。"
                : "所选的 agy 不能使用，暂不读取。请重新选择，或恢复自动查找。"
        }
        return "当前状态：" + status.statusTitle + "。" + (status.state.isQuota ? "" : status.statusDetail)
    }
    func setAntigravityEnabled(_ enabled: Bool) {
        agyProbeGeneration += 1
        agyProbeTask?.cancel()
        agyProbeTask = nil
        antigravitySearching = false
        antigravityEnabledPreference = enabled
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
    func refresh(manual: Bool = false, panelOpened: Bool = false) {
        guard !isPreview, !stopped, !sleeping, online, !isRefreshing,
              RefreshPolicy.shouldRefresh(now: Date(), lastAttempt: lastAttempt, fetchedAt: snapshot?.fetchedAt, panelOpened: panelOpened, manual: manual) else { return }
        guard let path = codexPath else { state = .missing; onChange?(); return }
        lastAttempt = Date(); isRefreshing = true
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
            case .success(let snapshot): self.snapshot = snapshot; self.state = snapshot.state
            case .failure(let error):
                switch error as? ReaderError {
                case .login: self.state = .login
                case .missing: self.state = .missing
                case .cancelled: return
                default: self.state = .unavailable
                }
            }
            self.onChange?()
        }
    }
    private func interrupt(waitForExit: Bool = false) {
        generation += 1; reader.cancel(waitForExit: waitForExit); job?.cancel(); isRefreshing = false
    }
    func reconnect() {
        guard !isPreview, !stopped else { return }
        interrupt(); lastAttempt = nil
        refresh(manual: true)
    }
    func sleep() {
        guard !stopped else { return }
        sleeping = true; interrupt(); state = .stale
        if !isPreview {
            antigravity.sleep()
            purity.networkChanged()
            updates.sleep(true)
        }
        onChange?()
    }
    func wake() {
        guard !stopped, !isPreview else { return }
        sleeping = false; lastAttempt = nil
        if allowAntigravityAutoStart {
            antigravity.wake()
        }
        purity.networkChanged()
        updates.sleep(false)
        if !online { state = .offline; onChange?(); return }
        refresh(manual: true)
    }
    func stop() {
        stopped = true
        agyProbeGeneration += 1
        agyProbeTask?.cancel(); agyProbeTask = nil
        timer?.invalidate()
        monitor.cancel()
        antigravity.stop(waitUpTo: 0.75)
        purity.stop()
        updates.stop()
        interrupt(waitForExit: true)
        job = nil
    }
    func chooseAntigravityExecutable() {
        let picker = NSOpenPanel()
        picker.title = "选择 Antigravity 命令行程序（agy）"
        picker.message = "请选择可执行的 agy 文件；不要选择登录凭据文件。"
        picker.canChooseFiles = true; picker.canChooseDirectories = false; picker.showsHiddenFiles = true
        picker.treatsFilePackagesAsDirectories = false
        if picker.runModal() == .OK, let path = picker.url?.path {
            guard AntigravityLocator.resolve(path) != nil else {
                antigravityPathError = "所选文件不是可执行的 agy 命令，请重新选择。"
                return
            }
            setAntigravityPath(path)
        }
    }
    func toggleLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            settingError = SMAppService.mainApp.status == .requiresApproval ? "请在系统设置的“登录项”中允许 Looppix Meter。" : nil
        } catch { settingError = "登录时启动设置未生效。请将 App 移至应用程序文件夹后重试。" }
    }
    func chooseExecutable() {
        let picker = NSOpenPanel()
        picker.title = "选择 Codex 应用或命令"; picker.message = "可直接选择 Codex.app，或选择 codex 命令；不要选择登录凭据文件。"
        picker.canChooseFiles = true; picker.canChooseDirectories = false; picker.showsHiddenFiles = true
        picker.treatsFilePackagesAsDirectories = false
        if picker.runModal() == .OK, let path = picker.url?.path {
            guard CodexLocator.resolve(path) != nil else { settingError = "所选项目中没有找到 Codex 命令。请选择 Codex 应用，或可执行的 codex 文件。"; return }
            defaults.set(path, forKey: "codexPath"); reconnect()
        }
    }
    func openCodex() {
        for path in CodexApplications.paths {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url); return }
        }
        NSWorkspace.shared.open(URL(string: "https://developers.openai.com/codex/app/")!)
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
