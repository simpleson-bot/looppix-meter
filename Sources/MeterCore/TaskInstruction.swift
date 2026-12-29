import Foundation

/// A bounded, locally processed excerpt of the user's instruction. No model call; titles use conservative local phrase rules.
public struct TaskInstruction: Codable, Equatable, Sendable {
    public let text: String
    public let truncated: Bool
    public static let characterLimit = 1200
    public init?(_ raw: String) {
        if let sent = OrcaTask.sent(raw) {
            if let task = OrcaTask.body(sent), OrcaTask.sent(task) == nil,
               let instruction = TaskInstruction(clean: OrcaTask.withoutHeading(task)) {
                self = instruction
            } else { self = TaskInstruction(text: OrcaTask.unknown, truncated: false) }
            return
        }
        var value = raw
        if let range = value.range(of: "## My request:", options: .backwards) { value = String(value[range.upperBound...]) }
        else if let range = value.range(of: "## 我的请求：", options: .backwards) { value = String(value[range.upperBound...]) }
        guard let instruction = TaskInstruction(clean: value) else { return nil }
        self = instruction
    }
    fileprivate static func withoutContext(_ raw: String) -> String {
        var value = raw
        for tag in ["in-app-browser-context", "external_codex_apps_open_page", "environment_context"] {
            value = value.replacingOccurrences(of: "(?s)<" + tag + "\\b[^>]*>.*?</" + tag + ">", with: "", options: .regularExpression)
        }
        return value
    }
    private init?(clean raw: String) {
        var value = Self.withoutContext(raw)
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("# AGENTS.md"), !value.hasPrefix("<INSTRUCTIONS>"), !value.hasPrefix("<permissions instructions>"), !value.hasPrefix("<system_reminder>"), !value.hasPrefix("<turn_aborted>") else { return nil }
        if value.hasPrefix("<send_user_message_question_reply>") {
            let json = value.replacingOccurrences(of: "<send_user_message_question_reply>", with: "").replacingOccurrences(of: "</send_user_message_question_reply>", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = json.data(using: .utf8), let replies = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
            let answers = replies.compactMap { $0["answer"] as? String }.filter { !$0.isEmpty }
            guard !answers.isEmpty else { return nil }
            if let question = replies.compactMap({ $0["question"] as? String }).first, !question.isEmpty {
                value = "确认：" + question + "\n答复：" + answers.joined(separator: "；")
            } else { value = "补充确认：" + answers.joined(separator: "；") }
        }
        // Redact common credential-shaped strings and links before retaining any excerpt.
        for pattern in ["(?i)\\bsk-[a-z0-9_-]{8,}\\b", "(?i)Bearer\\s+[^\\s,;]+", "(?i)(?:api[_ -]?key|password|密码|cookie|access[_ -]?token|refresh[_ -]?token|token)\\s*[:=：]\\s*[\\\"']?[^\\s\\\"',;，；]+", "https?://[^\\s<>]+"] {
            value = value.replacingOccurrences(of: pattern, with: "[已隐藏]", options: .regularExpression)
        }
        self.truncated = value.count > Self.characterLimit
        self.text = String(value.prefix(Self.characterLimit))
    }
    private init(text: String, truncated: Bool) { self.text = text; self.truncated = truncated }
    public func merging(_ other: TaskInstruction) -> TaskInstruction {
        if other.text == OrcaTask.unknown || text.contains(other.text) { return self }
        if text == OrcaTask.unknown { return other }
        let joined = text + "\n补充：" + other.text
        return TaskInstruction(text: String(joined.prefix(Self.characterLimit)), truncated: truncated || other.truncated || joined.count > Self.characterLimit)
    }
    // Keep the on-disk markers stable across all languages and index versions.
    public static func showRedacted(_ text: String) -> String {
        text.replacingOccurrences(of: "[已隐藏]", with: I18n.t("usage.redacted"))
    }
    public var displayText: String {
        if text == OrcaTask.unknown { return I18n.t("usage.orcaUnknown") }
        return Self.showRedacted(text)
            .replacingOccurrences(of: "\n补充：", with: I18n.t("usage.followUpPrefix"))
    }
    public var title: String {
        if text == OrcaTask.unknown { return I18n.t("usage.orcaUnknown") }
        var source = text.replacingOccurrences(of: "(?m)^\\s*\\[@?[^\\]]+\\]\\(plugin://[^)]+\\)\\s*$", with: "", options: .regularExpression)
        source = source.replacingOccurrences(of: "\\[@?([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
        let lines = source.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let ignored = ["PLEASE IMPLEMENT THIS PLAN:", "My request:", "我的请求："]
        var line = lines.first { !$0.isEmpty && !ignored.contains($0) && !$0.hasPrefix("# Files mentioned") } ?? text
        line = line.replacingOccurrences(of: "^[#>*\\-\\s]+", with: "", options: .regularExpression)
        for _ in 0..<5 {
            let cleaned = line.replacingOccurrences(of: "^(?:那你再|然后|另外|还有|现在|那|你再|请你|麻烦你|能帮我|我还想|我想要|我想|我希望|能不能|可不可以|能否|帮我|请)[，,：: ]*", with: "", options: .regularExpression)
            if cleaned == line || cleaned.isEmpty { break }; line = cleaned
        }
        line = line.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.rangeOfCharacter(from: .alphanumerics) != nil else { return "" }
        if text.hasPrefix("PLEASE IMPLEMENT THIS PLAN:"), let name = line.components(separatedBy: CharacterSet(charactersIn: "：:")).first { line = I18n.t("usage.implementPrefix") + name }
        // Keep the primary request separate from later steering. The original excerpt
        // remains available in the detail view; the title is only a navigation label.
        let primary = line.components(separatedBy: "补充：")[0]
        let clause = primary.components(separatedBy: CharacterSet(charactersIn: "，。！？；,;!?"))[0]
        var short = clause.isEmpty ? primary : clause
        // Never turn a prohibition into a positive action.
        if !short.contains("不要") && !short.replacingOccurrences(of: "能不能", with: "").contains("不能") && !short.hasPrefix("别") && !short.hasPrefix("先别") {
            if short.contains("磨砂") && (short.contains("调整") || short.contains("调节") || short.contains("再透明") || short.contains("透明一点") || short.contains("淡一点")) && !short.contains("滑块") {
                short = "调整磨砂透明度"
            } else if short.contains("透明度滑块") && (short.contains("加") || short.contains("添加")) {
                short = "添加透明度滑块"
            } else if short.contains("重置") && (short.contains("大一点") || short.contains("明显") || short.contains("放大")) {
                short = "调整重置次数显示"
            } else if short.localizedCaseInsensitiveContains("Codex") && (short.contains("识别") || short.contains("未找到")) && (short.contains("修") || short.contains("检查") || short.contains("解决")) {
                short = (short.contains("修") || short.contains("解决") ? "修复" : "检查") + " Codex 识别"
            } else {
                short = short.replacingOccurrences(of: "^在.{1,16}?(?:里面|中|里)(?=(?:加|添加|增加|设置|调整))", with: "", options: .regularExpression)
                short = short.replacingOccurrences(of: "^(?:加入|增加|加上|加)(?:一个|一下)?", with: "添加", options: .regularExpression)
                short = short.replacingOccurrences(of: "^把(.{2,18}?)(?:调大|变大|缩小|改小|放大).*$", with: "调整$1", options: .regularExpression)
                short = short.replacingOccurrences(of: "^(?:再把|把)(.{2,22}?)(?:也)?实际测试一下$", with: "测试$1", options: .regularExpression)
                short = short.replacingOccurrences(of: "(?:一下|一点点|一点|可以吗|好吗|吧)$", with: "", options: .regularExpression)
            }
        }
        short = short.trimmingCharacters(in: .whitespacesAndNewlines)
        short = Self.showRedacted(short)
        return String(short.prefix(20)) + (short.count > 20 ? "…" : "")
    }
}

public enum OrcaTask {
    public static let unknown = "Orca 任务"
    private static let heading = #"(?m)^[ \t]*## (?:My request:|我的请求：)"#
    static func sent(_ raw: String) -> String? {
        let text = TaskInstruction.withoutContext(raw)
        let opening = #"(?i)\A\s*You are\b[^\n]{0,40}\bOrca\b"#
        if text.range(of: opening, options: .regularExpression) != nil { return text }
        guard let match = text.range(of: heading, options: .regularExpression) else { return nil }
        let inner = String(text[match.upperBound...])
        return inner.range(of: opening, options: .regularExpression) == nil ? nil : inner
    }
    static func body(_ text: String) -> String? {
        let marker = #"(?m)^[ \t]*=+[ \t]*TASK[ \t]*=+[ \t]*$"#
        guard let match = text.range(of: marker, options: .regularExpression) else { return nil }
        let value = text[match.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
    static func withoutHeading(_ text: String) -> String {
        guard let match = text.range(of: heading, options: .regularExpression),
              text[..<match.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }
        return String(text[match.upperBound...])
    }
    public static func title(_ at: Date) -> String {
        I18n.f("usage.orcaTitle", ["label": I18n.t("usage.orcaUnknown"), "time": I18n.dateTime(at)])
    }
}
