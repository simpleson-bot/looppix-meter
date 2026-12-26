import CoreFoundation
import Foundation
#if canImport(Security)
import Security
#endif
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

public enum PurityState: String, Codable, Equatable, Sendable {
    case idle, checking, ready, offline, quotaExhausted, rateLimited, needsKey, invalidKey, keyUnreadable, denied, failed
}

public enum PurityGrade: String, Codable, Equatable, Sendable {
    case veryClean, clean, moderate, elevated, highRisk, unknown
}

public enum PurityKeyState: String, Codable, Equatable, Sendable {
    case unknown, missing, presentUnverified, ready, unreadable
}

public struct PurityResult: Equatable, Sendable {
    public let ip: String
    public let country: String?
    public let region: String?
    public let city: String?
    public let provider: String?
    public let networkType: String?
    public let proxy: Bool?
    public let vpn: Bool?
    public let tor: Bool?
    public let hosting: Bool?
    public let compromised: Bool?
    public let scraper: Bool?
    public let anonymous: Bool?
    public let risk: Double?
    public let confidence: Double?
    public let checkedAt: Date
    public let countryCode: String?

    public var maskedIp: String { IpAddressValidator.maskIPv4(ip) }
    public var grade: PurityGrade { PurityEvaluator.grade(self) }
    public var score: Int? { PurityEvaluator.score(self) }

    public init(
        ip: String,
        country: String?,
        region: String?,
        city: String?,
        provider: String?,
        networkType: String?,
        proxy: Bool?,
        vpn: Bool?,
        tor: Bool?,
        hosting: Bool?,
        compromised: Bool?,
        scraper: Bool?,
        anonymous: Bool?,
        risk: Double?,
        confidence: Double?,
        checkedAt: Date,
        countryCode: String? = nil
    ) {
        self.ip = ip; self.country = country; self.region = region; self.city = city
        self.provider = provider; self.networkType = networkType
        self.proxy = proxy; self.vpn = vpn; self.tor = tor; self.hosting = hosting
        self.compromised = compromised; self.scraper = scraper; self.anonymous = anonymous
        self.risk = risk; self.confidence = confidence; self.checkedAt = checkedAt
        self.countryCode = countryCode
    }
}

