import SwiftUI
import MeterCore

// "本次检测对比": the exits checked in this run. Only in memory, and no address anywhere, not even a masked one.
extension MeterModel {
    func comparisonChanged() {
        comparisonItems = comparison.items
        if let id = renamingID, !comparisonItems.contains(where: { $0.id == id }) { renamingID = nil }
        onChange?()
    }
    func toggleComparison() {
        endRename(save: true)
        comparisonOpen.toggle()
        onChange?()
    }
    func beginRename(_ item: PurityComparisonItem) {
        endRename(save: true)
        renameText = item.displayName
        renamingID = item.id
    }
    // Unchanged text stays the automatic name instead of becoming the user's own.
    func endRename(save: Bool) {
        guard let id = renamingID else { return }
        renamingID = nil
        guard save, let item = comparison.items.first(where: { $0.id == id }), renameText != item.displayName else { return }
        comparison.rename(id, name: renameText)
        comparisonChanged()
    }
    func removeComparison(_ id: String) {
        if renamingID == id { renamingID = nil } else { endRename(save: true) }
        comparison.remove(id)
        comparisonChanged()
    }
    // Clearing also drops what a check that is still running would add.
    func clearComparison() {
        renamingID = nil
        comparison.clear()
        comparisonChanged()
    }
}

// Plain words, kept out of the views so that the checks can reach them.
enum CompareText {
    static func best(_ items: [PurityComparisonItem]) -> PurityComparisonItem? {
        if let cleanest = items.first(where: { $0.isCleanest }) { return cleanest }
        return items.count == 1 && items[0].score != nil ? items[0] : nil
    }
    static func summary(_ items: [PurityComparisonItem], open: Bool) -> String {
        var text = I18n.f("mac.compare.title", ["n": items.count])
        if let best = best(items), let score = best.score {
            text += I18n.t("purity.detail.deductionSep") + (items.count > 1 ? I18n.t("mac.compare.best") : "") + best.displayName + I18n.f("mac.compare.points", ["score": score])
        }
        return text + (open ? I18n.t("mac.expanded") : I18n.t("mac.collapsed"))
    }
    static func place(_ item: PurityComparisonItem) -> String { item.countryCode == nil ? I18n.t("compare.unknownRegion") : item.region }
    static func sites(_ item: PurityComparisonItem) -> String { I18n.f("compare.sitesHelp", ["total": item.totalSites, "answered": item.answeredSites]) }
    static func result(_ item: PurityComparisonItem) -> String {
        guard let score = item.score else { return PurityText.gradeTitle(.unknown) }
        return I18n.f("mac.compare.grade", ["score": score]) + PurityText.gradeTitle(item.grade)
    }
    static func spoken(_ item: PurityComparisonItem) -> String {
        var parts = [item.displayName]
        if item.isCleanest { parts.append(I18n.t("compare.bestTag")) }
        parts.append(place(item))
        if item.supported == false { parts.append(I18n.t("purity.siteStatus.unsupported")) }
        parts.append(sites(item))
        if let delay = item.medianLatencyMs { parts.append(I18n.f("compare.latency", ["ms": delay])) }
        parts.append(result(item))
        return parts.joined(separator: I18n.t("purity.detail.deductionSep"))
    }
}

