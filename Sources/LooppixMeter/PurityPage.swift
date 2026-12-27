import AppKit
import SwiftUI
import MeterCore

extension MeterModel {
    // Fixed colours: the user's own quota colours never change what a grade looks like.
    func purityColor(_ grade: PurityGrade, dark: Bool) -> NSColor {
        let hex: String
        switch grade {
        case .aPlus: hex = dark ? "#2FA56F" : "#137A4B"
        case .a: hex = dark ? "#7CB84A" : "#4B7F1F"
        case .b: hex = dark ? "#D3B62A" : "#7D6700"
        case .c: hex = dark ? "#F59A23" : "#A35A00"
        case .d: hex = dark ? "#FF7A33" : "#C24A00"
        case .f: hex = dark ? "#FF6B70" : "#C9303A"
        case .unknown: return .secondaryLabelColor
        }
        let rgb = AccentRGB(hex: hex)!.readable(dark: dark).readable(on: UsagePalette.surfaceRGB(dark: dark), lighten: dark)
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
    var purityCheckTitle: String {
        if purityBusy { return "检测中…" }
        let wait = Int(purityRetryAfter.rounded(.up))
        if wait > 0 { return "\(wait) 秒后可再次检测" }
        return purityState == .idle ? "检测" : "重新检测"
    }
    var purityCheckEnabled: Bool { !purityBusy && purityRetryAfter <= 0 }
    var purityNeedsSettings: Bool {
        switch purityState {
        case .needsKey, .invalidKey, .quotaExhausted, .keyUnreadable: return true
        case .idle, .checking, .ready, .offline, .rateLimited, .denied, .failed: return false
        }
    }
    // What VoiceOver announces when a check starts, moves on or ends. One site finishing is not announced.
    var puritySpokenStatus: String {
        if purityState == .checking { return PurityText.checkingTitle(purityProgress) + "。" }
        let title = PurityText.pageTitle(purityState, result: purityResult, previous: purityResultIsPrevious)
        guard let result = purityResult, !purityResultIsPrevious else { return title + "。" }
        guard result.score != nil, purityState == .ready else {
            return title + "。" + PurityText.pageDetail(purityState, result: result, previous: false)
        }
        return PurityFormat.verdict(result) + PurityText.resultSpoken(result) + "。"
    }
}

// Plain text and measuring, kept out of the views so that the checks can reach it.
enum PurityFormat {
    static let steps: [PurityGrade] = [.f, .d, .c, .b, .a, .aPlus]

