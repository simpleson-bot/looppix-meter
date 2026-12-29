import Foundation

public enum PurityState: String, Codable, Equatable, Sendable {
    case idle, checking, ready, offline, quotaExhausted, rateLimited, needsKey, invalidKey, keyUnreadable, denied, failed
}

public enum PurityGrade: String, Codable, Equatable, Sendable {
    case aPlus, a, b, c, d, f, unknown
}

public enum PurityKeyState: String, Codable, Equatable, Sendable {
    case unknown, missing, presentUnverified, ready, unreadable
}

public struct PurityCap: Equatable, Sendable {
    public let reason: String
    public let max: Int
    public let short: String
}

public struct PurityDeduction: Equatable, Sendable {
    public let reason: String
    public let points: Int
    public let short: String
}

public enum PuritySiteStatus: Sendable {
    case silent, unsupported, same, different

    public var text: String {
        switch self {
        case .silent: return I18n.t("purity.siteStatus.silent")
        case .unsupported: return I18n.t("purity.siteStatus.unsupported")
        case .same: return I18n.t("purity.siteStatus.same")
        case .different: return I18n.t("purity.siteStatus.different")
        }
    }
}

public struct PuritySite: Equatable, Sendable {
    private let fallbackName: String
    let targetIndex: Int?
    public var name: String {
        if let index = targetIndex, PurityClient.targets.indices.contains(index) { return PurityClient.targets[index].name }
        return fallbackName
    }
    public let latencyMs: Int?
    public let countryCode: String?
    public let state: PuritySiteStatus
    public var status: String { state.text }
    // Unsupported regions take precedence in status, but still count towards matching exits.
    public let sameExit: Bool?
    public var country: String { PurityText.chineseCountry(countryCode) }

    public init(name: String, latencyMs: Int?, countryCode: String?, status: PuritySiteStatus, sameExit: Bool? = nil, targetIndex: Int? = nil) {
        self.fallbackName = name
        self.targetIndex = targetIndex
        self.latencyMs = latencyMs
        self.countryCode = PurityParser.countryCode(countryCode)
        self.state = status
        self.sameExit = sameExit
    }
}

public enum PurityStepState: Equatable, Sendable { case waiting, answered, silent }

// Never carry an address or an exit verdict in progress.
public struct PurityStep: Equatable, Sendable {
    private let fallbackName: String
    let targetIndex: Int?
    public var name: String {
        if let index = targetIndex, PurityClient.targets.indices.contains(index) { return PurityClient.targets[index].name }
        return fallbackName
    }
    public let state: PurityStepState
    public let latencyMs: Int?
    public let countryCode: String?

    public init(name: String, state: PurityStepState = .waiting, latencyMs: Int? = nil, countryCode: String? = nil, targetIndex: Int? = nil) {
        self.fallbackName = name
        self.targetIndex = targetIndex
        self.state = state
        self.latencyMs = latencyMs
        self.countryCode = PurityParser.countryCode(countryCode)
    }
}