struct PurityCompareSection: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let items = model.comparisonItems
        VStack(alignment: .leading, spacing: 6) {
            toggle(items)
            // Folded away means not there at all, so the keyboard cannot get into it.
            if model.comparisonOpen { list(items) }
        }.padding(.top, 4)
    }
    private func toggle(_ items: [PurityComparisonItem]) -> some View {
        Button { model.toggleComparison() } label: {
            HStack(spacing: 6) {
                Text(I18n.t("compare.title")).font(.system(size: model.scaled(12), weight: .semibold)).fixedSize()
                Text(I18n.plural("compare.count", items.count, ["n": items.count])).font(.system(size: model.scaled(10.5))).foregroundStyle(MeterInk.secondary(scheme)).fixedSize()
                Spacer(minLength: 4)
                if !model.comparisonOpen { folded(items) }
                if I18n.current != .english {
                    Text(model.comparisonOpen ? I18n.t("compare.hide") : I18n.t("compare.show")).font(.system(size: model.scaled(11))).fixedSize()
                }
                Image(systemName: model.comparisonOpen ? "chevron.up" : "chevron.down").font(.system(size: model.scaled(9), weight: .semibold))
            }.padding(.horizontal, 12).frame(minHeight: 36)
             .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }.buttonStyle(.plain)
         .accessibilityLabel(CompareText.summary(items, open: model.comparisonOpen))
         .accessibilityAddTraits(.isHeader)
    }
    // Give the name the width above the score when the summary is folded.
    @ViewBuilder private func folded(_ items: [PurityComparisonItem]) -> some View {
        if let best = CompareText.best(items), let score = best.score {
            VStack(alignment: .trailing, spacing: 1) {
                Text(best.displayName).font(.system(size: model.scaled(10.5))).foregroundStyle(MeterInk.secondary(scheme))
                    .lineLimit(3).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                Text((items.count > 1 ? I18n.t("compare.bestPrefix") : "") + String(score)).font(.system(size: model.scaled(10.5), weight: .semibold))
                    .monospacedDigit().foregroundStyle(ink(best.grade)).fixedSize()
            }.padding(.vertical, 4)
        }
    }
    private func list(_ items: [PurityComparisonItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                note(I18n.t("compare.hint"), size: 10.5)
                Spacer(minLength: 4)
                Button(I18n.t("compare.clear")) { model.clearComparison() }.buttonStyle(MeterActionStyle()).font(.system(size: model.scaled(11)))
                    .help(I18n.t("compare.clearHelp")).accessibilityLabel(I18n.t("compare.clearSpoken"))
            }
            VStack(spacing: 6) {
                ForEach(items) { item in
                    PurityCompareRow(model: model, item: item)
                    if item.id != items.last?.id {
                        Rectangle().fill(MeterInk.separator(scheme)).frame(height: 0.5).accessibilityHidden(true)
                    }
                }
            }.padding(.horizontal, 12).padding(.vertical, 8).background(UsagePalette.surface(scheme))
             .clipShape(RoundedRectangle(cornerRadius: 12))
            note(I18n.t("compare.footnote"), size: 10)
        }
    }
    private func note(_ text: String, size: Double) -> some View {
        Text(text).font(.system(size: model.scaled(size))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
    private func ink(_ grade: PurityGrade) -> Color { Color(nsColor: model.purityColor(grade, dark: scheme == .dark)) }
}

private struct PurityCompareRow: View {
    @ObservedObject var model: MeterModel
    let item: PurityComparisonItem
    @Environment(\.colorScheme) private var scheme
    @FocusState private var nameFocused: Bool

    init(model: MeterModel, item: PurityComparisonItem) {
        self.model = model
        self.item = item
    }

    private var editing: Bool { model.renamingID == item.id }
    private var secondary: Color { MeterInk.secondary(scheme) }
    private func ink(_ grade: PurityGrade) -> Color { Color(nsColor: model.purityColor(grade, dark: scheme == .dark)) }

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    // Keep the label's footprint while editing a multi-line name.
                    heading.opacity(editing ? 0 : 1).accessibilityHidden(editing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay { if editing { nameField } }
                    Spacer(minLength: 2)
                    result
                }.frame(minHeight: 26)
                facts
            }.modifier(CompareSpoken(text: editing ? nil : CompareText.spoken(item)))
            tools
        }
    }
    private var heading: some View {
        HStack(spacing: 6) {
            Text(item.displayName).font(.system(size: model.scaled(12), weight: .semibold))
                .lineLimit(3).fixedSize(horizontal: false, vertical: true).help(item.displayName)
            if item.isCleanest {
                Text(I18n.t("compare.bestTag")).font(.system(size: model.scaled(10), weight: .semibold)).foregroundStyle(ink(.aPlus)).fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 1).background(ink(.aPlus).opacity(0.14)).clipShape(Capsule())
            }
        }
    }
    // Enter and clicking elsewhere save, Esc does not.
    private var nameField: some View {
        TextField(I18n.t("compare.renamePlaceholder"), text: $model.renameText)
            .textFieldStyle(.roundedBorder).font(.system(size: model.scaled(12)))
            .focused($nameFocused)
            .onAppear { nameFocused = true }
            .onSubmit { model.endRename(save: true) }
            .onExitCommand { model.endRename(save: false) }
            .onChange(of: nameFocused) { was, now in
                if was && !now && editing { model.endRename(save: true) }
            }
            .accessibilityLabel(I18n.t("compare.renameSpoken"))
    }
    @ViewBuilder private var result: some View {
        if let score = item.score {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(String(score)).font(.system(size: model.scaled(19), weight: .light)).monospacedDigit()
                Text(PurityText.gradeTitle(item.grade)).font(.system(size: model.scaled(12), weight: .semibold)).foregroundStyle(ink(item.grade))
            }.fixedSize()
        } else {
            Text(PurityText.gradeTitle(.unknown)).font(.system(size: model.scaled(11), weight: .semibold)).foregroundStyle(secondary).fixedSize()
        }
    }
    // One line where it fits, otherwise the place gets a line of its own.
    private var facts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) { place; numbers }.fixedSize()
            VStack(alignment: .leading, spacing: 1) { place; HStack(spacing: 9) { numbers } }
        }.font(.system(size: model.scaled(10.5))).foregroundStyle(secondary)
    }
    private var place: some View {
        Text(CompareText.place(item)).lineLimit(1).help(CompareText.place(item))
    }
    @ViewBuilder private var numbers: some View {
        if item.supported == false { Text(I18n.t("purity.siteStatus.unsupported")).fontWeight(.semibold).foregroundStyle(ink(.f)).fixedSize() }
        Text(I18n.f("compare.sites", ["answered": item.answeredSites, "total": item.totalSites])).fixedSize().help(CompareText.sites(item))
        if let delay = item.medianLatencyMs { Text(I18n.f("compare.latency", ["ms": delay])).fixedSize().help(I18n.t("compare.latencyHelp")) }
    }
    private var tools: some View {
        HStack(spacing: 0) {
            if editing {
                tool("checkmark", I18n.t("compare.btnSave")) { model.endRename(save: true) }
            } else {
                tool("pencil", I18n.t("compare.btnRename")) { model.beginRename(item) }
            }
            tool("xmark", I18n.t("compare.btnRemove")) { model.removeComparison(item.id) }
        }
    }
    private func tool(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: model.scaled(11))).foregroundStyle(secondary)
                .frame(width: 26, height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help + I18n.t("mac.colon") + item.displayName)
    }
}

// Read out as one sentence. While a name is typed the text field speaks for itself.
private struct CompareSpoken: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text {
            content.accessibilityElement(children: .ignore).accessibilityLabel(text)
        } else {
            content
        }
    }
}
