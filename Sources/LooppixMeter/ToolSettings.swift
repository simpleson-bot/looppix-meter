import AppKit
import Combine
import SwiftUI
import MeterCore

// Holds only what the user is typing. The saved key is never read back into the field.
@MainActor final class PurityKeyForm: ObservableObject {
    @Published var input = ""
    @Published private(set) var notice: String?
    @Published private(set) var noticeIsError = false
    @Published private(set) var working = false
    private let model: MeterModel
    init(model: MeterModel) { self.model = model }

    func reset() {
        input = ""
        if !working { notice = nil; noticeIsError = false }
    }
    func save() async {
        guard !working, !model.isPreview else { return }
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { show("请先填写密钥。", error: true); return }
        working = true; notice = nil
        do {
            try await model.savePurityKey(key)
            input = ""
            show("密钥已保存到这台 Mac 的钥匙串。", error: false)
        } catch {
            show(PurityText.keyFailure(error, clearing: false), error: true)
        }
        working = false
    }
    func clear() async {
        guard !working, !model.isPreview else { return }
        working = true; notice = nil
        do {
            try await model.clearPurityKey()
            input = ""
            show("密钥已清除。", error: false)
        } catch {
            show(PurityText.keyFailure(error, clearing: true), error: true)
        }
        working = false
    }
    private func show(_ text: String, error: Bool) { notice = text; noticeIsError = error }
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
            if claudeSearching { return "当前状态：正在查找 Claude Code" }
            return "当前状态：没有找到 Claude Code。已安装的话，请在“高级”里选择 claude。"
        }
        if status.state == .missing {
            return "当前状态：没有找到 Claude Code。" + (claudePath == nil ? "已安装的话，请在“高级”里选择 claude。" : "请在“高级”里重新选择。")
        }
        let explained: [MeterState] = [.paused, .login, .unavailable]
        return "当前状态：" + status.statusTitle + (explained.contains(status.state) ? "。" + status.statusDetail : "")
    }
    var antigravityStatusText: String {
        let status = antigravity.status
        if antigravityUnfound && antigravitySearching { return "当前状态：正在查找 Antigravity" }
        if antigravityUnfound || status.state == .missing {
            return "当前状态：没有找到 Antigravity。" + (antigravityPath == nil ? "已安装的话，请在“高级”里选择 agy。" : "请在“高级”里重新选择。")
        }
        let explained: [MeterState] = [.login, .unavailable, .updateRequired]
        return "当前状态：" + status.statusTitle + (explained.contains(status.state) ? "。" + status.statusDetail : "")
    }
    var codexStatusText: String {
        let shown = displayedState
        if shown == .missing { return "当前状态：没有找到 Codex。已安装的话，请在“高级”里选择 Codex。" }
        return "当前状态：" + shown.title(for: .codex)
    }
    // The saved program is gone. Only then is there something to say below its path.
    var claudeProgramProblem: String? {
        if let claudePathError { return claudePathError }
        guard claudePath != nil, claude.state == .missing else { return nil }
        return "所选程序打不开，可能已移走。请重新选择，或恢复自动查找。"
    }
    var claudeFolderProblem: String? {
        if let claudeFolderError { return claudeFolderError }
        return claudeFolderUsable ? nil : "所选文件夹打不开，可能已移走。请重新选择，或恢复默认位置。"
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
            MeterBackHeader(model: model, title: "设置", help: "返回面板（Esc）", spoken: "返回面板") {
                model.onLeaveToolSettings?()
            }
            if fullLength { groups } else { scrollingGroups }
        }
        .frame(width: Self.size.width)
        .frame(minHeight: 240, idealHeight: fullLength ? nil : Self.size.height, maxHeight: .infinity, alignment: .top)
        // Runs up behind the transparent title bar, so that the window looks like one piece.
        .background { MeterInk.surface(scheme).ignoresSafeArea() }
        .onExitCommand { model.onLeaveToolSettings?() }
        .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
    private var groups: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let version = model.updateNotice { updateHint(version) }
            SettingsCard(model: model, title: "常用") { GeneralSettings(model: model) }
            SettingsCard(model: model, title: "外观") { AppearanceSettings(model: model) }
            SettingsCard(model: model, title: "额度提醒") { AlertSettings(model: model) }.id(SettingsGroup.alerts)
            SettingsCard(model: model, title: "Claude") { ClaudeSettings(model: model) }.id(SettingsGroup.claude)
            SettingsCard(model: model, title: "Antigravity") { AntigravitySettings(model: model) }.id(SettingsGroup.antigravity)
            SettingsCard(model: model, title: "Codex") { CodexSettings(model: model) }.id(SettingsGroup.codex)
            SettingsCard(model: model, title: "网络纯净度") { PurityKeySettings(model: model, form: form) }.id(SettingsGroup.key)
            SettingsCard(model: model, title: "软件更新") { UpdateSection(model: model) }.id(SettingsGroup.update)
            VStack(alignment: .leading, spacing: 8) {
                Button("退出 Looppix Meter") { NSApplication.shared.terminate(nil) }.font(.system(size: model.scaled(12)))
                SettingsNote(model: model, text: MeterVersion.name + " 测试版 · 非 OpenAI、Anthropic、Google 官方产品")
            }
        }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func updateHint(_ version: String) -> some View {
        HStack {
            Text(verbatim: "有新版本 " + version).font(.system(size: model.scaled(12), weight: .semibold))
            Spacer(minLength: 8)
            Button("去看看") { model.expandUpdate(); model.settingsReveal = .update }.font(.system(size: model.scaled(11)))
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
            Text("高级").font(.system(size: model.scaled(12)))
        }.accessibilityLabel(tool.displayName + " 高级选项")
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
            }.accessibilityElement(children: .ignore).accessibilityLabel(label + "，" + shown)
            if let problem { SettingsProblem(model: model, text: problem) }
        }
    }
}

