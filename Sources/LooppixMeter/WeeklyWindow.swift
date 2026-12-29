import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MeterCore

// The two ways out of the window. Previews and checks never get the real one.
@MainActor protocol WeeklyOutlet: AnyObject {
    func copy(_ png: Data) throws
    // False: the user closed the dialog, and nothing was written.
    func save(_ png: Data, name: String) throws -> Bool
}

enum WeeklyOutletError: Error { case clipboard }

@MainActor final class SystemWeeklyOutlet: WeeklyOutlet {
    func copy(_ png: Data) throws {
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setData(png, forType: .png) else { throw WeeklyOutletError.clipboard }
        // Some programs only take the older kind of picture. It holds nothing but the pixels either.
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { board.setData(tiff, forType: .tiff) }
    }
    func save(_ png: Data, name: String) throws -> Bool {
        let panel = NSSavePanel()
        panel.title = I18n.t("weekly.saveDialogTitle")
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [UTType.png]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        try png.write(to: url, options: .atomic)
        return true
    }
}

enum WeeklySource: String, CaseIterable {
    case all, claude, codex
    var title: String {
        switch self {
        case .all: return I18n.t("weekly.source.all")
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }
    var spoken: String { self == .all ? I18n.t("weekly.source.allSpoken") : I18n.t("mac.only") + title }
}

// Everything the window can say about the records, taken once per refresh.
struct WeeklyRecords: Equatable {
    var tasks: [SettledTask] = []
    var skipped = 0, unreadable = 0, files = 0
    var indexed = false
    var claude: ClaudeUsageResult?
    var claudeEnabled = false
    // Nil when Claude has figures for these seven days.
    var claudeGap: String?

    @MainActor static func take(_ analysis: UsageAnalysisModel, _ meter: MeterModel) -> WeeklyRecords {
        var records = WeeklyRecords()
        records.tasks = analysis.tasks
        records.skipped = analysis.skippedRecords
        records.unreadable = analysis.unreadableFiles
        records.files = analysis.fileCount
        records.indexed = analysis.updatedAt != nil
        records.claude = meter.claudeUsage.result
        records.claudeEnabled = meter.claude.enabled
        records.claudeGap = meter.claudeUsageGap(days: 7)
        return records
    }
    var codex: UsageIndexResult { UsageIndexResult(tasks: tasks, fileCount: files, skippedRecords: skipped, unreadableFiles: unreadable) }
}

// Shows the very picture that is copied or saved. Nothing chosen here is remembered: names are hidden again next time.
@MainActor final class WeeklyShareModel: ObservableObject {
    @Published private(set) var picture: CGImage?
    @Published private(set) var report: WeeklyReport?
    @Published private(set) var shown: WeeklySource?
    @Published private(set) var usable: Set<WeeklySource> = []
    @Published private var message: (() -> String)?
    var status: String { message?() ?? "" }
    @Published private(set) var failed = false
    @Published private(set) var hideNames = true
    // Nil until the user chooses: then both tools when both have figures, otherwise the one that has.
    private(set) var pick: WeeklySource?
    private(set) var imageDark: Bool?
    private(set) var codexGap: String?
    private(set) var records = WeeklyRecords()
    // The folder of Claude the records came from. Nil while Claude is switched off.
    private var claudeSource: String?
    private var windowDark = false
    private var drawn: Drawn?
    private var statusTurn = 0
    private let outlet: WeeklyOutlet?
    private let fadeAfter: TimeInterval
    private let clock: () -> Date
    private struct Drawn: Equatable {
        let records: WeeklyRecords, day: Date, pick: WeeklySource?, hide: Bool, dark: Bool, language: AppLanguage
    }

    init(outlet: WeeklyOutlet? = nil, fadeAfter: TimeInterval = 2.5, clock: @escaping () -> Date = { Date() }) {
        self.outlet = outlet
        self.fadeAfter = fadeAfter
        self.clock = clock
    }
    var pictureDark: Bool { imageDark ?? windowDark }
    // Every opening starts with hidden names and the automatic choices, and closing leaves nothing behind.
    func reset() {
        hideNames = true; pick = nil; imageDark = nil
        forget()
        say(nil)
    }
    private func forget() {
        records = WeeklyRecords()
        drawn = nil; report = nil; picture = nil; shown = nil
        usable = []; codexGap = nil
    }
    // Claude switched on or off, or read from another folder: nothing that was drawn before may stay.
    func follow(claude source: String?) {
        let same: Bool
        if let source, let claudeSource { same = ClaudeUsageSummary.sameProject(source, claudeSource) }
        else { same = source == nil && claudeSource == nil }
        claudeSource = source
        if !same { forget() }
    }
    func update(_ records: WeeklyRecords, dark: Bool) {
        self.records = records
        windowDark = dark
        refresh()
    }
    func choose(_ source: WeeklySource) { pick = source; refresh() }
    func setHidden(_ hidden: Bool) { hideNames = hidden; refresh() }
    func setDark(_ dark: Bool) { imageDark = dark; refresh() }

