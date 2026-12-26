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
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var settingError: String?
    var onChange: (() -> Void)?
    var onShowColorPicker: (() -> Void)?
    var onShowAnalysis: (() -> Void)?
    var onShowUsagePart: ((UsageGrouping, UsageDistribution.Part?) -> Void)?
    var isPreview = false
    private var reader = CodexRPC()
    private var timer: Timer?
    private let monitor = NWPathMonitor()
    private var online = true, sleeping = false, stopped = false
    private var lastAttempt: Date?
    private var job: Task<Void, Never>?
    private var generation = 0
    private let executableResolver: (() -> String?)?
    init(executableResolver: (() -> String?)? = nil) { self.executableResolver = executableResolver; super.init() }
    var codexPath: String? {
        if let executableResolver { return executableResolver() }
        return CodexApplications.find(custom: UserDefaults.standard.string(forKey: "codexPath"))
    }
    var displayedState: MeterState {
        if state.isQuota, let snapshot, !snapshot.isFresh(at: Date()) { return .stale }
        return state
    }
    var tooltip: String {
        guard displayedState.isQuota, let quota = snapshot?.tightest else { return "Looppix Meter · \(displayedState.title)" }
        return "Codex 剩余 \(quota.percentageText)% · \(quota.periodText)"
    }
    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.networkChanged(path.status == .satisfied) }
        }
        monitor.start(queue: DispatchQueue(label: "studio.looppix.meter.network"))
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.state.isQuota, let s = self.snapshot, !s.isFresh(at: Date()) { self.state = .stale; self.onChange?() }
                self.refresh()
            }
        }
        refresh()
    }
    func networkChanged(_ available: Bool) {
        guard !stopped else { return }
        let previous = online; online = available
        if !online { interrupt(); state = .offline; onChange?() }
        else if !previous { lastAttempt = nil; refresh(manual: true) }
    }
    func refresh(manual: Bool = false, panelOpened: Bool = false) {
        guard !isPreview, !stopped, !sleeping, online, !isRefreshing,
              RefreshPolicy.shouldRefresh(now: Date(), lastAttempt: lastAttempt, fetchedAt: snapshot?.fetchedAt, panelOpened: panelOpened, manual: manual) else { return }
        guard let path = codexPath else { state = .missing; onChange?(); return }
        lastAttempt = Date(); isRefreshing = true
        if snapshot == nil { state = .loading }
        generation += 1; let requestGeneration = generation
        let reader = CodexRPC(); self.reader = reader
        job = Task { [weak self] in
            let result = await Task.detached(priority: .utility) { () -> Result<UsageSnapshot, Error> in
                Result { try reader.fetch(path: path) }
            }.value
            guard let self, self.generation == requestGeneration, !self.stopped else { return }
            self.isRefreshing = false
            switch result {
            case .success(let snapshot): self.snapshot = snapshot; self.state = snapshot.state
            case .failure(let error):
                switch error as? ReaderError {
                case .login: self.state = .login
                case .missing: self.state = .missing
                default: self.state = .unavailable
                }
            }
            self.onChange?()
        }
    }
    private func interrupt(waitForExit: Bool = false) {
        generation += 1; reader.cancel(waitForExit: waitForExit); job?.cancel(); job = nil; isRefreshing = false
    }
    func reconnect() {
        interrupt(); lastAttempt = nil
        refresh(manual: true)
    }
    func sleep() { sleeping = true; interrupt(); state = .stale; onChange?() }
    func wake() {
        sleeping = false; lastAttempt = nil
        if !online { state = .offline; onChange?(); return }
        refresh(manual: true)
    }
    func stop() { stopped = true; timer?.invalidate(); monitor.cancel(); interrupt(waitForExit: true) }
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
            UserDefaults.standard.set(path, forKey: "codexPath"); reconnect()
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
