import Foundation

public enum QuotaToolId: String, Codable, CaseIterable, Sendable {
    case codex, antigravity, claude
    public var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .antigravity: return "Antigravity"
        }
    }
}

public struct QuotaToolStatus: Equatable, Sendable {
    public let id: QuotaToolId
    public let name: String
    public let enabled: Bool
    public let busy: Bool
    public let state: MeterState
    public let snapshot: UsageSnapshot?
    public let statusTitle: String
    public let statusDetail: String
    public init(id: QuotaToolId, name: String, enabled: Bool, busy: Bool, state: MeterState, snapshot: UsageSnapshot?, statusTitle: String, statusDetail: String) {
        self.id = id; self.name = name; self.enabled = enabled; self.busy = busy
        self.state = state; self.snapshot = snapshot; self.statusTitle = statusTitle; self.statusDetail = statusDetail
    }
}

public enum QuotaSummary {
    private static func rank(_ id: QuotaToolId) -> Int { id == .codex ? 0 : id == .claude ? 1 : 2 }
    public static func selectTrayTool(_ tools: [QuotaToolStatus]) -> QuotaToolStatus? {
        tools.filter { $0.enabled && $0.state.isQuota && $0.snapshot?.tightest != nil }
            .min {
                let a = $0.snapshot?.tightest?.remaining ?? .infinity
                let b = $1.snapshot?.tightest?.remaining ?? .infinity
                return a == b ? rank($0.id) < rank($1.id) : a < b
            }
    }
    public static func trayState(_ tools: [QuotaToolStatus]) -> MeterState {
        selectTrayTool(tools)?.state ?? .unavailable
    }
    public static func trayText(_ tools: [QuotaToolStatus]) -> String {
        tools.map { tool in
            if tool.enabled, tool.state.isQuota, let window = tool.snapshot?.tightest {
                let groupPrefix = tool.id == .antigravity ? AntigravityGroups.displayName(window.bucket) + " · " : ""
                return "\(tool.name)：\(window.percentageText)% 剩余 · \(groupPrefix)\(tool.id == .claude ? ClaudeGroups.title(window) : window.periodText)"
            }
            return "\(tool.name)：\(tool.statusTitle)"
        }.joined(separator: "\n")
    }
}

public enum MeterState: String, Codable, CaseIterable, Sendable {
    case green, yellow, red, loading, login, offline, missing, unavailable, stale, updateRequired, disabled, incomplete, paused
    public static func quota(_ remaining: Double) -> MeterState {
        remaining > 65 ? .green : remaining >= 35 ? .yellow : .red
    }
    public var isQuota: Bool { [.green, .yellow, .red].contains(self) }
    public var title: String { title(for: .codex) }
    public func title(for tool: QuotaToolId) -> String {
        let name = tool.displayName
        switch self {
        case .green: return "额度充足"
        case .yellow: return "留意用量"
        case .red: return "额度偏低"
        case .loading: return "正在连接"
        case .login: return "请先登录 \(name)"
        case .offline: return "当前没有网络"
        case .missing: return "未找到 \(name)"
        case .unavailable: return tool == .claude ? "暂时读不到" : "暂时无法读取额度"
        case .paused: return "已暂停自动读取"
        case .stale: return "等待更新额度"
        case .updateRequired: return "需要更新 \(name)"
        case .disabled: return "已关闭"
        case .incomplete: return "额度资料不全"
        }
    }
    public var detail: String { detail(for: .codex) }
    public func detail(for tool: QuotaToolId) -> String {
        if tool == .claude {
            switch self {
            case .login: return "请先在 Claude Code 登录，再刷新。"
            case .missing: return "没有找到 Claude Code。请到设置里重新选择 claude，或恢复自动查找。"
            case .disabled: return "已关闭 Claude 额度读取和本机 Token 统计。"
            case .loading: return "正在读取本机 Claude 的额度。"
            case .paused: return "上次读取时，Claude Code 报告了对话轮次或费用，可能会消耗额度，所以先停了。要恢复，点面板右上角的 ↻，或到设置里把“读取 Claude 额度”关掉再打开。"
            case .incomplete: return "只读到一部分额度，下面是已读到的。请稍后刷新核对。"
            case .unavailable: return "请检查 Claude Code 和它的配置文件夹（.claude），稍后再刷新。"
            default: break
            }
        }
        if tool == .antigravity {
            switch self {
            case .loading: return "正在读取本机 Antigravity 的额度。"
            case .login: return "请在终端运行 agy login，登录后再刷新。"
            case .offline: return "网络恢复后会自动刷新。"
            case .missing: return "请先安装 Antigravity 命令行工具；已安装的话，在设置里选择 agy。"
            case .updateRequired: return "请将 agy 更新至 1.5.22 及以上版本。"
            case .disabled: return "已在设置中关闭 Antigravity 额度读取。"
            case .incomplete: return "部分额度窗口无法识别，已仅显示有效项；请稍后刷新核对。"
            case .unavailable: return "请稍后再刷新。若未登录，请先在终端运行 agy login。"
            case .stale: return "这是之前的数据，点 ↻ 重新读取。"
            default: return "以剩余最少的有效额度为准"
            }
        }
        switch self {
        case .loading: return "正在读取本机 Codex 的额度。"
        case .login: return "打开 Codex，使用 ChatGPT 账号登录后重试。"
        case .offline: return "网络恢复后会自动刷新。"
        case .missing: return "已安装？请在设置中直接选择 Codex 应用。"
        case .updateRequired: return "请更新 Codex 后重试。"
        case .disabled: return "已关闭 Codex 额度读取。"
        case .incomplete: return "部分额度窗口无法识别，请稍后刷新核对。"
        case .unavailable: return "请确认 Codex 已登录 ChatGPT，稍后重试。"
        case .stale: return "这是之前的数据，点 ↻ 重新读取。"
        default: return "以剩余最少的有效额度为准"
        }
    }
}

