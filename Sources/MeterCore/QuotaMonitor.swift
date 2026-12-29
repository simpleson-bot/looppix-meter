import Foundation

public enum ClaudeGroups {
    public static func name(_ w: QuotaWindow) -> String? {
        w.durationMinutes == 10080 && w.bucket != "all models" ? w.bucket : nil
    }
    public static func title(_ w: QuotaWindow) -> String { w.periodText + (name(w).map { " · " + $0 } ?? "") }
    public static func arrange(_ s: UsageSnapshot) -> [QuotaWindow] {
        s.windows.sorted {
            let a = $0.durationMinutes ?? .infinity, b = $1.durationMinutes ?? .infinity
            return a == b ? name($0) == nil && name($1) != nil : a < b
        }
    }
}

public enum FirstTool {
    public static func found(_ t: QuotaToolStatus) -> Bool { t.enabled && t.state != .missing && t.state != .disabled }
    public static func pick(_ tools: [QuotaToolStatus], searching: Bool) -> QuotaToolId? {
        guard let codex = tools.first(where: { $0.id == .codex }), codex.state != .loading else { return nil }
        if codex.state != .missing { return .codex }
        if searching { return nil }
        var fallback: QuotaToolId?
        for id in [QuotaToolId.claude, .antigravity] {
            guard let tool = tools.first(where: { $0.id == id }), found(tool) else { continue }
            if ![MeterState.login, .updateRequired, .unavailable, .paused].contains(tool.state) { return id }
            fallback = fallback ?? id
        }
        return fallback
    }
}

public enum QuotaAlertKind: String, Sendable { case low = "Low", critical = "Critical", recovered = "Recovered" }
public struct QuotaEstimate: Equatable, Sendable {
    public let sampledAt: Date
    public let runsOutAt: Date
    public let percentPerMinute: Double
    public init(sampledAt: Date, runsOutAt: Date, percentPerMinute: Double) {
        self.sampledAt = sampledAt; self.runsOutAt = runsOutAt; self.percentPerMinute = percentPerMinute
    }
    public func runsOutText(now: Date = Date()) -> String {
        let minutes = max(1, ceil(runsOutAt.timeIntervalSince(now) / 60))
        if minutes < 60 { return I18n.plural("forecast.minutes", Int(minutes), ["n": Int(minutes)]) }
        let halves = Int((minutes / 30).rounded())
        let hours = String(halves / 2) + (halves.isMultiple(of: 2) ? "" : ".5")
        return I18n.plural("forecast.hours", halves == 2 ? 1 : 2, ["n": hours])
    }
}
public struct QuotaAlert: Equatable, Sendable {
    public let tool: QuotaToolId
    public let window: QuotaWindow
    public let kind: QuotaAlertKind
    public let estimate: QuotaEstimate?
}