// In-memory only. Neither the full result nor an address is Codable.
public struct PurityResult: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let ip: String?
    public let checkedAt: Date
    public let proxyCountryCode: String?
    public var region: String? { didSet { region = PurityText.external(region, ip: ip) } }
    public var city: String? { didSet { city = PurityText.external(city, ip: ip) } }
    public let provider: String?
    public var networkType: String?
    public var asn: UInt32?
    public var attacked: Bool
    public var datacenter: Bool { PurityEvaluator.datacenter(self) }
    public var cap: PurityCap? { PurityEvaluator.cap(self) }
    public var proxy: Bool?
    public var vpn: Bool?
    public var tor: Bool?
    public var hosting: Bool?
    public var compromised: Bool?
    public var warp: Bool?
    public var exitCount: Int
    public var sites: [PuritySite]

    public var maskedIp: String { IpAddressValidator.mask(ip) }
    public var description: String { "PurityResult (\(maskedIp), \(grade))" }
    public var debugDescription: String { description }
    public var countryCode: String? { proxyCountryCode ?? sites.lazy.compactMap(\.countryCode).first }
    public var country: String { PurityText.chineseCountry(countryCode) }
    // Every site reached through the main exit that names a country must name the one proxycheck gave.
    public var mainExitCountryMatchesProxy: Bool {
        guard let proxyCountryCode else { return false }
        let seen = Set(sites.filter { $0.sameExit == true }.compactMap(\.countryCode))
        return seen == [proxyCountryCode]
    }
    public var supported: Bool? { PurityEvaluator.supported(countryCode) }
    public var vpnOrProxy: Bool? {
        if vpn == true || proxy == true { return true }
        return vpn == false && proxy == false ? false : nil
    }
    public var lineType: String { PurityText.lineType(self) }
    public var deductions: [PurityDeduction] { PurityEvaluator.deductions(self) }
    public var score: Int? { PurityEvaluator.score(self) }
    public var grade: PurityGrade { PurityEvaluator.grade(score) }

    public init(
        ip: String?, checkedAt: Date, proxyCountryCode: String? = nil, region: String? = nil,
        city: String? = nil, provider: String? = nil, networkType: String? = nil,
        proxy: Bool? = nil, vpn: Bool? = nil, tor: Bool? = nil, hosting: Bool? = nil,
        compromised: Bool? = nil, warp: Bool? = nil, exitCount: Int = 1, sites: [PuritySite] = [],
        asn: UInt32? = nil, attacked: Bool = false
    ) {
        self.asn = asn
        self.attacked = attacked
        self.ip = ip
        self.checkedAt = checkedAt
        self.proxyCountryCode = PurityParser.countryCode(proxyCountryCode)
        self.region = PurityText.external(region, ip: ip)
        self.city = PurityText.external(city, ip: ip)
        self.provider = PurityText.external(provider, ip: ip)
        self.networkType = networkType
        self.proxy = proxy
        self.vpn = vpn
        self.tor = tor
        self.hosting = hosting
        self.compromised = compromised
        self.warp = warp
        self.exitCount = exitCount
        self.sites = sites
    }
}

public enum PurityEvaluator {
    public static func supported(_ code: String?) -> Bool? {
        guard let code else { return nil }
        switch code.uppercased() {
        case "CN", "HK", "MO", "RU", "BY", "KP", "IR", "SY", "CU", "VE", "AF", "CF", "SD", "SS": return false
        default: return true
        }
    }

    public static func grade(_ score: Int?) -> PurityGrade {
        guard let score else { return .unknown }
        switch score {
        case 90...: return .aPlus
        case 80...: return .a
        case 68...: return .b
        case 52...: return .c
        case 35...: return .d
        default: return .f
        }
    }

    public static func limit(_ score: Int) -> Int { min(99, max(10, score)) }

    // The place comes from proxycheck alone, so it stays only if the sites reached through the main exit name the same
    // country. A missing country on either side, or two main-exit sites that disagree, drops it.
    public static func checkPlace(_ r: PurityResult) -> PurityResult {
        guard !r.mainExitCountryMatchesProxy else { return r }
        var bare = r
        bare.region = nil
        bare.city = nil
        return bare
    }

    private static func canScore(_ r: PurityResult) -> Bool {
        r.exitCount > 0 && r.proxy != nil && r.vpn != nil && r.tor != nil && r.hosting != nil && r.compromised != nil
    }

    public static let fullScore = 96, torMax = 20, unconfirmedMax = 88, silentMax = 89
    private static func raw(_ r: PurityResult) -> Int { r.deductions.reduce(fullScore) { $0 - $1.points } }
    private static func home(_ r: PurityResult) -> Bool {
        let kind = r.networkType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return kind == "residential" || kind == "wireless"
    }
    public static func datacenter(_ r: PurityResult) -> Bool {
        let hosting = r.networkType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "hosting"
        return r.hosting == true || (!home(r) && (hosting || HostingNetworks.contains(r.asn)))
    }
    public static func cap(_ r: PurityResult) -> PurityCap? {
        guard canScore(r) else { return nil }
        let n = r.sites.filter { $0.sameExit == nil }.count
        let limit: PurityCap
        if r.tor == true { limit = PurityCap(reason: I18n.t("purity.torAbuse.tor"), max: torMax, short: "Tor") }
        else if !r.datacenter && !home(r) { limit = PurityCap(reason: I18n.t("purity.cap.unconfirmed"), max: unconfirmedMax, short: I18n.t("purity.cap.unconfirmedShort")) }
        else if n > 0 { limit = PurityCap(reason: I18n.plural("purity.cap.silent", n, ["n": n]), max: silentMax, short: I18n.plural("purity.cap.silentShort", n, ["n": n])) }
        else { return nil }
        return raw(r) > limit.max ? limit : nil
    }

