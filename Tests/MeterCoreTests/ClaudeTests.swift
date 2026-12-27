import Foundation
import Darwin
import XCTest
@testable import MeterCore

extension QuotaTests {
    func testClaudeQuotaCasesAndSignals() throws {
        let url = Bundle.module.url(forResource: "claude-quota-cases", withExtension: "json", subdirectory: "Fixtures")!
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        for c in cases {
            let input = try JSONSerialization.data(withJSONObject: c["response"]!)
            let name = c["name"] as! String
            do {
                let date = TaskLogState.date(c["now"]) ?? Date()
                let s = try ClaudeQuotaParser.parse(String(decoding: input, as: UTF8.self), now: date)
                XCTAssertNil(c["error"], name)
                XCTAssertEqual(s.windows.map(\.remaining), c["remaining"] as! [Double], name)
                XCTAssertEqual(s.windows.map(\.bucket), c["groups"] as! [String], name)
                XCTAssertEqual(s.windows.map(\.resetsAt), (c["reset"] as! [Any]).map { TaskLogState.date($0) }, name)
                XCTAssertEqual(s.incomplete, c["incomplete"] as? Bool ?? false)
                if s.windows.count == 3 {
                    let titles = ClaudeGroups.arrange(s).map { ClaudeGroups.title($0) }
                    XCTAssertEqual(titles, ["5 小时额度","每周额度","每周额度 · Model A"])
                }
            } catch let e as ClaudeReaderError {
                XCTAssertEqual(e.meterState.rawValue, (c["error"] as? String)?.lowercased(), name)
            }
        }
        for text in ["{\"broken\":oops\n{\"num_turns\":1}", "{oops\nNotice\n{\"num_turns\":1", "\u{FEFF}Notice\r\n{}\n {\"total_cost_usd\":1e-7}",
                     "{\n\"num_turns\": 2}", #"{"num\u005fturns":1,"num_turns":0}"#] {
            XCTAssertTrue(ClaudeQuotaParser.hasCharge(Data(text.utf8)))
        }
        for text in ["{\"usage\":\n{\"num_turns\":1}\n", #"{"result":"{\"num_turns\":1}"}"#,
                     "Notice\n{\"num_turns\":0", "Notice\n{\"total_cost_usd\":", "\"num_turns\":1"] {
            XCTAssertFalse(ClaudeQuotaParser.hasCharge(Data(text.utf8)))
        }
    }