public enum PurityText {
    public static func title(_ state: PurityState, grade: PurityGrade? = nil) -> String {
        switch state {
        case .idle: return "尚未检测"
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

    public static func detail(_ state: PurityState, grade: PurityGrade? = nil) -> String {
        switch state {
        case .idle: return "点“检测”后，会把当前出口地址发给 ipify.org 和 proxycheck.io 查询。结果不保存，退出软件就清除。"
        case .checking: return "正在查询出口地址和风险标记，最多等 20 秒。"
        case .ready: return gradeDetail(grade ?? .unknown)
        case .offline: return "连上网络后，再点一次“检测”。"
        case .quotaExhausted: return "该网站的免费次数用完了。请明天再试，或在设置里填入自己的密钥。"
        case .rateLimited: return "该网站提示请求太快。请稍等一会儿再检测。"
        case .needsKey: return "该网站拒绝了未登记的 VPN 或代理地址。填入自己的免费密钥后可再试。"
        case .invalidKey: return "该网站不认已保存的密钥。请到设置里重新填写，或清除后再试。"
        case .keyUnreadable: return "已保存的密钥读不出来，请到设置里清除后重填。"
        case .denied: return "该网站没有说明原因。请稍后再试，或换一个网络。"
        case .failed: return "没能完成查询。请检查网络，稍后再试。"
        }
    }

    public static func gradeTitle(_ grade: PurityGrade) -> String {
        switch grade {
        case .veryClean: return "很干净"
        case .clean: return "较干净"
        case .moderate: return "一般"
        case .elevated: return "风险偏高"
        case .highRisk: return "高风险"
        case .unknown: return "无法判断"
        }
    }

    public static func gradeDetail(_ grade: PurityGrade) -> String {
        switch grade {
        case .veryClean: return "没有查到风险标记，网站风险分很低。"
        case .clean: return "没有查到风险标记，网站风险分略高。"
        case .moderate: return "查到 VPN、机房等标记，或网站风险分偏高。"
        case .elevated: return "网站风险分较高。"
        case .highRisk: return "查到代理、Tor、受感染标记，或网站风险分很高。"
        case .unknown: return "缺少部分信息，给不出可靠等级。"
        }
    }

    public static func networkType(_ raw: String?) -> String {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "residential": return "住宅"
        case "business": return "商业"
        case "wireless", "mobile", "cellular": return "移动"
        case "hosting", "data center", "datacenter": return "机房"
        default: return "未知"
        }
    }

    public static func flag(_ value: Bool?) -> String {
        guard let value else { return "未知" }
        return value ? "是" : "否"
    }

    public static func risk(_ value: Double?) -> String {
        guard let value else { return "未知" }
        if value.rounded() == value {
            return "\(Int(value)) / 100"
        }
        return String(format: "%.1f / 100", value)
    }

    public static func score(_ value: Int?) -> String {
        guard let value else { return "数值未知" }
        return "\(value)"
    }

    public static func scoreSpoken(_ value: Int?) -> String {
        guard let value else { return "数值未知" }
        return "纯净度 \(value)，满分 100，越高越干净"
    }

    // A ready state restored after a network change or wake still describes the old route.
    public static func pageTitle(_ state: PurityState, result: PurityResult?, previous: Bool) -> String {
        if state == .ready && previous { return "需要重新检测" }
        return title(state, grade: result?.grade)
    }

    public static func pageDetail(_ state: PurityState, result: PurityResult?, previous: Bool) -> String {
        if state == .ready && previous { return "网络有变化，下面是上次结果，可能已不准确。" }
        if let result, !previous { return resultDetail(result) }
        return detail(state, grade: result?.grade)
    }

    // Every flag that was found, for the part of the page that is always visible.
    public static func foundFlags(_ result: PurityResult) -> String? {
        var names: [String] = []
        if result.vpn == true { names.append("VPN") }
        if result.proxy == true { names.append("代理") }
        if result.tor == true { names.append("Tor") }
        if let other = otherFlags(result) { names.append(other) }
        return names.isEmpty ? nil : names.joined(separator: "、")
    }

    // Gives the actual reason: the flags that were found, the website's score, or both when the flags alone would grade higher.
    public static func resultDetail(_ result: PurityResult) -> String {
        let grade = result.grade
        let level: String
        switch grade {
        case .moderate: level = "偏高"
        case .elevated: level = "较高"
        case .highRisk: level = "很高"
        case .veryClean, .clean, .unknown: level = ""
        }
        if let found = foundFlags(result) {
            let scoreToo = !PurityEvaluator.hasHighRiskFlag(result) && (grade == .elevated || grade == .highRisk)
            return "查到这些标记：" + found + (scoreToo ? "；网站风险分也" + level : "")
        }
        if level.isEmpty { return gradeDetail(grade) }
        return "网站风险分" + level + "，" + (PurityEvaluator.allFlagsKnown(result) ? "但没有查到风险标记。" : "部分标记没有结果。")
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

    // macOS already knows country names in Chinese; provinces, cities and unknown codes keep the original text.
    public static func chineseCountry(code: String?, name: String) -> String {
        guard let code, code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return name }
        let upper = code.uppercased()
        guard upper != "ZZ", let shown = Locale(identifier: "zh_CN").localizedString(forRegionCode: upper),
              shown.unicodeScalars.contains(where: { $0.value >= 0x4E00 && $0.value <= 0x9FFF }) else { return name }
        return shown
    }

    public static func place(_ result: PurityResult) -> String {
        var unique: [String] = []
        for part in [result.country, result.region, result.city].compactMap({ $0 }) where !unique.contains(part) {
            unique.append(part)
        }
        if let country = result.country { unique[0] = chineseCountry(code: result.countryCode, name: country) }
        return unique.isEmpty ? "未知" : unique.joined(separator: " · ")
    }

    public static func otherFlags(_ result: PurityResult) -> String? {
        let names = [
            (result.hosting, "机房"),
            (result.compromised, "受感染"),
            (result.scraper, "爬虫"),
            (result.anonymous, "匿名")
        ].compactMap { $0.0 == true ? $0.1 : nil }
        return names.isEmpty ? nil : names.joined(separator: "、")
    }
}

public enum IpAddressValidator {
    public static func parsePublicIPv4(_ raw: String?) -> String? {
        guard let octets = parseCanonicalOctets(raw) else { return nil }
        if isNonPublicIPv4(octets.0, octets.1, octets.2, octets.3) { return nil }
        return "\(octets.0).\(octets.1).\(octets.2).\(octets.3)"
    }

    public static func maskIPv4(_ ip: String?) -> String {
        guard let octets = parseCanonicalOctets(ip) else { return "*.*.*.*" }
        return "\(octets.0).\(octets.1).*.*"
    }

    private static func parseCanonicalOctets(_ raw: String?) -> (UInt8, UInt8, UInt8, UInt8)? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
            if part.count > 1 && part.first == "0" { return nil }
            guard let value = UInt8(part) else { return nil }
            bytes.append(value)
        }
        return (bytes[0], bytes[1], bytes[2], bytes[3])
    }

    private static func isNonPublicIPv4(_ a: UInt8, _ b: UInt8, _ c: UInt8, _ d: UInt8) -> Bool {
        if a == 0 { return true }                            // 0.0.0.0/8 current network
        if a == 10 { return true }                           // 10.0.0.0/8 private
        if a == 100 && b >= 64 && b <= 127 { return true }   // 100.64.0.0/10 CGNAT
        if a == 127 { return true }                          // 127.0.0.0/8 loopback
        if a == 169 && b == 254 { return true }              // 169.254.0.0/16 link-local
        if a == 172 && b >= 16 && b <= 31 { return true }    // 172.16.0.0/12 private
        if a == 192 && b == 0 && c == 0 { return true }      // 192.0.0.0/24 IETF protocol
        if a == 192 && b == 0 && c == 2 { return true }      // 192.0.2.0/24 TEST-NET-1
        if a == 192 && b == 88 && c == 99 { return true }    // 192.88.99.0/24 6to4 relay
        if a == 192 && b == 168 { return true }              // 192.168.0.0/16 private
        if a == 198 && (b == 18 || b == 19) { return true }  // 198.18.0.0/15 benchmarking
        if a == 198 && b == 51 && c == 100 { return true }   // 198.51.100.0/24 TEST-NET-2
        if a == 203 && b == 0 && c == 113 { return true }    // 203.0.113.0/24 TEST-NET-3
        if a >= 224 { return true }                          // 224.0.0.0/4 multicast + 240.0.0.0/4 reserved + 255.255.255.255
        _ = d
        return false
    }
}

