import CryptoKit
import Foundation
import XCTest
@testable import MeterCore

extension QuotaTests {
    func testUpdateCSharpFixtures() throws {
        let file = Bundle.module.url(forResource: "update-mac-cases", withExtension: "json", subdirectory: "Fixtures")!
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let keys = ["primary": cases["publicKey"] as! String]
        func data(_ name: String) throws -> Data { try JSONSerialization.data(withJSONObject: cases[name]!) }
        let valid = try data("valid")
        let release = try UpdateManifest.verify(valid, keys: keys)
        XCTAssertEqual(release.build, 42)
        XCTAssertEqual(release.version, "1.2.3")
        XCTAssertEqual(release.notes, "模拟更新：第一行。\n第二行")
        XCTAssertEqual(release.releasePageURL.absoluteString, UpdateManifest.page + "mac-v1.2.3")
        XCTAssertTrue(abs(release.publishedAt.timeIntervalSince1970 - 1_767_225_600.1234567) < 0.001)
        for name in ["tampered", "windows", "wrongKey"] {
            let invalid = try data(name)
            XCTAssertNil(try? UpdateManifest.verify(invalid, keys: keys), name)
        }
        XCTAssertNil(try? UpdateManifest.verify(valid))
        XCTAssertEqual(Set(UpdateManifest.keys.keys), Set(["primary", "backup"]))
        let trusted = try UpdateManifest.keys.values.map {
            try P256.Signing.PublicKey(derRepresentation: Data(base64Encoded: $0)!).rawRepresentation
        }
        XCTAssertEqual(Set(trusted).count, 2)
        let limit = valid + Data(repeating: 32, count: 65536 - valid.count)
        let atLimit = try UpdateManifest.verify(limit, keys: keys)
        XCTAssertEqual(atLimit, release)
        XCTAssertNil(try? UpdateManifest.verify(limit + Data([32]), keys: keys))
    }

