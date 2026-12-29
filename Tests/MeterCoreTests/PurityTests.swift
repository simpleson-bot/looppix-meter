import Foundation
import XCTest
@testable import MeterCore

private let v4 = "93.184.216.34"
private let v6 = "2606:4700:4700::1111"
private let hosts = ["api.anthropic.com", "claude.ai", "platform.claude.com", "anthropic.auth0.com", "challenges.cloudflare.com", "chatgpt.com"]
private let names = ["Claude 接口", "Claude 网页", "Claude 控制台", "Claude 登录", "人机验证", "ChatGPT"]
private let lookupHost = "proxycheck.io"

private func sample(_ code: String? = nil, network: String? = nil, proxy: Bool? = false, vpn: Bool? = false,
                    tor: Bool? = false, hosting: Bool? = false, abuse: Bool? = false, warp: Bool? = nil,
                    exits: Int = 1, sites: [PuritySite] = []) -> PurityResult {
    PurityResult(ip: exits == 0 ? nil : v4, checkedAt: Date(timeIntervalSince1970: 0), proxyCountryCode: code,
                 networkType: network, proxy: proxy, vpn: vpn, tor: tor, hosting: hosting,
                 compromised: abuse, warp: warp, exitCount: exits, sites: sites)
}

private func site(_ kind: Character) -> PuritySite {
    switch kind {
    case "S": return PuritySite(name: "站", latencyMs: 10, countryCode: "JP", status: .same, sameExit: true)
    case "D": return PuritySite(name: "站", latencyMs: 10, countryCode: "JP", status: .different, sameExit: false)
    case "U", "X": return PuritySite(name: "站", latencyMs: 10, countryCode: "HK", status: .unsupported, sameExit: kind == "U")
    default: return PuritySite(name: "站", latencyMs: nil, countryCode: nil, status: .silent)
    }
}