struct GeneralSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        Toggle("菜单栏显示百分比", isOn: $model.showPercentage).font(.system(size: model.scaled(12)))
        Toggle("登录时启动", isOn: Binding(get: { model.launchAtLogin }, set: { model.toggleLogin($0, inSettings: true) }))
            .font(.system(size: model.scaled(12)))
        if let error = model.loginError { SettingsProblem(model: model, text: error) }
    }
}

struct AppearanceSettings: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme
    private static let presets = [("绿", "#199A61"), ("蓝", "#3478F6"), ("青", "#00A6B0"), ("紫", "#9B69E8")]
    var body: some View {
        Group {
            row("文字大小") {
                Picker("文字大小", selection: $model.textSizeRaw) {
                    ForEach(MeterTextSize.allCases, id: \.rawValue) { size in Text(size.title).tag(size.rawValue) }
                }
            }
            row("深浅模式") {
                Picker("深浅模式", selection: $model.appearance) {
                    Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark")
                }
            }
            row("额度充足时的颜色") { accents }
            row("Token 分布配色") {
                Picker("Token 分布配色", selection: $model.usagePaletteRaw) {
                    ForEach(UsageColorScheme.allCases, id: \.rawValue) { palette in Text(palette.title).tag(palette.rawValue) }
                }
            }
            if model.usagePalette == .custom { customColors }
            row("背景效果") {
                Picker("背景效果", selection: $model.backgroundRaw) {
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
            Button("自选…") { model.chooseAccent() }.help("自己选一种颜色")
        }
    }
    private var customColors: some View {
        HStack(spacing: 6) {
            Text("逐项调色")
            ForEach(0..<4, id: \.self) { index in
                Button("\(index + 1)") { model.chooseUsageColor(index: index) }.accessibilityLabel("调整第 \(index + 1) 项颜色")
            }
            Spacer(minLength: 4)
            Button("恢复绿色") { model.resetUsageColors() }
        }
    }
    private var transparency: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("背景透明度")
                Slider(value: $model.frostTransparency, in: 0...100).accessibilityLabel("背景透明度")
                Text("\(Int(model.frostTransparency.rounded()))%").monospacedDigit().frame(width: 44 * model.textSize.scale, alignment: .trailing)
            }
            SettingsNote(model: model, text: "越高越通透；只改变背景，不影响文字和图表颜色。")
        }
    }
}

struct AlertSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("额度快用完时提醒我", isOn: Binding(get: { model.lowQuotaAlerts }, set: { model.setQuotaAlerts(low: $0, recovery: model.recoveryAlerts) }))
                .font(.system(size: model.scaled(12)))
            SettingsNote(model: model, text: "剩 20% 和 5% 时各提醒一次。").padding(.leading, 20)
        }
        Toggle("用完后恢复时也提醒我", isOn: Binding(get: { model.recoveryAlerts }, set: { model.setQuotaAlerts(low: model.lowQuotaAlerts, recovery: $0) }))
            .font(.system(size: model.scaled(12))).disabled(!model.lowQuotaAlerts)
        if model.notificationsDenied && model.lowQuotaAlerts {
            SettingsProblem(model: model, text: "系统没有允许 Looppix Meter 发通知，提醒发不出来。")
            Button("打开系统通知设置") { model.openURL(MeterModel.notificationSettings) }.font(.system(size: model.scaled(11)))
        }
    }
}

