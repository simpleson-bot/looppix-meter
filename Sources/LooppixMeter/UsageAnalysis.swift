import AppKit
import SwiftUI
import Combine
import MeterCore

final class UsageAnalysisWindow: NSWindow {
    var onEscape: (() -> Void)?
    var onClose: (() -> Void)?
    override func close() { super.close(); onClose?() }
    override func cancelOperation(_ sender: Any?) { if let onEscape { onEscape() } else { performClose(sender) } }
}

@MainActor final class UsageAnalysisModel: ObservableObject {
    @Published var tasks: [SettledTask] = [] {
        didSet {
            firstTasks = tasks.reduce(into: [String: SettledTask]()) { first, task in
                if let known = first[task.conversationID], known.startedAt <= task.startedAt { return }
                first[task.conversationID] = task
            }
        }
    }
    private var firstTasks: [String: SettledTask] = [:]
    @Published var titles: [String: String] = [:]
    @Published var scanning = false
    @Published var updatedAt: Date?
    @Published var activeCount = 0
    @Published var fileCount = 0
    @Published var skippedRecords = 0
    @Published var unreadableFiles = 0
    @Published var selectedRankID: String?
    @Published var tool: QuotaToolId = .codex {
        didSet { if tool != oldValue { selectedProject = nil } }
    }
    // Another range keeps the project, even one without any usage in it.
    @Published var days = 7 { didSet { if days != oldValue { selectedRankID = nil } } }
    @Published var selectedProject: String? { didSet { selectedRankID = nil } }
    @Published var byConversation = false { didSet { selectedRankID = nil } }
    // The folder the chosen Claude project was seen in. Another folder is another set of projects.
    private var claudeSource: String?
    private var preview = false
    private var timer: Timer?
    private let queue = DispatchQueue(label: "studio.looppix.usage-index", qos: .utility)
    private let index: UsageIndex
    init(home: URL? = nil, cache: URL? = nil) {
        let codexHome = home ?? URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path)
        let usual = UsageAnalysisModel.defaultCache
        index = UsageIndex(codexHome: codexHome, cacheURL: cache ?? usual())
    }
    // The index of the real records. Checks replace this to see who asks for it.
    static var defaultCache: () -> URL = {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Looppix Meter/usage-index-v2.json")
    }
    // Made-up tasks: no index is opened, and the folder does not exist.
    private init(sampleOnly: Void) {
        index = UsageIndex(codexHome: URL(fileURLWithPath: "/looppix-preview", isDirectory: true), cacheURL: nil)
        preview = true
    }
    var since: Date {
        if days == 0 { return .distantPast }
        return Calendar.current.date(byAdding: .day, value: -(days - 1), to: Calendar.current.startOfDay(for: Date())) ?? .distantPast
    }
    var eligibleTasks: [SettledTask] {
        let now = Date(), start = since
        return tasks.filter { $0.completedAt >= start && $0.completedAt <= now }
    }
    var projects: [UsageProject] { TaskUsageSummary.projects(eligibleTasks, since: since) }
    var total: Int64 { projects.reduce(0) { $0 + $1.total } }
    var filteredTasks: [SettledTask] { eligibleTasks.filter { selectedProject == nil || $0.project == selectedProject } }
    var selectionTotal: Int64 { filteredTasks.reduce(0) { $0 + $1.tokens.total } }
    var selectionTitle: String { selectedProject.map { TaskUsageSummary.projectName($0) } ?? I18n.t("analysis.allProjects") }
    // Still chosen, but without usage in these days: shown right below "全部项目".
    var idleProject: String? {
        guard let selectedProject, !projects.contains(where: { $0.id == selectedProject }) else { return nil }
        return selectedProject
    }
    var result: UsageIndexResult {
        UsageIndexResult(tasks: tasks, activeCount: activeCount, fileCount: fileCount, skippedRecords: skippedRecords, unreadableFiles: unreadableFiles)
    }
    // From the panel. The project counts from the first time on, before any records were read.
    func open(_ tool: QuotaToolId, project: String? = nil, task: String? = nil) {
        self.tool = tool
        days = 7
        byConversation = false
        selectedProject = project
        selectedRankID = task
    }
    // Whether a project is gone for good can only be said while every file can be read.
    func checkCodexProject() {
        guard tool == .codex, let selectedProject, updatedAt != nil, unreadableFiles == 0 else { return }
        if !tasks.contains(where: { $0.project == selectedProject }) { self.selectedProject = nil }
    }
    func checkClaudeProject(_ usage: ClaudeUsageState, folder: String) {
        let changed = claudeSource.map { !ClaudeUsageSummary.sameProject($0, folder) } ?? false
        claudeSource = folder
        guard tool == .claude, let selectedProject else { return }
        if changed { self.selectedProject = nil; return }
        guard !usage.busy, let result = usage.result, result.unreadable == 0, !result.rows.isEmpty || !result.incomplete else { return }
        if !result.rows.contains(where: { ClaudeAnalysis.same($0.project, selectedProject) }) { self.selectedProject = nil }
    }
    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
    }
    func pause() { timer?.invalidate(); timer = nil }
    func refresh() {
        guard !preview, !scanning else { return }; scanning = true
        let index = self.index
        queue.async { [weak self] in
            let result = index.scan()
            let titles = ConversationTitles.read(codexHome: index.codexHome)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.tasks = result.tasks; self.titles = titles
                self.activeCount = result.activeCount; self.fileCount = result.fileCount
                self.skippedRecords = result.skippedRecords; self.unreadableFiles = result.unreadableFiles
                self.updatedAt = Date(); self.scanning = false
                self.checkCodexProject()
            }
        }
    }
    // Orca's introduction is no title for a conversation; the task it was started with is.
    func conversationTitle(for task: SettledTask) -> String {
        guard let title = titles[task.conversationID] else { return I18n.t("analysis.unnamedConversation") }
        guard title == OrcaTask.unknown else { return TaskInstruction.showRedacted(title) }
        return firstTasks[task.conversationID]?.title ?? I18n.t("usage.orcaUnknown")
    }
    func title(for task: SettledTask) -> String { task.title }
    var detailRank: Rank? { guard let selectedRankID else { return nil }; return ranks.first { $0.id == selectedRankID } }
    func toggleDetail(_ id: String) { selectedRankID = selectedRankID == id ? nil : id }
    struct Rank: Identifiable {
        let id: String, title: String, detail: String
        let tokens: TokenTally
        let partial: Bool
        let instruction: TaskInstruction?
    }
    var ranks: [Rank] {
        if byConversation {
            return Dictionary(grouping: filteredTasks, by: { $0.conversationID + "|" + $0.project }).map { key, tasks in
                let amount = I18n.plural("analysis.taskCount", tasks.count, ["n": tasks.count])
                let detail = amount + " · " + TaskUsageSummary.projectName(tasks[0].project)
                return Rank(id: key, title: conversationTitle(for: tasks[0]), detail: detail,
                            tokens: tasks.reduce(TokenTally()) { $0 + $1.tokens },
                            partial: tasks.contains { $0.partial }, instruction: nil)
            }.sorted { $0.tokens.total > $1.tokens.total }
        }
        let numbers = Dictionary(grouping: tasks, by: \.conversationID).values.reduce(into: [String: Int]()) { result, group in
            for (index, task) in group.sorted(by: { $0.startedAt < $1.startedAt }).enumerated() { result[task.id] = index + 1 }
        }
        return filteredTasks.sorted { $0.tokens.total > $1.tokens.total }.map { task in
            let number = numbers[task.id] ?? 1
            let date = I18n.dateTime(task.completedAt)
            var detail = I18n.f("mac.task.detail", ["title": conversationTitle(for: task), "n": number, "date": date])
            if task.aborted { detail += I18n.t("mac.task.aborted") }
            detail += " · " + TaskUsageSummary.projectName(task.project)
            return Rank(id: task.id, title: task.title, detail: detail, tokens: task.tokens,
                        partial: task.partial, instruction: task.instruction)
        }
    }
    var emptyText: String {
        if updatedAt == nil { return I18n.t("panel.tokens.indexing") }
        if fileCount == 0 { return I18n.t("panel.tokens.noFiles") }
        return selectedProject == nil ? I18n.t("analysis.empty.noRecent") : ProjectChoice.nothing
    }
    static func percentage(_ value: Int64, of total: Int64) -> String {
        let share = TaskUsageSummary.share(value, of: total)
        return share > 0 && share < 0.05 ? "<0.1%" : String(format: "%.1f%%", share)
    }
    static func amount(_ value: Int64) -> String { value.formatted(.number.grouping(.automatic)) }
    static func sample(empty: Bool = false) -> UsageAnalysisModel {
        let model = UsageAnalysisModel(sampleOnly: ()); model.fileCount = 1
        if !empty {
            let examples = [I18n.t("mac.demo.auto"), I18n.t("mac.demo.blur"), I18n.t("mac.demo.reconnect")]
            let projects: [(String, String, [Int])] = [
                ("/Projects/Looppix Meter", I18n.t("demo.title.frosted"), [420_000, 180_000, 80_000]),
                (I18n.t("mac.demo.site"), I18n.t("mac.demo.home"), [200_000, 120_000]),
                (I18n.t("mac.demo.course"), I18n.t("mac.demo.handout"), [100_000])
            ]
            for (project, title, amounts) in projects {
                for (i, amount) in amounts.enumerated() {
                    let id = project + String(i)
                    model.titles[project] = title
                    let suffix = i > 0 ? I18n.t("mac.demo.review") : I18n.t("mac.demo.verify")
                    let request = project.contains("Looppix") ? examples[i] : I18n.t("mac.demo.please") + title + suffix
                    let tokens = TokenTally(input: Int64(amount * 9 / 10), cached: Int64(amount / 2), output: Int64(amount / 10))
                    model.tasks.append(SettledTask(id: id, conversationID: project, project: project,
                                                  startedAt: Date().addingTimeInterval(Double(-3600 * (i + 1))),
                                                  completedAt: Date().addingTimeInterval(Double(-1800 * (i + 1))),
                                                  tokens: tokens, instruction: TaskInstruction(request)))
                }
            }
            model.activeCount = 1; model.fileCount = 3
        }
        model.updatedAt = Date(); return model
    }
}

