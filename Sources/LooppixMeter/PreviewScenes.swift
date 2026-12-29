import AppKit
import SwiftUI
import MeterCore

// Writes views as pictures into one folder. Everything in them is made up; nothing is read, sent or copied.
@MainActor final class PreviewWriter {
    let directory: URL
    private(set) var metrics: [String: [String: Double]] = [:]

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    // Without a size the view gets its natural one.
    func save<Content: View>(_ content: Content, theme: String, name: String, size: CGSize? = nil) {
        let view = content.environment(\.locale, I18n.current.locale).environment(\.colorScheme, theme == "dark" ? .dark : .light).environment(\.controlActiveState, .key)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size ?? host.fittingSize)
        metrics[theme + "-" + name] = ["width": Double(host.frame.width), "height": Double(host.frame.height)]
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: theme == "dark" ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) { write(png, theme + "-" + name) }
        }
        window.contentView = nil
    }
    func save(picture: CGImage, theme: String, name: String) {
        metrics[theme + "-" + name] = ["width": Double(picture.width), "height": Double(picture.height)]
        if let png = WeeklyPicture.png(picture) { write(png, theme + "-" + name) }
    }
    func finish() {
        guard let data = try? JSONSerialization.data(withJSONObject: metrics, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: directory.appendingPathComponent("render-metrics.json"))
    }
    private func write(_ png: Data, _ name: String) {
        try? png.write(to: directory.appendingPathComponent(name + ".png"))
    }
}

// The pictures that came with 0.9.9.
@MainActor enum PreviewScenes {
    static func render(_ writer: PreviewWriter) {
        for theme in ["light", "dark"] {
            panels(writer, theme)
            comparisons(writer, theme)
            settings(writer, theme)
            analyses(writer, theme)
            weekly(writer, theme)
        }
    }
    private static func dress(_ model: MeterModel, _ theme: String, _ size: MeterTextSize) {
        model.appearance = theme
        model.textSizeRaw = size.rawValue
        model.backgroundRaw = "solid"
        model.accentHex = "#199A61"
    }
    private static func panels(_ writer: PreviewWriter, _ theme: String) {
        for scene in PanelScene.allCases {
            let model = scene.model()
            dress(model, theme, scene == .forecastShort ? .extraLarge : .standard)
            writer.save(MeterPanel(model: model), theme: theme, name: "panel-" + scene.rawValue)
        }
        // Three tabs at the same height, also with the largest text.
        for size in [MeterTextSize.standard, .extraLarge] {
            let model = PanelScene.claude.model()
            dress(model, theme, size)
            for tool in [QuotaToolId.claude, .antigravity, .codex] {
                model.selectTool(tool)
                writer.save(MeterPanel(model: model), theme: theme, name: "three-" + tool.rawValue + "-" + size.rawValue)
            }
        }
        for scene in [PanelScene.groups, .paused, .login, .nothing] {
            let model = scene.model()
            dress(model, theme, .extraLarge)
            writer.save(MeterPanel(model: model), theme: theme, name: "panel-" + scene.rawValue + "-extraLarge")
        }
    }
    private static func comparisons(_ writer: PreviewWriter, _ theme: String) {
        for scene in CompareScene.allCases {
            let model = scene.model()
            dress(model, theme, .standard)
            writer.save(MeterPanel(model: model), theme: theme, name: "compare-" + scene.rawValue)
        }
        let large = CompareScene.open.model()
        dress(large, theme, .extraLarge)
        writer.save(MeterPanel(model: large), theme: theme, name: "compare-open-extraLarge")
    }
    private static func settings(_ writer: PreviewWriter, _ theme: String) {
        for name in SettingsScene.allCases {
            let model = name.model()
            dress(model, theme, .standard)
            save(writer, model, theme, "settings-page-" + name.rawValue)
        }
        for name in [SettingsScene.advanced, .denied] {
            let model = name.model()
            dress(model, theme, .extraLarge)
            save(writer, model, theme, "settings-page-" + name.rawValue + "-extraLarge")
        }
    }
    private static func save(_ writer: PreviewWriter, _ model: MeterModel, _ theme: String, _ name: String) {
        writer.save(ToolSettingsView(model: model, form: PurityKeyForm(model: model), fullLength: true), theme: theme, name: name)
    }
    private static func analyses(_ writer: PreviewWriter, _ theme: String) {
        for scene in AnalysisScene.allCases {
            for size in [MeterTextSize.standard, .extraLarge] {
                let (analysis, model) = scene.models()
                dress(model, theme, size)
                let name = "analysis-" + scene.rawValue + (size == .extraLarge ? "-extraLarge" : "")
                writer.save(UsageAnalysisView(analysis: analysis, meter: model), theme: theme, name: name, size: CGSize(width: 740, height: 600))
            }
        }
    }
    private static func weekly(_ writer: PreviewWriter, _ theme: String) {
        let dark = theme == "dark"
        for scene in WeeklyScene.allCases {
            let share = scene.model(dark: dark)
            let model = PanelScene.claude.model()
            dress(model, theme, .standard)
            writer.save(WeeklyView(share: share, meter: model), theme: theme, name: "weekly-" + scene.rawValue, size: WeeklyView.size)
            if let picture = share.picture { writer.save(picture: picture, theme: theme, name: "weekly-card-" + scene.rawValue) }
        }
        let large = PanelScene.claude.model()
        dress(large, theme, .extraLarge)
        writer.save(WeeklyView(share: WeeklyScene.incomplete.model(dark: dark), meter: large), theme: theme, name: "weekly-extraLarge", size: WeeklyView.size)
    }
}

enum SettingsScene: String, CaseIterable {
    case normal, advanced, denied, missing, searching, paused, update
    case alertsOff = "alerts-off"

    @MainActor func model() -> MeterModel {
        let model: MeterModel
        switch self {
        case .missing, .searching: model = (self == .missing ? PanelScene.nothing : .searching).model()
        case .paused: model = PanelScene.paused.model()
        default: model = PanelScene.claude.model()
        }
        switch self {
        case .advanced:
            model.claudePath = I18n.t("mac.demo.path")
            model.claudeFolder = I18n.t("mac.demo.config")
            model.applyPreviewSettings(folderUsable: false)
            model.openAdvanced = Set(QuotaToolId.allCases)
        case .denied: model.applyPreviewSettings(notificationsDenied: true)
        case .missing: model.openAdvancedOnTrouble()
        case .update: UpdateScene.available.apply(to: model)
        case .alertsOff: model.setQuotaAlerts(low: false, recovery: false)
        default: break
        }
        return model
    }
}

// The analysis window with Claude in it. The pictures of the Codex side are older and made in main.swift.
enum AnalysisScene: String, CaseIterable {
    case claude, project = "claude-project", kept = "claude-kept", none = "claude-none", off = "claude-off", partial = "claude-partial"
    case codexKept = "codex-kept"

    @MainActor func models() -> (UsageAnalysisModel, MeterModel) {
        let analysis = UsageAnalysisModel.sample()
        let scene: PanelScene = self == .none ? .recordsNone : self == .partial ? .recordsPartial : .claude
        let model = self == .off ? MeterModel.demo() : scene.model()
        analysis.tool = self == .codexKept ? .codex : .claude
        switch self {
        case .project: analysis.selectedProject = "/Projects/Looppix Meter"
        case .kept, .codexKept: analysis.selectedProject = I18n.t("mac.demo.old")
        default: break
        }
        return (analysis, model)
    }
}