public enum PurityEvaluator {
    // The whole-number score is the only thing that decides the grade, so the two can never disagree.
    // Clean grades also need every flag to be known; without a score only a flag that was found can give a grade.
    public static func grade(_ result: PurityResult) -> PurityGrade {
        guard let value = number(result) else {
            if hasHighRiskFlag(result) { return .highRisk }
            return hasMediumFlag(result) ? .moderate : .unknown
        }
        if value < 25 { return .highRisk }
        if value < 50 { return .elevated }
        if value < 75 { return .moderate }
        guard allFlagsKnown(result) else { return .unknown }
        return value < 90 ? .clean : .veryClean
    }

    public static func grade(
        proxy: Bool?,
        vpn: Bool?,
        tor: Bool?,
        hosting: Bool?,
        compromised: Bool?,
        scraper: Bool?,
        anonymous: Bool?,
        risk: Double?
    ) -> PurityGrade {
        grade(PurityResult(
            ip: "", country: nil, region: nil, city: nil, provider: nil, networkType: nil,
            proxy: proxy, vpn: vpn, tor: tor, hosting: hosting, compromised: compromised,
            scraper: scraper, anonymous: anonymous, risk: risk, confidence: nil, checkedAt: Date(timeIntervalSince1970: 0)
        ))
    }

    public static func hasHighRiskFlag(_ result: PurityResult) -> Bool {
        result.proxy == true || result.tor == true || result.compromised == true
    }

    private static func hasMediumFlag(_ result: PurityResult) -> Bool {
        result.vpn == true || result.hosting == true || result.scraper == true || result.anonymous == true
    }

    public static func allFlagsKnown(_ result: PurityResult) -> Bool {
        let flags: [Bool?] = [result.proxy, result.vpn, result.tor, result.hosting, result.compromised, result.scraper, result.anonymous]
        return flags.allSatisfy { $0 != nil }
    }

    // The displayed number, higher is cleaner. No risk score or no reliable grade means no number; never fall back to 0 or 100.
    public static func score(_ result: PurityResult) -> Int? {
        grade(result) == .unknown ? nil : number(result)
    }

    // 100 minus the website's risk score, rounded, then capped by what was found: proxy, Tor or compromised allow
    // at most 24; VPN, hosting, scraper or anonymous at most 74.
    private static func number(_ result: PurityResult) -> Int? {
        guard let risk = result.risk, risk.isFinite else { return nil }
        let cap: Double = hasHighRiskFlag(result) ? 24 : (hasMediumFlag(result) ? 74 : 100)
        let rounded = (100 - risk).rounded(.toNearestOrAwayFromZero)
        return Int(min(cap, max(0, rounded)))
    }
}

public enum PurityParser {
    public static func parseProxyCheck(
        requestedIp: String,
        statusCode: Int,
        body: Data,
        checkedAt: Date,
        hasKey: Bool = false
    ) -> (state: PurityState, result: PurityResult?) {
        guard let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else {
            return (classifyHttpStatus(statusCode, hasKey: hasKey), nil)
        }
        let status = (root["status"] as? String)?.lowercased()
        let message = root["message"] as? String
        if status == "denied" || statusCode == 401 || statusCode == 403 || statusCode == 429 {
            return (classifyDenied(statusCode: statusCode, message: message, hasKey: hasKey), nil)
        }
        if status == "error" || statusCode == 400 {
            return (.failed, nil)
        }
        guard statusCode == 200, status == "ok" || status == "warning",
              let entry = root[requestedIp] as? [String: Any] else {
            return (.failed, nil)
        }
        let network = entry["network"] as? [String: Any]
        let location = entry["location"] as? [String: Any]
        let detections = entry["detections"] as? [String: Any]
        let provider = nonEmpty(network?["provider"] as? String) ?? nonEmpty(network?["organisation"] as? String)
        let result = PurityResult(
            ip: requestedIp,
            country: nonEmpty(location?["country_name"] as? String),
            region: nonEmpty(location?["region_name"] as? String),
            city: nonEmpty(location?["city_name"] as? String),
            provider: provider,
            networkType: nonEmpty(network?["type"] as? String),
            proxy: strictBool(detections?["proxy"]),
            vpn: strictBool(detections?["vpn"]),
            tor: strictBool(detections?["tor"]),
            hosting: strictBool(detections?["hosting"]),
            compromised: strictBool(detections?["compromised"]),
            scraper: strictBool(detections?["scraper"]),
            anonymous: strictBool(detections?["anonymous"]),
            risk: boundedScore(detections?["risk"]),
            confidence: boundedScore(detections?["confidence"]),
            checkedAt: checkedAt,
            countryCode: nonEmpty(location?["country_code"] as? String)
        )
        return (.ready, result)
    }