    public static func score(_ r: PurityResult) -> Int? {
        if r.exitCount == 0 { return 20 }
        guard canScore(r) else { return nil }
        return limit(min(raw(r), r.cap?.max ?? fullScore))
    }

    public static func deductions(_ r: PurityResult) -> [PurityDeduction] {
        guard canScore(r) else { return [] }
        var list: [PurityDeduction] = []
        func add(_ reason: String, _ points: Int, _ short: String) {
            list.append(PurityDeduction(reason: reason, points: points, short: short))
        }
        if r.supported == false { add(I18n.t("purity.deduct.unsupported"), 50, I18n.t("purity.deduct.unsupported")) }
        if r.vpnOrProxy == true {
            let short = r.vpn == true ? (r.proxy == true ? I18n.t("purity.deduct.vpnProxyShort") : "VPN") : I18n.t("purity.deduct.proxyShort")
            add(PurityText.vpnProxy(r), 32, short)
        }
        if r.exitCount >= 3 { add(I18n.f("purity.deduct.exits", ["n": r.exitCount]), 30, I18n.f("purity.deduct.exitsShort", ["n": r.exitCount])) }
        if r.compromised == true { add(I18n.t("purity.torAbuse.abuse"), 24, I18n.t("purity.deduct.compromisedShort")) }
        if r.datacenter { add(I18n.t("purity.line.datacenter"), 24, I18n.t("purity.deduct.datacenterShort")) }
        if r.exitCount == 2 { add(I18n.t("purity.deduct.twoExits"), 22, I18n.t("purity.deduct.twoExitsShort")) }
        if r.warp == true { add(I18n.t("purity.deduct.warp"), 8, "WARP") }
        if r.attacked { add(I18n.t("purity.deduct.attacked"), 8, I18n.t("purity.deduct.attackedShort")) }
        return list
    }
}

public enum PurityText {
    // Text from outside or typed by the user is looked at this far. No address is longer than addressLimit.
    static let inputLimit = 512, addressLimit = 45

    // Every address goes, not only the exit of this check. That happens before the text is cut to its shown length.
    static func external(_ value: String?, ip: String?) -> String? {
        guard let value, let text = PlaceNames.clean(bounded(value), limit: inputLimit * 2) else { return nil }
        guard text.contains(".") || text.contains(":") else { return PlaceNames.clean(text) }
        let own = ip.flatMap { IpAddressValidator.addressKey($0) }
        return PlaceNames.clean(removingAddresses(text) { $0 == own })
    }

    // Cuts very long text. What may be the front part of an address goes with the cut.
    static func bounded(_ raw: String) -> String {
        let all = raw.unicodeScalars
        guard let end = all.index(all.startIndex, offsetBy: inputLimit, limitedBy: all.endIndex), end < all.endIndex else { return raw }
        var head = Array(all[..<end])
        var dropped = 0
        while dropped < addressLimit, let last = head.last {
            let kind = last.properties.generalCategory
            let hidden = kind == .format || kind == .privateUse || kind == .unassigned
            guard hidden || (last.isASCII && isAddressByte(UInt8(last.value))) else { break }
            head.removeLast()
            if !hidden { dropped += 1 }
        }
        var text = String.UnicodeScalarView()
        text.append(contentsOf: head)
        return String(text)
    }

    // Leaves a space where an address was, so that the text on both sides cannot join into another one.
    // "known" also catches the rare spellings of an exit that nobody would read as an address, such as 93.184.55330.
    static func removingAddresses(_ text: String, known: (Data) -> Bool = { _ in false }) -> String {
        let line = Array(text.utf8)
        var kept: [UInt8] = []
        var i = 0
        while i < line.count {
            if let end = addressEnd(line, from: i, known: known) {
                kept.append(32)
                i = end
            } else {
                kept.append(line[i])
                i += 1
            }
        }
        return String(decoding: kept, as: UTF8.self)
    }