struct ClaudeSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("读取 Claude 额度", isOn: Binding(get: { model.claude.enabled }, set: { model.setClaudeEnabled($0) }))
                .font(.system(size: model.scaled(12)))
            SettingsNote(model: model, text: "通过 Claude Code 读取，不读登录信息。若报告对话轮次或费用，会暂停自动读取。关闭后也不再统计本机 Claude Code 的 Token。").padding(.leading, 20)
        }
        SettingsNote(model: model, text: model.claudeStatusText)
        AdvancedSettings(model: model, tool: .claude) {
            SettingsPlace(model: model, label: "Claude Code 程序", path: model.claudePath, automatic: "自动查找", problem: model.claudeProgramProblem)
            HStack(spacing: 8) {
                Button("选择 claude…") { model.chooseClaudeExecutable() }.help("手动选择 Claude Code 程序")
                Button("恢复自动查找") { model.setClaudePath(nil) }.help("让软件自己查找 Claude Code")
            }.font(.system(size: model.scaled(11)))
            SettingsPlace(model: model, label: "Claude Code 配置文件夹（.claude）", path: model.claudeFolder, automatic: "默认位置", problem: model.claudeFolderProblem)
            HStack(spacing: 8) {
                Button("选择文件夹…") { model.chooseClaudeFolder() }.help("Claude Code 换过配置文件夹位置时才需要选")
                Button("恢复默认位置") { model.setClaudeFolder(nil) }.help("改回 Claude Code 默认的配置文件夹")
            }.font(.system(size: model.scaled(11)))
        }
    }
}

struct AntigravitySettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        Toggle("读取 Antigravity 额度", isOn: Binding(get: { model.antigravity.enabled }, set: { model.setAntigravityEnabled($0) }))
            .font(.system(size: model.scaled(12)))
        SettingsNote(model: model, text: model.antigravityStatusText)
        AdvancedSettings(model: model, tool: .antigravity) {
            SettingsPlace(model: model, label: "Antigravity 命令行程序（agy）", path: model.antigravityPath, automatic: "自动查找", problem: model.antigravityPathError)
            HStack(spacing: 8) {
                Button("选择 agy…") { model.chooseAntigravityExecutable() }.help("手动选择 Antigravity 命令行程序")
                Button("恢复自动查找") { model.setAntigravityPath(nil) }.help("让软件自己查找 Antigravity")
            }.font(.system(size: model.scaled(11)))
        }
    }
}

struct CodexSettings: View {
    @ObservedObject var model: MeterModel
    var body: some View {
        SettingsNote(model: model, text: model.codexStatusText)
        Button("安装与登录指引 ↗") { model.openGuide(.codex) }.buttonStyle(.link).font(.system(size: model.scaled(11)))
        AdvancedSettings(model: model, tool: .codex) {
            SettingsPlace(model: model, label: "Codex 程序", path: model.savedCodexPath, automatic: "自动查找", problem: model.codexPathError)
            HStack(spacing: 8) {
                Button("选择 Codex 应用或命令…") { model.chooseExecutable() }.help("手动选择 Codex 程序")
                Button("恢复自动查找") { model.setCodexPath(nil) }.help("让软件自己查找 Codex 程序")
            }.font(.system(size: model.scaled(11)))
        }
    }
}

struct PurityKeySettings: View {
    @ObservedObject var model: MeterModel
    @ObservedObject var form: PurityKeyForm
    var body: some View {
        SettingsNote(model: model, text: "只有点“检测”才联网。不填密钥也能检测，但 proxycheck.io 可能拒绝 VPN 或代理地址，这时会显示“无法判断”。密钥只存在这台 Mac 的钥匙串，检测时才发给它。")
        HStack(alignment: .firstTextBaseline) {
            Text("proxycheck 密钥（可不填）").font(.system(size: model.scaled(11)))
            Spacer(minLength: 8)
            Text(PurityText.keyStatus(model.purityKeyState)).font(.system(size: model.scaled(11), weight: .semibold))
        }
        // Without a key the text above already says everything.
        if model.purityKeyState != .missing { SettingsNote(model: model, text: PurityText.keyDetail(model.purityKeyState)) }
        if model.isPreview { SettingsNote(model: model, text: "这是预览：不能填写密钥，也不会用到钥匙串。") }
        SecureField("填写新密钥", text: $form.input)
            .textFieldStyle(.roundedBorder).font(.system(size: model.scaled(12)))
            .disabled(form.working || model.isPreview).accessibilityLabel("proxycheck 密钥")
        if let notice = form.notice { SettingsProblem(model: model, text: notice, isError: form.noticeIsError) }
        HStack(spacing: 8) {
            Button(form.working ? "正在处理…" : PurityText.keySaveTitle(model.purityKeyState)) { Task { await form.save() } }
                .disabled(form.working || model.isPreview)
            Button("清除") { Task { await form.clear() } }
                .disabled(form.working || model.isPreview || !model.canClearPurityKey)
            if model.purityKeyState == .unknown {
                Button("重新查询") { Task { await model.refreshPurityKeyState() } }.disabled(form.working)
            }
        }.font(.system(size: model.scaled(11)))
        Button("去 proxycheck.io 免费注册 ↗") {
            if let url = URL(string: "https://proxycheck.io/") { model.openURL(url) }
        }.buttonStyle(.link).font(.system(size: model.scaled(11)))
    }
}