    private static func classifyHttpStatus(_ code: Int, hasKey: Bool) -> PurityState {
        if code == 429 || code == 401 || code == 403 {
            return classifyDenied(statusCode: code, message: nil, hasKey: hasKey)
        }
        return .failed
    }

    // Wording from https://proxycheck.io/api/
    private static func classifyDenied(statusCode: Int, message: String?, hasKey: Bool) -> PurityState {
        let lower = (message ?? "").lowercased()
        func says(_ words: [String]) -> Bool { words.contains { lower.contains($0) } }
        if says(["re-enable access by proxy", "using a proxy server"]) { return .needsKey }
        if says(["per second", "too many requests", "too fast"]) { return .rateLimited }
        if says(["exhausted", "daily limit", "query limit"]) { return .quotaExhausted }
        if hasKey && (statusCode == 401 || says(["invalid api", "invalid key", "disabled key"])) { return .invalidKey }
        return .denied
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func strictBool(_ value: Any?) -> Bool? {
        guard let num = value as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() else { return nil }
        return num.boolValue
    }

    private static func boundedScore(_ value: Any?) -> Double? {
        guard let num = value as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else { return nil }
        let n = num.doubleValue
        return n.isFinite && n >= 0 && n <= 100 ? n : nil
    }
}

public enum PurityKeyStoreError: Error, Equatable, Sendable {
    case busy
    case saveFailed(Int32)
    case clearFailed(Int32)
    case unavailable
}

public protocol PurityKeyStore: Sendable {
    // Passive refresh only checks existence. Only an explicit check may request secret data.
    func probeState() -> PurityKeyState
    // Reads the key; allowInteraction is true only on explicit user actions (check).
    func read(allowInteraction: Bool) -> (state: PurityKeyState, key: String?)
    func save(_ key: String?) throws
    func clear() throws
}

#if canImport(Security)
public protocol KeychainBackend: Sendable {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?)
    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus
    func add(_ attributes: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

public struct SystemKeychainBackend: KeychainBackend {
    public init() {}
    public func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }
    public func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
    }
    public func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }
    public func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}

// Local-only macOS Keychain storage: kSecAttrSynchronizable = false and ThisDeviceOnly accessibility (never syncs to iCloud).
public final class KeychainPurityKeyStore: PurityKeyStore {
    public let service: String
    public let account: String
    private let backend: KeychainBackend

    public init(
        service: String = "studio.looppix.meter",
        account: String = "proxycheck-api-key",
        backend: KeychainBackend = SystemKeychainBackend()
    ) {
        self.service = service
        self.account = account
        self.backend = backend
    }

    public func probeState() -> PurityKeyState {
        var query = baseQuery()
        query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        #if canImport(LocalAuthentication)
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        #else
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        #endif
        switch backend.copyMatching(query).status {
        case errSecSuccess: return .presentUnverified
        case errSecItemNotFound: return .missing
        default: return .unknown
        }
    }

    public func read(allowInteraction: Bool) -> (state: PurityKeyState, key: String?) {
        guard allowInteraction else { return (probeState(), nil) }
        var query = baseQuery()
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let result = backend.copyMatching(query)
        if result.status == errSecItemNotFound {
            return (.missing, nil)
        }
        guard result.status == errSecSuccess,
              let data = result.data,
              let raw = String(data: data, encoding: .utf8) else {
            return (.unreadable, nil)
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (.unreadable, nil) : (.ready, trimmed)
    }

    public func save(_ key: String?) throws {
        guard let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            try clear()
            return
        }
        let data = Data(trimmed.utf8)
        let updates: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        // Update atomically in place first so a failure never deletes the previously working key.
        let updateStatus = backend.update(baseQuery(), attributesToUpdate: updates)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw PurityKeyStoreError.saveFailed(updateStatus)
        }
        var attributes = baseQuery()
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = backend.add(attributes)
        if addStatus != errSecSuccess {
            throw PurityKeyStoreError.saveFailed(addStatus)
        }
    }

    public func clear() throws {
        let status = backend.delete(baseQuery())
        if status != errSecSuccess && status != errSecItemNotFound {
            throw PurityKeyStoreError.clearFailed(status)
        }
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
    }
}
#endif

