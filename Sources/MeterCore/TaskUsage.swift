import Foundation

public struct TokenTally: Codable, Equatable, Sendable {
    public var input: Int64 = 0, cached: Int64 = 0, output: Int64 = 0
    public var total: Int64 { input + output }
    public init(input: Int64 = 0, cached: Int64 = 0, output: Int64 = 0) {
        self.input = max(0, input); self.cached = min(max(0, cached), self.input); self.output = max(0, output)
    }
    init?(_ object: Any?) {
        guard let d = object as? [String: Any], let input = d["input_tokens"] as? NSNumber,
              let output = d["output_tokens"] as? NSNumber, input.int64Value >= 0, output.int64Value >= 0,
              input.int64Value < Int64.max / 4, output.int64Value < Int64.max / 4 else { return nil }
        self.init(input: input.int64Value, cached: (d["cached_input_tokens"] as? NSNumber)?.int64Value ?? 0, output: output.int64Value)
    }
    func difference(from old: TokenTally) -> TokenTally? {
        guard input >= old.input, output >= old.output, cached >= old.cached else { return nil }
        return TokenTally(input: input - old.input, cached: cached - old.cached, output: output - old.output)
    }
    public static func + (a: TokenTally, b: TokenTally) -> TokenTally {
        TokenTally(input: a.input + b.input, cached: a.cached + b.cached, output: a.output + b.output)
    }
}

public struct SettledTask: Codable, Identifiable, Equatable, Sendable {
    public var id: String, conversationID: String, project: String
    public var startedAt: Date, completedAt: Date
    public var tokens: TokenTally
    public var title: String {
        if instruction?.text == OrcaTask.unknown { return OrcaTask.title(startedAt) }
        guard let title = instruction?.title, !title.isEmpty else { return I18n.t("usage.noInstruction") }
        return title
    }
    public var instruction: TaskInstruction?
    public var aborted: Bool, partial: Bool
    public init(id: String, conversationID: String, project: String, startedAt: Date, completedAt: Date, tokens: TokenTally, aborted: Bool = false, partial: Bool = false, instruction: TaskInstruction? = nil) {
        self.id = id; self.conversationID = conversationID; self.project = project
        self.startedAt = startedAt; self.completedAt = completedAt; self.tokens = tokens; self.aborted = aborted; self.partial = partial; self.instruction = instruction
    }
}

/// Contains numeric counters and bounded, redacted user-instruction excerpts; no assistant/tool content.
public struct TaskLogState: Codable {
    public var conversationID = "", cwd = ""
    public var previous: TokenTally?
    public var pending: SettledTask?
    public var hasTokenSample = false
    public var tasks: [String: SettledTask] = [:]
    public var malformedRecords = 0
    public var earlyInstructions: [String: TaskInstruction] = [:]
    public init() {}
    public mutating func consume(_ line: Data) {
        // Skip known non-user messages early; decode ambiguous field order within the streaming line-size limit.
        let prefix = String(decoding: line.prefix(512), as: UTF8.self)
        if prefix.contains("\"response_item\""), prefix.range(of: "\"role\"\\s*:\\s*\"(?:assistant|developer|system|tool)\"", options: .regularExpression) != nil { return }
        guard let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let type = d["type"] as? String,
              let p = d["payload"] as? [String: Any] else { malformedRecords += 1; return }
        guard ["session_meta", "turn_context", "event_msg", "response_item"].contains(type) else { return }
        if type == "response_item" {
            guard p["role"] as? String == "user" else { return }
            var meta = p["internal_chat_message_metadata_passthrough"] as? [String: Any]
            if meta == nil, let raw = p["internal_chat_message_metadata_passthrough"] as? String, let data = raw.data(using: .utf8) { meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }
            guard let id = (meta?["turn_id"] as? String) ?? (p["turn_id"] as? String), !id.isEmpty else { return }
            let content = p["content"] as? [[String: Any]] ?? []
            let text = content.filter { ["input_text", "text"].contains($0["type"] as? String ?? "") }.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if let instruction = TaskInstruction(text) { assign(instruction, to: id) }
            return
        }
        if type == "session_meta" {
            conversationID = (p["id"] as? String) ?? (p["session_id"] as? String) ?? conversationID
            cwd = p["cwd"] as? String ?? cwd; return
        }
        if type == "turn_context" {
            cwd = p["cwd"] as? String ?? cwd
            if let turn = p["turn_id"] as? String, pending?.id == turn { pending?.project = cwd }
            return
        }
        let time = Self.date(d["timestamp"]) ?? Date(timeIntervalSince1970: 0)
        switch p["type"] as? String {
        case "task_started":
            guard let id = p["turn_id"] as? String else { malformedRecords += 1; return }
            // Duplicate starts should not erase already accumulated usage.
            if pending?.id == id { return }
            pending = SettledTask(id: id, conversationID: conversationID, project: cwd, startedAt: Self.date(p["started_at"]) ?? time, completedAt: time, tokens: TokenTally())
            pending?.instruction = earlyInstructions.removeValue(forKey: id)
            hasTokenSample = false
        case "user_message":
            if let id = p["turn_id"] as? String, let message = p["message"] as? String, let instruction = TaskInstruction(message) { assign(instruction, to: id) }
        case "token_count":
            guard let info = p["info"] as? [String: Any], let total = TokenTally(info["total_token_usage"]) else { return }
            let last = TokenTally(info["last_token_usage"])
            var delta: TokenTally?
            if let previous { delta = total.difference(from: previous) }
            else if total == last { delta = total }
            // A missing baseline or counter reset cannot be reconstructed reliably. Count the known last response only and flag it.
            if delta == nil { delta = last; pending?.partial = true }
            previous = total
            if let delta, pending != nil { pending!.tokens = pending!.tokens + delta; hasTokenSample = true }
        case "task_complete", "turn_aborted":
            guard let id = p["turn_id"] as? String, var task = pending, task.id == id else { return }
            task.completedAt = Self.date(p["completed_at"]) ?? time
            task.aborted = (p["type"] as? String) == "turn_aborted"
            task.partial = task.partial || !hasTokenSample
            tasks[id] = task; pending = nil; hasTokenSample = false
        default: break
        }
    }
    private mutating func assign(_ instruction: TaskInstruction, to id: String) {
        if pending?.id == id {
            var task = pending!; task.instruction = task.instruction.map { $0.merging(instruction) } ?? instruction; pending = task
        } else if tasks[id] != nil {
            var task = tasks[id]!; task.instruction = task.instruction.map { $0.merging(instruction) } ?? instruction; tasks[id] = task
        } else {
            if earlyInstructions[id] == nil, earlyInstructions.count >= 8, let oldest = earlyInstructions.keys.sorted().first { earlyInstructions.removeValue(forKey: oldest) }
            earlyInstructions[id] = earlyInstructions[id].map { $0.merging(instruction) } ?? instruction
        }
    }
    static func date(_ value: Any?) -> Date? {
        if let n = value as? NSNumber { return Date(timeIntervalSince1970: n.doubleValue) }
        guard let s = value as? String else { return nil }
        dateLock.lock(); defer { dateLock.unlock() }
        return fractional.date(from: s) ?? plain.date(from: s)
    }
    private static let dateLock = NSLock()
    private static let fractional: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let plain = ISO8601DateFormatter()
}