    func testClaudeMockCLI() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("临时 " + UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let exe = dir.appendingPathComponent(".nvm/versions/node/v20/bin/claude")
        try fm.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
        let script = #"""
        #!/bin/sh
        set -eu
        test "$#" = 10 && test "$1" = -p && test "$2" = /usage && test "$3" = --output-format && test "$4" = json &&
          test "$5" = --setting-sources && test -z "$6" && test "$7" = --strict-mcp-config &&
          test "$8" = --tools && test -z "$9" && test "${10}" = --no-session-persistence || exit 3
        test -z "$(ls -A)" || exit 4
        cd "$CLAUDE_CONFIG_DIR"
        case "$(cat mode)" in
          ok) echo '{"num_turns":0,"total_cost_usd":0,"result":"Current session: 5% used"}' ;;
          long) printf '{"num_turns":1,"result":"%01000d' 0 ;;
          timeout) sleep 20 ;;
          *) sleep 20 & echo $! > child
             printf 'Notice\n{"total_cost_usd":0.1' >&2
             touch sent
             wait ;;
        esac
        """#
        try script.write(to: exe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        XCTAssertEqual(ClaudeLocator.find(home: dir.path, globalPaths: [], searchPath: ""), exe.path)
        XCTAssertNil(ClaudeLocator.find(custom: dir.path, home: dir.path, globalPaths: [exe.path], searchPath: ""))
        let client = ClaudeClient()
        XCTAssertEqual(ClaudeLocator.configDirectory("selected", environment: "env", home: dir.path), "selected")
        XCTAssertEqual(ClaudeLocator.configDirectory(" ", environment: "env", home: dir.path), "env")
        XCTAssertEqual(ClaudeLocator.configDirectory(nil, environment: nil, home: dir.path), dir.path + "/.claude")
        XCTAssertTrue(ClaudeLocator.validConfigDirectory(nil) && ClaudeLocator.validConfigDirectory(" "))
        XCTAssertTrue(ClaudeLocator.validConfigDirectory(dir.path))
        XCTAssertFalse(ClaudeLocator.validConfigDirectory(dir.path + "/missing"))
        for mode in ["ok","long","timeout","paid","cancel"] {
            try mode.write(to: dir.appendingPathComponent("mode"), atomically: true, encoding: .utf8)
            let token = ClaudeCancelToken()
            let sent = dir.appendingPathComponent("sent")
            try? fm.removeItem(at: sent)
            if mode == "cancel" {
                DispatchQueue.global().async {
                    for _ in 0..<100 where !FileManager.default.fileExists(atPath: sent.path) { usleep(10000) }
                    token.cancel()
                }
            }
            do {
                let result = try client.fetch(path: exe.path, configDir: dir.path, timeout: mode == "cancel" ? 3 : 0.7,
                                              maxOutputBytes: 256, cancelToken: token)
                XCTAssertEqual(mode, "ok")
                XCTAssertEqual(result.tightest?.remaining, 95)
            } catch let error as ClaudeReaderError {
                XCTAssertFalse(mode == "ok")
                XCTAssertEqual(error, mode == "timeout" ? .unavailable : .paused, mode)
            }
            if mode == "paid" || mode == "cancel" {
                let id = try String(contentsOf: dir.appendingPathComponent("child"), encoding: .utf8)
                let pid = Int32(id.trimmingCharacters(in: .whitespacesAndNewlines))!
                for _ in 0..<100 where kill(pid, 0) == 0 { usleep(10000) }
                XCTAssertEqual(kill(pid, 0), -1)
            }
        }
        // Stop while a grandchild holds the pipe. A paid reply must survive the service generation change.
        let sent = dir.appendingPathComponent("sent")
        try? fm.removeItem(at: sent)
        let store = ClaudePauseStore(directory: dir)
        let service = ClaudeService(resolver: { exe.path }, fetcher: { path, token in
            try client.fetch(path: path, configDir: dir.path, cancelToken: token)
        }, pauseStore: store)
        service.refresh()
        for _ in 0..<200 where !fm.fileExists(atPath: sent.path) { usleep(10000) }
        service.stop(waitUpTo: 3)
        XCTAssertTrue(service.paused && ClaudePauseStore(directory: dir).paused)
        let child = try String(contentsOf: dir.appendingPathComponent("child"), encoding: .utf8)
        let pid = Int32(child.trimmingCharacters(in: .whitespacesAndNewlines))!
        for _ in 0..<100 where kill(pid, 0) == 0 { usleep(10000) }
        XCTAssertEqual(kill(pid, 0), -1)
    }

    func testClaudePauseAndBackup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let setting = dir.appendingPathComponent("claude-pause.json")
        let store = ClaudePauseStore(directory: dir)
        XCTAssertFalse(store.paused)
        try fm.createDirectory(at: setting, withIntermediateDirectories: true)
        store.save(true)
        XCTAssertTrue(store.wait(until: .now() + 2))
        XCTAssertTrue(store.pendingWrite)
        XCTAssertTrue(fm.fileExists(atPath: dir.appendingPathComponent("claude-paused").path))
        try fm.removeItem(at: setting)
        XCTAssertTrue(ClaudePauseStore(directory: dir).paused)
        store.retry()
        XCTAssertTrue(store.wait(until: .now() + 2))
        XCTAssertFalse(store.pendingWrite)
        store.save(false)
        XCTAssertTrue(store.wait(until: .now() + 2))
        try "broken".write(to: setting, atomically: true, encoding: .utf8)
        let bad = ClaudePauseStore(directory: dir)
        XCTAssertTrue(bad.detail.contains("设置无法读取"))
        let failed = ClaudeService(resolver: { "/mock" }, fetcher: { _,_ in throw ClaudeReaderError.login }, pauseStore: bad)
        await failed.refresh(manual: true)?.value
        XCTAssertTrue(failed.paused)
        XCTAssertNil(failed.refresh())
        await failed.stopAndWait()
        let service = ClaudeService(resolver: { "/mock" }, fetcher: { _,_ in
            try ClaudeQuotaParser.parse(#"{"num_turns":0,"total_cost_usd":0,"result":"Current session: 4% used"}"#)
        }, pauseStore: bad)
        XCTAssertNil(service.refresh(panelOpened: true))
        XCTAssertEqual(service.state, .paused)
        await service.refresh(manual: true)?.value
        XCTAssertFalse(service.paused)
        XCTAssertTrue(bad.wait(until: .now() + 2))
        XCTAssertFalse(ClaudePauseStore(directory: dir).paused)
        let started = DispatchSemaphore(value: 0)
        let racing = ClaudeService(resolver: { "/fake" }, fetcher: { _, token in
            started.signal()
            for _ in 0..<200 where !token.isCancelled { usleep(5000) }
            throw ClaudeReaderError.paused
        }, pauseStore: bad)
        let job = racing.refresh()
        XCTAssertTrue(started.wait(timeout: .now() + 2) == .success)
        racing.sleep()
        await job?.value
        racing.wake()
        XCTAssertEqual(racing.state, .paused)
        XCTAssertTrue(bad.wait(until: .now() + 2))
        XCTAssertTrue(ClaudePauseStore(directory: dir).paused)
        await racing.stopAndWait()
    }

    func testClaudeBrokenLinesAndSplitSignals() {
        let paid = #"{"num\u005fturns":1}"#
        for bad in [#"{"x":1"#, #"{"x":"a""#, #"{"x":true"#, #"{"x":null"#, #"{"x":[]"#,
                    #"{"x":[1"#, #"{"x":{"a":2"#, #"{"x":1e"#, #"{"x":"\q""#, #"{"x":false,"#] {
            let text = bad + "\r\n  " + paid
            XCTAssertTrue(ClaudeQuotaParser.hasCharge(Data(text.utf8)), bad)
        }
        let zeros = String(repeating: "0", count: 2048)
        XCTAssertFalse(ClaudeQuotaParser.hasCharge(Data(("{\"num_turns\":0." + zeros + "1}").utf8)))
        XCTAssertTrue(ClaudeQuotaParser.hasCharge(Data(("{\"num_turns\":0." + zeros + "1e2049}").utf8)))
        let nested = "{\"usage\":[true,false,null,-0.03e+2,\n" + paid + "\n],\"num_turns\":0}"
        let cases = [(nested, false), ("{\"x\":1\n{\"num_turns\":1}", true),
                     ("{\"a\":\n" + paid + "\ninvalid", true), ("{\"a\":\n" + paid + "\n", false),
                     (#"{"num_turns":+1}"#, true), (#"{"num_turns":.1}"#, true),
                     (#"{"num_turns":1.}"#, true), (#"{"num_turns":01}"#, true),
                     (#"{"num_turns":Infinity}"#, true), (#"{"num_turns":Inf}"#, false),
                     ("\u{FEFF}{}\n" + paid, true), (#"{"total_cost_usd":1e-7"#, true),
                     (#"{"total_cost_usd":1e-"#, false), (#"{"num_turns":1oops}"#, false),
                     (#"{"num_turns":0e12}"#, false), (#"{"num_turns":1e-999}"#, false)]
        for (text, expected) in cases {
            let bytes = Array(text.utf8)
            for split in 0...bytes.count {
                var scan = ClaudeQuotaParser.ChargeScan()
                scan.append(bytes.prefix(split))
                scan.append(bytes.dropFirst(split))
                XCTAssertEqual(scan.hasCharge, expected, text)
            }
        }
    }

    func testClaudeStderrBeyondSavedPrefix() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let exe = dir.appendingPathComponent("mock")
        let script = #"""
        #!/bin/sh
        /bin/cat "$CLAUDE_CONFIG_DIR/log" >&2
        echo 'failure'
        """#
        try script.write(to: exe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        let full = String(repeating: "x", count: QuotaProcess.maxErrorBytes)
        let prefix = "\n{\"num_turns\":1"
        let nested = "{\"usage\":\"" + full + "\",\"other\":\n{\"num_turns\":1}}"
        let cases = [(full + "\n{\"total_cost_usd\":0.01}", true),
                     (full + "\n{\"x\":1\n{\"num_turns\":1}", true),
                     (String(full.dropLast(6)) + "\n{\"num_turns\":1", true),
                     (String(full.dropLast(prefix.utf8.count)) + prefix + "oops}", false),
                     (full + full + "\nwarning", false), (nested, false)]
        for (index, item) in cases.enumerated() {
            try item.0.write(to: dir.appendingPathComponent("log"), atomically: true, encoding: .utf8)
            do {
                _ = try ClaudeClient().fetch(path: exe.path, configDir: dir.path, timeout: 4)
                XCTAssertTrue(false)
            } catch let error as ClaudeReaderError {
                XCTAssertEqual(error, item.1 ? .paused : .unavailable, "stderr case \(index)")
            }
        }
    }
}
