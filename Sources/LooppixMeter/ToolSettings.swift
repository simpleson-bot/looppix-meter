import AppKit
import Combine
import SwiftUI
import MeterCore

// Holds only what the user is typing. The saved key is never read back into the field.
@MainActor final class PurityKeyForm: ObservableObject {
    @Published var input = ""
    @Published private var message: (() -> String)?
    var notice: String? { message?() }
    @Published private(set) var noticeIsError = false
    @Published private(set) var working = false
    private let model: MeterModel
    init(model: MeterModel) { self.model = model }

    func reset() {
        input = ""
        if !working { message = nil; noticeIsError = false }
    }
    func save() async {
        guard !working, !model.isPreview else { return }
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { show({ I18n.t("mac.key.enter") }, error: true); return }
        working = true; message = nil
        do {
            try await model.savePurityKey(key)
            input = ""
            show({ I18n.t("mac.key.saved") }, error: false)
        } catch {
            show({ PurityText.keyFailure(error, clearing: false) }, error: true)
        }
        working = false
    }
    func clear() async {
        guard !working, !model.isPreview else { return }
        working = true; message = nil
        do {
            try await model.clearPurityKey()
            input = ""
            show({ I18n.t("mac.key.cleared") }, error: false)
        } catch {
            show({ PurityText.keyFailure(error, clearing: true) }, error: true)
        }
        working = false
    }
    private func show(_ text: @escaping () -> String, error: Bool) { message = text; noticeIsError = error }
}

// Window frames in screen coordinates, which may be negative on a display to the left.
enum SettingsPlacement {
    // Right and top edges line up with the panel, so going there and back stays in one place.
    static func frame(size: NSSize, panel: NSRect, visible: NSRect) -> NSRect {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        let x = min(max(panel.maxX - width, visible.minX), visible.maxX - width)
        let y = min(max(panel.maxY - height, visible.minY), visible.maxY - height)
        return NSRect(x: x, y: y, width: width, height: height)
    }
}

enum SettingsGroup: String {
    case top, alerts, claude, antigravity, codex, key, update
}

// What the settings say about each tool. Not found and switched off by the user are two different things.
extension MeterModel {
    var claudeStatusText: String {
        let status = claude.status
        if !status.enabled && claudeEnabledPreference == nil {
            if claudeSearching { return I18n.t("settings.claude.statusSearching") }
            return I18n.t("mac.status.noClaude")
        }
        if status.state == .missing {
            return I18n.t("mac.status.claude") + (claudePath == nil ? I18n.t("mac.status.pickClaude") : I18n.t("mac.status.pickAgain"))
        }
        let explained: [MeterState] = [.paused, .login, .unavailable]
        return I18n.t("mac.status.prefix") + status.statusTitle + (explained.contains(status.state) ? I18n.t("mac.stop") + status.statusDetail : "")
    }
    var antigravityStatusText: String {
        let status = antigravity.status
        if antigravityUnfound && antigravitySearching { return I18n.t("settings.agy.statusSearching") }
        if antigravityUnfound || status.state == .missing {
            return I18n.t("mac.status.agy") + (antigravityPath == nil ? I18n.t("mac.status.pickAgy") : I18n.t("mac.status.pickAgain"))
        }
        let explained: [MeterState] = [.login, .unavailable, .updateRequired]
        return I18n.t("mac.status.prefix") + status.statusTitle + (explained.contains(status.state) ? I18n.t("mac.stop") + status.statusDetail : "")
    }
    var codexStatusText: String {
        let shown = displayedState
        if shown == .missing { return I18n.t("mac.status.codex") }
        return I18n.t("mac.status.prefix") + shown.title(for: .codex)
    }
    // The saved program is gone. Only then is there something to say below its path.
    var claudeProgramProblem: String? {
        if let claudePathError { return claudePathError }
        guard claudePath != nil, claude.state == .missing else { return nil }
        return I18n.t("settings.claude.missingProgram")
    }
    var claudeFolderProblem: String? {
        if let claudeFolderError { return claudeFolderError }
        return claudeFolderUsable ? nil : I18n.t("settings.claude.missingFolder")
    }
    // What the choices under "高级" may help with. Switched off by the user, nothing is wrong.
    func hasTrouble(_ tool: QuotaToolId) -> Bool {
        switch tool {
        case .codex: return state == .missing
        case .antigravity:
            return antigravity.state == .missing || (!antigravity.enabled && antigravityEnabledPreference == nil && antigravityPath != nil && !antigravitySearching)
        case .claude:
            if claudeEnabledPreference == false { return false }
            if !claude.enabled { return claudeEnabledPreference == nil && !claudeSearching }
            let states: [MeterState] = [.missing, .login, .unavailable]
            return states.contains(claude.state) || !claudeFolderUsable
        }
    }
    // Opens "高级" once when the trouble starts. After that the user may fold it again.
    func openAdvancedOnTrouble() {
        for tool in QuotaToolId.allCases {
            if !hasTrouble(tool) { troubleShown.remove(tool); continue }
            if troubleShown.insert(tool).inserted { openAdvanced.insert(tool) }
        }
    }
    // Every opening starts at the top, unless something asked for a group of its own.
    func settingsOpened(fromPanel: Bool) {
        settingsFromPanel = fromPanel
        claudePathError = nil; claudeFolderError = nil; antigravityPathError = nil; codexPathError = nil
        if settingsReveal == nil { settingsReveal = .top }
        if let group = settingsReveal, let tool = QuotaToolId(rawValue: group.rawValue) { openAdvanced.insert(tool) }
        openAdvancedOnTrouble()
        checkClaudeFolder()
        settingsOpenings += 1
    }
    static let notificationSettings = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
}

