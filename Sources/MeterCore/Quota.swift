import Foundation

public enum MeterState: String, Codable, CaseIterable {
    case green, yellow, red, loading, login, offline, missing, unavailable, stale
    public static func quota(_ remaining: Double) -> MeterState {
        remaining > 65 ? .green : remaining >= 35 ? .yellow : .red
    }
    public var isQuota: Bool { [.green, .yellow, .red].contains(self) }
    public var title: String {
        switch self {
        case .green: return "额度充足"
        case .yellow: return "留意用量"
        case .red: return "额度偏低"
        case .loading: return "正在连接"
        case .login: return "请先登录 Codex"
        case .offline: return "当前没有网络"
        case .missing: return "未找到 Codex"
        case .unavailable: return "暂时无法读取额度"
        case .stale: return "等待更新额度"
        }
    }
    public var detail: String {
        switch self {
        case .loading: return "正在读取本机 Codex 的额度。"
        case .login: return "打开 Codex，使用 ChatGPT 账号登录后重试。"
        case .offline: return "网络恢复后会自动刷新。"
        case .missing: return "已安装？请在设置中直接选择 Codex 应用。"
        case .unavailable: return "请确认 Codex 已登录 ChatGPT，稍后重试。"
        case .stale: return "上次数据已过期，刷新后恢复状态颜色。"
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
    public var tightest: QuotaWindow? { windows.min { $0.remaining < $1.remaining } }
    public var state: MeterState { hasUnknownWindows ? .unavailable : tightest.map { .quota($0.remaining) } ?? .unavailable }
    public func isFresh(at now: Date) -> Bool { now.timeIntervalSince(fetchedAt) < 600 && now >= fetchedAt }
    public init(windows: [QuotaWindow], fetchedAt: Date, hasUnknownWindows: Bool = false, resetCredits: ResetCredits? = nil) {
        self.windows = windows; self.fetchedAt = fetchedAt; self.hasUnknownWindows = hasUnknownWindows
        self.resetCredits = resetCredits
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
    public static func shouldRefresh(now: Date, lastAttempt: Date?, fetchedAt: Date?, panelOpened: Bool = false, manual: Bool = false) -> Bool {
        if let attempt = lastAttempt {
            let elapsed = now.timeIntervalSince(attempt)
            if elapsed >= 0 && elapsed < 15 { return false }
        }
        if manual { return true }
        if panelOpened { return fetchedAt.map { now < $0 || now.timeIntervalSince($0) >= 60 } ?? true }
        return lastAttempt.map { now < $0 || now.timeIntervalSince($0) >= 300 } ?? true
    }
}
