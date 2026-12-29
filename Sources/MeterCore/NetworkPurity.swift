import CoreFoundation
import Darwin
import Foundation
#if canImport(Security)
import Security
#endif
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

public enum IpAddressValidator {
    public static func parsePublic(_ raw: String?) -> String? {
        guard let ip = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        guard ip.contains(":") else { return parsePublicIPv4(ip) }
        guard var address = ipv6(ip) else { return nil }
        let b = withUnsafeBytes(of: address) { Array($0) }
        // Global unicast, excluding IETF assignments, documentation, 6to4 and 6bone.
        guard b[0] & 0xe0 == 0x20,
              !(b[0] == 0x20 && b[1] == 1 && (b[2] <= 1 || (b[2] == 0x0d && b[3] == 0xb8))),
              !(b[0] == 0x20 && b[1] == 2),
              !(b[0] == 0x3f && (b[1] == 0xfe || (b[1] == 0xff && b[2] < 0x10))) else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &address, &text, socklen_t(INET6_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: text)
    }

    private static func ipv6(_ ip: String) -> in6_addr? {
        guard ip.allSatisfy({ $0 == ":" || $0 == "." || ($0.isASCII && $0.isHexDigit) }) else { return nil }
        var address = in6_addr()
        guard ip.withCString({ inet_pton(AF_INET6, $0, &address) }) == 1 else { return nil }
        return address
    }

    static func addressKey(_ ip: String) -> Data? {
        if let v6 = ipv6(ip) { return withUnsafeBytes(of: v6) { Data($0) } }
        var v4 = in_addr()
        guard ip.contains("."), ip.withCString({ inet_aton($0, &v4) }) == 1 else { return nil }
        var bytes = Data(repeating: 0, count: 10)
        bytes.append(contentsOf: [255,255])
        bytes.append(withUnsafeBytes(of: v4) { Data($0) })
        return bytes
    }

    public static func mask(_ ip: String?) -> String {
        guard let ip else { return I18n.t("common.unknown") }
        guard ip.contains(":") else { return maskIPv4(ip) }
        guard let address = ipv6(ip) else { return "*:*:*" }
        let b = withUnsafeBytes(of: address) { Array($0) }
        let first = Int(b[0]) * 256 + Int(b[1])
        let second = Int(b[2]) * 256 + Int(b[3])
        return "\(String(first, radix: 16)):\(String(second, radix: 16)):*"
    }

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

public enum PurityParser {
    static func countryCode(_ raw: String?) -> String? {
        guard let code = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              code.count == 2, code != "XX", code != "ZZ",
              code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return code
    }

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
        guard statusCode == 200, status == "ok" || status == "warning" else { return (.failed, nil) }
        var item = root[requestedIp]
        if item == nil, requestedIp.contains(":"), let canonical = IpAddressValidator.parsePublic(requestedIp) {
            item = root.first { IpAddressValidator.parsePublic($0.key) == canonical }?.value
        }
        guard let entry = item as? [String: Any] else { return (.failed, nil) }
        let network = entry["network"] as? [String: Any]
        let location = entry["location"] as? [String: Any]
        let detections = entry["detections"] as? [String: Any]
        let provider = nonEmpty(network?["provider"] as? String) ?? nonEmpty(network?["organisation"] as? String)
        let result = PurityResult(
            ip: requestedIp,
            checkedAt: checkedAt,
            proxyCountryCode: location?["country_code"] as? String,
            region: PlaceNames.clean(location?["region_name"] as? String),
            city: PlaceNames.clean(location?["city_name"] as? String),
            provider: provider,
            networkType: nonEmpty(network?["type"] as? String),
            proxy: strictBool(detections?["proxy"]),
            vpn: strictBool(detections?["vpn"]),
            tor: strictBool(detections?["tor"]),
            hosting: strictBool(detections?["hosting"]),
            compromised: strictBool(detections?["compromised"]),
            asn: HostingNetworks.parseASN(network?["asn"] as? String),
            attacked: hasAttacks(entry["attack_history"])
        )
        return (.ready, result)
    }