extension QuotaTests {
    func testPurityScoresAndAddresses() {
        let scores: [(PurityResult, Int)] = [
            (sample(), 88), (sample(hosting: true), 72), (sample(vpn: true), 64), (sample(proxy: true), 64),
            (sample(proxy: true, vpn: true), 64), (sample(tor: true), 20), (sample(abuse: true), 72),
            (sample(warp: true), 88), (sample(warp: false), 88), (sample(exits: 2), 74),
            (sample(exits: 3), 66), (sample(exits: 6), 66), (sample(vpn: true, hosting: true), 40),
            (sample("HK", vpn: true, hosting: true), 10)
        ]
        for (r, score) in scores {
            XCTAssertEqual(r.score, score)
            let raw = 96 - r.deductions.reduce(0) { $0 + $1.points }
            XCTAssertEqual(max(10, min(raw, r.cap?.max ?? 96)), score)
        }
        for code in "CN HK MO RU BY KP IR SY CU VE AF CF SD SS".components(separatedBy: " ") {
            let r = sample(code)
            XCTAssertEqual(r.score, 46)
            XCTAssertEqual(r.supported, false)
            XCTAssertTrue(r.country != "未知" && r.country.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) }, code)
        }
        XCTAssertNil(sample().supported)
        XCTAssertNil(sample().warp)
        let worst = sample("CN", proxy: true, vpn: true, tor: true, hosting: true, abuse: true, warp: true, exits: 4)
        XCTAssertEqual(worst.score, 10)
        XCTAssertEqual(worst.grade, .f)
        XCTAssertEqual(worst.deductions.map(\.points), [50, 32, 30, 24, 24, 8])
        XCTAssertEqual([101, 99, 10, 9].map(PurityEvaluator.limit), [99, 99, 10, 10])
        for (n, text) in [(99, "A+"), (90, "A+"), (89, "A"), (80, "A"), (79, "B"), (68, "B"),
                          (67, "C"), (52, "C"), (51, "D"), (35, "D"), (34, "F"), (10, "F")] {
            XCTAssertEqual(PurityText.gradeTitle(PurityEvaluator.grade(n)), text)
        }
        XCTAssertEqual([true, false, nil].map(PurityText.flag), ["是", "否", "未知"])
        XCTAssertNil(sample(vpn: nil).vpnOrProxy)
        XCTAssertEqual(sample(proxy: nil, vpn: true).vpnOrProxy, true)
        XCTAssertEqual(sample().vpnOrProxy, false)
        let lines: [(PurityResult, String)] = [
            (sample(), "没查到"), (sample(network: "Residential", hosting: true), "家庭宽带"),
            (sample(network: "Wireless"), "家庭宽带"), (sample(network: "Business"), "商业宽带"),
            (sample(network: "Business", hosting: nil), "没查到"), (sample(network: "Business", hosting: true), "机房线路"),
            (sample(network: "Hosting"), "机房线路"), (sample(hosting: true), "机房线路"),
            (sample(network: "Other"), "其他线路"), (sample(network: "Residential", exits: 2), "多个出口轮换")
        ]
        for (r, text) in lines { XCTAssertEqual(r.lineType, text) }
        for bad in ["::", "::1", "::ffff:8.8.8.8", "2001:db8::1", "2001:2::1", "2002::1", "3fff::1", "3ffe::1",
                    "fc00::1", "fd00::1", "fe80::1", "ff02::1", "100::1", "64:ff9b::1", "[2606:4700::1]", v6+"%2", v6+"/64", v6+"::1"] {
            XCTAssertNil(IpAddressValidator.parsePublic(bad), bad)
        }
        XCTAssertEqual(IpAddressValidator.parsePublic("2606:4700:4700:0:0:0:0:1111"), v6)
        for ip in [v4, v6] {
            let r = PurityResult(ip: ip, checkedAt: Date())
            XCTAssertFalse(String(describing: r).contains(ip) || String(reflecting: r).contains(ip))
            XCTAssertFalse((r as Any) is Encodable)
        }
    }

    func testPurityWording() {
        for (code, name) in [("CN", "中国大陆"), ("HK", "中国香港"), ("MO", "中国澳门"), ("TW", "中国台湾"),
                             ("hk", "中国香港"), ("JP", "日本"), ("US", "美国")] {
            XCTAssertEqual(PurityText.chineseCountry(code), name)
        }
        XCTAssertEqual(PurityText.chineseCountry(nil), "未知")
        XCTAssertEqual(PurityText.region(sample()), "没查到")
        XCTAssertEqual(PurityText.region(sample("HK")), "中国香港 · 不支持")
        XCTAssertEqual(PurityText.region(sample("JP")), "日本 · 支持")
        XCTAssertEqual(PurityText.score(92), "92")
        XCTAssertEqual(PurityText.score(nil), "数值未知")
        XCTAssertEqual(PurityText.scoreSpoken(92), "纯净度 92，满分 96，越高越干净")
        XCTAssertEqual(PurityText.pageTitle(.ready, result: sample(), previous: true), "需要重新检测")
        XCTAssertEqual(PurityText.pageTitle(.ready, result: sample(), previous: false), "A")
        XCTAssertEqual(PurityText.pageDetail(.failed, result: sample(), previous: true), PurityText.detail(.failed))
        let reasons: [(PurityResult, String)] = [
            (sample(network: "Residential"), "没有发现问题"),
            (sample(), "没法确认是家庭宽带（最高 88），这不代表线路有问题"), (sample(vpn: true, hosting: true), "识别为 VPN（−32），机房线路（−24）"),
            (sample("HK", vpn: true, hosting: true), "地区不支持（−50），VPN（−32），机房（−24）"),
            (sample(exits: 2), "有 2 个不同出口（−22）"), (sample(proxy: true, exits: 4), "识别为代理（−32），有 4 个不同出口（−30）"),
            (sample(exits: 0), "出口无响应，请检查网络或节点"),
            (sample(vpn: nil, hosting: nil), "出口一致，但没查到是不是 VPN 或机房，所以不打分。"),
            (sample(tor: nil, abuse: nil, exits: 2), "有 2 个不同出口，也没查到这些标记：Tor、滥用记录，所以不打分。"),
            (sample(vpn: nil, sites: [site("-")]), "有 1 个网站没响应，也没查到这些标记：VPN，所以不打分。"),
            (sample(vpn: nil, hosting: nil, exits: 2, sites: [site("-")]), "有 2 个不同出口，有 1 个网站没响应，也没查到是不是 VPN 或机房，所以不打分。")
        ]
        for (r, text) in reasons { XCTAssertEqual(PurityText.resultDetail(r), text) }
        let gaps = "S--".map(site)
        let partial = sample(network: "Wireless", sites: gaps)
        let both = sample(vpn: true, hosting: true, sites: gaps)
        XCTAssertTrue(partial.score == 89 && partial.grade == .a && partial.deductions.isEmpty)
        XCTAssertEqual(PurityText.resultDetail(partial), "有 2 个网站没响应，结果可能不完整（最高 89）")
        XCTAssertEqual(PurityText.resultSpoken(partial), "有 2 个网站没响应，结果可能不完整，最高 89 分")
        XCTAssertTrue(both.score == 40 && both.grade == .d)
        XCTAssertEqual(PurityText.resultDetail(both), "有 2 个网站没响应，结果可能不完整。识别为 VPN（−32），机房线路（−24）")
        XCTAssertEqual(PurityText.resultSpoken(both), "有 2 个网站没响应，结果可能不完整。识别为 VPN，扣 32 分；机房线路，扣 24 分")
        let waiting = PurityStep(name: "站"), silent = PurityStep(name: "站", state: .silent)
        let answered = PurityStep(name: "站", state: .answered, latencyMs: 9, countryCode: "HK")
        XCTAssertEqual([waiting, silent, answered].map(PurityText.stepSpoken), ["站，等待中。", "站，无响应。", "站，延迟 9 毫秒，地区中国香港。"])
        XCTAssertEqual(PurityText.stepValue(PurityStep(name: "站", state: .answered)), "没查到")
        XCTAssertEqual(PurityText.checkingTitle(nil), "正在检测")
        XCTAssertEqual(PurityText.checkingTitle([waiting, answered]), "正在检测")
        XCTAssertEqual(PurityText.checkingTitle([silent, silent]), "正在检测")
        XCTAssertEqual(PurityText.checkingTitle([silent, answered]), "正在查询线路标记")
        let vpn: [(Bool?, Bool?, String)] = [
            (false, false, "未发现"), (true, false, "识别为 VPN"), (false, true, "识别为代理"), (true, true, "识别为 VPN 和代理"),
            (nil, false, "没查到"), (nil, nil, "没查到"), (true, nil, "识别为 VPN")
        ]
        for (v, p, text) in vpn { XCTAssertEqual(PurityText.vpnProxy(sample(proxy: p, vpn: v)), text) }
        let abuse: [(Bool?, Bool?, String)] = [
            (false, false, "未发现"), (true, false, "识别为 Tor"), (false, true, "有滥用记录"), (true, true, "识别为 Tor，有滥用记录"),
            (nil, nil, "没查到"), (nil, false, "Tor 没查到"), (false, nil, "滥用记录没查到"),
            (true, nil, "识别为 Tor，滥用记录没查到"), (nil, true, "有滥用记录，Tor 没查到")
        ]
        for (tor, a, text) in abuse { XCTAssertEqual(PurityText.torAbuse(sample(tor: tor, abuse: a)), text) }
        XCTAssertEqual([sample(), sample(warp: true), sample(warp: false)].map(PurityText.warpState), ["没查到", "已开启", "未开启"])
        XCTAssertEqual(PurityText.line(sample(network: "Residential", hosting: true)), "家庭宽带 · 识别为机房线路")
        XCTAssertEqual(PurityText.line(sample(network: "Hosting", hosting: true)), "机房线路")
        for (kinds, exits, text) in [("SSSSSS", 1, "出口一致"), ("UUUUUU", 1, "出口一致"), ("SSSSSD", 2, "5 个一致"),
                                    ("UUUUUX", 2, "5 个一致"), ("SSSUXD", 3, "4 个一致"), ("SSSSS-", 1, "5 个一致，1 个无响应"),
                                    ("SSSD--", 2, "3 个一致，2 个无响应"), ("S-----", 1, "1 个有响应，5 个无响应"),
                                    ("SD----", 2, "2 个不同出口，4 个无响应"), ("SDDDDD", 6, "6 个不同出口"), ("------", 0, "无响应")] {
            XCTAssertEqual(PurityText.siteSummary(sample(exits: exits, sites: kinds.map(site))), text)
        }
        let rows: [(Character, String, String)] = [
            ("S", "日本", "站，延迟 10 毫秒，地区日本，出口一致。"), ("D", "出口不同", "站，延迟 10 毫秒，地区日本，出口不同。"),
            ("X", "不支持地区", "站，延迟 10 毫秒，地区中国香港，不支持，出口不同。"), ("-", "无响应", "站，无响应。")
        ]
        for (kind, value, spoken) in rows {
            XCTAssertEqual(PurityText.siteValue(site(kind)), value)
            XCTAssertEqual(PurityText.siteSpoken(site(kind)), spoken)
        }
        let missing = PuritySite(name: "站", latencyMs: 9, countryCode: nil, status: .same, sameExit: true)
        XCTAssertEqual(PurityText.siteValue(missing), "没查到")
        XCTAssertTrue(sample("JP", sites: [missing, site("S")]).mainExitCountryMatchesProxy)
        XCTAssertFalse(sample("JP", sites: [missing]).mainExitCountryMatchesProxy)
        XCTAssertFalse(sample("JP", sites: [site("S"), site("U")]).mainExitCountryMatchesProxy, "main-exit sites disagree")
        XCTAssertFalse(sample(sites: [site("S")]).mainExitCountryMatchesProxy)
        XCTAssertFalse(sample("JP", sites: [site("D"), site("U")]).mainExitCountryMatchesProxy)
        XCTAssertTrue(sample("hk", sites: [site("D"), site("U")]).mainExitCountryMatchesProxy)
    }
}

