import AppKit
import SwiftUI
import MeterCore

// What the finished app says about itself. A bare `swift run` has no Info.plist, so it only gets a name to show.
enum MeterVersion {
    static let bundled: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    static let build: Int? = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) }
    static let name: String = bundled ?? "0.10.0"
}

enum UpdateFormat {
    static func when(_ date: Date, now: Date = Date(), calendar: Calendar = Calendar.current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return I18n.f("time.todayAt", ["time": time]) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return I18n.f("time.yesterdayAt", ["time": time])
        }
        return I18n.dateTime(date, calendar: calendar)
    }
}

extension MeterModel {
    // The version behind the dot and the menu item. Nil means neither is there.
    var updateNotice: String? { updates.shouldNotify ? updates.release?.version : nil }
    var settingsSpoken: String { updateNotice == nil ? I18n.t("panel.settings.name") : I18n.t("panel.settings.nameUpdate") }
    var settingsHelp: String {
        guard let version = updateNotice else { return I18n.t("panel.settings.name") }
        return I18n.t("mac.update.settings") + version
    }
    var updateCollapsed: Bool {
        guard let release = updates.release else { return false }
        return release.build == collapsedUpdateBuild
    }
    var updateNotes: String {
        let simulated = isPreview ? previewUpdateNotes : nil
        return I18n.notes(simulated ?? updates.release?.notes ?? "")
    }
    var updateStatusText: String {
        let last: String? = updates.lastChecked.map { UpdateFormat.when($0) }
        // An automatic check keeps the previous state, so ask for the running work itself.
        if updates.busy { return I18n.t("update.status.checking") }
        let message = (updates.message.hasSuffix("。") || updates.message.hasSuffix(".")) ? String(updates.message.dropLast()) : updates.message
        switch updates.state {
        case .disabled, .cancelled:
            return message
        case .failed:
            guard let last else { return "" }
            return I18n.t("mac.update.last") + last
        case .current, .idle, .checking, .available:
            guard let last else { return message.isEmpty ? I18n.t("update.status.neverChecked") : message }
            // The new version has its own heading right below.
            if message.isEmpty || updates.state == .available { return I18n.t("mac.update.last") + last }
            return message + " · " + last
        }
    }
    // Read out once, after the user pressed the check button.
    var updateSpokenResult: String {
        switch updates.state {
        case .failed: return I18n.t("mac.update.failed") + updates.message
        case .available: return I18n.t("mac.newVersion") + (updates.release?.version ?? "") + I18n.t("mac.stop")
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
        Toggle(I18n.t("update.autoCheck"), isOn: Binding(
            get: { model.updates.enabled && model.updates.autoCheck },
            set: { model.updates.setAutoCheck($0) }
        )).font(.system(size: model.scaled(12))).disabled(!model.updates.enabled)
        note(I18n.t("mac.update.interval"))
        HStack {
            Text(I18n.t("update.currentVersion"))
            Spacer(minLength: 8)
            Text(verbatim: MeterVersion.name).fontWeight(.semibold)
        }.font(.system(size: model.scaled(11)))
        HStack(spacing: 10) {
            // Stays enabled during a check, so the keyboard focus is not thrown out. The service ignores a second press.
            Button(I18n.t("update.checkNow")) { model.checkUpdates() }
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
                    Text(verbatim: I18n.t("mac.update.view") + release.version).font(.system(size: model.scaled(11)))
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
        heading(I18n.t("update.failedCheckTitle"), ink: Color(nsColor: model.interfaceColor(.red, dark: scheme == .dark)))
        note(model.updates.message + (I18n.current == .english ? " " : "") + I18n.t("mac.update.current") + MeterVersion.name + I18n.t("mac.update.safe"))
        HStack(spacing: 8) {
            Button(I18n.t("common.retry")) { model.checkUpdates() }
            Button(I18n.t("mac.update.web")) { model.openReleasesPage() }.help(I18n.t("update.webDownloadTip"))
        }.font(.system(size: model.scaled(11)))
    }
    @ViewBuilder private func available(_ release: UpdateRelease) -> some View {
        heading(I18n.t("mac.update.version") + release.version, ink: Color.primary)
        Text(I18n.t("update.whatsNew")).font(.system(size: model.scaled(11), weight: .semibold))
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
            Text(I18n.t("mac.update.download")).font(.system(size: model.scaled(12), weight: .semibold)).frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).tint(PurityPage.green).controlSize(.large)
        note(I18n.t("mac.update.browser"))
        HStack(spacing: 8) {
            Button(I18n.t("update.later")) { model.collapseUpdate() }.help(I18n.t("update.laterTip"))
            // The service cannot skip while a check is running.
            Button(I18n.t("update.skip")) { model.updates.skip() }.disabled(model.updates.busy)
                .help(I18n.t("update.skipTip"))
        }.font(.system(size: model.scaled(11)))
    }
}