struct ToolSettingsView: View {
    @ObservedObject var model: MeterModel
    @ObservedObject var form: PurityKeyForm
    // Preview images show every group at its natural height instead of a scrolling window.
    var fullLength = false
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 420, height: 620)

    var body: some View {
        VStack(spacing: 0) {
            // Outside the scrolling part, so the way back is always in view.
            MeterBackHeader(model: model, title: I18n.t("panel.settings.name"), help: I18n.t("settings.back.help"), spoken: I18n.t("mac.backPanel")) {
                model.onLeaveToolSettings?()
            }
            if fullLength { groups } else { scrollingGroups }
        }
        .frame(width: Self.size.width)
        .frame(minHeight: 240, idealHeight: fullLength ? nil : Self.size.height, maxHeight: .infinity, alignment: .top)
        // Runs up behind the transparent title bar, so that the window looks like one piece.
        .background { MeterInk.surface(scheme).ignoresSafeArea() }
        .onExitCommand { model.onLeaveToolSettings?() }
        .environment(\.locale, I18n.current.locale)
        .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
    private var groups: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let version = model.updateNotice { updateHint(version) }
            SettingsCard(model: model, title: I18n.t("settings.group.general")) { GeneralSettings(model: model) }
            SettingsCard(model: model, title: I18n.t("settings.group.appearance")) { AppearanceSettings(model: model) }
            SettingsCard(model: model, title: I18n.t("settings.group.alerts")) { AlertSettings(model: model) }.id(SettingsGroup.alerts)
            SettingsCard(model: model, title: "Claude") { ClaudeSettings(model: model) }.id(SettingsGroup.claude)
            SettingsCard(model: model, title: "Antigravity") { AntigravitySettings(model: model) }.id(SettingsGroup.antigravity)
            SettingsCard(model: model, title: "Codex") { CodexSettings(model: model) }.id(SettingsGroup.codex)
            SettingsCard(model: model, title: I18n.t("panel.network.help")) { PurityKeySettings(model: model, form: form) }.id(SettingsGroup.key)
            SettingsCard(model: model, title: I18n.t("settings.group.updates")) { UpdateSection(model: model) }.id(SettingsGroup.update)
            VStack(alignment: .leading, spacing: 8) {
                Button(I18n.t("settings.quit")) { NSApplication.shared.terminate(nil) }.font(.system(size: model.scaled(12)))
                SettingsNote(model: model, text: MeterVersion.name + I18n.t("mac.about"))
            }
        }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func updateHint(_ version: String) -> some View {
        HStack {
            Text(verbatim: I18n.t("mac.newVersion") + version).font(.system(size: model.scaled(12), weight: .semibold))
            Spacer(minLength: 8)
            Button(I18n.t("update.hintGo")) { model.expandUpdate(); model.settingsReveal = .update }.font(.system(size: model.scaled(11)))
        }.padding(12).background(PurityPage.green.opacity(0.14)).clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private var scrollingGroups: some View {
        ScrollViewReader { proxy in
            ScrollView { groups.id(SettingsGroup.top) }
                .onAppear { reveal(proxy) }
                .onChange(of: model.settingsReveal) { _, _ in reveal(proxy) }
                .onChange(of: model.settingsOpenings) { _, _ in reveal(proxy) }
        }
    }
    // One pass later, when everything unfolded already has its height. Moves the page only, never the focus.
    private func reveal(_ proxy: ScrollViewProxy) {
        guard let group = model.settingsReveal else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(group, anchor: .top)
            model.settingsReveal = nil
        }
    }
}