private func at(_ code: String?, _ region: String?, _ city: String?) -> PurityResult {
    PurityResult(ip: v4, checkedAt: Date(timeIntervalSince1970: 0), proxyCountryCode: code, region: region, city: city,
                 proxy: false, vpn: false, tor: false, hosting: false, compromised: false)
}

extension QuotaTests {
    // The same table as PlaceTexts in the Windows checks.
    func testPlaceNames() {
        XCTAssertTrue(PlaceNames.isLoaded, "Assets/place-names.json is found")
        let regions: [(PurityResult, String)] = [
            (at("US", "New York", "New York"), "美国 · 纽约 · 支持"), (at("US", "New York", nil), "美国 · 纽约州 · 支持"),
            (at("US", nil, nil), "美国 · 支持"), (at("us", "WASHINGTON", "seattle"), "美国 · 西雅图 · 支持"),
            (at("US", "Washington", nil), "美国 · 华盛顿州 · 支持"), (at("US", "District of Columbia", "Washington"), "美国 · 华盛顿 · 支持"),
            (at("SG", "Central Singapore", "Singapore"), "新加坡 · 支持"), (at("SG", "Singapore", nil), "新加坡 · 支持"),
            (at("HK", "Hong Kong", "Hong Kong"), "中国香港 · 不支持"), (at("MO", nil, "Macau"), "中国澳门 · 不支持"),
            (at("LU", nil, "Luxembourg"), "卢森堡 · 支持"), (at("TW", nil, "Taipei"), "中国台湾 · 台北 · 支持"),
            // The same name in another country, and names missing from the table, stay as they came.
            (at("GB", nil, "London"), "英国 · 伦敦 · 支持"), (at("CA", "Ontario", "London"), "加拿大 · London · 支持"),
            (at("US", nil, "Paris"), "美国 · Paris · 支持"), (at("US", "Nowhere", nil), "美国 · Nowhere · 支持"),
            (at("BR", nil, "São Paulo"), "巴西 · 圣保罗 · 支持"), (at("RU", nil, "Moscow"), "俄罗斯 · 莫斯科 · 不支持"),
            (at(nil, "New York", "New York"), "没查到")
        ]
        for (r, text) in regions {
            XCTAssertEqual(PurityText.region(r), text)
            XCTAssertEqual(r.score, at(r.countryCode, nil, nil).score, "a place never changes the score")
        }
        let x79 = String(repeating: "x", count: 79)
        let raw: [(String?, String?)] = [
            (nil, nil), ("", nil), (" \r\n\t ", nil), ("-", nil), ("\u{0}\u{1b}", nil), ("  New\r\n\tYork ", "New York"),
            ("New\u{2028}York\u{85}", "New York"), ("New York\u{202e}\u{200b}\u{2066}", "New York"),
            ("\u{7}Bell\u{1b}[31m", "Bell [31m"), ("Sa\u{303}o Paulo", "São Paulo"),
            ("a" + String(repeating: "\u{301}", count: 50) + "b", "a\u{301}\u{301}b"), ("\u{fffd}Rome", "Rome"),
            (x79, x79), (String(repeating: "x", count: 5000), x79 + "…"), ("東京", "東京")
        ]
        for (text, name) in raw { XCTAssertEqual(PlaceNames.clean(text), name) }
        XCTAssertEqual(PlaceNames.clean("Sa\u{303}o")?.unicodeScalars.count, 3)
        // A damaged or missing table must only cost the translation.
        for bad in ["", "[]", "{}", #"{"cities":{"US":{"New York":1}},"regions":{}}"#] {
            XCTAssertTrue(PlaceNames.parse(Data(bad.utf8)) == nil, bad)
        }
        XCTAssertEqual(PlaceNames.city("US", "Nowhere"), "Nowhere")
    }

    // The place is kept only if proxycheck and the sites behind the main exit agree on the country.
    private func places(_ client: PurityClient) async throws {
        func from(_ loc: String?, _ ip: String = v4) -> String { "ip=" + ip + (loc.map { "\nloc=" + $0 } ?? "") }
        let other = "8.8.8.8"
        let cases: [(String, String, [String], String)] = [
            ("match", "us", [from("US")], "美国 · 纽约 · 支持"),
            ("mismatch", "US", [from("DE")], "美国 · 支持"),
            ("no lookup country", "", [from("US")], "美国 · 支持"),
            ("no trace country", "US", [from(nil)], "美国 · 支持"),
            ("only other exit matches", "US", [from("US", other), from("DE")], "美国 · 支持"),
            ("only other exit differs", "US", [from("DE", other), from("US")], "美国 · 纽约 · 支持"),
            ("other exit has the only country", "US", [from("US", other), from(nil)], "美国 · 支持"),
            ("some main sites without country", "US", [from(nil), from("US")], "美国 · 纽约 · 支持"),
            ("main sites disagree", "US", [from("DE"), from("US")], "美国 · 支持"),
            ("unsupported", "RU", [from("RU")], "俄罗斯 · New York · 不支持")
        ]
        for (name, code, traces, text) in cases {
            PurityStub.prepare { host in
                guard let i = hosts.firstIndex(of: host) else {
                    return Reply(lookup(code: code).replacingOccurrences(of: "Test region", with: "New York").replacingOccurrences(of: "Test city", with: "New York"))
                }
                return Reply(traces[min(i, traces.count - 1)])
            }
            let (_, r) = try await client.check(apiKey: nil)
            XCTAssertEqual(r.map { PurityText.region($0) }, text, name)
            XCTAssertEqual(r?.city == nil, r?.region == nil, name)
        }
    }
}

