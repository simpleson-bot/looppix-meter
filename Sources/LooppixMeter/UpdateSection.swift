import AppKit
import SwiftUI
import MeterCore

// What the finished app says about itself. A bare `swift run` has no Info.plist, so it only gets a name to show.
enum MeterVersion {
    static let bundled: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    static let build: Int? = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) }
    static let name: String = bundled ?? "0.9.9"
}

enum UpdateFormat {
    static func when(_ date: Date, now: Date = Date(), calendar: Calendar = Calendar.current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return "今天 " + time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 " + time
        }
        let parts = calendar.dateComponents([.month, .day], from: date)
        return String(parts.month ?? 0) + "月" + String(parts.day ?? 0) + "日 " + time
    }
}

extension MeterModel {
    // The version behind the dot and the menu item. Nil means neither is there.
    var updateNotice: String? { updates.shouldNotify ? updates.release?.version : nil }
    var settingsSpoken: String { updateNotice == nil ? "设置" : "设置，有新版本" }
    var settingsHelp: String {
        guard let version = updateNotice else { return "设置" }
        return "设置，有新版本 " + version
    }
    var updateCollapsed: Bool {
        guard let release = updates.release else { return false }
        return release.build == collapsedUpdateBuild
    }
    var updateNotes: String {
        let simulated = isPreview ? previewUpdateNotes : nil
        return (simulated ?? updates.release?.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var updateStatusText: String {
        let last: String? = updates.lastChecked.map { UpdateFormat.when($0) }
        // An automatic check keeps the previous state, so ask for the running work itself.
        if updates.busy { return "正在检查更新…" }
        let message = (updates.message.hasSuffix("。") || updates.message.hasSuffix(".")) ? String(updates.message.dropLast()) : updates.message
        switch updates.state {
        case .disabled, .cancelled:
            return message
        case .failed:
            guard let last else { return "" }
            return "上次检查：" + last
        case .current, .idle, .checking, .available:
            guard let last else { return message.isEmpty ? "本次启动后还没有检查" : message }
            // The new version has its own heading right below.
            if message.isEmpty || updates.state == .available { return "上次检查：" + last }
            return message + " · " + last
        }
    }
    // Read out once, after the user pressed the check button.
    var updateSpokenResult: String {
        switch updates.state {
        case .failed: return "没能检查更新。" + updates.message
        case .available: return "有新版本 " + (updates.release?.version ?? "") + "。"
        case .disabled, .idle, .checking, .current, .cancelled: return updates.message
        }
    }
}

// Sits on top of the settings menu: a borderless menu drops custom views inside its label.
// An overlay takes no room, so the panel keeps its size.
struct UpdateNoticeDot: ViewModifier {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme
    private var ink: Color {
        scheme == .dark ? Color(red: 0.21, green: 0.73, blue: 0.49) : Color(red: 0.08, green: 0.50, blue: 0.31)
    }
    func body(content: Content) -> some View {
        content
            .help(model.settingsHelp)
            .accessibilityLabel(model.settingsSpoken)
            .overlay(alignment: .trailing) {
                if model.updateNotice != nil {
                    Circle().fill(ink).frame(width: 7, height: 7).offset(x: 10)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

// The "软件更新" group in settings. It only shows the service's state; checks keep running without this window.
struct UpdateSection: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Toggle("自动检查新版本", isOn: Binding(
            get: { model.updates.enabled && model.updates.autoCheck },
            set: { model.updates.setAutoCheck($0) }
        )).font(.system(size: model.scaled(12))).disabled(!model.updates.enabled)
        note("启动后和每天各检查一次，不会自动下载。")
        HStack {
            Text("当前版本")
            Spacer(minLength: 8)
            Text(verbatim: MeterVersion.name).fontWeight(.semibold)
        }.font(.system(size: model.scaled(11)))
        HStack(spacing: 10) {
            // Stays enabled during a check, so the keyboard focus is not thrown out. The service ignores a second press.
            Button("检查更新") { model.checkUpdates() }
                .font(.system(size: model.scaled(11))).disabled(!model.updates.enabled)
            Text(verbatim: model.updateStatusText)
                .font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        if model.updates.state == .failed {
            divider
            failure
        }
        // A failed check does not take away a version that is already known.
        if let release = model.updates.release {
            divider
            if model.updateCollapsed {
                Button { model.expandUpdate() } label: {
                    Text(verbatim: "查看新版本 " + release.version).font(.system(size: model.scaled(11)))
                }
            } else {
                available(release)
            }
        }
    }
    private var divider: some View {
        Rectangle().fill(MeterInk.separator(scheme)).frame(height: 0.5).accessibilityHidden(true)
    }
    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
    private func heading(_ text: String, ink: Color) -> some View {
        Text(verbatim: text).font(.system(size: model.scaled(14), weight: .semibold)).foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
    @ViewBuilder private var failure: some View {
        heading("没能检查更新", ink: Color(nsColor: model.interfaceColor(.red, dark: scheme == .dark)))
        note(model.updates.message + "现在的 " + MeterVersion.name + " 不受影响。")
        HStack(spacing: 8) {
            Button("重试") { model.checkUpdates() }
            Button("去网页看看 ↗") { model.openReleasesPage() }.help("用浏览器打开下载页面")
        }.font(.system(size: model.scaled(11)))
    }
    @ViewBuilder private func available(_ release: UpdateRelease) -> some View {
        heading("新版本 " + release.version, ink: Color.primary)
        Text("更新了什么").font(.system(size: model.scaled(11), weight: .semibold))
        // Long notes scroll on their own, so the buttons below stay close.
        CappedHeight(limit: 150) {
            ScrollView(.vertical) {
                // Plain text on purpose: nothing in the notes becomes a link or formatting.
                Text(verbatim: model.updateNotes).font(.system(size: model.scaled(11)))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.scrollBounceBehavior(.basedOnSize)
        }
        Button { model.openUpdatePage() } label: {
            Text("去下载 ↗").font(.system(size: model.scaled(12), weight: .semibold)).frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).tint(PurityPage.green).controlSize(.large)
        note("会用浏览器打开下载页。装之前先退出 Looppix Meter。")
        HStack(spacing: 8) {
            Button("以后再说") { model.collapseUpdate() }.help("先收起，不会跳过这个版本")
            // The service cannot skip while a check is running.
            Button("跳过这个版本") { model.updates.skip() }.disabled(model.updates.busy)
                .help("不再提醒这个版本，有更新的版本时再提醒")
        }.font(.system(size: model.scaled(11)))
    }
}