    private static func hasAttacks(_ raw: Any?) -> Bool {
        guard let fields = raw as? [String: Any] else { return false }
        for case let number as NSNumber in fields.values {
            guard CFGetTypeID(number) != CFBooleanGetTypeID(),
                  !["d", "f"].contains(String(cString: number.objCType)) else { continue }
            if let n = Int64(number.stringValue), n > 0 { return true }
        }
        return false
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

public final class PurityClient: Sendable {
    public static let userAgent = "LooppixMeter/0.10.0"
    public static let maxResponseBytes = 64 * 1024
    public static var targets: [(host: String, name: String)] { [
        ("api.anthropic.com", I18n.t("purity.site.claudeApi")), ("claude.ai", I18n.t("purity.site.claudeWeb")), ("platform.claude.com", I18n.t("purity.site.claudeConsole")),
        ("anthropic.auth0.com", I18n.t("purity.site.claudeAuth")), ("challenges.cloudflare.com", I18n.t("purity.site.captcha")), ("chatgpt.com", "ChatGPT")
    ] }
    private static let proxyCheckQueryAllowed = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"
    )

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
        // A fresh ephemeral session per request leaves the system proxy settings intact.
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpMaximumConnectionsPerHost = 1
        config.httpAdditionalHeaders = [
            "Connection": "close",
            "User-Agent": userAgent,
            "Accept-Encoding": "identity"
        ]
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return config
    }

    private struct Trace: Sendable, CustomStringConvertible {
        let index: Int
        var ip: String?
        var latencyMs: Int?
        var countryCode: String?
        var warp: Bool?

        var description: String { PurityClient.targets[index].name }
        var step: PurityStep {
            PurityStep(name: description, state: ip == nil ? .silent : .answered, latencyMs: latencyMs, countryCode: countryCode, targetIndex: index)
        }
        func site(main: String?) -> PuritySite {
            let same = ip.map { $0 == main }
            let status: PuritySiteStatus
            if same == nil { status = .silent }
            else if PurityEvaluator.supported(countryCode) == false { status = .unsupported }
            else { status = same == true ? .same : .different }
            return PuritySite(name: description, latencyMs: latencyMs, countryCode: countryCode, status: status, sameExit: same, targetIndex: index)
        }
    }

    public func check(
        apiKey: String?,
        timeout: TimeInterval = 20,
        now: Date = Date(),
        cancelToken: AntigravityCancelToken? = nil,
        progress: (@Sendable (PurityStep) -> Void)? = nil
    ) async throws -> (state: PurityState, result: PurityResult?) {
        try Self.checkCancellation(cancelToken)
        let deadline = DispatchTime.now() + timeout
        let traces = try await withThrowingTaskGroup(of: Trace.self) { group in
            for index in Self.targets.indices {
                group.addTask { await self.trace(index: index, deadline: deadline, cancelToken: cancelToken) }
            }
            var ordered = Self.targets.indices.map { Trace(index: $0) }
            for try await trace in group {
                try Self.checkCancellation(cancelToken)
                ordered[trace.index] = trace
                progress?(trace.step)
            }
            return ordered
        }
        try Self.checkCancellation(cancelToken)
        // Pick the first configured site in a tie, regardless of completion order.
        let ips = traces.compactMap(\.ip)
        let counts = Dictionary(grouping: ips, by: { $0 }).mapValues { $0.count }
        let most = counts.values.max()
        let main = ips.first { counts[$0] == most }
        let sites = traces.map { $0.site(main: main) }
        let warp = traces.lazy.compactMap(\.warp).first
        let partial = PurityResult(ip: main, checkedAt: now, warp: warp, exitCount: counts.count, sites: sites)
        guard let ip = main else {
            if DispatchTime.now() >= deadline { return (.failed, nil) }
            return (.ready, partial)
        }

        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var address = "https://proxycheck.io/v3/\(ip)?ver=24-June-2026&tag=0"
        if !key.isEmpty {
            guard let encoded = key.addingPercentEncoding(withAllowedCharacters: Self.proxyCheckQueryAllowed) else {
                return (.failed, partial)
            }
            address += "&key=" + encoded
        }
        guard let url = URL(string: address) else { return (.failed, partial) }
        do {
            let response = try await getBounded(url: url, deadline: deadline, cancelToken: cancelToken)
            try Self.checkCancellation(cancelToken)
            let lookup = PurityParser.parseProxyCheck(
                requestedIp: ip, statusCode: response.statusCode, body: response.body, checkedAt: now, hasKey: !key.isEmpty
            )
            guard var result = lookup.result else { return (lookup.state, partial) }
            result.sites = sites
            result.exitCount = counts.count
            result.warp = warp
            return (lookup.state, PurityEvaluator.checkPlace(result))
        } catch {
            // A URLSession error can include the full URL and key. Never return its description.
            try Self.checkCancellation(cancelToken)
            return (.failed, partial)
        }
    }

