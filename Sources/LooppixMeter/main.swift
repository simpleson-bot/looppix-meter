import AppKit
import SwiftUI
import Combine
import MeterCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let isPreviewLaunch = LaunchMode.of(CommandLine.arguments) == .preview
    // Only this model may start programs, read records and send notices.
    private let model: MeterModel = AppDelegate.isPreviewLaunch ? AppDelegate.previewModel() : MeterModel(live: true)
    private static func previewModel() -> MeterModel {
        let args = CommandLine.arguments
        guard let at = args.firstIndex(of: "--scene"), args.count > at + 1 else { return PanelScene.codex.model() }
        if let scene = CompareScene(rawValue: args[at + 1].replacingOccurrences(of: "compare-", with: "")) { return scene.model() }
        return (PanelScene(rawValue: args[at + 1]) ?? .codex).model()
    }
    private var item: NSStatusItem!
    private let panel = StatusPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    private var panelHost: ClearMeterHost<MeterWindowContent>!
    private var outsideMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var demoWindow: NSWindow?
    private var analysisWindow: NSWindow?
    private var toolSettingsWindow: NSWindow?
    private var weeklyWindow: NSWindow?
    private lazy var weekly: WeeklyShareModel = WeeklyShareModel(outlet: AppDelegate.isPreviewLaunch ? nil : SystemWeeklyOutlet())
    private var quitting = false
    private lazy var keyForm: PurityKeyForm = PurityKeyForm(model: self.model)
    // A preview gets made-up tasks and never opens a record.
    private let analysis: UsageAnalysisModel = AppDelegate.isPreviewLaunch ? UsageAnalysisModel.sample() : UsageAnalysisModel()
    private var usageSubscription: AnyCancellable?
    private func installMenu() {
        let mainMenu = NSMenu()
        let appMenu = NSMenu(); appMenu.addItem(withTitle: I18n.t("settings.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem(); appItem.submenu = appMenu; mainMenu.addItem(appItem)
        // Without an Edit menu, Command-V does not reach the key field.
        let editMenu = NSMenu(title: I18n.t("mac.menu.edit"))
        editMenu.addItem(withTitle: I18n.t("mac.menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: I18n.t("mac.menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: I18n.t("mac.menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: I18n.t("mac.menu.all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(title: I18n.t("mac.menu.edit"), action: nil, keyEquivalent: ""); editItem.submenu = editMenu; mainMenu.addItem(editItem)
        let windowMenu = NSMenu(title: I18n.t("mac.menu.window")); windowMenu.addItem(withTitle: I18n.t("mac.menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowItem = NSMenuItem(title: I18n.t("mac.menu.window"), action: nil, keyEquivalent: ""); windowItem.submenu = windowMenu; mainMenu.addItem(windowItem)
        NSApp.mainMenu = mainMenu
    }

    // Reuse the current in-memory readings. No services, pickers or windows are reopened.
    private func languageChanged() {
        installMenu()
        item.button?.setAccessibilityLabel(I18n.t("mac.tray.spoken"))
        analysisWindow?.title = I18n.t("app.title.analysis")
        weeklyWindow?.title = I18n.t("app.title.weekly")
        toolSettingsWindow?.title = I18n.t("app.title.settings")
        if let date = analysis.updatedAt {
            model.usageDistribution = UsageDistribution.make(
                tasks: analysis.tasks, titles: analysis.titles, now: date, fileCount: analysis.fileCount,
                recordsMissing: analysis.skippedRecords > 0 || analysis.unreadableFiles > 0
            )
        } else { model.usageDistribution = .loading }
        updateWeekly(opening: weeklyWindow != nil && weekly.report != nil)
        updateItem()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installMenu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(togglePanel)
        item.button?.setAccessibilityLabel(I18n.t("mac.tray.spoken"))
        panel.animationBehavior = .none
        panel.isFloatingPanel = true; panel.hidesOnDeactivate = false
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.transient, .fullScreenAuxiliary, .moveToActiveSpace]
        panel.title = "Looppix Meter"
        panelHost = ClearMeterHost(rootView: MeterWindowContent(model: model))
        panelHost.wantsLayer = true; panelHost.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = panelHost
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closePanel() }
        }
        panel.onEscape = { [weak self] in
            guard let self else { return }
            if self.model.renamingID != nil { self.model.endRename(save: false) }
            else if self.model.frostControlsVisible { self.model.frostControlsVisible = false }
            else if self.model.resetDetailsVisible { self.model.resetDetailsVisible = false }
            else if self.model.purityPageVisible { self.model.closePurityPage() }
            else { self.closePanel() }
        }
        model.onLanguageChange = { [weak self] in self?.languageChanged() }
        model.onChange = { [weak self] in self?.modelChanged() }
        model.onShowColorPicker = { [weak self] in self?.closePanel() }
        model.onShowAnalysis = { [weak self] in
            guard let self else { return }
            // An open window keeps the project someone is looking at.
            if self.analysisWindow?.isVisible != true { self.analysis.tool = self.model.analysisTool }
            self.showAnalysis()
        }
        model.onShowWeekly = { [weak self] in self?.showWeekly() }
        model.onOpenPanel = { [weak self] in
            guard let self else { return }
            if self.panel.isVisible { self.positionPanel() } else { self.openPanel(refresh: true) }
        }
        model.onShowToolSettings = { [weak self] in
            guard let self else { return }
            self.showToolSettings(fromPanel: self.panel.isVisible)
        }
        model.onAnnounceUpdate = { [weak self] text in
            guard let window = self?.toolSettingsWindow, window.isVisible else { return }
            NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ])
        }
        model.onLeaveToolSettings = { [weak self] in self?.leaveToolSettings() }
        model.onShowUsagePart = { [weak self] tool, grouping, part in
            guard let self else { return }
            let chosen = part?.isOther == false ? part?.id : nil
            self.analysis.open(tool, project: grouping == .projects ? chosen : nil, task: grouping == .tasks ? chosen : nil)
            self.showAnalysis()
        }
        if !AppDelegate.isPreviewLaunch { usageSubscription = analysis.$updatedAt.compactMap { $0 }.sink { [weak self] date in
            guard let self else { return }
            self.model.codexFileCount = self.analysis.fileCount
            self.model.usageDistribution = UsageDistribution.make(
                tasks: self.analysis.tasks, titles: self.analysis.titles, now: date, fileCount: self.analysis.fileCount,
                recordsMissing: self.analysis.skippedRecords > 0 || self.analysis.unreadableFiles > 0
            )
            // This arrives just before the new date is stored.
            DispatchQueue.main.async { [weak self] in self?.updateWeekly() }
        } }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.model.sleep(); self?.analysis.pause() } })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.model.wake(); self?.analysis.start() } })
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--preview"), args.count > index + 1, let state = MeterState(rawValue: args[index + 1]) {
            if !args.contains("--scene") { model.applyPreview(state) }
            if let at = args.firstIndex(of: "--update"), args.count > at + 1, let scene = UpdateScene(rawValue: args[at + 1]) {
                scene.apply(to: model)
                if args.contains("--show-settings") { model.settingsReveal = .update }
            }
        } else if !args.contains("--render-previews") && !args.contains("--surface-demo") && !args.contains("--analysis-demo") { model.start(); analysis.start() }
        updateItem()
        if args.contains("--show-analysis") { analysis.tool = model.analysisTool; showAnalysis() }
        if args.contains("--show-weekly") { showWeekly() }
        if args.contains("--show-settings") { showToolSettings(fromPanel: false) }
        if args.contains("--analysis-demo") { model.applyPreview(.green); showAnalysis(sample: UsageAnalysisModel.sample(empty: args.contains("--empty"))) }
        if args.contains("--surface-demo") { model.applyPreview(.green); demoWindow = makeSurfaceDemo(theme: args.contains("--light") ? "light" : "dark") }
        if args.contains("--show") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.togglePanel() } }
        if let index = args.firstIndex(of: "--render-previews"), args.count > index + 1 {
            renderPreviews(to: URL(fileURLWithPath: args[index + 1])); NSApp.terminate(nil)
        }
    }
    private func showAnalysis(sample: UsageAnalysisModel? = nil) {
        closePanel()
        if analysisWindow == nil {
            let window = UsageAnalysisWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 600), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = I18n.t("app.title.analysis"); window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: UsageAnalysisView(analysis: sample ?? analysis, meter: model))
            window.appearance = model.preferredAppearance
            let target = sample ?? analysis
            window.onEscape = { [weak target, weak window] in
                if target?.selectedRankID != nil { target?.selectedRankID = nil } else { window?.performClose(nil) }
            }
            window.center(); analysisWindow = window
        }
        if sample == nil {
            analysis.refresh()
            if !AppDelegate.isPreviewLaunch { checkClaudeProject() }
        }
        NSApp.activate(ignoringOtherApps: true); analysisWindow?.makeKeyAndOrderFront(nil)
    }
    private func checkClaudeProject() {
        analysis.checkClaudeProject(model.claudeUsage, folder: ClaudeLocator.configDirectory(model.claudeFolder))
    }
    private func modelChanged() {
        updateItem()
        if !AppDelegate.isPreviewLaunch { checkClaudeProject() }
        updateWeekly()
    }
    // Every opening starts with hidden project names. The window keeps itself up to date while it is open.
    private func showWeekly() {
        closePanel()
        if weeklyWindow == nil {
            let window = UsageAnalysisWindow(contentRect: NSRect(origin: .zero, size: WeeklyView.size), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = I18n.t("app.title.weekly"); window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: WeeklyView(share: weekly, meter: model))
            // A closed window holds neither records nor a picture with names in it.
            window.onClose = { [weak self] in self?.weekly.reset() }
            window.center(); weeklyWindow = window
        }
        weeklyWindow?.appearance = model.preferredAppearance
        if weeklyWindow?.isVisible != true {
            // The picture without names is there before the window is.
            weekly.reset()
            updateWeekly(opening: true)
            weeklyWindow?.contentView?.layoutSubtreeIfNeeded()
            weeklyWindow?.displayIfNeeded()
        }
        if !AppDelegate.isPreviewLaunch { analysis.refresh() }
        NSApp.activate(ignoringOtherApps: true); weeklyWindow?.makeKeyAndOrderFront(nil)
        updateWeekly()
    }
    private func updateWeekly(opening: Bool = false) {
        guard let weeklyWindow else { return }
        if !AppDelegate.isPreviewLaunch {
            // Also while the window is minimized: what was read from the old folder has to go.
            weekly.follow(claude: model.claude.enabled ? ClaudeLocator.configDirectory(model.claudeFolder) : nil)
        }
        guard opening || weeklyWindow.isVisible else { return }
        let records = AppDelegate.isPreviewLaunch ? WeeklyScene.all.records() : WeeklyRecords.take(analysis, model)
        weekly.update(records, dark: model.usesDarkPalette)
    }
    // Opening this window only asks whether a key exists; the key itself is read when the user presses the check button.
    // From the panel it takes the panel's place; from anywhere else it opens in the middle.
    private func showToolSettings(fromPanel: Bool) {
        model.settingsOpened(fromPanel: fromPanel)
        let window: NSWindow = toolSettingsWindow ?? makeToolSettingsWindow()
        toolSettingsWindow = window
        window.appearance = model.preferredAppearance
        let alreadyOpen = window.isVisible
        if !alreadyOpen { keyForm.reset() }
        if fromPanel, let screen = panel.screen ?? NSScreen.main {
            window.setFrame(SettingsPlacement.frame(size: ToolSettingsView.size, panel: panel.frame, visible: screen.visibleFrame), display: alreadyOpen)
        } else if !alreadyOpen {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
        // Only now, so that the desktop does not flash between the two.
        closePanel()
        Task { @MainActor [weak self] in
            await self?.model.prepareToolSettings()
            await self?.model.refreshNotificationAccess()
        }
    }
    // An ordinary titled window, so that keyboard, VoiceOver and the close button work as everywhere else.
    // Its title bar is see-through and without text; the title stays for VoiceOver and the window list.
    private func makeToolSettingsWindow() -> UsageAnalysisWindow {
        let window = UsageAnalysisWindow(contentRect: NSRect(origin: .zero, size: ToolSettingsView.size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.animationBehavior = .none
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.title = I18n.t("app.title.settings"); window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ToolSettingsView(model: model, form: keyForm))
        // The window decides the height; a small screen gets a shorter one and the content scrolls.
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.onEscape = { [weak self] in self?.leaveToolSettings() }
        return window
    }
    // The arrow and Esc both lead to the panel. It kept its page and results while hidden, and going back to it
    // reads nothing. If the settings were opened from elsewhere, this is a new opening. The close button only closes.
    private func leaveToolSettings() {
        guard let window = toolSettingsWindow, window.isVisible else { return }
        openPanel(refresh: !model.settingsFromPanel)
        // Present the panel before dismissing the settings window underneath it.
        panel.displayIfNeeded()
        CATransaction.flush()
        window.close()
    }
    // The lowest remaining valid tool decides colour and number; purity never does.
    private func updateItem() {
        let state = model.trayState
        let statusColor = model.menuBarColor(state)
        if let button = item.button {
            let icon = NSImage(size: NSSize(width: 16, height: 20), flipped: true) { rect in
                let path = LogoMark().path(in: CGRect(x: 2, y: 0, width: 12, height: 20))
                let context = NSGraphicsContext.current!.cgContext
                context.setFillColor(statusColor.cgColor); context.addPath(path.cgPath); context.drawPath(using: .eoFill)
                return true
            }
            icon.isTemplate = false; button.image = icon
            button.imagePosition = .imageLeading
            button.title = model.showPercentage && state.isQuota ? " \(model.trayTool?.snapshot?.tightest?.percentageText ?? "—")%" : ""
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            button.toolTip = model.trayTooltip; button.setAccessibilityValue(model.trayTooltip)
        }
        let appearance = model.preferredAppearance
        panel.appearance = appearance
        analysisWindow?.appearance = appearance
        toolSettingsWindow?.appearance = appearance
        weeklyWindow?.appearance = appearance
        DispatchQueue.main.async { [weak self] in self?.positionPanel() }
    }
    private func positionPanel() {
        guard let button = item.button, let barWindow = button.window else { return }
        let size = panelHost.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        let anchor = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = barWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let room = max(240, anchor.minY - 6 - visible.minY - 8)
        if abs(model.panelRoom - room) > 0.5 {
            // The new limit reaches the measured size on the next pass.
            model.panelRoom = room
            DispatchQueue.main.async { [weak self] in self?.positionPanel() }
        }
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        let y = max(visible.minY + 8, anchor.minY - 6 - size.height)
        let frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: panel.isVisible) }
    }
    private func closePanel() {
        model.panelClosed()
        panel.orderOut(nil)
    }
    @objc private func togglePanel() {
        if panel.isVisible { closePanel(); return }
        openPanel(refresh: true)
    }
    private func openPanel(refresh: Bool) {
        if refresh { model.refreshAll(panelOpened: true) }
        positionPanel()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let demoWindow { NSApp.activate(ignoringOtherApps: true); demoWindow.makeKeyAndOrderFront(nil) }
        else if let analysisWindow, analysisWindow.isVisible { NSApp.activate(ignoringOtherApps: true); analysisWindow.makeKeyAndOrderFront(nil) }
        else if !panel.isVisible { togglePanel() }
        return false
    }
    // Reads that are still running get a moment to end their programs. The main thread stays free meanwhile.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if AppDelegate.isPreviewLaunch { return .terminateNow }
        if quitting { return .terminateLater }
        quitting = true
        let deadline = DispatchTime.now() + 4
        let reply = ExitWait.Reply(deadline: deadline) { sender.reply(toApplicationShouldTerminate: true) }
        model.stop()
        analysis.pause()
        closePanel()
        Task { @MainActor [weak self] in
            await self?.model.shutDown(until: deadline)
            reply.finish()
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) {
        model.stop(); analysis.pause()
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if item != nil { NSStatusBar.system.removeStatusItem(item) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        demoWindow != nil
    }
    private func renderPreviews(to directory: URL) {
        let writer = PreviewWriter(directory: directory)
        func render(_ preview: MeterModel, theme: String, name: String, controls: Bool = false, toolSettings: Bool = false, fullLength: Bool = false) {
            let view = Group {
                if controls {
                    FrostControls(model: preview).background(Color(nsColor: .windowBackgroundColor))
                } else if toolSettings {
                    ToolSettingsView(model: preview, form: PurityKeyForm(model: preview), fullLength: fullLength)
                } else if preview.frostControlsVisible { MeterWindowContent(model: preview) }
                else { MeterPanel(model: preview) }
            }
            writer.save(view, theme: theme, name: name)
        }
        for theme in ["light", "dark"] {
            for state in MeterState.allCases {
                let preview = MeterModel(preview: true); preview.applyPreview(state); preview.appearance = theme; preview.textSizeRaw = "standard"; preview.backgroundRaw = "solid"; preview.accentHex = "#199A61"; preview.frostTransparency = FrostTransparency.defaultValue
                render(preview, theme: theme, name: state.rawValue)
            }
            for size in MeterTextSize.allCases {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.textSizeRaw = size.rawValue; preview.backgroundRaw = "solid"; preview.accentHex = "#199A61"; preview.frostTransparency = FrostTransparency.defaultValue
                render(preview, theme: theme, name: "font-" + size.rawValue)
                preview.usageGrouping = .tasks
                render(preview, theme: theme, name: "tasks-font-" + size.rawValue)
                preview.usageGrouping = .projects
                preview.backgroundRaw = "frosted"
                render(preview, theme: theme, name: "controls-" + size.rawValue, controls: true)
                preview.frostControlsVisible = true
                render(preview, theme: theme, name: "settings-" + size.rawValue)
            }
            for creditState in ["none", "zero", "no-expiry"] {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.textSizeRaw = "standard"; preview.backgroundRaw = "solid"; preview.accentHex = "#199A61"; preview.frostTransparency = FrostTransparency.defaultValue
                let sample = preview.snapshot!
                let credits: ResetCredits? = creditState == "none" ? nil : ResetCredits(availableCount: creditState == "zero" ? 0 : 2, earliestKnownExpiration: nil)
                preview.snapshot = UsageSnapshot(windows: sample.windows, fetchedAt: sample.fetchedAt, resetCredits: credits)
                render(preview, theme: theme, name: "credits-" + creditState)
            }
        }
        for theme in ["light", "dark"] {
            func demo(_ purity: PurityResult?, size: MeterTextSize) -> MeterModel {
                let preview = MeterModel.demo(purity: purity); preview.applyPreview(.green); preview.appearance = theme
                preview.textSizeRaw = size.rawValue; preview.backgroundRaw = "solid"; preview.accentHex = "#199A61"
                return preview
            }
            for size in MeterTextSize.allCases {
                let preview = demo(PurityResult.sample(.f), size: size)
                render(preview, theme: theme, name: "tools-codex-" + size.rawValue)
                preview.selectTool(.antigravity)
                render(preview, theme: theme, name: "tools-antigravity-" + size.rawValue)
                preview.openPurityPage()
                render(preview, theme: theme, name: "purity-font-" + size.rawValue)
                // A low screen: the page keeps its header and scrolls below it.
                preview.panelRoom = 420
                render(preview, theme: theme, name: "purity-low-" + size.rawValue)
                preview.panelRoom = .infinity
                render(preview, theme: theme, name: "tool-settings-" + size.rawValue, toolSettings: true)
            }
            for size in [MeterTextSize.standard, .extraLarge] {
                let preview = demo(PurityResult.sample(.f), size: size)
                UpdateScene.available.apply(to: preview)
                render(preview, theme: theme, name: "update-panel-codex-" + size.rawValue)
                preview.selectTool(.antigravity)
                render(preview, theme: theme, name: "update-panel-antigravity-" + size.rawValue)
            }
            for scene in UpdateScene.allCases {
                let preview = demo(nil, size: .standard)
                scene.apply(to: preview)
                render(preview, theme: theme, name: "update-" + scene.rawValue, toolSettings: true, fullLength: true)
            }
            for scene in [UpdateScene.available, .long, .failed] {
                let preview = demo(nil, size: .extraLarge)
                scene.apply(to: preview)
                render(preview, theme: theme, name: "update-" + scene.rawValue + "-extraLarge", toolSettings: true, fullLength: true)
            }
            for grade in [PurityGrade.aPlus, .a, .b, .c, .d, .f, .unknown] {
                let preview = demo(PurityResult.sample(grade), size: .standard); preview.openPurityPage()
                render(preview, theme: theme, name: "purity-" + grade.rawValue)
            }
            for scene in PurityScene.allCases {
                let preview = scene.model(); preview.applyPreview(.green); preview.appearance = theme
                preview.textSizeRaw = "standard"; preview.backgroundRaw = "solid"; preview.accentHex = "#199A61"
                preview.openPurityPage()
                render(preview, theme: theme, name: "purity-" + scene.rawValue)
            }
        }
        for theme in ["light", "dark"] {
            for palette in UsageColorScheme.allCases {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.backgroundRaw = "solid"
                preview.textSizeRaw = "standard"; preview.usagePaletteRaw = palette.rawValue; preview.usageGrouping = .tasks
                if palette == .custom { preview.usageCustomColors = ["#E9724C", "#4263C7", "#9740B8", "#2E976E"] }
                render(preview, theme: theme, name: "palette-" + palette.rawValue)
            }
        }
        for theme in ["light", "dark"] {
            for kind in ["empty", "full"] {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.backgroundRaw = "solid"
                preview.textSizeRaw = MeterTextSize.allCases.last!.rawValue
                preview.usageDistribution = kind == "empty" ? .empty : UsageDistribution(projects: [.init(id: "one", title: I18n.t("mac.demo.singleProject"), tokens: 100, help: I18n.t("mac.demo.project"))], tasks: [.init(id: "one", title: I18n.t("mac.demo.singleTask"), tokens: 100, help: I18n.t("mac.demo.task"))], total: 100)
                render(preview, theme: theme, name: "summary-" + kind)
                preview.usageGrouping = .tasks
                render(preview, theme: theme, name: "summary-tasks-" + kind)
            }
        }
        for theme in ["light", "dark"] {
            for style in MeterBackgroundStyle.allCases {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.textSizeRaw = "standard"; preview.accentHex = "#199A61"; preview.frostTransparency = FrostTransparency.defaultValue; preview.backgroundRaw = style.rawValue
                render(preview, theme: theme, name: "background-" + style.rawValue)
                render(preview, theme: theme, name: "controls-" + style.rawValue, controls: true)
            }
            for value in [0.0, 50.0, 100.0] {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.textSizeRaw = "standard"; preview.backgroundRaw = "frosted"; preview.accentHex = "#199A61"; preview.frostTransparency = value
                render(preview, theme: theme, name: "frost-" + String(Int(value)))
            }
            for (name, hex) in [("green", "#199A61"), ("blue", "#3478F6"), ("cyan", "#00A6B0"), ("purple", "#9B69E8"), ("white", "#FFFFFF")] {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme; preview.textSizeRaw = "standard"; preview.backgroundRaw = "solid"; preview.accentHex = hex
                render(preview, theme: theme, name: "accent-" + name)
            }
        }
        for theme in ["light", "dark"] {
            for variant in ["standard", "largest", "empty", "detail", "largest-detail", "missing-instruction", "palette-colorful", "palette-custom", "conversation"] {
                let preview = MeterModel(preview: true); preview.applyPreview(.green); preview.appearance = theme
                if variant == "palette-colorful" { preview.usagePaletteRaw = "colorful" }
                if variant == "palette-custom" { preview.usagePaletteRaw = "custom"; preview.usageCustomColors = ["#D8583B", "#5278D4", "#329C86", "#C28A2F"] }
                preview.textSizeRaw = variant == "largest" ? "extraLarge" : "standard"
                if variant.contains("largest") { preview.textSizeRaw = MeterTextSize.allCases.last!.rawValue }
                let demo = UsageAnalysisModel.sample(empty: variant == "empty")
                if variant == "conversation" { demo.byConversation = true }
                if variant == "missing-instruction" { for i in demo.tasks.indices { demo.tasks[i].instruction = nil } }
                if variant.contains("detail") {
                    demo.selectedProject = "/Projects/Looppix Meter"
                    if variant.contains("largest"), let index = demo.tasks.firstIndex(where: { $0.tokens.total == 420_000 }) {
                        demo.tasks[index].instruction = TaskInstruction(I18n.t("mac.demo.fix") + String(repeating: I18n.t("mac.demo.local"), count: 40))
                    }
                    demo.selectedRankID = demo.ranks.first?.id
                }
                writer.save(UsageAnalysisView(analysis: demo, meter: preview), theme: theme, name: "analysis-" + variant, size: CGSize(width: 740, height: 600))
            }
        }
        PreviewScenes.render(writer)
        writer.finish()
        print("Rendered light/dark states, text sizes and reset-credit variants to \(directory.path)")
    }
}

