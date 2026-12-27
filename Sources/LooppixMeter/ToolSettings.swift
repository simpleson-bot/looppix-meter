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
        guard !working else { return }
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
        guard !working else { return }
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

struct ToolSettingsView: View {
    @ObservedObject var model: MeterModel
    @ObservedObject var form: PurityKeyForm
    // Preview images show every group at its natural height instead of a scrolling window.
    var fullLength = false
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 420, height: 560)

    var body: some View {
        VStack(spacing: 0) {
            // Outside the scrolling part, so the way back is always in view.
            MeterBackHeader(model: model, title: "设置", help: model.settingsFromPanel ? "返回面板（Esc）" : "返回面板", spoken: "返回面板") {
                model.onLeaveToolSettings?(false)
            }
            if fullLength { groups } else { scrollingGroups }
        }
        .frame(width: Self.size.width)
        .frame(minHeight: 240, idealHeight: fullLength ? nil : Self.size.height, maxHeight: .infinity, alignment: .top)
        .background(MeterInk.surface(scheme))
        .onExitCommand { model.onLeaveToolSettings?(true) }
        .preferredColorScheme(model.appearance == "dark" ? .dark : model.appearance == "light" ? .light : nil)
    }
    private var groups: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("Antigravity") { antigravitySection }
            section("网络纯净度") { puritySection }
            section("软件更新") { UpdateSection(model: model) }.id("update")
        }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
    }
    private var scrollingGroups: some View {
        ScrollViewReader { proxy in
            ScrollView { groups }
                .onAppear { revealUpdate(proxy) }
                .onChange(of: model.updateRevealPending) { _, _ in revealUpdate(proxy) }
        }
    }
    // One pass later, when an unfolded release already has its height. Moves the page only, never the focus.
    private func revealUpdate(_ proxy: ScrollViewProxy) {
        guard model.updateRevealPending else { return }
        DispatchQueue.main.async {
            proxy.scrollTo("update", anchor: .top)
            model.updateRevealPending = false
        }
    }
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: model.scaled(12), weight: .semibold)).foregroundStyle(MeterInk.secondary(scheme))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme), lineWidth: 0.5))
        }
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
    private func message(_ text: String, error: Bool) -> some View {
        Text(text).font(.system(size: model.scaled(11), weight: .medium))
            .foregroundStyle(error ? Color(nsColor: model.interfaceColor(.red, dark: scheme == .dark)) : Color.primary)
            .fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private var antigravitySection: some View {
        Toggle("读取 Antigravity 额度", isOn: Binding(get: { model.antigravity.enabled }, set: { model.setAntigravityEnabled($0) }))
            .font(.system(size: model.scaled(12)))
        note(model.antigravityStatusText)
        if let error = model.antigravityPathError { message(error, error: true) }
        VStack(alignment: .leading, spacing: 2) {
            Text("命令行程序（agy）").font(.system(size: model.scaled(11), weight: .medium))
            Text(model.antigravityPath ?? "自动查找").font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                .lineLimit(1).truncationMode(.middle).help(model.antigravityPath ?? "自动查找")
        }
        HStack(spacing: 8) {
            Button("选择 agy…") { model.chooseAntigravityExecutable() }
            Button("恢复自动查找") { model.setAntigravityPath(nil) }
        }.font(.system(size: model.scaled(11)))
    }
    @ViewBuilder private var puritySection: some View {
        note("只有点“检测”才联网。密钥只存在这台 Mac 的钥匙串，检测时才发给 proxycheck.io。")
        HStack(alignment: .firstTextBaseline) {
            Text("proxycheck 密钥（可不填）").font(.system(size: model.scaled(11)))
            Spacer(minLength: 8)
            Text(PurityText.keyStatus(model.purityKeyState)).font(.system(size: model.scaled(11), weight: .semibold))
        }
        note(PurityText.keyDetail(model.purityKeyState))
        SecureField("填写新密钥", text: $form.input)
            .textFieldStyle(.roundedBorder).font(.system(size: model.scaled(12)))
            .disabled(form.working).accessibilityLabel("proxycheck 密钥")
        if let notice = form.notice { message(notice, error: form.noticeIsError) }
        HStack(spacing: 8) {
            Button(form.working ? "正在处理…" : PurityText.keySaveTitle(model.purityKeyState)) { Task { await form.save() } }
                .disabled(form.working)
            Button("清除") { Task { await form.clear() } }
                .disabled(form.working || !model.canClearPurityKey)
            if model.purityKeyState == .unknown {
                Button("重新查询") { Task { await model.refreshPurityKeyState() } }.disabled(form.working)
            }
        }.font(.system(size: model.scaled(11)))
        Button("去 proxycheck.io 免费注册 ↗") {
            if let url = URL(string: "https://proxycheck.io/") { NSWorkspace.shared.open(url) }
        }.buttonStyle(.link).font(.system(size: model.scaled(11)))
    }
}
