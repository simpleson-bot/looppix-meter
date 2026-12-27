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
    // The same scanner sees whole responses and arbitrarily split stderr. Never treat
    // the end of a read (or the saved log prefix) as the end of a number.
    static func hasCharge(_ data: Data) -> Bool {
        var scan = ChargeScan()
        scan.append(data)
        return scan.hasCharge
    }

    struct ChargeScan {
        private enum State { case start, skip, object, key, colon, array, value, after, string, escape, unicode, literal, number }
        private enum Digit { case leadingSign, zero, integer, point, fraction, exponent, sign, power, infinity }
        private static let utf8BOM: [UInt8] = [239,187,191]
        private var state = State.start
        private var digit = Digit.zero
        private var ends: [UInt8] = []
        private var key: [UInt8] = []
        private var literal: [UInt8] = []
        private var hex = 0, bom = 0
        private var lineStart = true, readingKey = false, watched = false, charged = false
        private var retryDepth = 0, retryCharge = false
        private var scanKey: Bool { readingKey && (ends.count == 1 || ends.count == retryDepth) }
        private var significant: [UInt8] = []
        private var shift = 0, exponent = 0, negativePower = false

        private var complete: Bool {
            digit == .zero || digit == .integer || digit == .fraction || digit == .power ||
                (watched && digit == .point && !significant.isEmpty) || (digit == .infinity && literal.isEmpty)
        }
        private var paidNumber: Bool {
            guard state == .number, watched, complete else { return false }
            if digit == .infinity { return true }
            guard !significant.isEmpty else { return false }
            let power = shift + (negativePower ? -exponent : exponent)
            let text = String(decoding: significant, as: UTF8.self) + "e" + String(power)
            return Double(text).map { $0 != 0 } ?? false
        }
        var hasCharge: Bool { charged || (ends.count == 1 && paidNumber) }

        mutating func append<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
            for b in bytes {
                if charged { return }
                if bom < 3 {
                    if b == Self.utf8BOM[bom] { bom += 1; continue }
                    bom = 3
                }
                let newline = b == 10 || b == 13
                let space = newline || b == 32 || b == 9
                if !consume(b, space: space) {
                    // A missing comma/closer may only become apparent at the next
                    // line's opening brace. Keep that brace for the new object.
                    if retryCharge { charged = true; return }
                    retryDepth = 0
                    ends.removeAll(keepingCapacity: true)
                    watched = false
                    state = .skip
                    if lineStart && b == 123 { ends.append(125); state = .object }
                }
                if newline {
                    lineStart = true
                    if state == .skip { state = .start }
                } else if !space { lineStart = false }
            }
        }

        private mutating func consume(_ b: UInt8, space: Bool) -> Bool {
            switch state {
            case .skip: return true
            case .string, .escape, .unicode:
                // Even fully escaped, neither key can occupy more than 86 bytes.
                if scanKey && key.count < 88 { key.append(b) }
                if state == .unicode {
                    guard (48...57).contains(b) || (65...70).contains(b) || (97...102).contains(b) else { return false }
                    hex -= 1
                    if hex == 0 { state = .string }
                } else if state == .escape {
                    if b == 117 { state = .unicode; hex = 4 }
                    else if [34,47,92,98,102,110,114,116].contains(b) { state = .string }
                    else { return false }
                } else if b == 34 {
                    if scanKey && key.count < 88 {
                        let name = try? JSONDecoder().decode(String.self, from: Data(key))
                        watched = name == "num_turns" || name == "total_cost_usd"
                    }
                    state = readingKey ? .colon : .after
                } else if b == 92 { state = .escape }
                else if b < 32 { return false }
                return true
            case .literal:
                guard literal.popLast() == b else { return false }
                if literal.isEmpty { state = .after }
                return true
            case .number:
                // Windows checks the watched value with Utf8Parser before reading
                // the next JSON token. Accept its extra numeric spellings only here.
                if digit == .infinity && !literal.isEmpty { return literal.popLast() == (b | 32) }
                if watched && digit == .leadingSign && (b == 73 || b == 105) {
                    beginInfinity()
                    return true
                }
                if (48...57).contains(b) || b == 45 || b == 43 || b == 46 || b == 69 || b == 101 {
                    switch (digit, b) {
                    case (.leadingSign, 48): digit = .zero
                    case (.leadingSign, 49...57), (.integer, 48...57): digit = .integer
                    case (.leadingSign, 46) where watched: digit = .point
                    case (.zero, 48...57) where watched: digit = .integer
                    case (.integer, 46), (.zero, 46): digit = .point
                    case (.point, 48...57), (.fraction, 48...57): digit = .fraction
                    case (.exponent, 43), (.exponent, 45): digit = .sign
                    case (.exponent, 48...57), (.sign, 48...57), (.power, 48...57): digit = .power
                    default:
                        guard (b == 69 || b == 101) && complete && digit != .power && digit != .infinity else { return false }
                        digit = .exponent
                    }
                    if watched { recordDigit(b) }
                    return true
                }
                guard complete, space || b == 44 || b == ends.last else { return false }
                if paidNumber {
                    if ends.count == 1 { charged = true }
                    else { retryCharge = true }
                }
                state = .after
            default: break
            }
            if space { return true }
            if (state == .after || state == .object || state == .array) && ends.last == b {
                if ends.count == retryDepth { retryDepth = 0 }
                ends.removeLast()
                if ends.isEmpty { retryCharge = false }
                state = ends.isEmpty ? .start : .after
                return true
            }
            switch state {
            case .start:
                guard b == 123 else { return false }
                ends.append(125); state = .object
            case .object, .key:
                guard b == 34 else { return false }
                readingKey = true; watched = false; key = [34]; state = .string
            case .colon:
                guard b == 58 else { return false }
                state = .value
            case .after:
                guard b == 44 else { return false }
                state = ends.last == 125 ? .key : .value
            case .array, .value:
                switch b {
                case 123, 91:
                    guard ends.count < 64 else { return false }
                    // A line inside a valid object is never independent. Remember
                    // its signal only in case a later syntax error invalidates the outer object.
                    if b == 123 && lineStart && retryDepth == 0 { retryDepth = ends.count + 1 }
                    ends.append(b == 123 ? 125 : 93); state = b == 123 ? .object : .array
                case 34: readingKey = false; state = .string
                case 116: literal = [101,117,114]; state = .literal
                case 102: literal = [101,115,108,97]; state = .literal
                case 110: literal = [108,108,117]; state = .literal
                case 73, 105:
                    guard watched else { return false }
                    state = .number
                    beginInfinity()
                    return true
                case 43, 45, 46, 48...57:
                    guard watched || b == 45 || b >= 48 else { return false }
                    state = .number
                    if b == 46 { digit = .point }
                    else if b < 48 { digit = .leadingSign }
                    else { digit = b == 48 ? .zero : .integer }
                    significant.removeAll(keepingCapacity: true)
                    shift = 0; exponent = 0; negativePower = false
                    if watched { recordDigit(b) }
                    return true
                default: return false
                }
                watched = false
            default: return false
            }
            return true
        }

        // Preserve the decimal scale even for very long runs of zeros. The sign of
        // the value does not matter. Digits of its exponent never count as a charge.
        private mutating func recordDigit(_ b: UInt8) {
            switch digit {
            case .integer, .fraction:
                if digit == .fraction { shift -= 1 }
                if b == 48 && significant.isEmpty { return }
                if significant.count < 800 { significant.append(b) }
                else { shift += 1 }
            case .sign: negativePower = b == 45
            case .power:
                if exponent < 1_000_000_000_000 { exponent = exponent * 10 + Int(b - 48) }
            default: break
            }
        }

        private mutating func beginInfinity() {
            digit = .infinity
            literal = Array("nfinity".utf8.reversed())
        }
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
        if hasCharge(Data(stdout.utf8)) || hasCharge(Data(stderr.utf8)) { throw ClaudeReaderError.paused }
        return try parseScanned(stdout, now: now, exitCode: exitCode, stderr: stderr)
    }
    fileprivate static func parseScanned(_ stdout: String, now: Date, exitCode: Int32, stderr: String) throws -> UsageSnapshot {
        let data = Data(stdout.utf8)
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
        return try ClaudeQuotaParser.parseScanned(run.stdout, now: Date(), exitCode: run.exitCode, stderr: run.stderr)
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