    private static func isDigit(_ b: UInt8) -> Bool { (48...57).contains(b) }
    private static func isAddressByte(_ b: UInt8) -> Bool {
        b == 46 || b == 58 || isDigit(b) || (65...70).contains(b) || (97...102).contains(b)
    }
    private static func isWordByte(_ b: UInt8) -> Bool { isDigit(b) || (65...90).contains(b) || (97...122).contains(b) }

    // The end of the longest address that starts right here.
    private static func addressEnd(_ line: [UInt8], from start: Int, known: (Data) -> Bool) -> Int? {
        var end = start
        while end < line.count, end - start < addressLimit, isAddressByte(line[end]) { end += 1 }
        while end >= start + 2 {
            let part = line[start..<end]
            if part.contains(46) || part.contains(58) {
                if isIPv4(line, start, end) || isIPv6(line, start, end) { return end }
                if let key = IpAddressValidator.addressKey(String(decoding: part, as: UTF8.self)), known(key) { return end }
            }
            end -= 1
        }
        return nil
    }

    // Exactly four numbers from 0 to 255. "1.2", "2026.12.28.1" and "1.2.3.4.5" are versions and dates.
    private static func isIPv4(_ line: [UInt8], _ start: Int, _ end: Int) -> Bool {
        let groups = line[start..<end].split(separator: 46, omittingEmptySubsequences: false)
        guard groups.count == 4 else { return false }
        for group in groups {
            guard (1...3).contains(group.count), group.allSatisfy({ isDigit($0) }) else { return false }
            var value = 0
            for digit in group { value = value * 10 + Int(digit) - 48 }
            if value > 255 { return false }
        }
        if start > 0, isDigit(line[start - 1]) { return false }
        if start > 1, line[start - 1] == 46, isDigit(line[start - 2]) { return false }
        if end < line.count, isDigit(line[end]) { return false }
        if end + 1 < line.count, line[end] == 46, isDigit(line[end + 1]) { return false }
        return true
    }

    // "12:30" and "12:30:45" are no addresses. Without any digit it has to stand alone, so that "Foo::Bar" stays.
    private static func isIPv6(_ line: [UInt8], _ start: Int, _ end: Int) -> Bool {
        let part = line[start..<end]
        guard part.filter({ $0 == 58 }).count >= 2, part.contains(where: { $0 != 58 && $0 != 46 }) else { return false }
        if !part.contains(where: { isDigit($0) }) {
            if start > 0, isWordByte(line[start - 1]) { return false }
            if end < line.count, isWordByte(line[end]) { return false }
        }
        return IpAddressValidator.addressKey(String(decoding: part, as: UTF8.self)) != nil
    }

    public static func title(_ state: PurityState, grade: PurityGrade? = nil) -> String {
        switch state {
        case .idle: return I18n.t("purity.state.idle")
        case .checking: return I18n.t("purity.state.checking")
        case .ready: return gradeTitle(grade ?? .unknown)
        case .offline: return I18n.t("quota.state.offline")
        case .quotaExhausted: return I18n.t("purity.state.quotaExhausted")
        case .rateLimited: return I18n.t("purity.state.rateLimited")
        case .needsKey: return I18n.t("purity.state.needsKey")
        case .invalidKey: return I18n.t("purity.state.invalidKey")
        case .keyUnreadable: return I18n.t("purity.state.keyUnreadable")
        case .denied: return I18n.t("purity.state.denied")
        case .failed: return I18n.t("purity.state.failed")
        }
    }

    public static func detail(_ state: PurityState) -> String {
        switch state {
        case .idle: return I18n.t("purity.detail.idle")
        case .checking: return I18n.t("purity.detail.checking")
        case .ready: return I18n.t("purity.detail.ready")
        case .offline: return I18n.t("purity.detail.offline")
        case .quotaExhausted: return I18n.t("purity.detail.quotaExhausted")
        case .rateLimited: return I18n.t("purity.detail.rateLimited")
        case .needsKey: return I18n.t("purity.detail.needsKey")
        case .invalidKey: return I18n.t("purity.detail.invalidKey")
        case .keyUnreadable: return I18n.t("purity.detail.keyUnreadable")
        case .denied: return I18n.t("purity.detail.denied")
        case .failed: return I18n.t("purity.detail.failed")
        }
    }

