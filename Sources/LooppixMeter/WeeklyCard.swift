import AppKit
import SwiftUI
import MeterCore

// The shared picture. Always 1080 × 1350 pixels with its own sizes and colours: neither the screen nor the user's text
// size or palette changes it. Everything on it comes from the report, which holds no paths, addresses or task texts.
struct WeeklyLook {
    let back: Color, ink: Color, quiet: Color, bar: Color, accent: Color
    let parts: [Color]

    init(dark: Bool) {
        func color(_ hex: String) -> Color { AccentRGB(hex: hex).map { Color($0) } ?? Color.gray }
        back = color(dark ? "#1B1C1F" : "#F8F8F4")
        ink = color(dark ? "#F4F4F5" : "#1B1C1E")
        quiet = color(dark ? "#A7A9AF" : "#65676C")
        bar = color(dark ? "#36383C" : "#E3E3DE")
        accent = color(dark ? "#35B97C" : "#157F50")
        let light = ["#17553B", "#2C8958", "#6DB98B", "#B6DCC2"]
        let night = ["#B6DCC2", "#6DB98B", "#2C8958", "#1F6243"]
        parts = (dark ? night : light).map { color($0) }
    }
}

enum WeeklyLayout {
    static let width: CGFloat = 1080, height: CGFloat = 1350
    static let inner: CGFloat = 940
    static let address = "github.com/simpleson-bot/looppix-meter"

    // Shares of the bar with gaps of 6. A very small part keeps 8 pixels; the largest one gives them up.
    static func parts(_ tokens: [Int64], width: CGFloat = inner) -> [CGFloat] {
        guard !tokens.isEmpty else { return [] }
        let room = width - 6 * CGFloat(tokens.count - 1)
        let total = max(1, tokens.reduce(Int64(0), +))
        var widths = tokens.map { max(8, room * CGFloat(Double($0) / Double(total))) }
        let over = widths.reduce(0, +) - room
        if over > 0, let largest = widths.indices.max(by: { widths[$0] < widths[$1] }) { widths[largest] -= over }
        return widths
    }
    static func barHeight(_ tokens: Int64, peak: Int64, room: CGFloat) -> CGFloat {
        max(6, room * CGFloat(Double(tokens) / Double(max(1, peak))))
    }
}

struct WeeklyCard: View {
    let report: WeeklyReport
    let look: WeeklyLook