// Preview/testing store: stays in memory and never touches the real macOS Keychain.
public final class MemoryPurityKeyStore: PurityKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storedKey: String?
    private var _forcedState: PurityKeyState?
    private var _failClear = false
    private var _failSave = false
    private var _readCount = 0
    private var _probeCount = 0
    private var _lastAllowInteraction: Bool?

    public init(initialKey: String? = nil) {
        let trimmed = initialKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.storedKey = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    public var forcedState: PurityKeyState? {
        get { lock.lock(); defer { lock.unlock() }; return _forcedState }
        set { lock.lock(); _forcedState = newValue; lock.unlock() }
    }

    public var failClear: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _failClear }
        set { lock.lock(); _failClear = newValue; lock.unlock() }
    }

    public var failSave: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _failSave }
        set { lock.lock(); _failSave = newValue; lock.unlock() }
    }

    public var readCount: Int {
        lock.lock(); defer { lock.unlock() }; return _readCount
    }

    public var probeCount: Int {
        lock.lock(); defer { lock.unlock() }; return _probeCount
    }

    public var lastAllowInteraction: Bool? {
        lock.lock(); defer { lock.unlock() }; return _lastAllowInteraction
    }

    public func probeState() -> PurityKeyState {
        lock.lock(); defer { lock.unlock() }
        _probeCount += 1
        _lastAllowInteraction = false
        if let forced = _forcedState {
            return forced == .missing || forced == .unknown ? forced : .presentUnverified
        }
        return storedKey == nil ? .missing : .presentUnverified
    }

    public func read(allowInteraction: Bool) -> (state: PurityKeyState, key: String?) {
        guard allowInteraction else { return (probeState(), nil) }
        lock.lock(); defer { lock.unlock() }
        _readCount += 1
        _lastAllowInteraction = allowInteraction
        if let forced = _forcedState {
            return (forced, forced == .ready ? storedKey : nil)
        }
        guard let storedKey, !storedKey.isEmpty else { return (.missing, nil) }
        return (.ready, storedKey)
    }

    public func save(_ key: String?) throws {
        lock.lock(); defer { lock.unlock() }
        if _failSave { throw PurityKeyStoreError.unavailable }
        _forcedState = nil
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        storedKey = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    public func clear() throws {
        lock.lock(); defer { lock.unlock() }
        if _failClear { throw PurityKeyStoreError.unavailable }
        _forcedState = nil
        storedKey = nil
    }
}

public final class PurityClient: @unchecked Sendable {
    public static let userAgent = "LooppixMeter/0.9.5"
    public static let maxResponseBytes = 64 * 1024
    private static let ipifyURL = URL(string: "https://api.ipify.org?format=json")!
    private static let proxyCheckQueryAllowed: CharacterSet = {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return allowed
    }()

    private enum FetchError: Error {
        case cancelled
        case failed
    }

    private typealias HTTPResponse = (statusCode: Int, body: Data)

    private final class SessionDelegate: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private let maxBytes: Int
        private var statusCode = 0
        private var buffer = Data()
        private var rejected = false
        private var continuation: CheckedContinuation<HTTPResponse, Error>?

        init(maxBytes: Int, continuation: CheckedContinuation<HTTPResponse, Error>) {
            self.maxBytes = maxBytes
            self.continuation = continuation
        }