/// Keep one instance per application on the UI queue. Only fresh, finished reads advance the history.
public final class QuotaMonitor {
    private struct Key: Hashable {
        let tool: QuotaToolId
        let id: String
    }
    private final class History {
        var reset: Date?, last: Date?, estimate: QuotaEstimate?
        var remaining = 0.0, lowest = 0.0
        var low = false, critical = false, recoverable = false, previouslyNotified = false
        var baseline = true, visible = false
        var samples: [(at: Date, remaining: Double)] = []
    }
    private var histories: [Key: History] = [:]
    private var low = false, recovery = false
    private let clock: () -> Date
    public init(clock: @escaping () -> Date = { Date() }) { self.clock = clock }
    public func configure(lowEnabled: Bool, recoveryEnabled: Bool) {
        if low != lowEnabled || recovery != recoveryEnabled {
            for h in histories.values { h.baseline = true }
        }
        low = lowEnabled
        recovery = recoveryEnabled
    }
    public func pause(_ tool: QuotaToolId? = nil) {
        for (key, h) in histories where tool == nil || key.tool == tool {
            h.baseline = true
            h.visible = false
            h.samples.removeAll()
            h.estimate = nil
        }
    }
    public func forget(_ tool: QuotaToolId) { histories = histories.filter { $0.key.tool != tool } }
    public func deliveryFailed(_ batch: [QuotaAlert]) {
        for a in batch where a.kind != .recovered {
            if let h = histories[Key(tool: a.tool, id: a.window.id)] { h.recoverable = h.previouslyNotified }
        }
    }
    public func estimate(_ tool: QuotaToolId, windowID: String) -> QuotaEstimate? {
        let at = clock()
        guard let h = histories[Key(tool: tool, id: windowID)], h.visible, let e = h.estimate,
              at >= e.sampledAt, at.timeIntervalSince(e.sampledAt) < 600, at < e.runsOutAt else { return nil }
        if let reset = h.reset, at >= reset { return nil }
        return e
    }
    public func observe(_ tools: [QuotaToolStatus], preview: Bool = false) -> [QuotaAlert] {
        guard !preview else { return [] }
        let at = clock()
        var alerts: [QuotaAlert] = []
        for t in tools where !t.busy {
            for (key, h) in histories where key.tool == t.id { h.visible = false }
            if !t.enabled || [.stale, .offline, .disabled].contains(t.state) { pause(t.id); continue }
            guard t.state.isQuota || t.state == .incomplete, let s = t.snapshot, !s.hasUnknownWindows else { continue }
            guard s.isFresh(at: at) else { pause(t.id); continue }
            for w in s.windows where (0...100).contains(w.remaining) {
                if let reset = w.resetsAt, reset <= at { continue }
                let key = Key(tool: t.id, id: w.id)
                let h = histories[key] ?? History()
                histories[key] = h
                h.visible = true
                guard h.last != s.fetchedAt else { continue }
                if let kind = record(h, w, s.fetchedAt) {
                    alerts.append(QuotaAlert(tool: t.id, window: w, kind: kind, estimate: estimate(t.id, windowID: w.id)))
                }
            }
        }
        return alerts
    }
    private func record(_ h: History, _ w: QuotaWindow, _ at: Date) -> QuotaAlertKind? {
        let value = w.remaining
        let gap = h.last.map { at < $0 || at.timeIntervalSince($0) >= 600 } ?? true
        let baseline = h.baseline || gap
        // Anchor to the first reset. A small postponement may straddle the original reset.
        var changed = false
        if let old = h.reset {
            if let next = w.resetsAt, next > at { changed = next.timeIntervalSince(old) > 120 }
            else { changed = at >= old }
        }
        let rebound = h.last != nil && value - h.lowest >= 10
        let newCycle = changed || (h.reset == nil && w.resetsAt == nil && rebound)
        let recovered = h.recoverable && (newCycle || rebound)
        if newCycle || rebound {
            h.recoverable = false
            h.lowest = value
            if newCycle { h.low = false; h.critical = false; h.reset = nil }
        }
        if h.last == nil || value < h.lowest { h.lowest = value }
        h.reset = h.reset ?? w.resetsAt
        if newCycle || value > h.remaining || gap { h.samples.removeAll() }
        h.estimate = sample(h, w, at)
        let previous = changed ? 100 : h.remaining
        h.last = at
        h.remaining = value
        h.baseline = false
        if baseline { return nil }
        if recovered && recovery && value > 0 && (!changed || value > 20) { return .recovered }
        guard low else { return nil }
        h.previouslyNotified = h.recoverable
        if !h.critical && previous > 5 && value <= 5 {
            h.low = true; h.critical = true; h.recoverable = true
            return .critical
        }
        if !h.low && previous > 20 && value <= 20 {
            h.low = true; h.recoverable = true
            return .low
        }
        return nil
    }
    private func sample(_ h: History, _ w: QuotaWindow, _ at: Date) -> QuotaEstimate? {
        guard w.durationMinutes == 300, w.remaining > 0 else { h.samples.removeAll(); return nil }
        h.samples.removeAll { at.timeIntervalSince($0.at) > 1800 }
        h.samples.append((at, w.remaining))
        let first = h.samples[0]
        let minutes = at.timeIntervalSince(first.at) / 60
        let used = first.remaining - w.remaining
        guard h.samples.count >= 3, minutes >= 15, used >= 3 else { return nil }
        let speed = used / minutes
        let end = at.addingTimeInterval(w.remaining / speed * 60)
        if let reset = w.resetsAt ?? h.reset, end > reset { return nil }
        return QuotaEstimate(sampledAt: at, runsOutAt: end, percentPerMinute: speed)
    }
}