    init(report: WeeklyReport, dark: Bool) {
        self.report = report
        look = WeeklyLook(dark: dark)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            line(I18n.f("weekly.card.lead", ["source": report.sourceName]), size: 41, color: look.quiet).padding(.top, 48)
            hero
            facts.padding(.top, 10)
            chart.padding(.top, 44)
            shareBar.padding(.top, 38)
            projects.padding(.top, 24)
            notes.padding(.top, 32)
        }
        .padding(.top, 64).padding(.bottom, 50).padding(.horizontal, 70)
        .frame(width: WeeklyLayout.width, height: WeeklyLayout.height, alignment: .topLeading)
        .background(look.back)
    }
    // Long text gets smaller instead of running off the picture.
    private func line(_ text: String, size: CGFloat, color: Color, weight: Font.Weight = .regular) -> some View {
        Text(verbatim: text).font(.system(size: size, weight: weight)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.3)
    }
    private var head: some View {
        HStack(spacing: 28) {
            LogoMark().fill(look.ink, style: FillStyle(eoFill: true)).frame(width: 51, height: 83)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "LOOPPIX").font(.system(size: 35, weight: .bold)).tracking(8.4).foregroundColor(look.ink)
                Text(verbatim: "Meter").font(.system(size: 32)).foregroundColor(look.quiet)
            }.fixedSize()
            line(report.dateRangeText, size: 34, color: look.quiet).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
    private var hero: some View {
        let hero = report.heroNumber
        let unit = " " + (hero.unit.isEmpty ? I18n.t("weekly.card.unitToken") : I18n.f("weekly.card.unitScaled", ["unit": hero.unit]))
        let number = Text(verbatim: hero.number).font(.system(size: 190, weight: .light)).foregroundColor(look.ink)
        let words = Text(verbatim: unit).font(.system(size: 51)).foregroundColor(look.quiet)
        return (number + words).lineLimit(1).minimumScaleFactor(0.3).frame(height: 236, alignment: .leading)
    }
    private func strong(_ text: String) -> Text {
        Text(verbatim: text).font(.system(size: 38, weight: .semibold)).foregroundColor(look.ink)
    }
    private func plain(_ text: String) -> Text {
        Text(verbatim: text).font(.system(size: 38)).foregroundColor(look.quiet)
    }
    private var facts: some View {
        var text = Text(verbatim: "")
        // Claude Code writes down no tasks; the figure is left out instead of being shown as none.
        if let count = report.taskCount {
            text = text + strong(count.formatted(.number.grouping(.automatic))) + plain(" " + I18n.plural("weekly.card.tasks", count) + "      ")
        }
        text = text + strong(String(report.activeDays)) + plain(" " + I18n.plural("weekly.card.activeDays", report.activeDays))
        if let change = report.comparison { text = text + plain("      " + I18n.t("weekly.card.vsLastWeek") + " ") + strong(change.summaryText) }
        return text.lineLimit(1).minimumScaleFactor(0.3)
    }
    // Takes whatever height the rest leaves.
    private var chart: some View {
        GeometryReader { geometry in
            HStack(alignment: .bottom, spacing: 29) {
                ForEach(report.days, id: \.date) { day in
                    column(day, room: max(0, geometry.size.height - 46 - 50))
                }
            }
        }.frame(maxHeight: .infinity)
    }
    private func column(_ day: WeeklyReportDay, room: CGFloat) -> some View {
        let height = WeeklyLayout.barHeight(day.tokens, peak: report.peakDay.tokens, room: room)
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            line(day.isPeak ? day.tokensText : " ", size: 32, color: look.accent, weight: .semibold).frame(height: 46)
            RoundedRectangle(cornerRadius: height > 18 ? 9 : 3).fill(day.isPeak ? look.accent : look.bar).frame(height: height)
            line(day.weekdayLabel, size: 32, color: look.quiet).frame(height: 42).padding(.top, 8)
        }.frame(maxWidth: .infinity)
    }
    private var shareBar: some View {
        let widths = WeeklyLayout.parts(report.projects.map(\.tokens))
        return HStack(spacing: 6) {
            ForEach(Array(widths.enumerated()), id: \.offset) { index, width in
                RoundedRectangle(cornerRadius: 5).fill(look.parts[min(index, 3)]).frame(width: max(0, width), height: 16)
            }
        }
    }
    private var projects: some View {
        let list = Array(report.projects.enumerated())
        return VStack(alignment: .leading, spacing: 12) {
            projectRow(list.filter { $0.offset < 2 })
            if list.count > 2 { projectRow(list.filter { $0.offset >= 2 }) }
        }
    }
    private func projectRow(_ list: [(offset: Int, element: WeeklyReportProject)]) -> some View {
        HStack(spacing: 57) {
            ForEach(list, id: \.offset) { index, project in projectCell(index, project) }
            if list.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
    }
    private func projectCell(_ index: Int, _ project: WeeklyReportProject) -> some View {
        HStack(spacing: 19) {
            RoundedRectangle(cornerRadius: 6).fill(look.parts[min(index, 3)]).frame(width: 22, height: 22)
            Text(verbatim: project.label).font(.system(size: 35)).foregroundColor(look.ink).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: project.sharePercent < 1 ? project.percentageText : project.roundedPercentageText)
                .font(.system(size: 35, weight: .semibold)).foregroundColor(look.ink).fixedSize()
        }.frame(maxWidth: .infinity)
    }
    private var notes: some View {
        VStack(alignment: .leading, spacing: 4) {
            if report.isIncomplete { line(report.incompleteText, size: 30, color: look.quiet) }
            line(I18n.f("weekly.card.footnote", ["records": report.recordsName, "cached": report.cachedShareText]), size: 30, color: look.quiet)
            line(WeeklyLayout.address, size: 30, color: look.ink, weight: .semibold)
        }
    }
}

enum WeeklyPicture {
    // Drawn without a window, at one pixel per point, so every Mac makes the same size.
    @MainActor static func draw(_ report: WeeklyReport, dark: Bool) -> CGImage? {
        let card = WeeklyCard(report: report, dark: dark)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.locale, I18n.current.locale)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: WeeklyLayout.width, height: WeeklyLayout.height)
        return renderer.cgImage
    }
    static func png(_ picture: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]).flatMap { clean($0) }
    }
    // Only the parts a PNG cannot do without. No text, time or program name can ride along.
    static func clean(_ png: Data) -> Data? {
        let bytes = [UInt8](png)
        let kept: Set<String> = ["IHDR", "PLTE", "sRGB", "IDAT", "IEND"]
        guard bytes.count > 20, bytes[1...3].elementsEqual("PNG".utf8) else { return nil }
        var result = Data(bytes[0..<8])
        var at = 8
        while at + 12 <= bytes.count {
            var length = 0
            for index in 0..<4 { length = length << 8 | Int(bytes[at + index]) }
            let end = at + 12 + length
            guard end <= bytes.count else { return nil }
            let name = String(decoding: bytes[(at + 4)..<(at + 8)], as: UTF8.self)
            if kept.contains(name) { result.append(contentsOf: bytes[at..<end]) }
            if name == "IEND" { return result }
            at = end
        }
        return nil
    }
}