    public static var notFound: String { I18n.t("common.notFound") }

    public static func gradeTitle(_ grade: PurityGrade) -> String {
        switch grade {
        case .aPlus: return "A+"
        case .unknown: return I18n.t("purity.grade.unknown")
        default: return grade.rawValue.uppercased()
        }
    }

    private enum LineKind { case rotating, home, datacenter, business, unknown, other }
    public static func lineType(_ r: PurityResult) -> String {
        switch lineKind(r) {
        case .rotating: return I18n.t("purity.line.rotating")
        case .home: return I18n.t("purity.line.residential")
        case .datacenter: return I18n.t("purity.line.datacenter")
        case .business: return I18n.t("purity.line.business")
        case .unknown: return notFound
        case .other: return I18n.t("purity.line.other")
        }
    }

    private static func lineKind(_ r: PurityResult) -> LineKind {
        if r.exitCount > 1 { return .rotating }
        let kind = r.networkType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if kind == "residential" || kind == "wireless" { return .home }
        if r.datacenter { return .datacenter }
        if kind == "business" && r.hosting == false { return .business }
        if kind.isEmpty || kind == "business" { return .unknown }
        return .other
    }

    public static func chineseCountry(_ code: String?) -> String {
        guard let code = PurityParser.countryCode(code) else { return I18n.t("common.unknown") }
        switch code {
        case "CN": return I18n.t("country.CN")
        case "HK": return I18n.t("country.HK")
        case "MO": return I18n.t("country.MO")
        case "TW": return I18n.t("country.TW")
        default:
            if I18n.current == .hant, let name = PlaceNames.hkCountry(code) { return name }
            return I18n.current.locale.localizedString(forRegionCode: code) ?? I18n.t("common.unknown")
        }
    }

    public static func flag(_ value: Bool?) -> String {
        guard let value else { return I18n.t("common.unknown") }
        return value ? I18n.t("common.yes") : I18n.t("common.no")
    }

    public static func score(_ value: Int?) -> String { value.map { String($0) } ?? I18n.t("purity.score.unknown") }
    public static func scoreSpoken(_ value: Int?) -> String {
        value.map { I18n.f("purity.score.spoken", ["score": $0, "max": PurityEvaluator.fullScore]) } ?? I18n.t("purity.score.unknown")
    }

    public static func pageTitle(_ state: PurityState, result: PurityResult?, previous: Bool) -> String {
        if state == .ready && previous { return I18n.t("purity.state.recheckTitle") }
        if let result, !previous { return gradeTitle(result.grade) }
        return title(state)
    }

    public static func pageDetail(_ state: PurityState, result: PurityResult?, previous: Bool) -> String {
        if state == .ready && previous { return I18n.t("purity.state.recheckDetail") }
        guard let result, !previous else { return detail(state) }
        return state == .ready ? resultDetail(result) : title(state) + I18n.t("mac.stop") + detail(state)
    }

    private static func silent(_ r: PurityResult) -> Int { r.sites.filter { $0.sameExit == nil }.count }