struct SettingsCard<Content: View>: View {
    @ObservedObject var model: MeterModel
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: model.scaled(12), weight: .semibold)).foregroundStyle(MeterInk.secondary(scheme))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme), lineWidth: 0.5))
        }
    }
}

struct SettingsNote: View {
    @ObservedObject var model: MeterModel
    let text: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(verbatim: text).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsProblem: View {
    @ObservedObject var model: MeterModel
    let text: String
    var isError = true
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(verbatim: text).font(.system(size: model.scaled(11), weight: .medium))
            .foregroundStyle(isError ? Color(nsColor: model.interfaceColor(.red, dark: scheme == .dark)) : Color.primary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// The rarely needed choices of one tool, folded away.
struct AdvancedSettings<Content: View>: View {
    @ObservedObject var model: MeterModel
    let tool: QuotaToolId
    @ViewBuilder let content: Content
    private var expanded: Binding<Bool> {
        Binding(
            get: { model.openAdvanced.contains(tool) },
            set: { open in if open { model.openAdvanced.insert(tool) } else { model.openAdvanced.remove(tool) } }
        )
    }
    var body: some View {
        DisclosureGroup(isExpanded: expanded) {
            VStack(alignment: .leading, spacing: 8) { content }.padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(I18n.t("settings.advanced")).font(.system(size: model.scaled(12)))
        }.accessibilityLabel(tool.displayName + I18n.t("mac.advanced"))
    }
}

// One chosen location: its name, the path cut to fit with the full one in the tooltip and read out, and what is wrong with it.
struct SettingsPlace: View {
    @ObservedObject var model: MeterModel
    let label: String
    let path: String?
    let automatic: String
    let problem: String?
    @Environment(\.colorScheme) private var scheme
    private var shown: String { path.map { TaskUsageSummary.shortPath($0) } ?? automatic }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: model.scaled(11), weight: .medium))
                Text(verbatim: shown).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true).help(shown)
            }.accessibilityElement(children: .ignore).accessibilityLabel(label + I18n.t("purity.detail.deductionSep") + shown)
            if let problem { SettingsProblem(model: model, text: problem) }
        }
    }
}

struct GeneralSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        Toggle(I18n.t("mac.tray.percent"), isOn: $model.showPercentage).font(.system(size: model.scaled(12)))
        Toggle(I18n.t("settings.general.loginStart"), isOn: Binding(get: { model.launchAtLogin }, set: { model.toggleLogin($0, inSettings: true) }))
            .font(.system(size: model.scaled(12)))
        if let error = model.loginError { SettingsProblem(model: model, text: error) }
    }
}