    static func verdict(_ result: PurityResult) -> String {
        "纯净等级 " + PurityText.gradeTitle(result.grade) + "。" + PurityText.scoreSpoken(result.score) + "。"
    }
    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
    static func address(_ result: PurityResult, shown: Bool) -> String {
        guard let ip = result.ip else { return PurityText.notFound }
        return shown ? ip : result.maskedIp.replacingOccurrences(of: "*", with: "•••")
    }
    static func addressSpoken(_ result: PurityResult, shown: Bool) -> String {
        guard let ip = result.ip else { return "出口地址，" + PurityText.notFound + "。" }
        if shown { return "出口地址，" + ip + "。" }
        let start = result.maskedIp.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ".:"))
        return "出口地址，已隐藏，开头是 " + start + "。"
    }
    static func footnote(_ result: PurityResult, previous: Bool) -> String {
        var parts: [String] = []
        if let provider = result.provider { parts.append("运营商 " + provider) }
        if !previous { parts.append("检测于 " + time(result.checkedAt)) }
        return parts.joined(separator: " · ")
    }

    static func width(_ text: String, size: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
    static func height(_ text: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let box = NSSize(width: width, height: 10_000)
        let bounds = (text as NSString).boundingRect(with: box, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return ceil(bounds.height)
    }
    // The country and whether it is supported always stay readable. Only a very long place is shortened, to two lines;
    // the tooltip and VoiceOver keep the whole name.
    static func region(_ result: PurityResult, size: CGFloat, width: CGFloat) -> String {
        let full = PurityText.region(result)
        guard let place = PurityText.place(result) else { return full }
        let limit = height("国A", size: size, width: width) * 2 + 2
        if height(full, size: size, width: width) <= limit { return full }
        var short = place
        while short.count > 1 {
            short.removeLast()
            let trimmed = short.trimmingCharacters(in: CharacterSet(charactersIn: " …"))
            let text = PurityText.region(result, place: trimmed + "…")
            if height(text, size: size, width: width) <= limit { return text }
        }
        return PurityText.region(result, place: nil)
    }
}

// Network purity lives inside the same 340-point panel. Nothing here sends a request except the check button.
struct PurityPage: View {
    @ObservedObject var model: MeterModel
    @FocusState private var checkFocused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            MeterBackHeader(model: model, title: "网络纯净度", help: "返回额度页（Esc）", spoken: "返回额度页", showsPreview: model.isPreview) {
                model.closePurityPage()
            }
            CappedHeight(limit: model.panelRoom - CGFloat(MeterLayout.headerHeight)) {
                ScrollView(.vertical) { content }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear { checkFocused = true }
        .onChange(of: model.puritySpokenStatus) { _, text in announce(text) }
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            PurityHero(model: model)
            actions.padding(.top, 4)
            // While a check runs only its own progress is shown; an older result comes back if the check is stopped.
            if model.purityState == .checking {
                if let steps = model.purityProgress { PuritySitesCard(model: model, content: .progress(steps)) }
            } else if let result = model.purityResult {
                PurityReport(model: model, result: result, previous: model.purityResultIsPrevious)
            }
            if !model.comparisonItems.isEmpty { PurityCompareSection(model: model) }
            if model.purityState != .checking, model.purityResult != nil { disclaimer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22).padding(.top, 2).padding(.bottom, 16)
    }
    private var disclaimer: some View {
        Text("结果仅供参考，不代表 AI 平台的判断。城市只供参考，不影响打分。检测会访问上面 6 个 AI 相关网站，并把出口地址发给 proxycheck.io 查询。")
            .font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
    private var actions: some View {
        VStack(spacing: 8) {
            if model.purityNeedsSettings {
                Button { model.showSettings(at: .key) } label: {
                    Text("去设置填写密钥").font(.system(size: model.scaled(12), weight: .semibold)).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(PurityPage.green).controlSize(.large)
                checkButton.buttonStyle(.bordered)
            } else {
                checkButton.buttonStyle(.borderedProminent).tint(PurityPage.green)
            }
        }
    }
    // Only the label changes each second, so the button keeps its place and keyboard focus.
    private var checkButton: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { _ in
            Button { Task { await model.checkPurity() } } label: {
                Text(model.purityCheckTitle).font(.system(size: model.scaled(12), weight: .semibold)).monospacedDigit().frame(maxWidth: .infinity)
            }.controlSize(.large).disabled(!model.purityCheckEnabled).focused($checkFocused)
        }
    }
    static let green = Color(red: 0x15 / 255.0, green: 0x7F / 255.0, blue: 0x50 / 255.0)
    private func announce(_ text: String) {
        guard !model.isPreview, let window = NSApp.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }
}

private struct PurityHero: View {
    @ObservedObject var model: MeterModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let current = model.purityResultIsPrevious ? nil : model.purityResult
        VStack(alignment: .leading, spacing: 8) {
            if let result = current, let score = result.score {
                PurityVerdict(model: model, result: result, score: score)
            } else {
                Text(headline).font(.system(size: model.scaled(20), weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            Text(detail)
                .font(.system(size: model.scaled(12), weight: current == nil ? .regular : .semibold))
                .foregroundStyle(current == nil ? MeterInk.secondary(scheme) : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(spokenDetail(current))
        }
    }
    private var headline: String {
        if model.purityState == .checking { return PurityText.checkingTitle(model.purityProgress) }
        return PurityText.pageTitle(model.purityState, result: model.purityResult, previous: model.purityResultIsPrevious)
    }
    private var detail: String {
        PurityText.pageDetail(model.purityState, result: model.purityResult, previous: model.purityResultIsPrevious)
    }
    private func spokenDetail(_ current: PurityResult?) -> String {
        guard let current, model.purityState == .ready else { return detail }
        return PurityText.resultSpoken(current)
    }
}

// Grade on the left, number on the right, both on one baseline, with the six steps below.
private struct PurityVerdict: View {
    @ObservedObject var model: MeterModel
    let result: PurityResult
    let score: Int
    @Environment(\.colorScheme) private var scheme

    private func color(_ grade: PurityGrade) -> Color { Color(nsColor: model.purityColor(grade, dark: scheme == .dark)) }

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                numbers
                captions
            }
            HStack(spacing: 3) {
                ForEach(PurityFormat.steps, id: \.rawValue) { step in stepCell(step) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PurityFormat.verdict(result))
        .accessibilityAddTraits(.isHeader)
    }
    private var numbers: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(PurityText.gradeTitle(result.grade)).font(.system(size: model.scaled(44), weight: .bold))
            Spacer(minLength: 8)
            Text(String(score)).font(.system(size: model.scaled(30), weight: .semibold)).monospacedDigit()
        }.foregroundStyle(color(result.grade)).lineLimit(1)
    }
    private var captions: some View {
        HStack {
            Text("纯净等级")
            Spacer(minLength: 8)
            Text("满分 96，越高越干净")
        }.font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
    }
    // The current step is also bold and fully opaque, so it does not depend on colour vision.
    private func stepCell(_ step: PurityGrade) -> some View {
        let on = step == result.grade
        return VStack(spacing: 3) {
            Capsule().fill(color(step)).frame(height: 5).opacity(on ? 1 : 0.28)
            Text(PurityText.gradeTitle(step)).font(.system(size: model.scaled(10), weight: on ? .bold : .regular))
                .foregroundStyle(on ? Color.primary : MeterInk.secondary(scheme))
        }.frame(maxWidth: .infinity)
    }
}

private struct PurityReport: View {
    @ObservedObject var model: MeterModel
    let result: PurityResult
    let previous: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if previous { heading }
        // Without any exit there is nothing to say about the line.
        if previous || result.exitCount > 0 { PurityFactsCard(model: model, result: result, previous: previous) }
        if !result.sites.isEmpty { PuritySitesCard(model: model, content: .result(result, previous: previous)) }
        let footnote = PurityFormat.footnote(result, previous: previous)
        if !footnote.isEmpty { small(footnote) }
    }
    private var heading: some View {
        HStack {
            Text("上次结果").font(.system(size: model.scaled(12), weight: .semibold))
            Spacer(minLength: 8)
            Text(PurityFormat.time(result.checkedAt)).font(.system(size: model.scaled(10.5))).foregroundStyle(MeterInk.secondary(scheme))
        }
        .padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("上次结果，检测于 " + PurityFormat.time(result.checkedAt) + "。")
        .accessibilityAddTraits(.isHeader)
    }
    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: model.scaled(10))).foregroundStyle(MeterInk.secondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PurityFactsCard: View {
    @ObservedObject var model: MeterModel
    let result: PurityResult
    let previous: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if previous { earlier }
            if result.exitCount > 0 { line }
        }.modifier(PurityCard())
    }
    // Old values stay grey, so they never look like a fresh judgement.
    private func ink(_ bad: Bool, _ grade: PurityGrade) -> Color {
        if previous { return MeterInk.secondary(scheme) }
        return bad ? Color(nsColor: model.purityColor(grade, dark: scheme == .dark)) : Color.primary
    }
    @ViewBuilder private var earlier: some View {
        fact("参考等级", PurityText.gradeTitle(result.grade))
        if let score = result.score { fact("纯净度", String(score)) }
        fact("当时情况", PurityText.resultDetail(result), spoken: PurityText.resultSpoken(result))
    }
    @ViewBuilder private var line: some View {
        fact("线路类型", PurityText.line(result), bad: result.exitCount > 1 || result.datacenter, grade: result.exitCount > 1 ? .b : .c)
        region
        fact("VPN / 代理", PurityText.vpnProxy(result), bad: result.vpnOrProxy == true)
        fact("Tor / 滥用记录", PurityText.torAbuse(result), bad: result.tor == true || result.compromised == true, grade: .f)
        if result.attacked { fact("攻击记录", "最近有", bad: true, grade: .b) }
        fact("WARP", PurityText.warpState(result), bad: result.warp == true, grade: .b)
        address
    }
    private func fact(_ label: String, _ value: String, spoken: String? = nil, bad: Bool = false, grade: PurityGrade = .c) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            name(label)
            Text(value).font(.system(size: model.scaled(11), weight: .semibold)).foregroundStyle(ink(bad, grade))
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PurityFactsCard.sentence(label, spoken ?? value))
    }
    private static func sentence(_ label: String, _ value: String) -> String {
        label + "，" + value + (value.hasSuffix("。") ? "" : "。")
    }
    private func name(_ label: String) -> some View {
        Text(label).font(.system(size: model.scaled(11))).foregroundStyle(MeterInk.secondary(scheme)).fixedSize()
    }
    private var region: some View {
        let size = model.scaled(11)
        // Page margins, card padding, the gap beside the label and a little slack.
        let room: CGFloat = model.panelWidth - 82 - PurityFormat.width("出口地区", size: size)
        let full = PurityText.region(result)
        let visible = PurityFormat.region(result, size: size, width: room)
        return fact("出口地区", visible, spoken: full, bad: result.supported == false, grade: .f)
            .help(visible == full ? "" : full)
    }
    private var address: some View {
        let shown = model.purityAddressVisible
        let title = shown ? "隐藏完整地址" : "显示完整地址"
        return HStack(spacing: 4) {
            HStack(spacing: 14) {
                name("出口地址")
                Text(PurityFormat.address(result, shown: shown)).font(.system(size: model.scaled(11), weight: .semibold)).monospacedDigit()
                    .foregroundStyle(ink(false, .c)).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PurityFormat.addressSpoken(result, shown: shown))
            if result.ip != nil {
                Button { model.togglePurityAddress() } label: {
                    Image(systemName: shown ? "eye.slash" : "eye").font(.system(size: model.scaled(11))).frame(width: 24, height: 18).contentShape(Rectangle())
                }.buttonStyle(.plain).help(title).accessibilityLabel(title)
            }
        }
    }
}