struct UsageAnalysisView: View {
    @ObservedObject var analysis: UsageAnalysisModel
    @ObservedObject var meter: MeterModel
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { MeterInk.secondary(scheme) }
    private func distributionInk(_ index: Int) -> Color {
        UsagePalette.color(index: index, scheme: scheme, palette: meter.usagePalette, custom: meter.usageCustomColors)
    }
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if analysis.tool == .claude {
                ClaudeAnalysisContent(analysis: analysis, meter: meter)
            } else {
                HStack(spacing: 0) {
                    projectList.frame(width: 200)
                    Divider()
                    rankList.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                footer
            }
        }.font(.system(size: meter.scaled(13))).background(MeterInk.surface(scheme)).frame(width: 740, height: 600)
            .environment(\.locale, I18n.current.locale)
    }
    private var subtitle: String {
        if analysis.tool == .claude { return I18n.t("analysis.sub.claude") }
        return analysis.byConversation ? I18n.t("analysis.sub.conversations") : I18n.t("analysis.sub.tasks")
    }
    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(I18n.t("analysis.heading")).font(.system(size: meter.scaled(20), weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.system(size: meter.scaled(11))).foregroundStyle(ink).lineLimit(1)
            }
            Spacer(minLength: 4)
            Picker(I18n.t("mac.tool"), selection: $analysis.tool) {
                Text("Claude").tag(QuotaToolId.claude); Text("Codex").tag(QuotaToolId.codex)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 140).accessibilityLabel(I18n.t("mac.tool"))
            Button(I18n.t("analysis.shareWeekly")) { meter.onShowWeekly?() }.help(I18n.t("analysis.shareWeeklyTip"))
            Picker(I18n.t("mac.range"), selection: $analysis.days) {
                Text(I18n.t("analysis.range.today")).tag(1); Text(I18n.t("analysis.range.7d")).tag(7); Text(I18n.t("analysis.range.30d")).tag(30); Text(I18n.t("analysis.range.all")).tag(0)
            }.labelsHidden().fixedSize().accessibilityLabel(I18n.t("mac.range"))
            if analysis.tool == .codex {
                Button { analysis.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(analysis.scanning).help(I18n.t("mac.rescan")).accessibilityLabel(I18n.t("mac.refreshUsage"))
            }
        }.padding(.horizontal, 22).frame(height: 78)
    }
    private var projectList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(I18n.t("analysis.projectsHeading")).font(.system(size: meter.scaled(11), weight: .medium)).foregroundStyle(ink).padding(.horizontal, 16).padding(.vertical, 15)
            List(selection: ProjectChoice.binding(analysis, shown: analysis.selectedProject)) {
                ProjectRow(meter: meter, name: I18n.t("analysis.allProjects"), detail: I18n.t("analysis.codexByCwd"), tokens: analysis.total).tag(ProjectChoice.all)
                if let idle = analysis.idleProject {
                    ProjectRow(meter: meter, name: TaskUsageSummary.projectName(idle), detail: ProjectChoice.nothing, tokens: nil)
                        .tag(ProjectChoice.tag(idle)).help(TaskUsageSummary.shortPath(idle))
                }
                ForEach(analysis.projects) { project in
                    ProjectRow(meter: meter, name: project.name, detail: I18n.plural("analysis.taskCount", project.tasks.count, ["n": project.tasks.count]), tokens: project.total,
                               share: UsageAnalysisModel.percentage(project.total, of: analysis.total))
                        .tag(ProjectChoice.tag(project.id)).help(TaskUsageSummary.shortPath(project.id))
                }
            }.listStyle(.sidebar)
        }
    }
    private var rankList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(analysis.selectionTitle).font(.system(size: meter.scaled(17), weight: .semibold)).lineLimit(1).help(analysis.selectedProject.map { TaskUsageSummary.shortPath($0) } ?? I18n.t("analysis.allProjects"))
                    if !analysis.filteredTasks.isEmpty {
                        Text(I18n.plural("analysis.codexSummary", analysis.filteredTasks.count, ["tokens": UsageAnalysisModel.amount(analysis.selectionTotal), "n": analysis.filteredTasks.count])).font(.system(size: meter.scaled(11))).foregroundStyle(ink).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Picker(I18n.t("mac.grouping"), selection: $analysis.byConversation) { Text(I18n.t("analysis.mode.task")).tag(false); Text(I18n.t("analysis.mode.conversation")).tag(true) }
                    .labelsHidden().pickerStyle(.segmented).fixedSize().accessibilityLabel(I18n.t("mac.grouping"))
            }.padding(.horizontal, 20).frame(height: 76)
            if analysis.ranks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: analysis.updatedAt == nil ? "clock" : "chart.bar.xaxis").font(.system(size: 28)).accessibilityHidden(true)
                    Text(emptyText).fontWeight(.medium).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
            } else {
                HStack {
                    Text(I18n.t("analysis.sortByUsage"))
                    Spacer()
                    Text(analysis.selectedProject == nil ? I18n.t("analysis.shareOfAll") : I18n.t("analysis.shareOfProject"))
                }.font(.system(size: meter.scaled(10))).foregroundStyle(ink).padding(.horizontal, 20).padding(.bottom, 8)
                List(Array(analysis.ranks.enumerated()), id: \.element.id) { index, row in
                    Button { analysis.toggleDetail(row.id) } label: { taskRow(row, index: index) }
                        .buttonStyle(.plain).help(rowHelp(row))
                        .accessibilityLabel(TaskUsageSummary.shortPaths(in: row.title) + I18n.t("purity.detail.deductionSep") + share(row))
                        .listRowSeparator(.hidden)
                }.listStyle(.plain)
            }
            if let row = analysis.detailRank { instructionDetail(row) }
        }
    }
    private var emptyText: String { analysis.emptyText }
    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let date = analysis.updatedAt { Text(I18n.t("mac.updated") + I18n.clock(date, seconds: true)) }
                else { ProgressView().controlSize(.mini); Text(I18n.t("analysis.footer.indexing")) }
                Spacer()
                Text(analysis.activeCount > 0 ? I18n.plural("analysis.footer.activeTasks", analysis.activeCount, ["n": analysis.activeCount]) : I18n.t("analysis.footer.autoCount"))
            }
            Text(I18n.t("analysis.footer.codexNote"))
                .fixedSize(horizontal: false, vertical: true)
            if analysis.skippedRecords > 0 || analysis.unreadableFiles > 0 || analysis.filteredTasks.contains(where: \.partial) {
                Text(I18n.t("analysis.footer.codexPartial")).fixedSize(horizontal: false, vertical: true)
            }
        }.font(.system(size: meter.scaled(10.5))).foregroundStyle(ink).padding(.horizontal, 22).padding(.vertical, 12)
    }
    private func share(_ row: UsageAnalysisModel.Rank) -> String {
        row.partial && row.tokens.total == 0 ? "—" : UsageAnalysisModel.percentage(row.tokens.total, of: analysis.selectionTotal)
    }
    private func rowHelp(_ row: UsageAnalysisModel.Rank) -> String {
        let excerpt = row.instruction.map { $0.displayText + ($0.truncated ? I18n.t("mac.task.cut") : "") } ?? (analysis.byConversation ? I18n.t("mac.task.switch") : I18n.t("mac.task.noInstruction"))
        return TaskUsageSummary.shortPaths(in: row.title + "\n" + row.detail + "\n" + excerpt) + I18n.t("mac.task.help")
    }
    private func taskRow(_ row: UsageAnalysisModel.Rank, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%02d", index + 1)).font(.system(size: meter.scaled(10), weight: .medium, design: .monospaced)).foregroundStyle(ink).frame(width: 18, alignment: .leading)
                Text(row.title).font(.system(size: meter.scaled(13), weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(share(row)).font(.system(size: meter.scaled(16), weight: .semibold)).monospacedDigit().fixedSize()
            }
            Text(row.detail + (row.partial ? I18n.t("analysis.partialTag") : "")).font(.system(size: meter.scaled(10.5))).foregroundStyle(ink).lineLimit(1)
            HStack {
                Text(row.partial && row.tokens.total == 0 ? I18n.t("mac.noCount") : I18n.f("analysis.tokensCount", ["tokens": UsageAnalysisModel.amount(row.tokens.total)])).monospacedDigit()
                Spacer()
                Text(row.partial && row.tokens.total == 0 ? I18n.t("mac.unknownCache") : I18n.t("mac.cached") + String(format: "%.0f%%", TaskUsageSummary.share(row.tokens.cached, of: row.tokens.total)))
            }.font(.system(size: meter.scaled(10.5))).foregroundStyle(ink)
            GeometryReader { proxy in
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(distributionInk(index)).frame(width: max(0, proxy.size.width * TaskUsageSummary.share(row.tokens.total, of: analysis.selectionTotal) / 100))
            }.frame(height: 3).accessibilityHidden(true)
        }.padding(10).background(Color.primary.opacity(analysis.selectedRankID == row.id ? 0.075 : 0.025))
            .clipShape(RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
    }
    private func instructionDetail(_ row: UsageAnalysisModel.Rank) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(analysis.byConversation ? I18n.t("analysis.detail.conversation") : I18n.t("analysis.detail.prompt")).fontWeight(.medium)
                Spacer()
                Button(I18n.t("common.close")) { analysis.selectedRankID = nil }.buttonStyle(.plain).help(I18n.t("mac.task.close"))
            }.font(.system(size: meter.scaled(10.5))).foregroundStyle(ink)
            Text(I18n.f("mac.task.tokens", ["input": UsageAnalysisModel.amount(row.tokens.input), "output": UsageAnalysisModel.amount(row.tokens.output), "cached": UsageAnalysisModel.amount(row.tokens.cached)]))
                .font(.system(size: meter.scaled(10))).foregroundStyle(ink).lineLimit(2)
            ScrollView {
                Text(row.instruction.map { $0.displayText + ($0.truncated ? I18n.t("mac.task.long") : "") } ?? (analysis.byConversation ? I18n.t("mac.task.whole") : I18n.t("mac.task.old")))
                    .font(.system(size: meter.scaled(11))).foregroundStyle(ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.padding(.horizontal, 20).padding(.vertical, 12).frame(height: 142).background(Color.primary.opacity(0.025))
         .overlay(alignment: .top) { Divider() }
    }
}