    private static func checkCancellation(_ token: AntigravityCancelToken?) throws {
        if token?.isCancelled == true || Task.isCancelled { throw CancellationError() }
    }

    private func trace(index: Int, deadline: DispatchTime, cancelToken: AntigravityCancelToken?) async -> Trace {
        let start = DispatchTime.now()
        let end = min(start + .seconds(5), deadline)
        let silent = Trace(index: index)
        let url = URL(string: "https://\(Self.targets[index].host)/cdn-cgi/trace")!
        guard let response = try? await getBounded(url: url, deadline: end, cancelToken: cancelToken),
              (200..<300).contains(response.statusCode) else { return silent }
        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        var rawIp: String?
        var code: String?
        var warp: Bool?
        for line in String(decoding: response.body, as: UTF8.self).split(whereSeparator: \.isNewline) {
            guard let split = line.firstIndex(of: "=") else { continue }
            let value = line[line.index(after: split)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }
            switch line[..<split] {
            case "ip": rawIp = value
            case "loc": code = PurityParser.countryCode(value)
            case "warp": warp = value.lowercased() != "off"
            default: break
            }
        }
        guard let ip = IpAddressValidator.parsePublic(rawIp) else { return silent }
        return Trace(index: index, ip: ip, latencyMs: elapsed, countryCode: code, warp: warp)
    }

    private func getBounded(url: URL, deadline: DispatchTime, cancelToken: AntigravityCancelToken?) async throws -> HTTPResponse {
        try Self.checkCancellation(cancelToken)
        let start = DispatchTime.now()
        guard start < deadline else { throw FetchError.failed }
        let remaining = Double(deadline.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: remaining)
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("close", forHTTPHeaderField: "Connection")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.httpShouldHandleCookies = false

        let config = Self.makeSessionConfiguration(timeout: remaining, protocolClasses: protocolClasses)
        let sessionHolder = SessionHolder()
        // Enforce the absolute deadline even if a protocol never calls back.
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: deadline)
        timer.setEventHandler { sessionHolder.cancel() }
        timer.resume()
        defer {
            timer.cancel()
            sessionHolder.invalidate()
        }