struct AppearanceSettings: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme
    private static var presets: [(String, String)] { [(I18n.t("settings.appearance.accent.green"), "#199A61"), (I18n.t("settings.appearance.accent.blue"), "#3478F6"), (I18n.t("settings.appearance.accent.teal"), "#00A6B0"), (I18n.t("settings.appearance.accent.purple"), "#9B69E8")] }
    var body: some View {
        Group {
            row(I18n.t("settings.appearance.language")) {
                Picker(I18n.t("settings.appearance.language"), selection: $model.language) {
                    Text(I18n.t("settings.appearance.languageSystem")).tag("system")
                    Text(verbatim: "简体中文").tag("zh-Hans")
                    Text(verbatim: "繁體中文").tag("zh-Hant")
                    Text(verbatim: "English").tag("en")
                }.accessibilityIdentifier("appearance.language")
            }
            row(I18n.t("settings.appearance.fontSize")) {
                Picker(I18n.t("settings.appearance.fontSize"), selection: $model.textSizeRaw) {
                    ForEach(MeterTextSize.allCases, id: \.rawValue) { size in Text(size.title).tag(size.rawValue) }
                }
            }
            row(I18n.t("settings.appearance.theme")) {
                Picker(I18n.t("settings.appearance.theme"), selection: $model.appearance) {
                    Text(I18n.t("settings.appearance.theme.system")).tag("system"); Text(I18n.t("settings.appearance.theme.light")).tag("light"); Text(I18n.t("settings.appearance.theme.dark")).tag("dark")
                }
            }
            row(I18n.t("settings.appearance.accent")) { accents }
            row(I18n.t("settings.appearance.palette")) {
                Picker(I18n.t("settings.appearance.palette"), selection: $model.usagePaletteRaw) {
                    ForEach(UsageColorScheme.allCases, id: \.rawValue) { palette in Text(palette.title).tag(palette.rawValue) }
                }
            }
            if model.usagePalette == .custom { customColors }
            row(I18n.t("settings.appearance.background")) {
                Picker(I18n.t("settings.appearance.background"), selection: $model.backgroundRaw) {
                    ForEach(MeterBackgroundStyle.allCases, id: \.rawValue) { style in Text(style.title).tag(style.rawValue) }
                }
            }
            if model.backgroundStyle != .solid { transparency }
        }.font(.system(size: model.scaled(12)))
    }
    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            control().labelsHidden().fixedSize()
        }
    }
    private var accents: some View {
        HStack(spacing: 6) {
            ForEach(AppearanceSettings.presets, id: \.1) { name, hex in
                Button { model.accentHex = hex } label: {
                    Circle().fill(AccentRGB(hex: hex).map { Color($0) } ?? Color.gray).frame(width: 16, height: 16).padding(3)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(model.accentHex == hex ? 0.7 : 0), lineWidth: 1.5))
                }.buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(model.accentHex == hex ? .isSelected : [])
            }
            Button(I18n.t("settings.appearance.accent.pick")) { model.chooseAccent() }.help(I18n.t("settings.appearance.accent.pickTip"))
        }
    }
    private var customColors: some View {
        HStack(spacing: 6) {
            Text(I18n.t("settings.appearance.tokenColors"))
            ForEach(0..<4, id: \.self) { index in
                Button("\(index + 1)") { model.chooseUsageColor(index: index) }.accessibilityLabel(I18n.f("mac.color.edit", ["n": index + 1]))
            }
            Spacer(minLength: 4)
            Button(I18n.t("settings.appearance.paletteReset")) { model.resetUsageColors() }
        }
    }
    private var transparency: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(I18n.t("settings.appearance.transparency"))
                Slider(value: $model.frostTransparency, in: 0...100).accessibilityLabel(I18n.t("settings.appearance.transparency"))
                Text("\(Int(model.frostTransparency.rounded()))%").monospacedDigit().frame(width: 44 * model.textSize.scale, alignment: .trailing)
            }
            SettingsNote(model: model, text: I18n.t("settings.appearance.transparencyTip"))
        }
    }
}

struct AlertSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(I18n.t("settings.alerts.low"), isOn: Binding(get: { model.lowQuotaAlerts }, set: { model.setQuotaAlerts(low: $0, recovery: model.recoveryAlerts) }))
                .font(.system(size: model.scaled(12)))
            SettingsNote(model: model, text: I18n.t("settings.alerts.lowHint")).padding(.leading, 20)
        }
        Toggle(I18n.t("settings.alerts.recovery"), isOn: Binding(get: { model.recoveryAlerts }, set: { model.setQuotaAlerts(low: model.lowQuotaAlerts, recovery: $0) }))
            .font(.system(size: model.scaled(12))).disabled(!model.lowQuotaAlerts)
        if model.notificationsDenied && model.lowQuotaAlerts {
            SettingsProblem(model: model, text: I18n.t("mac.alerts.blocked"))
            Button(I18n.t("mac.alerts.settings")) { model.openURL(MeterModel.notificationSettings) }.font(.system(size: model.scaled(11)))
        }
    }
}

struct ClaudeSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(I18n.t("settings.claude.enable"), isOn: Binding(get: { model.claude.enabled }, set: { model.setClaudeEnabled($0) }))
                .font(.system(size: model.scaled(12)))
            SettingsNote(model: model, text: I18n.t("settings.claude.hint")).padding(.leading, 20)
        }
        SettingsNote(model: model, text: model.claudeStatusText)
        AdvancedSettings(model: model, tool: .claude) {
            SettingsPlace(model: model, label: I18n.t("settings.claude.program"), path: model.claudePath, automatic: I18n.t("settings.claude.autoLabel"), problem: model.claudeProgramProblem)
            HStack(spacing: 8) {
                Button(I18n.t("mac.chooseClaude")) { model.chooseClaudeExecutable() }.help(I18n.t("settings.claude.pickTip"))
                Button(I18n.t("settings.claude.auto")) { model.setClaudePath(nil) }.help(I18n.t("settings.claude.autoTip"))
            }.font(.system(size: model.scaled(11)))
            SettingsPlace(model: model, label: I18n.t("settings.claude.folder"), path: model.claudeFolder, automatic: I18n.t("settings.claude.defaultLabel"), problem: model.claudeFolderProblem)
            HStack(spacing: 8) {
                Button(I18n.t("settings.claude.folderPick")) { model.chooseClaudeFolder() }.help(I18n.t("settings.claude.folderPickTip"))
                Button(I18n.t("settings.claude.folderAuto")) { model.setClaudeFolder(nil) }.help(I18n.t("settings.claude.folderAutoTip"))
            }.font(.system(size: model.scaled(11)))
        }
    }
}