    private static func explanation(_ r: PurityResult, spoken: Bool) -> String {
        if r.exitCount == 0 { return I18n.t("purity.detail.noResponse") }
        let n = silent(r)
        guard r.score != nil else {
            var start = r.exitCount > 1 ? I18n.f("purity.missing.exits", ["n": r.exitCount]) : ""
            if n > 0 { start += I18n.plural("purity.missing.silent", n, ["n": n]) }
            start += start.isEmpty ? I18n.t("purity.missing.sameOnly") : I18n.t("purity.missing.also")
            if r.vpnOrProxy == nil && r.hosting == nil && !r.datacenter { return I18n.f("purity.missing.noVpnOrDc", ["start": start]) }
            let flags = [(r.vpn, "VPN"), (r.proxy, I18n.t("purity.deduct.proxyShort")), (r.hosting, I18n.t("purity.deduct.datacenterShort")), (r.tor, "Tor"), (r.compromised, I18n.t("purity.deduct.compromisedShort"))]
            let missing = flags.filter { $0.0 == nil }.map { $0.1 }.joined(separator: I18n.t("common.listSep"))
            return I18n.f("purity.missing.flags", ["start": start, "flags": missing])
        }
        let deductions = r.deductions
        let brief = deductions.count + (r.cap == nil ? 0 : 1) > 2
        var reasons = deductions.map { d in
            spoken ? I18n.f("purity.spoken.deductionItem", ["reason": d.reason, "points": d.points]) : I18n.f("purity.detail.deductionItem", ["reason": brief ? d.short : d.reason, "points": d.points])
        }
        var gap = n > 0 ? I18n.plural("purity.detail.silentGap", n, ["n": n]) : ""
        if let cap = r.cap {
            let suffix = spoken ? I18n.f("purity.spoken.capBare", ["max": cap.max]) : I18n.f("purity.detail.capBare", ["max": cap.max])
            if cap.max == PurityEvaluator.silentMax { gap += suffix }
            else {
                let note = cap.max == PurityEvaluator.unconfirmedMax ? I18n.t("purity.detail.unconfirmedNote") : ""
                reasons.append((brief && !spoken ? cap.short : cap.reason) + suffix + note)
            }
        }
        if !gap.isEmpty && !reasons.isEmpty { gap += I18n.t("mac.stop") }
        let text = gap + reasons.joined(separator: spoken ? I18n.t("purity.spoken.deductionSep") : I18n.t("purity.detail.deductionSep"))
        return text.isEmpty ? I18n.t("purity.detail.clean") : text
    }

    public static func resultDetail(_ r: PurityResult) -> String { explanation(r, spoken: false) }
    public static func resultSpoken(_ r: PurityResult) -> String { explanation(r, spoken: true) }

    public static func checkingTitle(_ steps: [PurityStep]?) -> String {
        guard let steps, !steps.contains(where: { $0.state == .waiting }),
              steps.contains(where: { $0.state == .answered }) else { return title(.checking) }
        return I18n.t("purity.state.checkingMarks")
    }

    public static func stepValue(_ s: PurityStep) -> String {
        switch s.state {
        case .waiting: return I18n.t("purity.step.waiting")
        case .silent: return I18n.t("purity.siteStatus.silent")
        case .answered:
            let name = chineseCountry(s.countryCode)
            return s.countryCode == nil ? notFound : name
        }
    }

    public static func stepSpoken(_ s: PurityStep) -> String {
        guard s.state == .answered, let ms = s.latencyMs else { return I18n.f("purity.step.spokenOther", ["name": s.name, "status": stepValue(s)]) }
        return I18n.f("purity.step.spokenAnswered", ["name": s.name, "ms": ms, "place": stepValue(s)])
    }

    public static func line(_ r: PurityResult) -> String {
        r.datacenter && lineKind(r) != .datacenter ? r.lineType + I18n.t("mac.hosting") : r.lineType
    }

    // City, else state or province, for reference only. Nil when unknown or when it only repeats the country.
    public static func place(_ r: PurityResult) -> String? {
        guard r.countryCode != nil else { return nil }
        return place(r.countryCode, city: r.city, region: r.region)
    }

    static func place(_ code: String?, city: String?, region: String?) -> String? {
        let name = PlaceNames.city(code, city) ?? PlaceNames.region(code, region)
        return name == chineseCountry(code) ? nil : name
    }

    public static func region(_ r: PurityResult) -> String { region(r, place: place(r)) }

    // The panel passes a shortened place when the full one does not fit.
    public static func region(_ r: PurityResult, place: String?) -> String {
        guard r.countryCode != nil else { return notFound }
        let middle = place.map { " · " + $0 } ?? ""
        return r.country + middle + (r.supported == false ? I18n.t("mac.unsupported") : I18n.t("mac.supported"))
    }

    public static func vpnProxy(_ r: PurityResult) -> String {
        if r.vpn == true { return r.proxy == true ? I18n.t("purity.vpnProxy.both") : I18n.t("purity.vpnProxy.vpn") }
        if r.proxy == true { return I18n.t("purity.vpnProxy.proxy") }
        return r.vpnOrProxy == false ? I18n.t("purity.vpnProxy.none") : notFound
    }