        let response: HTTPResponse = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if cancelToken?.isCancelled == true || Task.isCancelled {
                    continuation.resume(throwing: FetchError.cancelled)
                    return
                }
                let delegate = SessionDelegate(maxBytes: Self.maxResponseBytes, continuation: continuation)
                let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
                let task = session.dataTask(with: request)
                sessionHolder.set(session: session, task: task, delegate: delegate)
                cancelToken?.onCancel { [weak sessionHolder] in sessionHolder?.cancel() }
                if cancelToken?.isCancelled == true || Task.isCancelled {
                    sessionHolder.cancel()
                    return
                }
                task.resume()
            }
        } onCancel: {
            sessionHolder.cancel()
        }
        guard DispatchTime.now() < deadline else { throw FetchError.failed }
        return response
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
    public typealias ProgressHandler = @Sendable (PurityStep) -> Void
    public typealias ProgressChecker = @Sendable (String?, AntigravityCancelToken, Date, @escaping ProgressHandler) async throws -> (state: PurityState, result: PurityResult?)
    private static let minimumInterval: TimeInterval = 15

    private let lock = NSLock()
    // Dedicated serial background queue for all Keychain I/O; UI threads never touch Keychain synchronously.
    private let keyQueue = DispatchQueue(label: "studio.looppix.meter.keychain", qos: .utility)
    private let checker: ProgressChecker?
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
    private var _progress: [PurityStep]?
    private var _onProgress: (@Sendable () -> Void)?
    private var beforeCheck: (state: PurityState, outdated: Bool) = (.idle, false)
    private var _onChange: (@Sendable () -> Void)?

    public var onChange: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onChange }
        set { lock.lock(); _onChange = newValue; lock.unlock() }
    }

    public var state: PurityState { lock.lock(); defer { lock.unlock() }; return _state }
    public var result: PurityResult? { lock.lock(); defer { lock.unlock() }; return _result }
    public var busy: Bool { lock.withLock { activeRequestID != nil } }
    public var resultIsPrevious: Bool { lock.withLock { _result != nil && outdated } }
    public var progress: [PurityStep]? { lock.withLock { _progress } }
    // Invalidation only. UI observers re-read the current snapshot on the main actor.
    public var onProgress: (@Sendable () -> Void)? {
        get { lock.withLock { _onProgress } }
        set { lock.withLock { _onProgress = newValue } }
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
    public var statusTitle: String {
        lock.withLock {
            if let result = _result, !outdated { return PurityText.gradeTitle(result.grade) }
            return PurityText.title(_state, grade: _result?.grade)
        }
    }
    public var statusDetail: String {
        lock.withLock {
            if let result = _result, _state == .ready { return PurityText.resultDetail(result) }
            return PurityText.pageDetail(_state, result: _result, previous: outdated)
        }
    }

    public convenience init(client: PurityClient, keyStore: PurityKeyStore, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(progressChecker: { key, token, at, report in
            try await client.check(apiKey: key, now: at, cancelToken: token, progress: report)
        }, keyStore: keyStore, clock: clock)
    }

    public convenience init(checker: @escaping Checker, keyStore: PurityKeyStore, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(progressChecker: { key, token, at, _ in
            try await checker(key, token, at)
        }, keyStore: keyStore, clock: clock)
    }

    public init(progressChecker checker: @escaping ProgressChecker, keyStore: PurityKeyStore, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.checker = checker
        self.keyStore = keyStore
        self.clock = clock
    }

    // Preview/testing initializer: never makes network requests. With demoProgress it looks like a running check.
    public init(
        demo: PurityResult? = nil, keyStore: PurityKeyStore = MemoryPurityKeyStore(),
        demoState: PurityState? = nil, demoPrevious: Bool = false, demoProgress: [PurityStep]? = nil
    ) {
        self.checker = nil
        self.keyStore = keyStore
        self.clock = { Date() }
        self._result = demo
        self._state = demoState ?? (demo == nil ? .idle : .ready)
        self.outdated = demoPrevious
        if let demoProgress {
            self._state = .checking
            self.outdated = true
            self._progress = demoProgress
            self.activeRequestID = 0
        }
    }

    // Settings can request a metadata-only refresh. Startup leaves the state unknown.
    public func refreshKeyState() async {
        guard let store = keyStore, let version = lock.withLock({ disposed ? nil : keyStateVersion }) else { return }
        let probed = await runOnKeyQueue { store.probeState() }
        let notify = lock.withLock { () -> (@Sendable () -> Void)? in
            guard !disposed, !keyMutationInProgress, keyStateVersion == version, _cachedKeyState != probed else { return nil }
            _cachedKeyState = probed
            return _onChange
        }
        notify?()
    }

    public func check() async {
        guard !Task.isCancelled, let run = beginCheck() else { return }
        await withTaskCancellationHandler {
            await run.task.value
        } onCancel: {
            self.cancel(requestID: run.id)
        }
    }

    // Reserve the request before touching Keychain. A second click cannot start a second read.
    private func beginCheck() -> (id: UInt64, task: Task<Void, Never>)? {
        lock.lock()
        guard let checker, !disposed, online, activeRequestID == nil, !keyMutationInProgress else {
            lock.unlock()
            return nil
        }
        let now = clock()
        if let prev = lastAttempt, (0..<Self.minimumInterval).contains(now.timeIntervalSince(prev)) {
            lock.unlock()
            return nil
        }
        requestCounter += 1
        let id = requestCounter
        activeRequestID = id
        beforeCheck = (_state, outdated)
        _state = .checking
        outdated = true
        _progress = PurityClient.targets.enumerated().map { PurityStep(name: $0.element.name, targetIndex: $0.offset) }
        let token = AntigravityCancelToken()
        activeCancel = token
        let notify = _onChange
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.runCheck(requestID: id, checker: checker, token: token, startedAt: now)
        }
        activeTask = task
        lock.unlock()
        notify?()
        return (id, task)
    }

    private func runCheck(requestID: UInt64, checker: ProgressChecker, token: AntigravityCancelToken, startedAt: Date) async {
        await Task.yield()
        guard let store = keyStore else { return }
        let read: (state: PurityKeyState, key: String?)? = await runOnKeyQueue {
            let current = self.lock.withLock { !self.disposed && self.activeRequestID == requestID }
            guard current, !token.isCancelled else { return nil }
            return store.read(allowInteraction: true)
        }
        guard let read else { return }
        // Re-check ownership after a possible Keychain prompt.
        let usable = read.state == .ready || read.state == .missing
        let current = lock.withLock {
            guard !disposed, activeRequestID == requestID else { return false }
            _cachedKeyState = read.state
            keyStateVersion += 1
            if usable { lastAttempt = startedAt }
            return true
        }
        guard current else { return }
        guard usable else {
            finish(requestID: requestID, state: .keyUnreadable, result: nil)
            return
        }
        do {
            try Task.checkCancellation()
            let outcome = try await checker(read.key, token, startedAt) { [weak self] step in
                self?.report(step, requestID: requestID)
            }
            finish(requestID: requestID, state: outcome.state, result: outcome.result)
        } catch is CancellationError {
            cancel(requestID: requestID)
        } catch {
            finish(requestID: requestID, state: .failed, result: nil)
        }
    }

    private func report(_ step: PurityStep, requestID: UInt64) {
        let notify = lock.withLock { () -> (@Sendable () -> Void)? in
            guard activeRequestID == requestID,
                  let index = _progress?.firstIndex(where: { $0.state == .waiting && (step.targetIndex != nil ? $0.targetIndex == step.targetIndex : $0.name == step.name) }) else { return nil }
            _progress?[index] = step
            return _onProgress
        }
        notify?()
    }

    private func finish(requestID: UInt64, state: PurityState, result: PurityResult?) {
        let notify = lock.withLock { () -> (@Sendable () -> Void)? in
            guard activeRequestID == requestID else { return nil }
            _state = state
            // A failed lookup still carries this check's traces. Only earlier results are previous.
            if let result {
                _result = result
                outdated = false
            }
            detachLocked()
            return _onChange
        }
        notify?()
    }

    // Drop ownership and progress together. Invoke cancellation callbacks only outside the lock.
    @discardableResult
    private func detachLocked() -> () -> Void {
        let token = activeCancel
        let task = activeTask
        activeRequestID = nil
        activeCancel = nil
        activeTask = nil
        _progress = nil
        return {
            token?.cancel()
            task?.cancel()
        }
    }

    public func cancel() { cancel(requestID: nil) }

    private func cancel(requestID: UInt64?) {
        lock.lock()
        guard let id = activeRequestID, requestID == nil || requestID == id else { lock.unlock(); return }
        let stop = detachLocked()
        _state = _result == nil ? .idle : .ready
        let notify = _onChange
        lock.unlock()
        stop()
        notify?()
    }

    public func network(_ available: Bool) {
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        online = available
        let stop = available ? nil : detachLocked()
        if !available {
            _state = .offline
            outdated = true
        } else if _state == .offline {
            _state = _result != nil ? .ready : .idle
        }
        let notify = _onChange
        lock.unlock()
        stop?()
        notify?()
    }

    public func networkChanged() {
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        if activeRequestID != nil { _state = _result == nil ? .idle : .ready }
        let stop = detachLocked()
        if _result != nil { outdated = true }
        let notify = _onChange
        lock.unlock()
        stop()
        notify?()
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
        let stop = try lock.withLock { () throws -> () -> Void in
            guard !disposed else { throw PurityKeyStoreError.unavailable }
            guard !keyMutationInProgress else { throw PurityKeyStoreError.busy }
            keyMutationInProgress = true
            keyStateVersion += 1
            if activeRequestID != nil {
                _state = beforeCheck.state
                outdated = beforeCheck.outdated
            }
            return detachLocked()
        }
        stop()
        onChange?()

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
            lock.withLock {
                keyMutationInProgress = false
                guard !disposed else { return }
                _cachedKeyState = updatedKeyState
                keyStateVersion += 1
                lastAttempt = nil
                _state = !online ? .offline : (_result != nil ? .ready : .idle)
            }
            onChange?()
        case .failure(let error):
            let probed = await runOnKeyQueue { store.probeState() }
            lock.withLock {
                keyMutationInProgress = false
                guard !disposed else { return }
                // A failed write does not undo a previous manual read of the same item.
                if probed != .presentUnverified || (_cachedKeyState != .ready && _cachedKeyState != .unreadable) {
                    _cachedKeyState = probed
                }
                keyStateVersion += 1
            }
            onChange?()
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
        lock.lock()
        guard !disposed else { lock.unlock(); return }
        disposed = true
        let stop = detachLocked()
        if _state == .checking { _state = _result == nil ? .idle : .ready }
        lock.unlock()
        stop()
    }
}