struct AntigravitySettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        Toggle(I18n.t("settings.agy.enable"), isOn: Binding(get: { model.antigravity.enabled }, set: { model.setAntigravityEnabled($0) }))
            .font(.system(size: model.scaled(12)))
        SettingsNote(model: model, text: model.antigravityStatusText)
        AdvancedSettings(model: model, tool: .antigravity) {
            SettingsPlace(model: model, label: I18n.t("mac.agy"), path: model.antigravityPath, automatic: I18n.t("settings.claude.autoLabel"), problem: model.antigravityPathError)
            HStack(spacing: 8) {
                Button(I18n.t("mac.chooseAgy")) { model.chooseAntigravityExecutable() }.help(I18n.t("settings.agy.pickTip"))
                Button(I18n.t("settings.claude.auto")) { model.setAntigravityPath(nil) }.help(I18n.t("settings.agy.autoTip"))
            }.font(.system(size: model.scaled(11)))
        }
    }
}

struct CodexSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        SettingsNote(model: model, text: model.codexStatusText)
        Button(I18n.t("settings.codex.guide")) { model.openGuide(.codex) }.buttonStyle(.link).font(.system(size: model.scaled(11)))
        AdvancedSettings(model: model, tool: .codex) {
            SettingsPlace(model: model, label: I18n.t("settings.codex.program"), path: model.savedCodexPath, automatic: I18n.t("settings.claude.autoLabel"), problem: model.codexPathError)
            HStack(spacing: 8) {
                Button(I18n.t("mac.chooseCodex")) { model.chooseExecutable() }.help(I18n.t("settings.codex.pickTip"))
                Button(I18n.t("settings.claude.auto")) { model.setCodexPath(nil) }.help(I18n.t("settings.codex.autoTip"))
            }.font(.system(size: model.scaled(11)))
        }
    }
}

struct PurityKeySettings: View {
    @ObservedObject var model: MeterModel
    @ObservedObject var form: PurityKeyForm
    var body: some View {
        SettingsNote(model: model, text: I18n.t("mac.key.help"))
        HStack(alignment: .firstTextBaseline) {
            Text(I18n.t("settings.purity.keyLabel")).font(.system(size: model.scaled(11)))
            Spacer(minLength: 8)
            Text(PurityText.keyStatus(model.purityKeyState)).font(.system(size: model.scaled(11), weight: .semibold))
        }
        // Without a key the text above already says everything.
        if model.purityKeyState != .missing { SettingsNote(model: model, text: PurityText.keyDetail(model.purityKeyState)) }
        if model.isPreview { SettingsNote(model: model, text: I18n.t("mac.key.preview")) }
        SecureField(I18n.t("mac.key.new"), text: $form.input)
            .textFieldStyle(.roundedBorder).font(.system(size: model.scaled(12)))
            .disabled(form.working || model.isPreview).accessibilityLabel(I18n.t("settings.purity.keyInputName"))
        if let notice = form.notice { SettingsProblem(model: model, text: notice, isError: form.noticeIsError) }
        HStack(spacing: 8) {
            Button(form.working ? I18n.t("mac.processing") : PurityText.keySaveTitle(model.purityKeyState)) { Task { await form.save() } }
                .disabled(form.working || model.isPreview)
            Button(I18n.t("common.clear")) { Task { await form.clear() } }
                .disabled(form.working || model.isPreview || !model.canClearPurityKey)
            if model.purityKeyState == .unknown {
                Button(I18n.t("mac.retry")) { Task { await model.refreshPurityKeyState() } }.disabled(form.working)
            }
        }.font(.system(size: model.scaled(11)))
        Button(I18n.t("settings.purity.register")) {
            if let url = URL(string: "https://proxycheck.io/") { model.openURL(url) }
        }.buttonStyle(.link).font(.system(size: model.scaled(11)))
    }
}
