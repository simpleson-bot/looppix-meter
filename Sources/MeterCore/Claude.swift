import Foundation
import CoreFoundation
import Darwin

public typealias ClaudeReaderError = AntigravityReaderError
public typealias ClaudeCancelToken = AntigravityCancelToken

public enum ClaudeLocator {
    public static func configDirectory(_ selected: String? = nil, environment: String? = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"],
                                       home: String = NSHomeDirectory()) -> String {
        for case let path? in [selected, environment] where !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (path as NSString).expandingTildeInPath
        }
        return home + "/.claude"
    }
    static func local(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.utf8.contains(0) else { return false }
        var info = statfs()
        return statfs(path, &info) == 0 && (info.f_flags & UInt32(MNT_LOCAL)) != 0
    }
    static func directory(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return local(path) && FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }
    /// Same rule as ValidConfigDir on Windows: no choice is fine, a choice must be a folder on a local disk.
    public static func validConfigDirectory(_ path: String?) -> Bool {
        guard let path, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
        return directory((path as NSString).expandingTildeInPath)
    }

    public static func find(custom: String? = nil, home: String = NSHomeDirectory(),
                            globalPaths: [String] = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"],
                            searchPath: String = ProcessInfo.processInfo.environment["PATH"] ?? "") -> String? {
        func accept(_ path: String) -> String? {
            var info = stat()
            guard local(path), stat(path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                  FileManager.default.isExecutableFile(atPath: path) else { return nil }
            // Keep the symlink's bin directory for npm's /usr/bin/env node.
            return path
        }
        if let custom, !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return accept((custom as NSString).expandingTildeInPath)
        }
        var paths = [home + "/.local/bin/claude"] + globalPaths
        for dir in [".npm-global/bin", ".npm/bin", ".volta/bin", ".asdf/shims", ".local/share/mise/shims", ".local/share/pnpm"] {
            paths.append(home + "/" + dir + "/claude")
        }
        for dir in searchPath.split(separator: ":") where dir.hasPrefix("/") { paths.append(String(dir) + "/claude") }
        for path in paths { if let found = accept(path) { return found } }
        for dir in [".nvm/versions/node", ".asdf/installs/nodejs", ".local/share/mise/installs/node",
                    ".local/share/fnm/node-versions", "Library/Application Support/fnm/node-versions", ".nodenv/versions"] {
            let parent = home + "/" + dir
            guard directory(parent), let versions = try? FileManager.default.contentsOfDirectory(atPath: parent) else { continue }
            let bin = dir.contains("fnm/") ? "/installation/bin/claude" : "/bin/claude"
            for v in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                if let found = accept(parent + "/" + v + bin) { return found }
            }
        }
        return nil
    }
}