        private func finish(_ result: Result<HTTPResponse, Error>) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }

        func cancelImmediately() {
            finish(.failure(FetchError.cancelled))
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            // Never follow redirects.
            completionHandler(nil)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            guard let http = response as? HTTPURLResponse else {
                lock.lock(); rejected = true; lock.unlock()
                completionHandler(.cancel)
                return
            }
            let code = http.statusCode
            let expected = response.expectedContentLength
            if (300..<400).contains(code) || expected > Int64(maxBytes) {
                lock.lock(); statusCode = code; rejected = true; lock.unlock()
                completionHandler(.cancel)
                return
            }
            lock.lock(); statusCode = code; lock.unlock()
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            var overLimit = false
            lock.lock()
            if !rejected {
                if buffer.count + data.count > maxBytes {
                    rejected = true
                    buffer.removeAll()
                    overLimit = true
                } else {
                    buffer.append(data)
                }
            }
            lock.unlock()
            if overLimit { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            let wasRejected = rejected
            let code = statusCode
            let body = buffer
            lock.unlock()
            if wasRejected {
                finish(.failure(FetchError.failed))
                return
            }
            if let error {
                if (error as NSError).code == NSURLErrorCancelled {
                    finish(.failure(FetchError.cancelled))
                } else {
                    finish(.failure(FetchError.failed))
                }
                return
            }
            guard code > 0, !(300..<400).contains(code) else {
                finish(.failure(FetchError.failed))
                return
            }
            finish(.success((code, body)))
        }
    }

    private let protocolClasses: [AnyClass]?

    public init(protocolClasses: [AnyClass]? = nil) {
        self.protocolClasses = protocolClasses
    }

    public static func makeSessionConfiguration(timeout: TimeInterval, protocolClasses: [AnyClass]? = nil) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpMaximumConnectionsPerHost = 1
        config.httpAdditionalHeaders = [
            "Connection": "close",
            "User-Agent": userAgent,
            "Accept-Encoding": "identity"
        ]
        config.timeoutIntervalForRequest = max(0.1, timeout)
        config.timeoutIntervalForResource = max(0.1, timeout)
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return config
    }

    public func check(
        apiKey: String?,
        timeout: TimeInterval = 20,
        now: Date = Date(),
        cancelToken: AntigravityCancelToken? = nil
    ) async throws -> (state: PurityState, result: PurityResult?) {
        if cancelToken?.isCancelled == true || Task.isCancelled { throw CancellationError() }
        let deadline = Date().addingTimeInterval(timeout)
        do {
            let step1 = try await getBounded(url: Self.ipifyURL, deadline: deadline, cancelToken: cancelToken)
            guard step1.statusCode == 200,
                  let ipObj = (try? JSONSerialization.jsonObject(with: step1.body)) as? [String: Any],
                  let publicIp = IpAddressValidator.parsePublicIPv4(ipObj["ip"] as? String) else {
                return (.failed, nil)
            }
            if cancelToken?.isCancelled == true || Task.isCancelled { throw CancellationError() }
            let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasKey = trimmedKey?.isEmpty == false
            var urlString = "https://proxycheck.io/v3/\(publicIp)?ver=24-June-2026&tag=0"
            if let key = trimmedKey, !key.isEmpty {
                guard let encodedKey = key.addingPercentEncoding(withAllowedCharacters: Self.proxyCheckQueryAllowed) else {
                    return (.failed, nil)
                }
                urlString += "&key=" + encodedKey
            }
            guard let step2URL = URL(string: urlString) else { return (.failed, nil) }
            let step2 = try await getBounded(url: step2URL, deadline: deadline, cancelToken: cancelToken)
            return PurityParser.parseProxyCheck(
                requestedIp: publicIp,
                statusCode: step2.statusCode,
                body: step2.body,
                checkedAt: now,
                hasKey: hasKey
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch FetchError.cancelled {
            if cancelToken?.isCancelled == true || Task.isCancelled { throw CancellationError() }
            return (.failed, nil)
        } catch {
            // Never propagate error details because they may include the request URL and API key.
            if cancelToken?.isCancelled == true || Task.isCancelled { throw CancellationError() }
            return (.failed, nil)
        }
    }

    private func getBounded(url: URL, deadline: Date, cancelToken: AntigravityCancelToken?) async throws -> HTTPResponse {
        if cancelToken?.isCancelled == true || Task.isCancelled { throw CancellationError() }
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { throw FetchError.failed }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: remaining)
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("close", forHTTPHeaderField: "Connection")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.httpShouldHandleCookies = false

        let config = Self.makeSessionConfiguration(timeout: remaining, protocolClasses: protocolClasses)
        let sessionHolder = SessionHolder()
        defer { sessionHolder.invalidate() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if cancelToken?.isCancelled == true || Task.isCancelled {
                    continuation.resume(throwing: FetchError.cancelled)
                    return
                }
                let delegate = SessionDelegate(maxBytes: Self.maxResponseBytes, continuation: continuation)
                let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
                let task = session.dataTask(with: request)
                sessionHolder.set(session: session, task: task, delegate: delegate)
                cancelToken?.onCancel { sessionHolder.cancel() }
                if cancelToken?.isCancelled == true || Task.isCancelled {
                    sessionHolder.cancel()
                    return
                }
                task.resume()
            }
        } onCancel: {
            sessionHolder.cancel()
        }
    }

    private final class SessionHolder: @unchecked Sendable {
        private let lock = NSLock()
        private var session: URLSession?
        private var task: URLSessionDataTask?
        private var delegate: SessionDelegate?
        private var cancelled = false

        func set(session: URLSession, task: URLSessionDataTask, delegate: SessionDelegate) {
            lock.lock()
            let alreadyCancelled = cancelled
            self.session = session
            self.task = task
            self.delegate = delegate
            lock.unlock()
            if alreadyCancelled {
                delegate.cancelImmediately()
                task.cancel()
                session.invalidateAndCancel()
            }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let d = delegate
            let t = task
            let s = session
            lock.unlock()
            d?.cancelImmediately()
            t?.cancel()
            s?.invalidateAndCancel()
        }

        func invalidate() {
            lock.lock()
            let s = session
            session = nil
            task = nil
            delegate = nil
            lock.unlock()
            s?.invalidateAndCancel()
        }
    }
}

public final class PurityService: @unchecked Sendable {
    public typealias Checker = @Sendable (String?, AntigravityCancelToken, Date) async throws -> (state: PurityState, result: PurityResult?)
    private static let minimumInterval: TimeInterval = 15

    private let lock = NSLock()
    // Dedicated serial background queue for all Keychain I/O; UI threads never touch Keychain synchronously.
    private let keyQueue = DispatchQueue(label: "studio.looppix.meter.keychain", qos: .utility)
    private let checker: Checker?
    private let keyStore: PurityKeyStore?
    private let clock: @Sendable () -> Date
    private var requestCounter: UInt64 = 0
    private var activeRequestID: UInt64?
    private var keyMutationInProgress = false
    private var keyStateVersion: UInt64 = 0
    private var activeCancel: AntigravityCancelToken?
    private var activeTask: Task<Void, Never>?
    private var lastAttempt: Date?
    private var online = true
    private var disposed = false
    private var outdated = false
    private var _cachedKeyState: PurityKeyState = .unknown
    private var _state: PurityState = .idle
    private var _result: PurityResult?
    private var _busy = false
    private var beforeCheck: (state: PurityState, outdated: Bool) = (.idle, false)
    private var _onChange: (@Sendable () -> Void)?