    func testUpdateSignedSchemaAndURLs() throws {
        // Fresh in-memory signer so malformed payloads reach validation after a good signature.
        let key = P256.Signing.PrivateKey()
        let keys = ["backup": key.publicKey.derRepresentation.base64EncodedString()]
        let original = #"{"schemaVersion":1,"platform":"mac","channel":"beta","version":"1.2.3","build":42,"publishedAt":"2026-01-01T00:00:00Z","notes":"ok\r\n\t","releasePageUrl":"https://github.com/simpleson-bot/looppix-meter/releases/tag/v1.2.3"}"#
        func sign(_ json: String) throws -> String {
            let bytes = Data(json.utf8)
            let raw = try key.signature(for: bytes).rawRepresentation
            return #"{"keyId":"backup","payload":"\#(bytes.base64EncodedString())","signature":"\#(raw.base64EncodedString())"}"#
        }
        let outer = try sign(original)
        let valid = try UpdateManifest.verify(Data(outer.utf8), keys: keys)
        XCTAssertEqual(valid.build, 42)
        for (from, to) in [
            ("{", #"{"x":1,"#), ("{", #"{"\u006beyId":"backup","#),
            (#""keyId":"backup","#, ""), (#""backup""#, "false"),
            (#""signature":""#, #""signature":"AAAA"#), (#""payload":""#, #""payload":"!"#)
        ] {
            let changed = outer.replacingOccurrences(of: from, with: to)
            XCTAssertTrue(outer != changed)
            XCTAssertNil(try? UpdateManifest.verify(Data(changed.utf8), keys: keys))
        }
        func reject(_ from: String, _ to: String) throws {
            let changed = original.replacingOccurrences(of: from, with: to)
            XCTAssertTrue(original != changed)
            let signed = try sign(changed)
            XCTAssertNil(try? UpdateManifest.verify(Data(signed.utf8), keys: keys), to)
        }
        try reject("{", #"{"x64":{},"#)
        try reject("{", #"{"\u0062uild":42,"#)
        try reject("}", ",}")
        try reject("}", "}{}")
        try reject(#""platform":"mac","#, "")
        try reject(#""mac""#, "null")
        try reject(#""beta""#, "{}")
        try reject("beta", "stable")
        try reject(#""mac""#, #""windows""#)
        try reject("Version\":1", "Version\":2")
        for value in ["0", "-1", "1.0", "1e0", "01", "2147483648", "true", "null", "[]", #""42""#] {
            try reject("42", value)
        }
        for value in ["1.2", "1.2.3.4", "1..3", "+1.2.3", "１.2.3", "1.2.a", "1.2.2147483648"] {
            try reject("1.2.3", value)
        }
        for value in ["", " ", #"\t\n"#, #"a\u0000"#, #"a\u007f"#, #"a\u0085"#] {
            try reject(#"ok\r\n\t"#, value)
        }
        for value in ["", "now", "2026-02-30T00:00:00Z", "2026-01-01", "2026-01-01T00:00:00"] {
            try reject("2026-01-01T00:00:00Z", value)
        }
        for value in ["", ".", "..", "a..b", "a/b", "a/../b", "a?x", "abc#x", "a\\u005cb", "%2f", "%252F", "%2E%2e", "a%5Cb"] {
            try reject("v1.2.3", value)
        }
        for value in ["http://github.com", "https://github.com:443", "https://github.com:80",
                      "https://me@github.com", "https://github.com.evil", "https://release-assets.githubusercontent.com"] {
            try reject("https://github.com", value)
        }
        try reject("simpleson-bot", "another")
        try reject("/tag/", "/download/")
    }
}

private final class UpdateStub: URLProtocol, @unchecked Sendable {
    // One transport test owns the plan. Callbacks may arrive from a URLSession queue.
    final class Plan: @unchecked Sendable {
        private let lock = NSLock()
        private var mode = ""
        private var started = false
        private var stopped = false

        func prepare(_ value: String) {
            lock.withLock { mode = value; started = false; stopped = false }
        }
        func begin() -> String { lock.withLock { started = true; return mode } }
        func end() { lock.withLock { if mode == "hold" { stopped = true } } }
        var didStart: Bool { lock.withLock { started } }
        var didStop: Bool { lock.withLock { stopped } }
    }
    static let plan = Plan()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { Self.plan.end() }
    override func startLoading() {
        let mode = Self.plan.begin()
        if mode == "hold" { return }
        if mode == "timeout" {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let headers = mode == "length" ? ["Content-Length": "65537"] : [:]
        let response = HTTPURLResponse(url: request.url!, statusCode: Int(mode) ?? 200,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if mode == "limit" || mode == "overflow" {
            client?.urlProtocol(self, didLoad: Data(repeating: 1, count: 65536))
            if mode == "overflow" { client?.urlProtocol(self, didLoad: Data([2])) }
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension QuotaTests {
    func testUpdateRequests() async throws {
        let config = UpdateClient.configuration()
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.urlCredentialStorage)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
        XCTAssertEqual(config.timeoutIntervalForRequest, 20)
        XCTAssertEqual(config.timeoutIntervalForResource, 20)
        XCTAssertEqual(UpdateClient.source.absoluteString, "https://github.com/simpleson-bot/looppix-meter/releases/download/update-channel/update-mac-v1.json")
        var redirects = UpdateRedirects()
        var request = try UpdateClient.request(UpdateClient.source)
        for code in [301, 302, 303, 307, 308] {
            var proposed = URLRequest(url: URL(string: "https://release-assets.githubusercontent.com/path?x=1")!)
            proposed.setValue("fake", forHTTPHeaderField: "Cookie")
            proposed.setValue("fake", forHTTPHeaderField: "Authorization")
            request = try redirects.follow(status: code, proposed: proposed)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "LooppixMeter")
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        }
        XCTAssertNil(try? redirects.follow(status: 302, proposed: request))
        var invalid = UpdateRedirects()
        XCTAssertNil(try? invalid.follow(status: 305, proposed: request))
        for target in ["http://github.com", "https://github.com.evil", "https://github.com:444/",
                       "https://example.com@github.com/", "https://github.com@example.com/", "file:///tmp"] {
            var chain = UpdateRedirects()
            _ = try chain.follow(status: 302, proposed: request)
            let unsafe = URLRequest(url: URL(string: target)!)
            XCTAssertNil(try? chain.follow(status: 302, proposed: unsafe))
        }

        config.protocolClasses = [UpdateStub.self]
        let plan = UpdateStub.plan
        plan.prepare("limit")
        let body = try await UpdateClient.fetch(configuration: config)
        XCTAssertEqual(body.count, 65536)
        let failures: [(String, UpdateError)] = [
            ("length", .oversized), ("overflow", .oversized), ("404", .missing), ("500", .server), ("timeout", .timeout)
        ]
        for (mode, expected) in failures {
            plan.prepare(mode)
            do {
                _ = try await UpdateClient.fetch(configuration: config)
                XCTAssertTrue(false, mode)
            } catch {
                XCTAssertEqual(error as? UpdateError, expected, mode)
            }
        }
        plan.prepare("hold")
        let task = Task { try await UpdateClient.fetch(configuration: config) }
        for _ in 0..<200 where !plan.didStart { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(plan.didStart)
        task.cancel()
        let value = try? await task.value
        XCTAssertNil(value)
        for _ in 0..<200 where !plan.didStop { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(plan.didStop)
    }
}

@MainActor private final class UpdateHarness: UpdateSettings {
    var autoCheckUpdates = true
    var skippedUpdateBuild = 0
    var time = Date(timeIntervalSince1970: 1_767_225_600)
    var calls = 0
    var next = 42
    var failure: UpdateError?
    var hold = false
    var pending: CheckedContinuation<UpdateRelease, Never>?
    var returnedCancelled = false

    func release(_ build: Int) -> UpdateRelease {
        UpdateRelease(version: "1.2.3", build: build, publishedAt: time, notes: "模拟",
                      releasePageURL: URL(string: UpdateManifest.page + "v1.2.3")!)
    }

    func service(version: String? = "1.2.2", build: Int? = 41, preview: Bool = false) -> UpdateService {
        UpdateService(version: version, build: build, settings: self, preview: preview, now: { self.time }) {
            self.calls += 1
            if self.hold {
                self.hold = false
                let result: UpdateRelease = await withCheckedContinuation { self.pending = $0 }
                self.returnedCancelled = Task.isCancelled
                return result
            }
            if let failure = self.failure { throw failure }
            return self.release(self.next)
        }
    }

    func wait(_ ready: @MainActor () -> Bool) async {
        for _ in 0..<1000 {
            if ready() { return }
            await Task.yield()
        }
        XCTAssertTrue(ready(), "Update service did not reach expected state")
    }
}

extension QuotaTests {
    @MainActor func testUpdateDisabledAndPreview() async {
        let fake = UpdateHarness()
        let invalid: [(String?, Int?)] = [(nil, 1), ("1", 1), ("1.2.3", nil), ("1.2.3", 0), ("1.2.3", -1)]
        for (version, build) in invalid {
            let disabled = fake.service(version: version, build: build)
            disabled.start(online: true)
            disabled.check()
            XCTAssertFalse(disabled.enabled)
            XCTAssertFalse(disabled.busy)
            XCTAssertFalse(disabled.simulate(.available))
        }
        let live = UpdateService(version: "1.2.3", build: 42, settings: fake)
        XCTAssertFalse(live.simulate(.available))
        XCTAssertNil(live.downloadURL)
        let demo = fake.service(preview: true)
        demo.start(online: true)
        XCTAssertTrue(demo.simulate(.available))
        XCTAssertTrue(demo.shouldNotify)
        XCTAssertNil(demo.downloadURL)
        demo.check()
        demo.skip()
        demo.setAutoCheck(false)
        XCTAssertFalse(demo.shouldNotify)
        XCTAssertTrue(fake.autoCheckUpdates)
        XCTAssertEqual(fake.skippedUpdateBuild, 0)
        XCTAssertEqual(fake.calls, 0)
    }

    @MainActor func testUpdateScheduleAndSkip() async {
        let fake = UpdateHarness()
        let service = fake.service()
        var changes = 0
        service.onChange = { changes += 1 }
        service.start(online: true)
        fake.time.addTimeInterval(29)
        service.schedule()
        XCTAssertFalse(service.busy)
        fake.time.addTimeInterval(1)
        service.schedule()
        XCTAssertTrue(service.busy)
        service.check()
        await fake.wait { !service.busy }
        XCTAssertEqual(fake.calls, 1)
        XCTAssertTrue(changes > 0)
        XCTAssertTrue(service.shouldNotify)
        XCTAssertEqual(service.downloadURL, service.release?.releasePageURL)
        let first = service.lastChecked
        let previous = service.release
        let message = service.message
        fake.time.addTimeInterval(86_399)
        service.schedule()
        XCTAssertFalse(service.busy)
        fake.time.addTimeInterval(1)
        fake.failure = .missing
        service.schedule()
        await fake.wait { !service.busy }
        XCTAssertEqual(fake.calls, 2)
        XCTAssertEqual(service.state, .available)
        XCTAssertEqual(service.message, message)
        XCTAssertEqual(service.lastChecked, first)
        XCTAssertEqual(service.release, previous)
        fake.failure = nil
        service.skip()
        XCTAssertNil(service.release)
        XCTAssertEqual(fake.skippedUpdateBuild, 42)
        fake.time.addTimeInterval(86_400)
        service.schedule()
        await fake.wait { !service.busy }
        XCTAssertNil(service.release)
        XCTAssertFalse(service.shouldNotify)
        service.check()
        await fake.wait { !service.busy }
        XCTAssertEqual(service.release?.build, 42)
        XCTAssertFalse(service.shouldNotify)
        fake.next = 43
        fake.time.addTimeInterval(86_400)
        service.schedule()
        await fake.wait { !service.busy }
        XCTAssertTrue(service.shouldNotify)
        for build in [40, 41] {
            fake.next = build
            service.check()
            await fake.wait { !service.busy }
            XCTAssertEqual(service.state, .current)
            XCTAssertNil(service.release)
        }
        service.setAutoCheck(false)
        XCTAssertFalse(fake.autoCheckUpdates)
        service.stop()
        let restored = fake.service()
        restored.start(online: true)
        fake.time.addTimeInterval(100)
        restored.schedule()
        XCTAssertFalse(restored.busy)
        fake.next = 42
        restored.check()
        await fake.wait { !restored.busy }
        XCTAssertEqual(restored.release?.build, 42)
        XCTAssertFalse(restored.shouldNotify)
        restored.stop()
    }

    @MainActor func testUpdateInterruptionsAndStaleResults() async {
        for interruption in ["sleep", "offline", "disable", "stop"] {
            let fake = UpdateHarness()
            let service = fake.service()
            service.start(online: false)
            fake.time.addTimeInterval(30)
            service.schedule()
            service.check()
            XCTAssertEqual(service.state, .failed)
            XCTAssertEqual(fake.calls, 0)
            service.sleep(true)
            service.network(true)
            XCTAssertFalse(service.busy)
            fake.hold = true
            service.sleep(false)
            await fake.wait { fake.pending != nil }
            switch interruption {
            case "sleep": service.sleep(true)
            case "offline": service.network(false)
            case "disable": service.setAutoCheck(false)
            default: service.stop()
            }
            XCTAssertFalse(service.busy)
            XCTAssertEqual(service.state, .failed)
            fake.next = 43
            service.sleep(false)
            service.network(true)
            service.setAutoCheck(true)
            await fake.wait { !service.busy }
            let stopped = interruption == "stop"
            XCTAssertEqual(fake.calls, stopped ? 1 : 2)
            fake.pending?.resume(returning: fake.release(99))
            fake.pending = nil
            await fake.wait { fake.returnedCancelled }
            XCTAssertEqual(service.release?.build, stopped ? nil : 43)
            service.stop()
        }
    }

    @MainActor func testUpdateManualAndSilentFailures() async {
        let fake = UpdateHarness()
        let service = fake.service()
        service.start(online: true)
        fake.failure = .missing
        fake.time.addTimeInterval(30)
        service.schedule()
        await fake.wait { !service.busy }
        XCTAssertEqual(service.state, .idle)
        XCTAssertEqual(service.message, "")
        XCTAssertNil(service.lastChecked)
        XCTAssertFalse(service.shouldNotify)
        for reason in [UpdateError.missing, .timeout, .url, .signature, .connection] {
            fake.failure = reason
            service.check()
            XCTAssertEqual(service.state, .checking)
            await fake.wait { !service.busy }
            XCTAssertEqual(service.state, .failed)
            XCTAssertEqual(service.message, reason.rawValue)
        }
        fake.failure = nil
        fake.hold = true
        service.check()
        await fake.wait { fake.pending != nil }
        service.setAutoCheck(false)
        XCTAssertTrue(service.busy)
        fake.pending?.resume(returning: fake.release(42))
        fake.pending = nil
        await fake.wait { !service.busy }
        XCTAssertFalse(fake.returnedCancelled)
        XCTAssertTrue(service.shouldNotify)
        service.setAutoCheck(true)
        fake.hold = true
        service.check()
        await fake.wait { fake.pending != nil }
        service.network(false)
        XCTAssertEqual(service.state, .cancelled)
        fake.next = 44
        service.network(true)
        await fake.wait { !service.busy }
        fake.pending?.resume(returning: fake.release(43))
        fake.pending = nil
        await fake.wait { fake.returnedCancelled }
        XCTAssertEqual(service.release?.build, 44)
        service.stop()
    }
}
