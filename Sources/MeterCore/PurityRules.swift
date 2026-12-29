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
        case .silent: return "无响应"
        case .unsupported: return "不支持地区"
        case .same: return "一致"
        case .different: return "出口不同"
        }
    }
}

public struct PuritySite: Equatable, Sendable {
    public let name: String
    public let latencyMs: Int?
    public let countryCode: String?
    public let state: PuritySiteStatus
    public var status: String { state.text }
    // Unsupported regions take precedence in status, but still count towards matching exits.
    public let sameExit: Bool?
    public var country: String { PurityText.chineseCountry(countryCode) }

    public init(name: String, latencyMs: Int?, countryCode: String?, status: PuritySiteStatus, sameExit: Bool? = nil) {
        self.name = name
        self.latencyMs = latencyMs
        self.countryCode = PurityParser.countryCode(countryCode)
        self.state = status
        self.sameExit = sameExit
    }
}

public enum PurityStepState: Equatable, Sendable { case waiting, answered, silent }

// Never carry an address or an exit verdict in progress.
public struct PurityStep: Equatable, Sendable {
    public let name: String
    public let state: PurityStepState
    public let latencyMs: Int?
    public let countryCode: String?

    public init(name: String, state: PurityStepState = .waiting, latencyMs: Int? = nil, countryCode: String? = nil) {
        self.name = name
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
        if r.tor == true { limit = PurityCap(reason: "识别为 Tor", max: torMax, short: "Tor") }
        else if !r.datacenter && !home(r) { limit = PurityCap(reason: "没法确认是家庭宽带", max: unconfirmedMax, short: "没确认是家宽") }
        else if n > 0 { limit = PurityCap(reason: "有 \(n) 个网站没响应", max: silentMax, short: "\(n) 个没响应") }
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
        if r.supported == false { add("地区不支持", 50, "地区不支持") }
        if r.vpnOrProxy == true {
            let short = r.vpn == true ? (r.proxy == true ? "VPN 和代理" : "VPN") : "代理"
            add(PurityText.vpnProxy(r), 32, short)
        }
        if r.exitCount >= 3 { add("有 \(r.exitCount) 个不同出口", 30, "\(r.exitCount) 个出口") }
        if r.compromised == true { add("有滥用记录", 24, "滥用记录") }
        if r.datacenter { add("机房线路", 24, "机房") }
        if r.exitCount == 2 { add("有 2 个不同出口", 22, "2 个出口") }
        if r.warp == true { add("WARP 已开启", 8, "WARP") }
        if r.attacked { add("有最近攻击记录", 8, "攻击记录") }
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
        case .idle: return "还没检测"
        case .checking: return "正在检测"
        case .ready: return gradeTitle(grade ?? .unknown)
        case .offline: return "当前没有网络"
        case .quotaExhausted: return "检测次数已用完"
        case .rateLimited: return "检测太频繁"
        case .needsKey: return "需要密钥"
        case .invalidKey: return "密钥无效"
        case .keyUnreadable: return "密钥读不出来"
        case .denied: return "请求被拒绝"
        case .failed: return "检测失败"
        }
    }

    public static func detail(_ state: PurityState) -> String {
        switch state {
        case .idle: return "点“检测”后，会访问 6 个 AI 相关网站，看它们看到的出口是否一致，再把出口地址发给 proxycheck.io 查询。结果不保存，退出就清除。"
        case .checking: return "正在访问 6 个网站并查询线路标记，最多等 20 秒。"
        case .ready: return "检测结果仅供参考。"
        case .offline: return "连上网络后，再点一次“检测”。"
        case .quotaExhausted: return "proxycheck.io 的免费次数用完了。请明天再试，或在设置里填入自己的密钥。"
        case .rateLimited: return "proxycheck.io 提示请求太快。请稍等一会儿再检测。"
        case .needsKey: return "proxycheck.io 拒绝了未登记的 VPN 或代理地址。填入自己的免费密钥后可再试。"
        case .invalidKey: return "proxycheck.io 不认已保存的密钥。请到设置里重新填写，或清除后再试。"
        case .keyUnreadable: return "已保存的密钥读不出来，请到设置里清除后重填。"
        case .denied: return "proxycheck.io 没有说明原因。请稍后再试，或换一个网络。"
        case .failed: return "没能完成查询。请检查网络，稍后再试。"
        }
    }

    public static let notFound = "没查到"

    public static func gradeTitle(_ grade: PurityGrade) -> String {
        switch grade {
        case .aPlus: return "A+"
        case .unknown: return "无法判断"
        default: return grade.rawValue.uppercased()
        }
    }

    private enum LineKind { case rotating, home, datacenter, business, unknown, other }
    public static func lineType(_ r: PurityResult) -> String {
        switch lineKind(r) {
        case .rotating: return "多个出口轮换"
        case .home: return "家庭宽带"
        case .datacenter: return "机房线路"
        case .business: return "商业宽带"
        case .unknown: return notFound
        case .other: return "其他线路"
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
        guard let code = PurityParser.countryCode(code) else { return "未知" }
        switch code {
        case "CN": return "中国大陆"
        case "HK": return "中国香港"
        case "MO": return "中国澳门"
        case "TW": return "中国台湾"
        default: return Locale(identifier: "zh_CN").localizedString(forRegionCode: code) ?? "未知"
        }
    }

    public static func flag(_ value: Bool?) -> String {
        guard let value else { return "未知" }
        return value ? "是" : "否"
    }

    public static func score(_ value: Int?) -> String { value.map { String($0) } ?? "数值未知" }
    public static func scoreSpoken(_ value: Int?) -> String {
        value.map { "纯净度 \($0)，满分 \(PurityEvaluator.fullScore)，越高越干净" } ?? "数值未知"
    }

    public static func pageTitle(_ state: PurityState, result: PurityResult?, previous: Bool) -> String {
        if state == .ready && previous { return "需要重新检测" }
        if let result, !previous { return gradeTitle(result.grade) }
        return title(state)
    }

    public static func pageDetail(_ state: PurityState, result: PurityResult?, previous: Bool) -> String {
        if state == .ready && previous { return "下面是上次结果，网络可能已经变化。" }
        guard let result, !previous else { return detail(state) }
        return state == .ready ? resultDetail(result) : title(state) + "。" + detail(state)
    }

    private static func silent(_ r: PurityResult) -> Int { r.sites.filter { $0.sameExit == nil }.count }

    private static func explanation(_ r: PurityResult, spoken: Bool) -> String {
        if r.exitCount == 0 { return "出口无响应，请检查网络或节点" }
        let n = silent(r)
        guard r.score != nil else {
            var start = r.exitCount > 1 ? "有 \(r.exitCount) 个不同出口，" : ""
            if n > 0 { start += "有 \(n) 个网站没响应，" }
            start += start.isEmpty ? "出口一致，但" : "也"
            if r.vpnOrProxy == nil && r.hosting == nil && !r.datacenter { return start + "没查到是不是 VPN 或机房，所以不打分。" }
            let flags = [(r.vpn, "VPN"), (r.proxy, "代理"), (r.hosting, "机房"), (r.tor, "Tor"), (r.compromised, "滥用记录")]
            let missing = flags.filter { $0.0 == nil }.map { $0.1 }.joined(separator: "、")
            return start + "没查到这些标记：\(missing)，所以不打分。"
        }
        let deductions = r.deductions
        let brief = deductions.count + (r.cap == nil ? 0 : 1) > 2
        var reasons = deductions.map { d in
            spoken ? "\(d.reason)，扣 \(d.points) 分" : "\(brief ? d.short : d.reason)（−\(d.points)）"
        }
        var gap = n > 0 ? "有 \(n) 个网站没响应，结果可能不完整" : ""
        if let cap = r.cap {
            let suffix = spoken ? "，最高 \(cap.max) 分" : "（最高 \(cap.max)）"
            if cap.max == PurityEvaluator.silentMax { gap += suffix }
            else {
                let note = cap.max == PurityEvaluator.unconfirmedMax ? "，这不代表线路有问题" : ""
                reasons.append((brief && !spoken ? cap.short : cap.reason) + suffix + note)
            }
        }
        if !gap.isEmpty && !reasons.isEmpty { gap += "。" }
        let text = gap + reasons.joined(separator: spoken ? "；" : "，")
        return text.isEmpty ? "没有发现问题" : text
    }

    public static func resultDetail(_ r: PurityResult) -> String { explanation(r, spoken: false) }
    public static func resultSpoken(_ r: PurityResult) -> String { explanation(r, spoken: true) }

    public static func checkingTitle(_ steps: [PurityStep]?) -> String {
        guard let steps, !steps.contains(where: { $0.state == .waiting }),
              steps.contains(where: { $0.state == .answered }) else { return title(.checking) }
        return "正在查询线路标记"
    }

    public static func stepValue(_ s: PurityStep) -> String {
        switch s.state {
        case .waiting: return "等待中"
        case .silent: return "无响应"
        case .answered:
            let name = chineseCountry(s.countryCode)
            return s.countryCode == nil ? notFound : name
        }
    }

    public static func stepSpoken(_ s: PurityStep) -> String {
        guard s.state == .answered, let ms = s.latencyMs else { return "\(s.name)，\(stepValue(s))。" }
        return "\(s.name)，延迟 \(ms) 毫秒，地区\(stepValue(s))。"
    }

    public static func line(_ r: PurityResult) -> String {
        r.datacenter && lineKind(r) != .datacenter ? r.lineType + " · 识别为机房线路" : r.lineType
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
        return r.country + middle + (r.supported == false ? " · 不支持" : " · 支持")
    }

    public static func vpnProxy(_ r: PurityResult) -> String {
        if r.vpn == true { return r.proxy == true ? "识别为 VPN 和代理" : "识别为 VPN" }
        if r.proxy == true { return "识别为代理" }
        return r.vpnOrProxy == false ? "未发现" : notFound
    }

    public static func torAbuse(_ r: PurityResult) -> String {
        switch (r.tor, r.compromised) {
        case (false?, false?): return "未发现"
        case (nil, nil): return notFound
        case (true?, true?): return "识别为 Tor，有滥用记录"
        case (true?, false?): return "识别为 Tor"
        case (false?, true?): return "有滥用记录"
        case (true?, nil): return "识别为 Tor，滥用记录没查到"
        case (nil, true?): return "有滥用记录，Tor 没查到"
        case (false?, nil): return "滥用记录没查到"
        case (nil, false?): return "Tor 没查到"
        }
    }

    public static func warpState(_ r: PurityResult) -> String {
        guard let warp = r.warp else { return notFound }
        return warp ? "已开启" : "未开启"
    }

    public static func matchingExits(_ r: PurityResult) -> Bool {
        !r.sites.isEmpty && r.exitCount == 1 && silent(r) == 0
    }

    public static func siteSummary(_ r: PurityResult) -> String {
        let same = r.sites.filter { $0.sameExit == true }.count
        let n = silent(r)
        if n == r.sites.count { return "无响应" }
        if matchingExits(r) { return "出口一致" }
        let part = same > 1 ? "\(same) 个一致" : (r.exitCount > 1 ? "\(r.exitCount) 个不同出口" : "1 个有响应")
        return n == 0 ? part : "\(part)，\(n) 个无响应"
    }

    public static func siteValue(_ s: PuritySite) -> String {
        guard s.state == .same else { return s.status }
        return s.countryCode == nil ? notFound : s.country
    }

    public static func siteSpoken(_ s: PuritySite) -> String {
        guard let same = s.sameExit, let ms = s.latencyMs else { return "\(s.name)，无响应。" }
        let place = s.countryCode == nil ? "地区没查到" : "地区" + s.country + (s.state == .unsupported ? "，不支持" : "")
        return "\(s.name)，延迟 \(ms) 毫秒，\(place)，\(same ? "出口一致" : "出口不同")。"
    }

    public static func keyStatus(_ state: PurityKeyState) -> String {
        switch state {
        case .unknown: return "尚未确认"
        case .missing: return "未填写"
        case .presentUnverified: return "已保存，尚未读取"
        case .ready: return "已保存，可以读取"
        case .unreadable: return "已保存，但读不出来"
        }
    }

    public static func keyDetail(_ state: PurityKeyState) -> String {
        switch state {
        case .unknown: return "尚未确认钥匙串里是否保存了密钥。可以重新查询；直接保存会覆盖可能已有的密钥。"
        case .missing: return "不填也能检测，但该网站可能拒绝 VPN 或代理地址。"
        case .presentUnverified: return "钥匙串里有密钥。点“检测”时才会读取，系统可能会请你允许。"
        case .ready: return "最近一次检测已读到密钥。该网站是否认可，以检测结果为准。"
        case .unreadable: return "如果刚才拒绝了系统提示，可以再检测一次；否则请清除后重填。"
        }
    }

    public static func keySaveTitle(_ state: PurityKeyState) -> String {
        switch state {
        case .unknown, .missing: return "保存"
        case .presentUnverified, .ready, .unreadable: return "替换"
        }
    }

    // Never includes the underlying error, which could describe the stored item.
    public static func keyFailure(_ error: Error, clearing: Bool) -> String {
        if let known = error as? PurityKeyStoreError, known == .busy {
            return "上一次保存或清除还没结束，这次没有生效。请稍后再试。"
        }
        return clearing ? "没能清除，密钥可能还在。请重试。" : "没能保存，新密钥没有生效。请重试。"
    }
}
