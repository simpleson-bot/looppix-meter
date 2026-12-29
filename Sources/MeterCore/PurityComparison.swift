import Foundation
import CryptoKit

public struct PurityComparisonItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let countryCode: String?
    fileprivate let city: String?
    fileprivate let province: String?
    fileprivate let provider: String?
    fileprivate let sequence: Int
    public fileprivate(set) var customName: String?
    public var country: String { PurityText.chineseCountry(countryCode) }
    public var place: String? { PurityText.place(countryCode, city: city, region: province) }
    public var region: String { country + (place.map { " · " + $0 } ?? "") }
    public var defaultName: String {
        let parts = [countryCode == nil ? nil : region, provider].compactMap { $0 }
        return parts.isEmpty ? I18n.f("mac.route", ["n": sequence]) : parts.joined(separator: " · ")
    }
    public let answeredSites: Int
    public let totalSites: Int
    public let supported: Bool?
    public let medianLatencyMs: Int?
    public let score: Int?
    public let grade: PurityGrade
    public let checkedAt: Date
    public fileprivate(set) var isCleanest = false
    public var displayName: String { customName ?? defaultName }
    public var hasCustomName: Bool { customName != nil }
    fileprivate var tier: Int {
        if supported == false { return 2 }
        return supported == true && totalSites > 0 && answeredSites >= totalSites ? 0 : 1
    }
}

/// UI queue only. Capture epoch before starting a check so clearing also discards in-flight results.
public final class PurityComparison {
    public static let maxEntries = 5, maxCustomNameLength = 16
    private struct Slot {
        let key: Data
        var item: PurityComparisonItem
        let sequence: Int
    }
    private var slots: [Slot] = []
    private var sequence = 0
    public private(set) var epoch = 0
    public private(set) var items: [PurityComparisonItem] = []
    public init() {}

    @discardableResult
    public func record(_ result: PurityResult?, expectedEpoch: Int? = nil) -> Bool {
        guard expectedEpoch == nil || expectedEpoch == epoch, let r = result, r.exitCount > 0,
              let ip = r.ip, let bytes = IpAddressValidator.addressKey(ip.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        let key = Data(SHA256.hash(data: bytes))
        let old = slots.first { $0.key == key }?.item
        slots.removeAll { $0.key == key }
        if slots.count >= Self.maxEntries { slots.removeFirst() }
        sequence += 1
        let verified = PurityEvaluator.checkPlace(r)
        let id = old?.id ?? "cmp-\(sequence)"
        let item = PurityComparisonItem(id: id, countryCode: r.countryCode, city: verified.city,
            province: verified.region, provider: r.provider, sequence: sequence, customName: old?.customName,
            answeredSites: r.sites.filter { $0.sameExit != nil }.count,
            totalSites: r.sites.isEmpty ? PurityClient.targets.count : r.sites.count,
            supported: r.supported, medianLatencyMs: Self.medianLatency(r.sites),
            score: r.score, grade: r.grade, checkedAt: r.checkedAt)
        slots.append(Slot(key: key, item: item, sequence: sequence))
        rebuild()
        return true
    }

    @discardableResult
    public func rename(_ id: String, name: String?) -> Bool {
        guard let index = slots.firstIndex(where: { $0.item.id == id }) else { return false }
        let cleaned = Self.cleanCustomName(name) { bytes in
            let digest = Data(SHA256.hash(data: bytes))
            return slots.contains { $0.key == digest }
        }
        guard slots[index].item.customName != cleaned else { return false }
        slots[index].item.customName = cleaned
        rebuild()
        return true
    }
    @discardableResult
    public func remove(_ id: String) -> Bool {
        guard let index = slots.firstIndex(where: { $0.item.id == id }) else { return false }
        slots.remove(at: index)
        rebuild()
        return true
    }
    public func clear() { epoch += 1; slots.removeAll(); items.removeAll() }

    public static func cleanCustomName(_ raw: String?) -> String? { cleanCustomName(raw) { _ in false } }
    // Addresses go before the name is cut to its length, whether or not their line is in the list yet.
    static func cleanCustomName(_ raw: String?, known: (Data) -> Bool) -> String? {
        guard let raw else { return nil }
        let text = visible(PurityText.removingAddresses(visible(PurityText.bounded(raw)), known: known))
        let name = String(text.prefix(maxCustomNameLength)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
    // One line without invisible characters.
    private static func visible(_ raw: String) -> String {
        var text = "", gap = false
        for s in raw.unicodeScalars {
            switch s.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: gap = true; continue
            case .privateUse, .surrogate, .unassigned: continue
            // Joins emoji, but between plain letters and digits it only hides what they spell.
            case .format where text.unicodeScalars.last?.isASCII == true: continue
            default: break
            }
            switch s.value {
            case 0x061C,0x200E,0x200F,0xFEFF,0xFFFD,0x202A...0x202E,0x2066...0x2069: continue
            default: break
            }
            if gap && !text.isEmpty { text.append(" ") }
            gap = false
            text.unicodeScalars.append(s)
        }
        return text
    }
    public static func medianLatency(_ sites: [PuritySite]) -> Int? {
        let times = sites.filter { $0.sameExit != nil }.compactMap(\.latencyMs).filter { $0 >= 0 }.sorted()
        guard !times.isEmpty else { return nil }
        let middle = times.count / 2
        if !times.count.isMultiple(of: 2) { return times[middle] }
        let delta = times[middle] - times[middle-1]
        return times[middle-1] + delta / 2 + delta % 2
    }
    private func rebuild() {
        func first(_ lhs: Slot, _ rhs: Slot, winner: Bool) -> Bool {
            let a = lhs.item, b = rhs.item
            if (a.score == nil) != (b.score == nil) { return a.score != nil }
            if !winner && a.tier != b.tier { return a.tier < b.tier }
            if a.score != b.score { return (a.score ?? 0) > (b.score ?? 0) }
            if a.medianLatencyMs != b.medianLatencyMs { return (a.medianLatencyMs ?? .max) < (b.medianLatencyMs ?? .max) }
            if a.answeredSites != b.answeredSites { return a.answeredSites > b.answeredSites }
            if winner && a.supported != b.supported { return a.supported == true }
            if !winner && a.checkedAt != b.checkedAt { return a.checkedAt > b.checkedAt }
            return lhs.sequence > rhs.sequence
        }
        let scored = slots.filter { $0.item.score != nil }
        var best: String?
        if scored.count >= 2 {
            let eligible = scored.filter { $0.item.supported != false }
            best = eligible.min(by: { first($0, $1, winner: true) })?.item.id
        }
        items = slots.sorted(by: { first($0, $1, winner: false) }).map {
            var item = $0.item
            item.isCleanest = item.id == best
            return item
        }
    }
}