public struct QuotaWindow: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let bucket: String
    public let label: String
    public let remaining: Double
    public let durationMinutes: Double?
    public let resetsAt: Date?
    public var percentageText: String { String(format: "%.1f", remaining) }
    public var periodText: String {
        guard let minutes = durationMinutes, minutes.isFinite, minutes > 0 else { return "额度周期未提供" }
        if minutes == 10080 { return "每周额度" }
        if minutes.truncatingRemainder(dividingBy: 1440) == 0 { return "\(Int(minutes / 1440)) 天额度" }
        if minutes.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(minutes / 60)) 小时额度" }
        return "\(Int(minutes)) 分钟额度"
    }
    public init(id: String, bucket: String, label: String, remaining: Double, durationMinutes: Double?, resetsAt: Date?) {
        self.id = id; self.bucket = bucket; self.label = label; self.remaining = remaining
        self.durationMinutes = durationMinutes; self.resetsAt = resetsAt
    }
}

public enum MeterTextSize: String, CaseIterable, Sendable {
    case small, standard, large, extraLarge
    public var title: String {
        switch self {
        case .small: return "小"
        case .standard: return "标准"
        case .large: return "大"
        case .extraLarge: return "更大"
        }
    }
    public var scale: Double {
        switch self {
        case .small: return 0.9
        case .standard: return 1
        case .large: return 1.15
        case .extraLarge: return 1.3
        }
    }
}

public struct ResetCredits: Codable, Equatable, Sendable {
    public let availableCount: Int?
    public let earliestKnownExpiration: Date?
    public let knownExpirations: [Date?]
    public init(availableCount: Int?, earliestKnownExpiration: Date?, knownExpirations: [Date?] = []) {
        self.availableCount = availableCount; self.earliestKnownExpiration = earliestKnownExpiration
        self.knownExpirations = knownExpirations.isEmpty ? earliestKnownExpiration.map { [$0] } ?? [] : knownExpirations
    }
}

public struct UsageSnapshot: Codable, Equatable, Sendable {
    public let windows: [QuotaWindow]
    public let fetchedAt: Date
    public let hasUnknownWindows: Bool
    public let resetCredits: ResetCredits?
    public let incomplete: Bool
    public var tightest: QuotaWindow? { windows.min { $0.remaining < $1.remaining } }
    public var state: MeterState {
        guard !hasUnknownWindows, let tightest else { return .unavailable }
        let base = MeterState.quota(tightest.remaining)
        return incomplete && base == .green ? .incomplete : base
    }
    public func isFresh(at now: Date) -> Bool { now.timeIntervalSince(fetchedAt) < 600 && now >= fetchedAt }
    public init(windows: [QuotaWindow], fetchedAt: Date, hasUnknownWindows: Bool = false, resetCredits: ResetCredits? = nil, incomplete: Bool = false) {
        self.windows = windows; self.fetchedAt = fetchedAt; self.hasUnknownWindows = hasUnknownWindows
        self.resetCredits = resetCredits; self.incomplete = incomplete
    }
}