// One transport test owns the stub for its whole run. No global URLProtocol registration.
private final class PurityBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func update<T>(_ body: (inout Value) -> T) -> T { lock.withLock { body(&value) } }
    var snapshot: Value { lock.withLock { value } }
}

private actor PurityGate {
    private var opened = false
    private var waiter: CheckedContinuation<Void, Never>?

    func wait() async {
        guard !opened else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func open() {
        opened = true
        waiter?.resume()
        waiter = nil
    }
}

private struct Reply {
    let text: String
    let code: Int
    let length: Int?
    init(_ text: String, _ code: Int = 200, length: Int? = nil) {
        self.text = text
        self.code = code
        self.length = length
    }
}

private final class PurityStub: URLProtocol, @unchecked Sendable {
    struct Plan {
        var requests: [URLRequest] = []
        var pending: [String: PurityStub] = [:]
        var stopped = 0
        var reply: (String) -> Reply? = { _ in nil }
    }

    static let plan = PurityBox(Plan())
    static func prepare(_ reply: @escaping (String) -> Reply? = { _ in nil }) {
        plan.update { $0 = Plan(reply: reply) }
    }
    static func release(_ host: String, _ response: Reply) {
        let stub = plan.update { $0.pending.removeValue(forKey: host) }
        stub?.send(response)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        let response = Self.plan.update { state -> Reply? in
            state.requests.append(request)
            let reply = state.reply(host)
            if reply == nil { state.pending[host] = self }
            return reply
        }
        if let response { send(response) }
    }

    override func stopLoading() {
        let host = request.url?.host ?? ""
        Self.plan.update {
            if $0.pending[host] === self {
                $0.pending.removeValue(forKey: host)
                $0.stopped += 1
            }
        }
    }

    private func send(_ reply: Reply) {
        guard let url = request.url else { return }
        if reply.code == 0 {
            let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                                userInfo: [NSLocalizedDescriptionKey: url.absoluteString])
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let headers = reply.length.map { ["Content-Length": String($0)] } ?? [:]
        let response = HTTPURLResponse(url: url, statusCode: reply.code, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = Data(reply.text.utf8)
        client?.urlProtocol(self, didLoad: data.prefix(65536))
        if data.count > 65536 { client?.urlProtocol(self, didLoad: data.dropFirst(65536)) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func trace(_ ip: String = v4) -> String { "fl=test\r\nip=\(ip)\r\nloc=JP\r\nwarp=off\r\n" }

private func lookup(_ ip: String = v4, code: String = "", missing: String? = nil) -> String {
    var flags: [String: Any] = ["proxy": false, "vpn": false, "tor": false, "hosting": false, "compromised": false,
                                "risk": 100, "confidence": 0, "scraper": true, "anonymous": true]
    if let missing {
        for key in ["proxy", "vpn", "tor", "hosting", "compromised"] { flags[key] = true }
        flags.removeValue(forKey: missing)
    }
    let entry: [String: Any] = ["detections": flags, "network": ["type": "Business"],
                                "location": ["country_code": code, "region_name": " Test region ", "city_name": " Test city "]]
    let json: [String: Any] = ["status": "ok", ip: entry]
    return String(decoding: try! JSONSerialization.data(withJSONObject: json), as: UTF8.self)
}

private func expectSoon(_ message: String, _ condition: () -> Bool) async {
    for _ in 0..<400 {
        if condition() { break }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    XCTAssertTrue(condition(), message)
}

extension QuotaTests {
    func testPurityTransport() async throws {
        let client = PurityClient(protocolClasses: [PurityStub.self])
        defer { PurityStub.prepare() }
        try await requestFlow(client)
        try await responses(client)
        try await places(client)
        try await failures(client)
        try await cancellations(client)
        try await deadlines(client)
    }

    private func requestFlow(_ client: PurityClient) async throws {
        let now = PurityBox(Date())
        let events = PurityBox(0)
        let service = PurityService(client: client, keyStore: MemoryPurityKeyStore(), clock: { now.snapshot })
        service.onProgress = { events.update { $0 += 1 } }
        PurityStub.prepare()
        service.network(false)
        service.network(true)
        service.networkChanged()
        XCTAssertTrue(PurityStub.plan.snapshot.requests.isEmpty && service.state == .idle)
        XCTAssertNil(service.progress)
        let pending = Task { await service.check() }
        await expectSoon("six concurrent GETs") { PurityStub.plan.snapshot.pending.count == 6 }
        await service.check()
        let requests = PurityStub.plan.snapshot.requests
        XCTAssertEqual(requests.count, 6)
        XCTAssertEqual(Set(requests.compactMap { $0.url?.host }), Set(hosts))
        XCTAssertTrue(requests.allSatisfy {
            $0.httpMethod == "GET" && $0.url?.scheme == "https" && $0.url?.path == "/cdn-cgi/trace" &&
            $0.url?.query == nil && $0.value(forHTTPHeaderField: "User-Agent") == PurityClient.userAgent
        })
        XCTAssertEqual(service.progress?.map(\.name), names)
        XCTAssertEqual(service.progress?.map(\.state), Array(repeating: PurityStepState.waiting, count: 6))
        var finished = Set<Int>()
        for i in [3, 4, 1, 0, 5, 2] {
            PurityStub.release(hosts[i], i == 4 ? Reply("", 0) : Reply(trace(i == 1 ? "8.8.8.8" : v4)))
            finished.insert(i)
            await expectSoon("site \(i) updates once") { events.snapshot == finished.count }
            let steps = service.progress ?? []
            XCTAssertEqual(steps.count, 6)
            for (index, step) in steps.enumerated() {
                let expected: PurityStepState = !finished.contains(index) ? .waiting : (index == 4 ? .silent : .answered)
                XCTAssertEqual(step.state, expected)
                XCTAssertEqual((step.latencyMs ?? -1) >= 0 && step.countryCode == "JP", expected == .answered)
            }
            XCTAssertTrue(service.result == nil && service.busy && service.state == .checking)
            XCTAssertFalse(String(describing: steps).contains(v4) || String(describing: steps).contains("8.8.8.8"))
            XCTAssertEqual(PurityText.checkingTitle(steps), finished.count == 6 ? "正在查询线路标记" : "正在检测")
        }
        await expectSoon("lookup follows every trace") { PurityStub.plan.snapshot.pending[lookupHost] != nil }
        let query = PurityStub.plan.snapshot.requests.last
        XCTAssertEqual(query?.url?.absoluteString, "https://proxycheck.io/v3/\(v4)?ver=24-June-2026&tag=0")
        XCTAssertEqual(query?.value(forHTTPHeaderField: "User-Agent"), PurityClient.userAgent)
        XCTAssertEqual(query?.httpMethod, "GET")
        PurityStub.release(lookupHost, Reply(lookup()))
        await pending.value
        XCTAssertEqual(events.snapshot, 6)
        XCTAssertTrue(service.progress == nil && !service.busy && !service.resultIsPrevious && service.result?.exitCount == 2)
        XCTAssertEqual(PurityStub.plan.snapshot.requests.count, 7)
        now.update { $0.addTimeInterval(14) }
        await service.check()
        XCTAssertEqual(PurityStub.plan.snapshot.requests.count, 7)
        now.update { $0.addTimeInterval(1) }
        PurityStub.prepare { Reply($0 == lookupHost ? lookup(code: "jp") : trace()) }
        await service.check()
        XCTAssertEqual(PurityStub.plan.snapshot.requests.count, 7)
        let r = service.result
        XCTAssertTrue(r?.score == 88 && r?.grade == .a && r?.maskedIp == "93.184.*.*")
        XCTAssertTrue(r?.country == "日本" && r?.supported == true && r?.warp == false && r?.lineType == "商业宽带")
        XCTAssertEqual(r?.sites.map(\.name), names)
        XCTAssertTrue(r?.sites.allSatisfy { $0.status == "一致" && ($0.latencyMs ?? -1) >= 0 && $0.country == "日本" } == true)
        XCTAssertTrue(r?.mainExitCountryMatchesProxy == true && r?.region == "Test region" && r?.city == "Test city")
        service.network(false)
        now.update { $0.addTimeInterval(60) }
        await service.check()
        XCTAssertTrue(service.state == .offline && service.resultIsPrevious)
        service.network(true)
        XCTAssertTrue(service.resultIsPrevious && PurityStub.plan.snapshot.requests.count == 7)
    }

    private func responses(_ client: PurityClient) async throws {
        let traces = ["ip=\(v6)", trace(), "ip=2606:4700:4700:0:0:0:0:1111\nloc=HK\nwarp=plus", trace(), "ip=127.0.0.1", "bad"]
        let events = PurityBox(0)
        PurityStub.prepare { host in
            guard let i = hosts.firstIndex(of: host) else { return Reply(lookup("2606:4700:4700:0000:0000:0000:0000:1111", code: "us")) }
            return i == 0 ? nil : Reply(traces[i], 201)
        }
        let pending = Task { try await client.check(apiKey: " fake+& ", progress: { _ in events.update { $0 += 1 } }) }
        await expectSoon("first configured site finishes last") { events.snapshot == 5 && PurityStub.plan.snapshot.pending.count == 1 }
        PurityStub.release(hosts[0], Reply(traces[0], 201))
        let (_, r) = try await pending.value
        XCTAssertEqual(PurityStub.plan.snapshot.requests.last?.url?.absoluteString, "https://proxycheck.io/v3/\(v6)?ver=24-June-2026&tag=0&key=fake%2B%26")
        XCTAssertTrue(r?.ip == v6 && r?.maskedIp == "2606:4700:*" && r?.exitCount == 2 && r?.score == 74)
        XCTAssertTrue(r?.countryCode == "US" && r?.country == "美国" && r?.warp == false && r?.mainExitCountryMatchesProxy == false)
        XCTAssertEqual(r?.sites.map(\.status), ["一致", "出口不同", "不支持地区", "出口不同", "无响应", "无响应"])
        XCTAssertEqual(r?.sites.map(\.sameExit), [true, false, true, false, nil, nil])
        XCTAssertEqual(r.map(PurityText.siteSummary), "2 个一致，2 个无响应")
        let cases: [(String, Bool?)] = [("oFf", false), ("on", true), ("plus", true), ("", nil)]
        for (warp, enabled) in cases {
            PurityStub.prepare { host in
                if host == lookupHost { return Reply(lookup()) }
                if host == hosts[0] { return Reply("ip=8.8.8.8") }
                if host == hosts[1] { return Reply("ip=\(v6)\nloc=hk\nwarp=\(warp)") }
                return Reply("ip=\(v4)\nloc=DE" + (warp.isEmpty ? "" : "\nwarp=on"))
            }
            let (_, majority) = try await client.check(apiKey: nil)
            XCTAssertTrue(majority?.ip == v4 && majority?.exitCount == 3 && majority?.countryCode == "HK" && majority?.supported == false)
            XCTAssertTrue(majority?.proxyCountryCode == nil && majority?.mainExitCountryMatchesProxy == false)
            XCTAssertEqual(majority?.warp, enabled)
            XCTAssertEqual(majority?.score, enabled == true ? 10 : 16)
        }
        PurityStub.prepare { Reply($0 == lookupHost ? lookup(code: "ZZ") : "ip=\(v4)\nloc=XX") }
        let (_, unknown) = try await client.check(apiKey: nil)
        XCTAssertTrue(unknown?.score == 88 && unknown?.country == "未知" && unknown?.supported == nil && unknown?.warp == nil)
        PurityStub.prepare { host in
            let errors = [Reply(trace(), 302), Reply(trace(), 500), Reply(trace().padding(toLength: 65537, withPad: " ", startingAt: 0)),
                          Reply(trace("fe80::1")), Reply(trace("192.168.1.1")), Reply("", 0)]
            return hosts.firstIndex(of: host).map { errors[$0] } ?? Reply(lookup())
        }
        let (state, empty) = try await client.check(apiKey: nil)
        XCTAssertEqual(PurityStub.plan.snapshot.requests.count, 6)
        XCTAssertTrue(state == .ready && empty?.score == 20 && empty?.grade == .f && empty?.ip == nil && empty?.exitCount == 0)
        XCTAssertEqual(empty?.sites.map(\.status), Array(repeating: "无响应", count: 6))
        XCTAssertEqual(empty.map(PurityText.resultDetail), "出口无响应，请检查网络或节点")
    }

    private func failures(_ client: PurityClient) async throws {
        for flag in ["proxy", "vpn", "hosting", "tor", "compromised"] {
            PurityStub.prepare { Reply($0 == lookupHost ? lookup(missing: flag) : trace()) }
            let (state, r) = try await client.check(apiKey: nil)
            XCTAssertTrue(state == .ready && r?.score == nil && r?.grade == .unknown && r?.deductions.isEmpty == true, flag)
            XCTAssertTrue(r?.sites.count == 6 && r?.countryCode == "JP" && r?.warp == false)
        }
        let invalid = #"{"status":"ok","93.184.216.34":{"detections":{"proxy":0,"vpn":"false","tor":true,"hosting":false,"compromised":false}}}"#
        let parsed = PurityParser.parseProxyCheck(requestedIp: v4, statusCode: 200, body: Data(invalid.utf8), checkedAt: Date())
        XCTAssertTrue(parsed.result?.tor == true && parsed.result?.proxy == nil && parsed.result?.vpn == nil && parsed.result?.score == nil)
        let key = "fake-private-query"
        let cases: [(Int, String, PurityState)] = [
            (403, "using a proxy server", .needsKey), (429, "Free queries exhausted", .quotaExhausted),
            (429, "per second", .rateLimited), (401, "invalid API key", .invalidKey), (403, "denied", .denied),
            (0, "exception", .failed), (200, "wrong-ip", .failed), (302, "redirect", .failed),
            (200, "oversize", .failed), (200, "length", .failed), (400, "bad", .failed), (200, "broken", .failed)
        ]
        for (status, message, expected) in cases {
            PurityStub.prepare { host in
                if host != lookupHost { return Reply(trace().replacingOccurrences(of: "off", with: "plus")) }
                switch message {
                case "wrong-ip": return Reply(lookup("1.1.1.1"))
                case "redirect": return Reply(lookup(), 302)
                case "oversize": return Reply(lookup() + String(repeating: " ", count: 65537))
                case "length": return Reply(lookup(), length: 65537)
                case "bad": return Reply(#"{"status":"error"}"#, 400)
                case "broken": return Reply("bad JSON")
                default: return Reply(#"{"status":"denied","message":"\#(message) https://proxycheck.io/v3/\#(v4)?key=\#(key)"}"#, status)
                }
            }
            let service = PurityService(client: client, keyStore: MemoryPurityKeyStore(initialKey: key))
            await service.check()
            let r = service.result
            XCTAssertEqual(service.state, expected, message)
            XCTAssertTrue(!service.resultIsPrevious && r?.score == nil && r?.grade == .unknown && r?.sites.count == 6, message)
            XCTAssertTrue(r?.countryCode == "JP" && r?.warp == true && r?.lineType == "没查到")
            XCTAssertEqual(service.statusTitle, "无法判断")
            XCTAssertTrue(service.statusDetail.contains(PurityText.title(expected)))
            let error = service.statusTitle + service.statusDetail
            XCTAssertFalse(error.contains(key) || error.contains("https://") || error.contains(v4))
            XCTAssertNil(service.progress)
        }
    }

    private func cancellations(_ client: PurityClient) async throws {
        for change in ["save", "clear", "offline", "wake", "cancel", "stop"] {
            PurityStub.prepare()
            let service = PurityService(client: client, keyStore: MemoryPurityKeyStore(initialKey: "old-fake"))
            let run = Task { await service.check() }
            await expectSoon("cancellable traces") { PurityStub.plan.snapshot.pending.count == 6 }
            switch change {
            case "save": try await service.saveKey("new-fake")
            case "clear": try await service.clearKey()
            case "offline": service.network(false)
            case "wake": service.networkChanged()
            case "stop": service.stop()
            default: run.cancel()
            }
            await run.value
            await expectSoon("stopLoading called on every request") { PurityStub.plan.snapshot.stopped == 6 }
            XCTAssertTrue(!service.busy && service.state != .checking && service.result == nil && service.progress == nil)
            XCTAssertEqual(PurityStub.plan.snapshot.requests.count, 6)
            if change == "save" || change == "clear" {
                XCTAssertEqual(service.retryAfter, 0)
                XCTAssertEqual(service.hasKey, change == "save")
            }
        }
        for atLookup in [false, true] {
            PurityStub.prepare { host in atLookup && host != lookupHost ? Reply(trace()) : nil }
            let token = AntigravityCancelToken()
            let events = PurityBox(0)
            let run = Task {
                try await client.check(apiKey: "fake-cancel", cancelToken: token, progress: { _ in events.update { $0 += 1 } })
            }
            await expectSoon("client requests pending") { PurityStub.plan.snapshot.pending.count == (atLookup ? 1 : 6) }
            token.cancel()
            do {
                _ = try await run.value
                XCTAssertTrue(false, "caller cancellation must throw")
            } catch {
                XCTAssertTrue(error is CancellationError)
                XCTAssertFalse(String(reflecting: error).contains("fake-cancel") || String(reflecting: error).contains("https://"))
            }
            XCTAssertEqual(events.snapshot, atLookup ? 6 : 0)
            await expectSoon("client really stopped") { PurityStub.plan.snapshot.stopped == (atLookup ? 1 : 6) }
        }
    }

    private func deadlines(_ client: PurityClient) async throws {
        PurityStub.prepare()
        let (timeout, none) = try await client.check(apiKey: nil, timeout: 0.15)
        XCTAssertTrue(timeout == .failed && none == nil)
        let exact = trace() + String(repeating: " ", count: 65536 - trace().utf8.count)
        PurityStub.prepare { host in
            if host == hosts[0] { return nil }
            return Reply(host == lookupHost ? lookup() : exact)
        }
        let start = Date()
        let (_, partial) = try await client.check(apiKey: nil)
        XCTAssertTrue((4.8..<8).contains(Date().timeIntervalSince(start)), "five-second site timeout")
        XCTAssertTrue(partial?.score == 88 && partial?.sites.first?.status == "无响应")
        XCTAssertTrue(partial?.sites.dropFirst().allSatisfy { $0.status == "一致" } == true)
        PurityStub.prepare()
        let began = Date()
        let run = Task { try await client.check(apiKey: nil) }
        await expectSoon("start shared budget") { PurityStub.plan.snapshot.pending.count == 6 }
        try await Task.sleep(nanoseconds: 3_000_000_000)
        for host in hosts { PurityStub.release(host, Reply(trace())) }
        await expectSoon("lookup uses remaining time") { PurityStub.plan.snapshot.pending[lookupHost] != nil }
        let (state, retained) = try await run.value
        XCTAssertTrue((19.5..<22.5).contains(Date().timeIntervalSince(began)), "20 seconds includes trace time")
        XCTAssertTrue(state == .failed && retained?.score == nil && retained?.sites.count == 6 && retained?.countryCode == "JP")
        await expectSoon("deadline cancels lookup") { PurityStub.plan.snapshot.stopped == 1 }
    }

    func testPurityLateProgressAndResults() async throws {
        for end in ["save", "clear", "offline", "change", "cancel", "stop", "failure"] {
            let reports = PurityBox<[PurityService.ProgressHandler]>([])
            let events = PurityBox(0)
            let release = PurityGate()
            let next = PurityGate()
            let now = PurityBox(Date())
            let old = sample()
            let service = PurityService(progressChecker: { _, _, at, report in
                let n = reports.update { list -> Int in
                    list.append(report)
                    return list.count
                }
                if n == 1 { return (.ready, old) }
                // Ignore cancellation on purpose. Only the current request may publish updates.
                if n == 2 {
                    await release.wait()
                    if end == "failure" { throw URLError(.badServerResponse) }
                    return (.failed, sample(vpn: true))
                }
                await next.wait()
                return (.ready, PurityResult(ip: v6, checkedAt: at, proxy: false, vpn: false, tor: false, hosting: false, compromised: false))
            }, keyStore: MemoryPurityKeyStore(), clock: { now.snapshot })
            service.onProgress = { events.update { $0 += 1 } }
            await service.check()
            now.update { $0.addTimeInterval(60) }
            let run = Task { await service.check() }
            await expectSoon("second check") { reports.snapshot.count == 2 }
            let step = PurityStep(name: names[2], state: .answered, latencyMs: 7, countryCode: "JP")
            reports.snapshot[0](step)
            XCTAssertTrue(service.progress?.allSatisfy { $0.state == .waiting } == true && events.snapshot == 0)
            reports.snapshot[1](step)
            XCTAssertTrue(service.progress?[2] == step && service.result == old && service.resultIsPrevious && events.snapshot == 1)
            switch end {
            case "save": try await service.saveKey("fake")
            case "clear": try await service.clearKey()
            case "offline": service.network(false)
            case "change": service.networkChanged()
            case "stop": service.stop()
            case "cancel": service.cancel()
            default:
                await release.open()
                await run.value
            }
            XCTAssertTrue(service.progress == nil && !service.busy && service.result == old, end)
            let late = PurityStep(name: names[3], state: .answered, latencyMs: 8, countryCode: "US")
            reports.snapshot[1](late)
            XCTAssertTrue(service.progress == nil && events.snapshot == 1)
            if end == "save" || end == "clear" {
                XCTAssertTrue(!service.resultIsPrevious && service.state == .ready)
            } else {
                XCTAssertTrue(service.resultIsPrevious)
            }
            if end == "change" || end == "cancel" {
                now.update { $0.addTimeInterval(60) }
                let fresh = Task { await service.check() }
                await expectSoon("replacement started") { reports.snapshot.count == 3 }
                reports.snapshot[1](late)
                XCTAssertTrue(service.progress?.allSatisfy { $0.state == .waiting } == true && events.snapshot == 1)
                if end == "change" {
                    await release.open()
                    await run.value
                    XCTAssertTrue(service.busy && service.progress?.allSatisfy { $0.state == .waiting } == true)
                }
                await next.open()
                await fresh.value
            }
            await release.open()
            await run.value
            if end == "change" || end == "cancel" {
                XCTAssertTrue(service.state == .ready && service.progress == nil && !service.resultIsPrevious)
                XCTAssertTrue(service.result?.ip == v6 && service.result?.score == 88)
            }
        }
    }
}

extension QuotaTests {
    func purityScoreFixture() throws -> [String: Any] {
        let url = Bundle.module.url(forResource: "purity-score-cases", withExtension: "json", subdirectory: "Fixtures")!
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }
    func testPurityScoreCases() throws {
        let cases = try purityScoreFixture()["cases"] as! [[String: Any]]
        XCTAssertTrue(HostingNetworks.contains(24940))
        XCTAssertFalse(HostingNetworks.contains(7922))
        XCTAssertTrue(HostingNetworks.read(Data(repeating: 0, count: 50)).isEmpty)
        for c in cases {
            let name = c["name"] as! String
            let entry: [String: Any] = ["status": "ok", v4: c["entry"]!]
            let body = try JSONSerialization.data(withJSONObject: entry)
            let parsed = PurityParser.parseProxyCheck(requestedIp: v4, statusCode: 200, body: body, checkedAt: Date())
            XCTAssertEqual(parsed.state, .ready, name)
            var r = parsed.result!
            r.exitCount = c["exitCount"] as! Int
            r.warp = c["warp"] as? Bool
            let silent = c["silentSites"] as! Int
            r.sites = (0..<6).map { site($0 < silent ? "-" : "S") }
            let e = c["expected"] as! [String: Any]
            XCTAssertEqual(r.score, e["score"] as? Int, name)
            XCTAssertEqual(PurityText.gradeTitle(r.grade), e["grade"] as? String ?? "无法判断", name)
            XCTAssertEqual(r.datacenter, e["datacenter"] as! Bool, name)
            XCTAssertEqual(r.deductions.map(\.points), e["deductions"] as! [Int], name)
            XCTAssertEqual(r.cap?.max, e["cap"] as? Int, name)
            if let score = r.score, r.exitCount > 0 {
                let text = PurityText.resultDetail(r), spoken = PurityText.resultSpoken(r)
                if let cap = r.cap {
                    XCTAssertEqual(score, cap.max)
                    XCTAssertTrue(text.contains("（最高 \(cap.max)）") && spoken.contains("最高 \(cap.max) 分"), name)
                } else { XCTAssertFalse(text.contains("最高") || spoken.contains("最高"), name) }
                XCTAssertEqual(r.datacenter, PurityText.line(r).contains("机房"), name)
                if silent > 0 { XCTAssertTrue(text.hasPrefix("有 \(silent) 个网站没响应"), name) }
            }
        }
    }
    func testPurityComparisonAndRedaction() {
        let list = PurityComparison()
        let epoch = list.epoch
        func result(_ ip: String, _ vpn: Bool = false) -> PurityResult {
            PurityResult(ip: ip, checkedAt: Date(), proxyCountryCode: "JP", region: "区 \(ip)", city: "城 [\(ip)]:80",
                         provider: "线路：\(ip)", networkType: "Residential", proxy: false, vpn: vpn, tor: false,
                         hosting: false, compromised: false, sites: [site("S"), site("-")])
        }
        let r = result(v6)
        XCTAssertFalse(r.provider?.contains(v6) == true || r.city?.contains(v6) == true || r.region?.contains(v6) == true)
        XCTAssertEqual(PurityText.external("线路 ::ffff:93.184.216.34", ip: v4), "线路")
        XCTAssertTrue(list.record(r))
        let id = list.items[0].id
        XCTAssertTrue(list.rename(id, name: "  测试\n  \u{202E}节点  "))
        XCTAssertEqual(list.items[0].displayName, "测试 节点")
        XCTAssertTrue(list.record(result("2606:4700:4700:0:0:0:0:1111")))
        XCTAssertEqual(list.items.map(\.id), [id])
        XCTAssertTrue(list.items[0].hasCustomName)
        XCTAssertTrue(list.record(result(v4, true)))
        XCTAssertTrue(list.items[0].isCleanest)
        XCTAssertTrue(list.rename(id, name: "A " + v4))
        XCTAssertEqual(list.items[0].customName, "A")
        XCTAssertFalse(String(describing: list.items).contains(v4))
        XCTAssertFalse(String(describing: list.items).contains(v6))
        XCTAssertEqual(PurityComparison.cleanCustomName(String(repeating: "👩‍💻", count: 18))?.count, 16)
        XCTAssertEqual(PurityComparison.medianLatency([site("S"), site("-"), PuritySite(name: "", latencyMs: 11, countryCode: nil, status: .different, sameExit: false)]), 11)
        for n in 1...5 { list.record(result("192.0.2.\(n)")) }
        XCTAssertEqual(list.items.count, 5)
        XCTAssertFalse(list.remove(id))
        XCTAssertTrue(list.remove(list.items[0].id))
        list.clear()
        XCTAssertFalse(list.record(r, expectedEpoch: epoch))
        XCTAssertTrue(list.items.isEmpty)
    }
    func testEveryAddressLeavesNamesAndPlaces() {
        let cases = [
            ("出口 203.0.113.9", "出口"), ("203.0.113.9:8080 家里", ":8080 家里"), ("家203.0.113.9.", "家 ."),
            ("JP2001:db8::1备用", "JP 备用"), ("家 ::ffff:203.0.113.9", "家"), ("线 2001:0DB8:0:0:0:0:0:1 路", "线 路"),
            ("家203.0.\u{200B}113.9", "家"),
            // Times, versions and dates are no addresses.
            ("家里 12:30", "家里 12:30"), ("12:30:45 备用", "12:30:45 备用"), ("版本 1.2", "版本 1.2"), ("v1.2.3", "v1.2.3"),
            ("2026.12.28.1 版", "2026.12.28.1 版"), ("1.2.3.4.5 版", "1.2.3.4.5 版"), ("999.1.1.1 版", "999.1.1.1 版"),
            ("Foo::Bar", "Foo::Bar"), ("家里::备用", "家里::备用"), ("a.b.c", "a.b.c")
        ]
        for (text, expected) in cases {
            XCTAssertEqual(PurityText.external(text, ip: nil), expected, text)
            if expected.count <= 16 { XCTAssertEqual(PurityComparison.cleanCustomName(text), expected, text) }
        }
        // Cut to 16 characters only afterwards, so no front half of an address is left.
        XCTAssertEqual(PurityComparison.cleanCustomName("一二三四五六七八九十203.0.113.9"), "一二三四五六七八九十")
        XCTAssertNil(PurityComparison.cleanCustomName(String(repeating: "203.0.113.9 ", count: 100_000) + "家"))
        XCTAssertNil(PurityText.external(String(repeating: "2001:db8::1 ", count: 100_000), ip: nil))

        // The name of one line may hold the exit of another that is checked only later, or again after it was removed.
        let list = PurityComparison()
        func line(_ ip: String) -> PurityResult {
            PurityResult(ip: ip, checkedAt: Date(), proxyCountryCode: "JP", region: "区 198.51.100.7", city: "城 2001:db8::7", provider: "线 198.51.100.8")
        }
        XCTAssertTrue(list.record(line("203.0.113.1")))
        let id = list.items[0].id
        XCTAssertTrue(list.rename(id, name: "家 203.0.113.2"))
        XCTAssertTrue(list.record(line("203.0.113.2")))
        XCTAssertEqual(list.items.first { $0.id == id }?.customName, "家")
        XCTAssertTrue(list.remove(id))
        XCTAssertTrue(list.record(line("203.0.113.1")))
        let shown = String(describing: list.items)
        XCTAssertFalse(shown.contains("203.0.113") || shown.contains("198.51.100") || shown.contains("db8"))
    }
}