    private func refresh() {
        let now = clock()
        let key = Drawn(records: records, day: Calendar.current.startOfDay(for: now), pick: pick, hide: hideNames, dark: pictureDark, language: I18n.current)
        guard key != drawn else { return }
        drawn = key
        codexGap = findCodexGap(now)
        var possible: Set<WeeklySource> = []
        if records.claudeGap == nil { possible.insert(.claude) }
        if codexGap == nil { possible.insert(.codex) }
        if possible.count == 2 { possible.insert(.all) }
        usable = possible
        // A choice that has lost its figures gives way until they are back.
        if let pick, possible.contains(pick) { shown = pick }
        else { shown = WeeklySource.allCases.first { possible.contains($0) } }
        report = shown.flatMap { build($0, now: now) }
        picture = report.flatMap { WeeklyPicture.draw($0, dark: pictureDark) }
    }
    private func build(_ source: WeeklySource, now: Date) -> WeeklyReport? {
        WeeklyReportBuilder.build(claude: source == .codex ? nil : records.claude, codex: source == .claude ? nil : records.codex,
                                  showProjectNames: !hideNames, now: now)
    }
    private func findCodexGap(_ now: Date) -> String? {
        if WeeklyReportBuilder.build(codex: records.codex, now: now) != nil { return nil }
        if !records.indexed { return I18n.t("panel.tokens.indexing") }
        return records.files == 0 ? I18n.t("weekly.codexGap.noFiles") : I18n.t("panel.tokens.noRecentTasks")
    }
    // Why a source cannot be chosen.
    func reason(_ source: WeeklySource) -> String? {
        guard !usable.contains(source) else { return nil }
        switch source {
        case .all: return I18n.t("weekly.source.needBoth")
        case .claude: return I18n.t("mac.claude") + (records.claudeGap ?? "")
        case .codex: return I18n.t("mac.codex") + (codexGap ?? "")
        }
    }
    // Still being read counts first; "nothing found" only when that is true of both tools.
    var emptyText: String {
        if report != nil { return I18n.t("mac.drawFailed") }
        if !records.indexed || (records.claudeEnabled && records.claude == nil) { return I18n.t("weekly.reason.indexing") }
        if records.files == 0 && (records.claude?.files ?? 0) == 0 { return I18n.t("weekly.reason.noFiles") }
        return I18n.t("weekly.reason.noData")
    }
    var hint: String {
        guard let report else { return "" }
        if report.isIncomplete { return report.incompleteText + I18n.t("mac.incomplete") }
        return report.isSparse ? I18n.t("weekly.hint.sparse") : ""
    }
    var spoken: String {
        guard let report else { return "" }
        if let n = report.taskCount {
            return I18n.plural("weekly.previewSpokenTasks", n, ["range": report.dateRangeText, "source": report.sourceName, "tokens": report.totalTokensText, "n": n])
        }
        return I18n.f("weekly.previewSpoken", ["range": report.dateRangeText, "source": report.sourceName, "tokens": report.totalTokensText])
    }
    var fileName: String {
        guard let report else { return "looppix-weekly.png" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let sources = report.sources.map(\.rawValue).joined(separator: "-")
        return "looppix-" + sources + "-weekly-" + formatter.string(from: report.endDate) + ".png"
    }
    func copy() {
        say(nil)
        guard let picture, let outlet, let png = WeeklyPicture.png(picture) else { say({ I18n.t("weekly.copyFailed") }, failed: true); return }
        do {
            try outlet.copy(png)
            say({ I18n.t("weekly.copied") })
        } catch { say({ I18n.t("weekly.copyFailed") }, failed: true) }
    }
    func save() {
        say(nil)
        // What was on show when the button was pressed, even if new records arrive behind the dialog.
        guard let picture, let outlet, let png = WeeklyPicture.png(picture) else { say({ I18n.t("weekly.saveFailed") }, failed: true); return }
        do {
            if try outlet.save(png, name: fileName) { say({ I18n.t("weekly.saved") }) }
        } catch { say({ WeeklyShareModel.saveFailure(error) }, failed: true) }
    }
    static func saveFailure(_ error: Error) -> String {
        guard let problem = error as? CocoaError else { return I18n.t("weekly.saveFailed") }
        switch problem.code {
        case .fileWriteNoPermission, .fileWriteVolumeReadOnly: return I18n.t("weekly.saveNoPerm")
        default: return I18n.t("weekly.saveIoError")
        }
    }
    // A reason for a failure stays until the next try.
    private func say(_ text: (() -> String)?, failed: Bool = false) {
        statusTurn += 1
        message = text
        self.failed = failed
        guard !failed, text != nil else { return }
        let turn = statusTurn
        let delay = UInt64(max(0, fadeAfter) * 1_000_000_000)
        Task<Void, Never> { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard let self, self.statusTurn == turn else { return }
            self.message = nil
        }
    }
}

struct WeeklyView: View {
    @ObservedObject var share: WeeklyShareModel
    @ObservedObject var meter: MeterModel
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 460, height: 712)