public enum ClaudeQuotaParser {
    // Walk only JSON objects beginning a line, ignoring nested fields and quoted text.
    // A top-level number may be the last bytes received before a timeout or cancellation.
    static func hasCharge(_ data: Data) -> Bool {
        let bytes = Array(data)
        var i = bytes.starts(with: [239,187,191]) ? 3 : 0
        let n = bytes.count
        func spaces() { while i < n && [9,10,13,32].contains(bytes[i]) { i += 1 } }
        func skipLine() { while i < n && bytes[i] != 10 && bytes[i] != 13 { i += 1 } }
        while i < n {
            spaces()
            guard i < n else { break }
            guard bytes[i] == 123 else { skipLine(); continue }
            i += 1
            var depth = 1
            var expectsKey = true
            var expectsValue = false
            while i < n && depth > 0 {
                spaces()
                guard i < n else { break }
                let byte = bytes[i]
                if depth == 1 && expectsKey && byte != 34 && byte != 125 { skipLine(); break }
                if depth == 1 && expectsValue {
                    // A malformed diagnostic line must not swallow the next standalone result.
                    guard [34,45,91,102,110,116,123].contains(byte) || (48...57).contains(byte) else {
                        skipLine()
                        break
                    }
                    expectsValue = false
                }
                let start = i
                i += 1
                switch byte {
                case 123, 91: depth += 1
                case 125, 93: depth -= 1
                case 44: if depth == 1 { expectsKey = true }
                case 34:
                    while i < n && bytes[i] != 34 {
                        if bytes[i] < 32 { break }
                        if bytes[i] == 92 { i += 1 }
                        i += 1
                    }
                    guard i < n else { return false }
                    if bytes[i] != 34 { depth = 0; continue }
                    i += 1
                    guard depth == 1 && expectsKey else { continue }
                    expectsKey = false
                    let key = try? JSONDecoder().decode(String.self, from: Data(bytes[start..<i]))
                    spaces()
                    guard i < n, bytes[i] == 58 else { depth = 0; continue }
                    i += 1
                    expectsValue = true
                    guard key == "num_turns" || key == "total_cost_usd" else { continue }
                    spaces()
                    let number = i
                    while i < n && ((48...57).contains(bytes[i]) || [43,45,46,69,101].contains(bytes[i])) { i += 1 }
                    if i > number { expectsValue = false }
                    if i > number, i == n || [9,10,13,32,44,125].contains(bytes[i]),
                       let value = Double(String(decoding: bytes[number..<i], as: UTF8.self)), value != 0 { return true }
                default: break
                }
            }
        }
        return false
    }

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }
    private static func login(_ text: String?) -> Bool {
        let pattern = #"(?i)^\s*(?:error:\s*)?(?:not logged in\b|please run /login\b|authentication required\b)"#
        return text?.range(of: pattern, options: .regularExpression) != nil
    }
    private static func captures(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            guard let range = Range(match.range(at: index), in: text) else { return "" }
            return String(text[range])
        }
    }
    public static func parse(_ stdout: String, now: Date = Date(), exitCode: Int32 = 0, stderr: String = "") throws -> UsageSnapshot {
        let data = Data(stdout.utf8)
        if hasCharge(data) || hasCharge(Data(stderr.utf8)) { throw ClaudeReaderError.paused }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw login(stdout) || login(stderr) ? ClaudeReaderError.login : ClaudeReaderError.unavailable
        }
        let turns = number(root["num_turns"]), cost = number(root["total_cost_usd"])
        if (turns ?? 0) != 0 || (cost ?? 0) != 0 { throw ClaudeReaderError.paused }
        let result = root["result"] as? String
        if login(result) || login(stderr) || login(root["error"] as? String) { throw ClaudeReaderError.login }
        guard turns == 0, cost == 0, exitCode == 0, (root["is_error"] as? Bool) != true, let result else {
            throw ClaudeReaderError.unavailable
        }
        var windows: [QuotaWindow] = []
        var ids = Set<String>()
        let pattern = #"^Current (?:session|week \(([^()]+)\)):\s*([0-9]+(?:\.[0-9]+)?)% used(?:\s*·|$)"#
        for raw in result.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let week = line.hasPrefix("Current week (")
            guard week || line.hasPrefix("Current session:") else { continue }
            guard let fields = captures(pattern, line), let used = Double(fields[1]), used <= 100 else { throw ClaudeReaderError.unavailable }
            let group = week ? fields[0].trimmingCharacters(in: .whitespaces) : "Claude"
            let id = week ? "claude:week:" + group : "claude:session"
            guard !group.isEmpty, ids.insert(id).inserted else { throw ClaudeReaderError.unavailable }
            windows.append(QuotaWindow(id: id, bucket: group, label: group, remaining: 100 - used,
                                       durationMinutes: week ? 10080 : 300, resetsAt: reset(line, now)))
        }
        guard !windows.isEmpty else { throw ClaudeReaderError.unavailable }
        return UsageSnapshot(windows: windows, fetchedAt: now, incomplete: !ids.contains("claude:session") || windows.count == 1)
    }

    private static func reset(_ line: String, _ now: Date) -> Date? {
        let pattern = #"·\s*resets ([A-Za-z]{3}) ([0-9]{1,2}), (?:([0-9]{4}), )?([0-9]{1,2})(?::([0-9]{2}))?([ap]m) \(([a-zA-Z0-9_+./-]+)\)$"#
        let months = ["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"]
        guard let f = captures(pattern, line), let month = months.firstIndex(of: f[0].lowercased()),
              let day = Int(f[1]), let hour = Int(f[3]), (1...12).contains(hour),
              let zone = TimeZone(identifier: f[6]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let year = Int(f[2]) ?? calendar.component(.year, from: now)
        guard let lower = calendar.date(byAdding: .month, value: -6, to: now) else { return nil }
        for y in year...(f[2].isEmpty ? year + 1 : year) {
            let parts = DateComponents(year: y, month: month + 1, day: day, hour: hour % 12 + (f[5] == "pm" ? 12 : 0),
                                       minute: Int(f[4]) ?? 0, second: 0)
            guard let candidate = calendar.date(from: parts), calendar.date(candidate, matchesComponents: parts) else { continue }
            if f[2].isEmpty && y == year && candidate < lower { continue }
            for delta in [-86400.0, 86400.0] {
                let other = candidate.addingTimeInterval(delta)
                let difference = zone.secondsFromGMT(for: candidate) - zone.secondsFromGMT(for: other)
                if difference != 0 && calendar.date(candidate.addingTimeInterval(Double(difference)), matchesComponents: parts) { return nil }
            }
            return candidate
        }
        return nil
    }
}

public struct ClaudeClient: Sendable {
    public init() {}
    public func fetch(path: String, configDir: String? = nil, timeout: TimeInterval = 15, maxOutputBytes: Int = 512 * 1024,
                      cancelToken: ClaudeCancelToken? = nil) throws -> UsageSnapshot {
        let config = configDir.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : ($0 as NSString).expandingTildeInPath }
        if let config, !ClaudeLocator.directory(config) { throw ClaudeReaderError.unavailable }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("looppix-usage-" + UUID().uuidString)
        guard mkdir(dir.path, 0o700) == 0 else { throw ClaudeReaderError.unavailable }
        defer { try? FileManager.default.removeItem(at: dir) }
        let arguments = ["-p", "/usage", "--output-format", "json", "--setting-sources", "", "--strict-mcp-config",
                         "--tools", "", "--no-session-persistence"]
        let run = try QuotaProcess.runProcess(path: path, arguments: arguments, deadline: Date().addingTimeInterval(timeout),
                                              maxStdoutBytes: maxOutputBytes, cancelToken: cancelToken,
                                              claudeDirectory: dir.path, configDirectory: config)
        return try ClaudeQuotaParser.parse(run.stdout, exitCode: run.exitCode, stderr: run.stderr)
    }
}

public final class ClaudeService: CliQuotaService, @unchecked Sendable {
    public init(resolver: @escaping Resolver, fetcher: @escaping Fetcher, enabled: Bool = true,
                clock: @escaping @Sendable () -> Date = { Date() }, pauseStore: ClaudePauseStore = ClaudePauseStore()) {
        super.init(tool: .claude, resolver: resolver, fetcher: fetcher, enabled: enabled, clock: clock, pauseStore: pauseStore)
    }
    public init(demo: UsageSnapshot?, enabled: Bool = true, state: MeterState? = nil) {
        super.init(tool: .claude, demo: demo, enabled: enabled, demoState: state)
    }
}