public struct UsageProject: Identifiable {
    public let id: String
    public let tasks: [SettledTask]
    public var total: Int64 { tasks.reduce(0) { $0 + $1.tokens.total } }
    public var name: String { TaskUsageSummary.projectName(id) }
}
public enum TaskUsageSummary {
    public static func projectName(_ path: String) -> String {
        if path.isEmpty { return I18n.t("usage.project.unrecorded") }
        var folder = path.replacingOccurrences(of: "\\", with: "/")
        while folder.last == "/" { folder.removeLast() }
        if folder.hasPrefix("//?/") { folder.removeFirst(4) }
        var local = folder
        if local.range(of: "^[a-zA-Z]:", options: .regularExpression) != nil { local.removeFirst(2) }
        if local.isEmpty { return I18n.t("usage.project.driveRoot") }
        let parent = (local as NSString).deletingLastPathComponent
        if parent.lowercased() == "/users" || parent == "/home" ||
            folder.caseInsensitiveCompare(NSHomeDirectory()) == .orderedSame { return I18n.t("usage.project.userHome") }
        // The home folder of someone on another disk or in a backup of one.
        let parts = local.lowercased().split(separator: "/")
        if local.hasPrefix("/"), parts.count >= 4, parts[0] == "volumes", parts[parts.count - 2] == "users" { return I18n.t("usage.project.userHome") }
        return (folder as NSString).lastPathComponent
    }
    /// For tooltips and VoiceOver: the own home folder, which usually holds the user's name, becomes "~".
    public static func shortPath(_ path: String, home: String = NSHomeDirectory()) -> String {
        guard home.count > 1, let found = path.range(of: home, options: [.caseInsensitive, .anchored]) else { return path }
        let rest = path[found.upperBound...]
        return rest.isEmpty || rest.hasPrefix("/") ? "~" + String(rest) : path
    }
    /// The same inside a longer text, such as an instruction that names a file.
    public static func shortPaths(in text: String, home: String = NSHomeDirectory()) -> String {
        guard home.count > 1, text.range(of: home, options: .caseInsensitive) != nil else { return text }
        // "/Users/amy" is no part of "/Users/amy2" or "/Users/amy.old", but a full stop may follow it.
        let pattern = "(?<![A-Za-z0-9_.-])" + NSRegularExpression.escapedPattern(for: home) + "(?![.]?[A-Za-z0-9_-])"
        return text.replacingOccurrences(of: pattern, with: "~", options: [.regularExpression, .caseInsensitive])
    }
    public static func deduplicated(_ tasks: [SettledTask]) -> [SettledTask] {
        var map: [String: SettledTask] = [:]
        for task in tasks {
            // Forked history may repeat the same turn. Keep the most complete single record, never sum copies.
            if let old = map[task.id] {
                if !old.partial && task.partial { if old.instruction == nil { map[task.id]?.instruction = task.instruction }; continue }
                let winsTie = old.tokens.total == task.tokens.total && old.conversationID <= task.conversationID
                if old.partial == task.partial && (old.tokens.total > task.tokens.total || winsTie) {
                    if old.instruction == nil { map[task.id]?.instruction = task.instruction }
                    continue
                }
            }
            var chosen = task
            if chosen.instruction == nil { chosen.instruction = map[task.id]?.instruction }
            map[task.id] = chosen
        }
        return map.values.sorted { $0.completedAt > $1.completedAt }
    }
    public static func projects(_ tasks: [SettledTask], since: Date) -> [UsageProject] {
        Dictionary(grouping: tasks.filter { $0.completedAt >= since }, by: \.project)
            .map { UsageProject(id: $0.key, tasks: $0.value.sorted { $0.tokens.total > $1.tokens.total }) }
            .sorted { $0.total == $1.total ? $0.id < $1.id : $0.total > $1.total }
    }
    public static func share(_ value: Int64, of total: Int64) -> Double { total > 0 ? Double(value) / Double(total) * 100 : 0 }
}