let launch = LaunchMode.of(CommandLine.arguments)
if let index = CommandLine.arguments.firstIndex(of: "--lang") {
    guard launch == .preview, CommandLine.arguments.count > index + 1,
          let language = AppLanguage(rawValue: CommandLine.arguments[index + 1]) else {
        FileHandle.standardError.write(Data("Use --lang zh-Hans|zh-Hant|en with a preview.\n".utf8))
        exit(2)
    }
    I18n.current = language
} else if launch == .app && !CommandLine.arguments.contains("--check-resources") {
    I18n.current = AppLanguage.resolve(UserDefaults.standard.string(forKey: "language"))
}
if case .refused(let reason) = launch {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(2)
} else if CommandLine.arguments.contains("--check-resources") {
    // Run by build.sh and package.sh on the finished app: both tables must come from inside the bundle.
    let file = PlaceNames.bundledURL?.standardizedFileURL.path ?? ""
    let folder = Bundle.main.bundleURL.standardizedFileURL.path + "/Contents/Resources/"
    let networks = HostingNetworks.bundledURL?.standardizedFileURL.path ?? ""
    let listed = networks.hasPrefix(folder) && HostingNetworks.count == 12_538 && Bundle.main.url(forResource: "ipverse-as-metadata", withExtension: "txt") != nil
    let resources = Bundle.main.resourceURL?.standardizedFileURL.path == String(folder.dropLast())
    I18n.current = .hant
    let traditional = PlaceNames.city("US", "New York") == "紐約" && PlaceNames.region("US", "New York") == "紐約州"
    I18n.current = .hans
    let found = resources && I18n.validResources && traditional && file.hasPrefix(folder) && PlaceNames.isLoaded && PlaceNames.city("US", "New York") == "纽约" && PlaceNames.region("US", "New York") == "纽约州"
    print(found ? "Bundled place names: OK" : "Bundled place names: MISSING")
    print(listed ? "Bundled hosting networks: OK (\(HostingNetworks.count))" : "Bundled hosting networks: MISSING OR WRONG (\(HostingNetworks.count))")
    exit(found && listed ? 0 : 1)
} else if CommandLine.arguments.contains("--check-usage") {
    let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path)
    let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Looppix Meter/usage-index-v2.json")
    let index = UsageIndex(codexHome: home, cacheURL: cache)
    let result = index.scan()
    let next = index.scan()
    let safe: [String: Any] = ["files": result.fileCount, "tasks": result.tasks.count, "active": result.activeCount, "partial": result.tasks.filter { $0.partial }.count, "tokens": result.tasks.reduce(Int64(0)) { $0 + $1.tokens.total }, "projects": Set(result.tasks.map(\.project)).count, "skipped": result.skippedRecords, "unreadable": result.unreadableFiles, "bytesRead": result.bytesRead, "secondScanBytes": next.bytesRead, "namedConversations": ConversationTitles.read(codexHome: home).count, "namedTasks": result.tasks.filter { $0.instruction?.title.isEmpty == false }.count, "excerptTruncated": result.tasks.filter { $0.instruction?.truncated == true }.count]
    print(String(decoding: try JSONSerialization.data(withJSONObject: safe, options: [.sortedKeys]), as: UTF8.self))
    exit(result.unreadableFiles == 0 ? 0 : 1)
} else if CommandLine.arguments.contains("--check") {
    let located = MainActor.assumeIsolated { CodexApplications.find(custom: UserDefaults.standard.string(forKey: "codexPath")) }
    if let path = located {
        do {
            let snapshot = try CodexRPC().fetch(path: path)
            let safe: [String: Any] = ["state": snapshot.state.rawValue, "windowCount": snapshot.windows.count,
                "remaining": snapshot.tightest?.remaining ?? -1, "resetCount": snapshot.resetCredits?.availableCount ?? -1, "periodsMinutes": snapshot.windows.map { $0.durationMinutes ?? -1 },
                "resetsAt": snapshot.windows.map { $0.resetsAt?.timeIntervalSince1970 ?? -1 }]
            let data = try JSONSerialization.data(withJSONObject: safe, options: [.sortedKeys])
            print(String(data: data, encoding: .utf8)!); exit(snapshot.state.isQuota ? 0 : 2)
        } catch { print("Codex read failed: \(error)"); exit(1) }
    } else { print("Codex executable missing"); exit(1) }
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