private struct PuritySitesCard: View {
    enum Content {
        case progress([PurityStep])
        case result(PurityResult, previous: Bool)
    }
    private struct Row: Identifiable {
        let id: Int
        let name: String
        let delay: String
        let place: String
        let ink: Color
        let spoken: String
    }
    @ObservedObject var model: MeterModel
    let content: Content
    @Environment(\.colorScheme) private var scheme

    private var secondary: Color { MeterInk.secondary(scheme) }
    private func color(_ grade: PurityGrade) -> Color { Color(nsColor: model.purityColor(grade, dark: scheme == .dark)) }

    var body: some View {
        let list = rows
        let column = placeWidth(list)
        VStack(alignment: .leading, spacing: 7) {
            title
            ForEach(list) { row in site(row, column: column) }
        }.modifier(PurityCard())
    }
    @ViewBuilder private var title: some View {
        switch content {
        case .progress(let steps):
            let done = steps.filter { $0.state != .waiting }.count
            heading("6 个 AI 网站", "\(done) / \(steps.count) 已完成", ink: secondary, weight: .regular, spoken: "6 个 AI 网站，已完成 \(done) 个。")
        case .result(let result, let previous):
            let name = previous ? "6 个 AI 网站 · 上次" : "6 个 AI 网站"
            let summary = PurityText.siteSummary(result)
            heading(name, summary, ink: summaryInk(result, summary, previous), weight: .semibold, spoken: name + "，" + summary + "。")
        }
    }
    private func summaryInk(_ result: PurityResult, _ summary: String, _ previous: Bool) -> Color {
        if previous { return secondary }
        if summary == "出口一致" { return color(.aPlus) }
        return color(result.exitCount == 0 ? .f : .b)
    }
    private func heading(_ name: String, _ value: String, ink: Color, weight: Font.Weight, spoken: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(name).font(.system(size: model.scaled(11), weight: .semibold)).fixedSize()
            Text(value).font(.system(size: model.scaled(11), weight: weight)).monospacedDigit().foregroundStyle(ink)
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityAddTraits(.isHeader)
    }
    private var rows: [Row] {
        switch content {
        case .progress(let steps):
            return steps.enumerated().map { index, step in progressRow(index, step) }
        case .result(let result, let previous):
            return result.sites.enumerated().map { index, site in resultRow(index, site, previous) }
        }
    }
    private func progressRow(_ index: Int, _ step: PurityStep) -> Row {
        let delay: String
        let ink: Color
        switch step.state {
        case .waiting: delay = ""; ink = secondary
        case .silent: delay = "—"; ink = color(.b)
        case .answered: delay = PuritySitesCard.delay(step.latencyMs); ink = Color.primary
        }
        return Row(id: index, name: step.name, delay: delay, place: PurityText.stepValue(step), ink: ink, spoken: PurityText.stepSpoken(step))
    }
    private func resultRow(_ index: Int, _ site: PuritySite, _ previous: Bool) -> Row {
        let ink: Color
        if previous { ink = secondary }
        else if site.status == "不支持地区" { ink = color(.f) }
        else if site.status == "一致" { ink = Color.primary }
        else { ink = color(.b) }
        let spoken = (previous ? "上次，" : "") + PurityText.siteSpoken(site)
        return Row(id: index, name: site.name, delay: PuritySitesCard.delay(site.latencyMs), place: PurityText.siteValue(site), ink: ink, spoken: spoken)
    }
    private static func delay(_ ms: Int?) -> String {
        guard let ms else { return "—" }
        return String(ms) + " ms"
    }
    // One shared column keeps the delays aligned. A few country names are very long; they wrap instead of pushing the site name out.
    private func placeWidth(_ list: [Row]) -> CGFloat {
        let size = model.scaled(11)
        let widest = list.map { PurityFormat.width($0.place, size: size) }.max() ?? 0
        return min(model.scaled(80), widest + 2)
    }
    private func site(_ row: Row, column: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(row.name).lineLimit(1)
            Spacer(minLength: 0)
            Text(row.delay).monospacedDigit().foregroundStyle(secondary).fixedSize()
            Text(row.place).fontWeight(.semibold).foregroundStyle(row.ink)
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                .frame(width: column, alignment: .trailing)
        }
        .font(.system(size: model.scaled(11)))
        .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
    }
}

private struct PurityCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(UsagePalette.surface(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MeterInk.separator(scheme).opacity(0.6), lineWidth: 0.5))
    }
}