    public var onChange: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onChange }
        set { lock.lock(); _onChange = newValue; lock.unlock() }
    }

    public var state: PurityState { lock.lock(); defer { lock.unlock() }; return _state }
    public var result: PurityResult? { lock.lock(); defer { lock.unlock() }; return _result }
    public var busy: Bool { lock.lock(); defer { lock.unlock() }; return _busy }
    public var resultIsPrevious: Bool {
        lock.lock(); defer { lock.unlock() }
        return _result != nil && (outdated || _state != .ready)
    }
    public var retryAfter: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        guard let prev = lastAttempt else { return 0 }
        let elapsed = clock().timeIntervalSince(prev)
        return (elapsed < 0 || elapsed >= Self.minimumInterval) ? 0 : Self.minimumInterval - elapsed
    }
    // Cached state only — never caches plaintext key and never touches Keychain synchronously.
    public var keyState: PurityKeyState { lock.lock(); defer { lock.unlock() }; return _cachedKeyState }
    public var hasKey: Bool {
        let state = keyState
        return state == .presentUnverified || state == .ready
    }
    public var canClearKey: Bool {
        switch keyState {
        case .unknown, .missing: return false
        case .presentUnverified, .ready, .unreadable: return true
        }
    }
    public var statusTitle: String { PurityText.title(state, grade: result?.grade) }
    public var statusDetail: String { PurityText.detail(state, grade: result?.grade) }

    public convenience init(client: PurityClient, keyStore: PurityKeyStore, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(
            checker: { key, token, at in
                try await client.check(apiKey: key, now: at, cancelToken: token)
            },
            keyStore: keyStore,
            clock: clock
        )
    }

    public init(checker: @escaping Checker, keyStore: PurityKeyStore, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.checker = checker
        self.keyStore = keyStore
        self.clock = clock
    }

    // Preview/testing initializer: never makes network requests.
    public init(demo: PurityResult? = nil, keyStore: PurityKeyStore = MemoryPurityKeyStore()) {
        self.checker = nil
        self.keyStore = keyStore
        self.clock = { Date() }
        self._result = demo
        self._state = demo == nil ? .idle : .ready
    }

    // Settings can request a metadata-only refresh. Startup leaves the state unknown.
    public func refreshKeyState() async {
        guard let store = keyStore else { return }
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        let startVersion = keyStateVersion
        lock.unlock()
        let probed: PurityKeyState = await runOnKeyQueue { store.probeState() }
        var changed = false
        var notify: (@Sendable () -> Void)?
        lock.lock()
        if !disposed && !keyMutationInProgress && keyStateVersion == startVersion {
            changed = _cachedKeyState != probed
            _cachedKeyState = probed
            notify = _onChange
        }
        lock.unlock()
        if changed { notify?() }
    }

    public func check() async {
        let token: AntigravityCancelToken
        let startedAt: Date
        let checkerFn: Checker
        let myRequestID: UInt64
        let notify: (@Sendable () -> Void)?
        let runTask: Task<Void, Never>

        // Reserve busy state and request ID inside the lock BEFORE touching Keychain,
        // so double-clicks only read Keychain once and key changes/disconnects invalidate immediately.
        lock.lock()
        guard let c = checker, !disposed, !_busy, !keyMutationInProgress else {
            lock.unlock()
            return
        }
        if !online {
            _state = .offline
            let cb = _onChange
            lock.unlock()
            cb?()
            return
        }
        let now = clock()
        if let prev = lastAttempt {
            let elapsed = now.timeIntervalSince(prev)
            if elapsed >= 0 && elapsed < Self.minimumInterval {
                lock.unlock()
                return
            }
        }
        checkerFn = c
        startedAt = now
        _busy = true
        requestCounter += 1
        myRequestID = requestCounter
        activeRequestID = myRequestID
        beforeCheck = (_state, outdated)
        _state = .checking
        outdated = true
        token = AntigravityCancelToken()
        activeCancel = token
        notify = _onChange
        runTask = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.runCheck(requestID: myRequestID, checker: checkerFn, token: token, startedAt: startedAt)
        }
        activeTask = runTask
        lock.unlock()
        notify?()
        await runTask.value
    }

    private func runCheck(requestID: UInt64, checker: Checker, token: AntigravityCancelToken, startedAt: Date) async {
        await Task.yield()
        let keyRead: (state: PurityKeyState, key: String?)
        if let store = keyStore {
            let queuedRead: (state: PurityKeyState, key: String?)? = await runOnKeyQueue {
                self.lock.lock()
                let current = !self.disposed && self.activeRequestID == requestID && !token.isCancelled
                self.lock.unlock()
                guard current else { return nil }
                return store.read(allowInteraction: true)
            }
            guard let queuedRead else { return }
            keyRead = queuedRead
        } else {
            keyRead = (.missing, nil)
        }

        // Re-verify request ID after Keychain read: any key change, offline, network change, or stop invalidates it.
        lock.lock()
        guard !disposed, activeRequestID == requestID, !token.isCancelled else {
            lock.unlock()
            return
        }
        _cachedKeyState = keyRead.state
        keyStateVersion += 1
        if keyRead.state != .ready && keyRead.state != .missing {
            _state = .keyUnreadable
            _busy = false
            activeRequestID = nil
            activeCancel = nil
            activeTask = nil
            let notify = _onChange
            lock.unlock()
            notify?()
            return
        }
        lastAttempt = startedAt
        lock.unlock()

        var nextState: PurityState?
        var nextResult: PurityResult?
        do {
            if token.isCancelled {
                clearCancelledRun(requestID: requestID)
                return
            }
            let outcome = try await checker(keyRead.key, token, startedAt)
            nextState = outcome.state
            nextResult = outcome.result
        } catch is CancellationError {
            clearCancelledRun(requestID: requestID)
            return
        } catch {
            nextState = .failed
        }

        lock.lock()
        guard !disposed, activeRequestID == requestID else {
            lock.unlock()
            return
        }
        if let nextState {
            _state = nextState
            if nextState == .ready, let nextResult {
                _result = nextResult
                outdated = false
            }
        }
        _busy = false
        activeRequestID = nil
        activeCancel = nil
        activeTask = nil
        let notify = _onChange
        lock.unlock()
        notify?()
    }

    private func clearCancelledRun(requestID: UInt64) {
        lock.lock()
        guard activeRequestID == requestID else { lock.unlock(); return }
        _busy = false
        activeRequestID = nil
        activeCancel = nil
        activeTask = nil
        let notify = _onChange
        lock.unlock()
        notify?()
    }

    public func network(_ available: Bool) {
        var toCancel: AntigravityCancelToken?
        var taskToCancel: Task<Void, Never>?
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        online = available
        if !available {
            requestCounter += 1
            activeRequestID = nil
            toCancel = activeCancel
            taskToCancel = activeTask
            activeCancel = nil
            activeTask = nil
            _busy = false
            _state = .offline
            outdated = true
        } else if _state == .offline {
            _state = _result != nil ? .ready : .idle
        }
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        taskToCancel?.cancel()
        notify?()
        // Never auto-trigger check() on network recovery.
    }

    public func networkChanged() {
        var toCancel: AntigravityCancelToken?
        var taskToCancel: Task<Void, Never>?
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        if activeRequestID != nil || activeCancel != nil {
            requestCounter += 1
            activeRequestID = nil
            toCancel = activeCancel
            taskToCancel = activeTask
            activeCancel = nil
            activeTask = nil
            _busy = false
            _state = !online ? .offline : (_result != nil ? .ready : .idle)
        }
        if _result != nil { outdated = true }
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        taskToCancel?.cancel()
        notify?()
        // Never auto-trigger check() on network change or wake.
    }

    public func saveKey(_ key: String?) async throws {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetState: PurityKeyState = (trimmed?.isEmpty == false) ? .presentUnverified : .missing
        try await changeKey(targetState: targetState) { store in
            try store.save(key)
        }
    }

    public func clearKey() async throws {
        try await changeKey(targetState: .missing) { store in
            try store.clear()
        }
    }

    // Invalidates any running check immediately, blocks new checks while mutating Keychain on the background serial queue,
    // and only clears the old error + 15s cooldown once the Keychain mutation succeeds.
    private func changeKey(targetState: PurityKeyState, _ change: @escaping @Sendable (PurityKeyStore) throws -> Void) async throws {
        guard let store = keyStore else { throw PurityKeyStoreError.unavailable }
        var toCancel: AntigravityCancelToken?
        var taskToCancel: Task<Void, Never>?
        lock.lock()
        guard !disposed else { lock.unlock(); throw PurityKeyStoreError.unavailable }
        guard !keyMutationInProgress else { lock.unlock(); throw PurityKeyStoreError.busy }
        keyMutationInProgress = true
        keyStateVersion += 1
        let hadActive = activeRequestID != nil || activeCancel != nil
        requestCounter += 1
        activeRequestID = nil
        toCancel = activeCancel
        taskToCancel = activeTask
        activeCancel = nil
        activeTask = nil
        _busy = false
        if hadActive {
            _state = beforeCheck.state
            outdated = beforeCheck.outdated
        }
        let preNotify = _onChange
        lock.unlock()
        toCancel?.cancel()
        taskToCancel?.cancel()
        preNotify?()

        let result: Result<PurityKeyState, Error> = await runOnKeyQueue {
            do {
                try change(store)
                return .success(targetState)
            } catch {
                return .failure(error)
            }
        }

        switch result {
        case .success(let updatedKeyState):
            lock.lock()
            keyMutationInProgress = false
            if !disposed {
                _cachedKeyState = updatedKeyState
                keyStateVersion += 1
                lastAttempt = nil
                _state = !online ? .offline : (_result != nil ? .ready : .idle)
            }
            let notify = _onChange
            lock.unlock()
            notify?()
        case .failure(let error):
            let probed = await runOnKeyQueue { store.probeState() }
            lock.lock()
            keyMutationInProgress = false
            if !disposed {
                // A failed write does not undo a previous manual read of the same item.
                if probed != .presentUnverified || (_cachedKeyState != .ready && _cachedKeyState != .unreadable) {
                    _cachedKeyState = probed
                }
                keyStateVersion += 1
            }
            let notify = _onChange
            lock.unlock()
            notify?()
            throw error
        }
    }

    private func runOnKeyQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            keyQueue.async {
                continuation.resume(returning: work())
            }
        }
    }

    public func stop() {
        var toCancel: AntigravityCancelToken?
        var taskToCancel: Task<Void, Never>?
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        disposed = true
        requestCounter += 1
        activeRequestID = nil
        toCancel = activeCancel
        taskToCancel = activeTask
        activeCancel = nil
        activeTask = nil
        _busy = false
        lock.unlock()
        toCancel?.cancel()
        taskToCancel?.cancel()
    }
}