    public static func torAbuse(_ r: PurityResult) -> String {
        switch (r.tor, r.compromised) {
        case (false?, false?): return I18n.t("purity.vpnProxy.none")
        case (nil, nil): return notFound
        case (true?, true?): return I18n.t("purity.torAbuse.both")
        case (true?, false?): return I18n.t("purity.torAbuse.tor")
        case (false?, true?): return I18n.t("purity.torAbuse.abuse")
        case (true?, nil): return I18n.t("purity.torAbuse.torUnknownAbuse")
        case (nil, true?): return I18n.t("purity.torAbuse.abuseUnknownTor")
        case (false?, nil): return I18n.t("purity.torAbuse.unknownAbuse")
        case (nil, false?): return I18n.t("purity.torAbuse.unknownTor")
        }
    }

    public static func warpState(_ r: PurityResult) -> String {
        guard let warp = r.warp else { return notFound }
        return warp ? I18n.t("purity.warp.on") : I18n.t("purity.warp.off")
    }

    public static func matchingExits(_ r: PurityResult) -> Bool {
        !r.sites.isEmpty && r.exitCount == 1 && silent(r) == 0
    }

    public static func siteSummary(_ r: PurityResult) -> String {
        let same = r.sites.filter { $0.sameExit == true }.count
        let n = silent(r)
        if n == r.sites.count { return I18n.t("purity.siteStatus.silent") }
        if matchingExits(r) { return I18n.t("purity.summary.same") }
        let part = same > 1 ? I18n.plural("purity.summary.sameCount", same, ["n": same]) : (r.exitCount > 1 ? I18n.plural("purity.summary.exitsCount", r.exitCount, ["n": r.exitCount]) : I18n.t("purity.summary.oneAnswered"))
        return n == 0 ? part : I18n.plural("purity.summary.withSilent", n, ["part": part, "n": n])
    }

    public static func siteValue(_ s: PuritySite) -> String {
        guard s.state == .same else { return s.status }
        return s.countryCode == nil ? notFound : s.country
    }

    public static func siteSpoken(_ s: PuritySite) -> String {
        guard let same = s.sameExit, let ms = s.latencyMs else { return I18n.f("purity.siteSpoken.silent", ["name": s.name]) }
        let place: String
        if s.countryCode == nil { place = I18n.t("purity.siteSpoken.noPlace") }
        else if s.state == .unsupported { place = I18n.f("purity.siteSpoken.placeUnsupported", ["country": s.country]) }
        else { place = I18n.f("purity.siteSpoken.place", ["country": s.country]) }
        if same { return I18n.f("purity.siteSpoken.same", ["name": s.name, "ms": ms, "place": place]) }
        return I18n.f("purity.siteSpoken.diff", ["name": s.name, "ms": ms, "place": place])
    }

    public static func keyStatus(_ state: PurityKeyState) -> String {
        switch state {
        case .unknown: return I18n.t("mac.key.unknown")
        case .missing: return I18n.t("settings.purity.keyMissing")
        case .presentUnverified: return I18n.t("mac.key.unread")
        case .ready: return I18n.t("mac.key.ok")
        case .unreadable: return I18n.t("mac.key.failed")
        }
    }

    public static func keyDetail(_ state: PurityKeyState) -> String {
        switch state {
        case .unknown: return I18n.t("mac.key.unsure")
        case .missing: return I18n.t("mac.key.optional")
        case .presentUnverified: return I18n.t("mac.key.present")
        case .ready: return I18n.t("mac.key.read")
        case .unreadable: return I18n.t("mac.key.denied")
        }
    }

    public static func keySaveTitle(_ state: PurityKeyState) -> String {
        switch state {
        case .unknown, .missing: return I18n.t("common.save")
        case .presentUnverified, .ready, .unreadable: return I18n.t("mac.replace")
        }
    }

    // Never includes the underlying error, which could describe the stored item.
    public static func keyFailure(_ error: Error, clearing: Bool) -> String {
        if let known = error as? PurityKeyStoreError, known == .busy {
            return I18n.t("mac.key.busy")
        }
        return clearing ? I18n.t("mac.key.clearFailed") : I18n.t("mac.key.saveFailed")
    }
}