public enum UsageParser {
    public static func parse(_ result: [String: Any], now: Date = Date()) -> UsageSnapshot {
        let buckets: [String: Any]
        if let multi = result["rateLimitsByLimitId"] as? [String: Any], !multi.isEmpty { buckets = multi }
        else if let legacy = result["rateLimits"] as? [String: Any] { buckets = [legacy["limitId"] as? String ?? "codex": legacy] }
        else { buckets = [:] }
        var windows: [QuotaWindow] = [], unknown = false
        for key in buckets.keys.sorted() {
            guard let bucket = buckets[key] as? [String: Any] else { unknown = true; continue }
            let name = (bucket["limitName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (key == "codex" ? "Codex" : key)
            for slot in ["primary", "secondary"] {
                guard let value = bucket[slot], !(value is NSNull) else { continue }
                guard let w = value as? [String: Any], let used = number(w["usedPercent"]) else { unknown = true; continue }
                let reset = number(w["resetsAt"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                let duration = number(w["windowDurationMins"]).flatMap { $0 > 0 && $0 < 10_000_000 ? $0 : nil }
                windows.append(QuotaWindow(id: "\(key):\(slot)", bucket: key, label: name,
                    remaining: min(100, max(0, 100 - used)), durationMinutes: duration, resetsAt: reset))
            }
        }
        return UsageSnapshot(windows: windows, fetchedAt: now, hasUnknownWindows: unknown,
                             resetCredits: parseResetCredits(result["rateLimitResetCredits"], now: now))
    }
    private static func parseResetCredits(_ value: Any?, now: Date) -> ResetCredits? {
        guard let object = value as? [String: Any] else { return nil }
        let count = number(object["availableCount"]).flatMap { value -> Int? in
            guard value >= 0, value <= 1_000_000, value.rounded(.towardZero) == value else { return nil }
            return Int(value)
        }
        let expirations = (object["credits"] as? [[String: Any]] ?? []).filter {
            $0["status"] as? String == "available" && $0["resetType"] as? String == "codexRateLimits"
        }.map { credit -> Date? in
            guard let timestamp = number(credit["expiresAt"]), timestamp > 0 else { return nil }
            return Date(timeIntervalSince1970: timestamp)
        }
        return ResetCredits(availableCount: count,
                            earliestKnownExpiration: expirations.compactMap { $0 }.filter { $0 > now }.min(),
                            knownExpirations: expirations)
    }
    private static func number(_ value: Any?) -> Double? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        let n = value.doubleValue
        return n.isFinite ? n : nil
    }
}
import CoreFoundation

public enum RefreshPolicy {
    public static func retryAfter(now: Date, lastAttempt: Date?) -> TimeInterval {
        guard let lastAttempt, now >= lastAttempt else { return 0 }
        return max(0, 15 - now.timeIntervalSince(lastAttempt))
    }
    public static func waitSeconds(now: Date, lastAttempt: Date?) -> Int {
        Int(ceil(retryAfter(now: now, lastAttempt: lastAttempt)))
    }
    public static func backoffInterval(consecutiveFailures: Int) -> TimeInterval {
        switch consecutiveFailures {
        case ...0: return 300
        case 1: return 600
        case 2: return 1200
        default: return 1800
        }
    }
    public static func shouldRefresh(now: Date, lastAttempt: Date?, fetchedAt: Date?, panelOpened: Bool = false, manual: Bool = false) -> Bool {
        if retryAfter(now: now, lastAttempt: lastAttempt) > 0 { return false }
        if manual { return true }
        if panelOpened { return fetchedAt.map { now < $0 || now.timeIntervalSince($0) >= 60 } ?? true }
        return lastAttempt.map { now < $0 || now.timeIntervalSince($0) >= 300 } ?? true
    }
    public static func shouldRefreshWithBackoff(now: Date, lastAttempt: Date?, fetchedAt: Date?, consecutiveFailures: Int, panelOpened: Bool = false, manual: Bool = false, signedOut: Bool = false) -> Bool {
        if retryAfter(now: now, lastAttempt: lastAttempt) > 0 { return false }
        if manual { return true }
        if panelOpened && signedOut {
            return lastAttempt.map { now < $0 || now.timeIntervalSince($0) >= 60 } ?? true
        }
        if consecutiveFailures > 0 {
            let interval = backoffInterval(consecutiveFailures: consecutiveFailures)
            return lastAttempt.map { now < $0 || now.timeIntervalSince($0) >= interval } ?? true
        }
        return shouldRefresh(now: now, lastAttempt: lastAttempt, fetchedAt: fetchedAt, panelOpened: panelOpened, manual: false)
    }
}