    var body: some View {
        VStack(spacing: 12) {
            head
            preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            controls
        }
        .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 10)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.locale, I18n.current.locale)
        .background(MeterInk.surface(scheme))
    }
    private var head: some View {
        HStack {
            Text(I18n.t("weekly.title")).font(.system(size: meter.scaled(18), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(WeeklySource.allCases, id: \.rawValue) { source in sourceButton(source) }
            }
        }
    }
    // Buttons instead of a picker: a choice that cannot be made has to say why.
    private func sourceButton(_ source: WeeklySource) -> some View {
        let reason = share.reason(source)
        let selected = share.shown == source
        return Button { share.choose(source) } label: {
            Text(source.title).font(.system(size: meter.scaled(12), weight: selected ? .semibold : .regular))
                .padding(.horizontal, 9).frame(height: 26)
                .background(Color.primary.opacity(selected ? 0.12 : 0.03)).clipShape(RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).disabled(reason != nil).opacity(reason == nil ? 1 : 0.45)
         .help(reason ?? "").accessibilityLabel(source.spoken).accessibilityHint(reason ?? "")
         .accessibilityAddTraits(selected ? .isSelected : [])
    }
    @ViewBuilder private var preview: some View {
        if let picture = share.picture {
            Image(picture, scale: 1, label: Text(share.spoken)).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .overlay(Rectangle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 1))
        } else {
            Text(share.emptyText).font(.system(size: meter.scaled(13))).foregroundStyle(MeterInk.secondary(scheme))
                .multilineTextAlignment(.center).padding(30)
        }
    }
    private var controls: some View {
        VStack(spacing: 8) {
            HStack {
                Toggle(I18n.t("weekly.hideNames"), isOn: Binding(get: { share.hideNames }, set: { share.setHidden($0) }))
                    .toggleStyle(.checkbox).help(I18n.t("weekly.hideNamesTip"))
                Spacer(minLength: 8)
                Picker(I18n.t("mac.theme"), selection: Binding(get: { share.pictureDark }, set: { share.setDark($0) })) {
                    Text(I18n.t("settings.appearance.theme.light")).tag(false); Text(I18n.t("settings.appearance.theme.dark")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 120).accessibilityLabel(I18n.t("mac.theme"))
            }.font(.system(size: meter.scaled(12)))
            if !share.hint.isEmpty {
                Text(share.hint).font(.system(size: meter.scaled(11))).foregroundStyle(MeterInk.secondary(scheme))
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Button { share.copy() } label: { wide(I18n.t("weekly.copy")) }.buttonStyle(.borderedProminent).tint(PurityPage.green)
                Button { share.save() } label: { wide(I18n.t("weekly.save")) }.buttonStyle(.bordered)
            }.controlSize(.large).disabled(share.picture == nil)
            // Keeps its line while empty, so that nothing moves when a message comes and goes.
            Text(share.status.isEmpty ? " " : share.status).font(.system(size: meter.scaled(11), weight: .medium)).foregroundStyle(statusInk)
                .fixedSize(horizontal: false, vertical: true).accessibilityHidden(share.status.isEmpty)
        }.onChange(of: share.status) { _, text in announce(text) }
    }
    private func wide(_ text: String) -> some View {
        Text(text).font(.system(size: meter.scaled(12), weight: .semibold)).frame(maxWidth: .infinity)
    }
    private var statusInk: Color {
        if share.failed { return Color(nsColor: meter.interfaceColor(.red, dark: scheme == .dark)) }
        return Color(nsColor: meter.purityColor(.aPlus, dark: scheme == .dark))
    }
    private func announce(_ text: String) {
        guard !text.isEmpty, !meter.isPreview, let window = NSApp?.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }
}
