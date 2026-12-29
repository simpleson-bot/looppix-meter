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
                let percent = window.percentageText + "%"
                if tool.id == .antigravity {
                    let group = AntigravityGroups.trayName(window.bucket)
                    return I18n.f("tray.toolQuotaGrouped", ["tool": tool.name, "percent": percent, "group": group, "period": window.trayPeriod])
                }
                let model = tool.id == .claude ? ClaudeGroups.name(window) : nil
                let period = window.trayPeriod + (model.map { " · " + $0 } ?? "")
                return I18n.f("tray.toolQuota", ["tool": tool.name, "percent": percent, "period": period])
            }
            return I18n.f("tray.toolStatus", ["tool": tool.name, "status": tool.statusTitle])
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
        case .green: return I18n.t("quota.state.green")
        case .yellow: return I18n.t("quota.state.yellow")
        case .red: return I18n.t("quota.state.red")
        case .loading: return I18n.t("quota.state.loading")
        case .login: return I18n.f("quota.state.login", ["tool": name])
        case .offline: return I18n.t("quota.state.offline")
        case .missing: return I18n.f("quota.state.missing", ["tool": name])
        case .unavailable: return tool == .claude ? I18n.t("quota.state.claudeUnavailable") : I18n.t("quota.state.unavailable")
        case .paused: return I18n.t("quota.state.paused")
        case .stale: return I18n.t("quota.state.stale")
        case .updateRequired: return I18n.f("quota.state.updateRequired", ["tool": name])
        case .disabled: return I18n.t("quota.state.disabled")
        case .incomplete: return I18n.t("quota.state.incomplete")
        }
    }
    public var detail: String { detail(for: .codex) }
    public func detail(for tool: QuotaToolId) -> String {
        if tool == .claude {
            switch self {
            case .login: return I18n.t("quota.detail.claude.login")
            case .missing: return I18n.t("mac.missingClaude")
            case .disabled: return I18n.t("quota.detail.claude.disabled")
            case .loading: return I18n.t("quota.detail.claude.loading")
            case .paused: return I18n.t("quota.detail.claude.paused")
            case .incomplete: return I18n.t("quota.detail.claude.incomplete")
            case .unavailable: return I18n.t("quota.detail.claude.unavailable")
            default: break
            }
        }
        if tool == .antigravity {
            switch self {
            case .loading: return I18n.t("quota.detail.agy.loading")
            case .login: return I18n.t("quota.detail.agy.login")
            case .offline: return I18n.t("quota.detail.agy.offline")
            case .missing: return I18n.t("mac.missingAgy")
            case .updateRequired: return I18n.t("quota.detail.agy.updateRequired")
            case .disabled: return I18n.t("quota.detail.agy.disabled")
            case .incomplete: return I18n.t("quota.detail.agy.incomplete")
            case .unavailable: return I18n.t("quota.detail.agy.unavailable")
            case .stale: return I18n.t("quota.detail.agy.stale")
            default: return I18n.t("mac.lowest")
            }
        }
        switch self {
        case .loading: return I18n.t("quota.detail.codex.loading")
        case .login: return I18n.t("quota.detail.codex.login")
        case .offline: return I18n.t("quota.detail.agy.offline")
        case .missing: return I18n.t("mac.missingCodex")
        case .updateRequired: return I18n.t("quota.detail.codex.updateRequired")
        case .disabled: return I18n.t("quota.detail.codex.disabled")
        case .incomplete: return I18n.t("mac.incompleteQuota")
        case .unavailable: return I18n.t("quota.detail.codex.unavailable")
        case .stale: return I18n.t("quota.detail.agy.stale")
        default: return I18n.t("mac.lowest")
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
    var trayPeriod: String {
        guard let minutes = durationMinutes, minutes.isFinite, minutes > 0 else { return I18n.t("tray.period.unknown") }
        if minutes == 10080 { return I18n.t("tray.period.weekly") }
        if minutes.truncatingRemainder(dividingBy: 1440) == 0 { return I18n.f("tray.period.days", ["n": Int(minutes / 1440)]) }
        if minutes.truncatingRemainder(dividingBy: 60) == 0 { return I18n.f("tray.period.hours", ["n": Int(minutes / 60)]) }
        return I18n.f("tray.period.minutes", ["n": Int(minutes)])
    }
    public var periodText: String {
        guard let minutes = durationMinutes, minutes.isFinite, minutes > 0 else { return I18n.t("quota.period.unknown") }
        if minutes == 10080 { return I18n.t("quota.period.weekly") }
        if minutes.truncatingRemainder(dividingBy: 1440) == 0 { return I18n.plural("quota.period.days", Int(minutes / 1440), ["n": Int(minutes / 1440)]) }
        if minutes.truncatingRemainder(dividingBy: 60) == 0 { return I18n.plural("quota.period.hours", Int(minutes / 60), ["n": Int(minutes / 60)]) }
        return I18n.plural("quota.period.minutes", Int(minutes), ["n": Int(minutes)])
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
        case .small: return I18n.t("settings.appearance.fontSize.small")
        case .standard: return I18n.t("settings.appearance.fontSize.standard")
        case .large: return I18n.t("settings.appearance.fontSize.large")
        case .extraLarge: return I18n.t("settings.appearance.fontSize.extraLarge")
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
