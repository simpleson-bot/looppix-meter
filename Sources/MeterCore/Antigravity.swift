import CoreFoundation
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum AntigravityLocator {
    // Official macOS locations:
    // 1. Official installer script (curl -fsSL https://antigravity.google/cli/install.sh | bash): ~/.local/bin/agy
    // 2. Homebrew cask (brew install --cask antigravity-cli): /opt/homebrew/bin/agy (Apple Silicon) and /usr/local/bin/agy (Intel)
    public static let defaultGlobalPaths = ["/opt/homebrew/bin/agy", "/usr/local/bin/agy"]

    public static func officialPaths(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        globalPaths: [String] = defaultGlobalPaths
    ) -> [String] {
        ["\(home)/.local/bin/agy"] + globalPaths
    }

    public static func find(
        custom: String? = nil,
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        globalPaths: [String] = defaultGlobalPaths,
        searchPath: String = ProcessInfo.processInfo.environment["PATH"] ?? "",
        isRemotePath: ((String) -> Bool)? = nil
    ) -> String? {
        if let custom, !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return resolve(custom)
        }
        for candidate in officialPaths(home: home, globalPaths: globalPaths) {
            if let resolved = resolve(candidate) { return resolved }
        }
        let remoteCheck = isRemotePath ?? defaultIsRemotePath
        var seen = Set<String>()
        for raw in searchPath.split(separator: ":") {
            let dir = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard !dir.isEmpty, dir.hasPrefix("/"), seen.insert(dir).inserted else { continue }
            if remoteCheck(dir) { continue }
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent("agy").path
            if let resolved = resolve(candidate) { return resolved }
        }
        return nil
    }

    public static func resolve(_ path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let standardized = (expanded as NSString).standardizingPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized, isDirectory: &isDir),
              !isDir.boolValue,
              FileManager.default.isExecutableFile(atPath: standardized) else { return nil }
        return standardized
    }

    private static func defaultIsRemotePath(_ path: String) -> Bool {
        #if canImport(Darwin)
        var info = statfs()
        if statfs(path, &info) == 0 {
            return (info.f_flags & UInt32(MNT_LOCAL)) == 0
        }
        #endif
        return false
    }
}

public enum AntigravityVersion {
    public struct SemVer: Comparable, Equatable, Sendable {
        public let major: Int
        public let minor: Int
        public let patch: Int
        public init(major: Int, minor: Int, patch: Int) {
            self.major = major; self.minor = minor; self.patch = patch
        }
        public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
            if lhs.major != rhs.major { return lhs.major < rhs.major }
            if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
            return lhs.patch < rhs.patch
        }
    }

    public static let minimumSupported = SemVer(major: 1, minor: 5, patch: 22)
    private static let pattern = try! NSRegularExpression(pattern: "\\b(\\d+)\\.(\\d+)\\.(\\d+)\\b")

    public static func parse(_ text: String?) -> SemVer? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = pattern.firstMatch(in: text, range: range), match.numberOfRanges == 4,
              let r1 = Range(match.range(at: 1), in: text),
              let r2 = Range(match.range(at: 2), in: text),
              let r3 = Range(match.range(at: 3), in: text),
              let major = Int(text[r1]),
              let minor = Int(text[r2]),
              let patch = Int(text[r3]) else { return nil }
        return SemVer(major: major, minor: minor, patch: patch)
    }

    public static func isSupported(_ version: SemVer) -> Bool {
        version >= minimumSupported
    }
}

public enum AntigravityGroups {
    static func trayName(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "gemini models": return I18n.t("tray.group.agy.gemini")
        case "claude and gpt models": return I18n.t("tray.group.agy.3p")
        default: return raw
        }
    }

    public static func displayName(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "gemini models": return I18n.t("group.agy.gemini")
        case "claude and gpt models": return I18n.t("group.agy.3p")
        default: return raw
        }
    }

    // Groups keep the order agy reported; windows inside a group run from short to long.
    public static func arrange(_ snapshot: UsageSnapshot) -> [(title: String, windows: [QuotaWindow])] {
        var order: [String] = []
        var grouped: [String: [QuotaWindow]] = [:]
        for window in snapshot.windows {
            if grouped[window.bucket] == nil { order.append(window.bucket) }
            grouped[window.bucket, default: []].append(window)
        }
        return order.map { bucket in
            let sorted = (grouped[bucket] ?? []).sorted {
                ($0.durationMinutes ?? .greatestFiniteMagnitude) < ($1.durationMinutes ?? .greatestFiniteMagnitude)
            }
            return (displayName(bucket), sorted)
        }
    }
}

public enum AntigravityReaderError: Error, Equatable, Sendable {
    case missing, updateRequired, login, unavailable, cancelled, paused

    public var meterState: MeterState {
        switch self {
        case .missing: return .missing
        case .paused: return .paused
        case .updateRequired: return .updateRequired
        case .login: return .login
        case .unavailable, .cancelled: return .unavailable
        }
    }
}

public enum AntigravityQuotaParser {
    // The only wording documented for a signed-out non-interactive run:
    // https://antigravity.google/docs/cli/headless ("exits with an `authentication required` error").
    private static let loginMarker = "authentication required"
    private static let epsilon = 0.000001
    private static let dateLock = NSLock()
    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    public static func classifyErrorText(_ text: String?) -> MeterState {
        guard let text else { return .unavailable }
        return text.range(of: loginMarker, options: .caseInsensitive) != nil ? .login : .unavailable
    }

    public static func parse(_ root: [String: Any], now: Date = Date()) throws -> UsageSnapshot {
        let status = root["status"] as? String
        if status != "SUCCESS" {
            let command = root["command"] as? [String: Any]
            let errText = (root["error"] as? String) ?? (root["message"] as? String) ?? (command?["error"] as? String)
            if classifyErrorText(errText) == .login { throw AntigravityReaderError.login }
            return UsageSnapshot(windows: [], fetchedAt: now, hasUnknownWindows: true)
        }
        guard let command = root["command"] as? [String: Any],
              let data = command["data"] as? [String: Any],
              let groups = data["groups"] as? [Any] else {
            return UsageSnapshot(windows: [], fetchedAt: now, hasUnknownWindows: true)
        }
        var windows: [QuotaWindow] = []
        var incomplete = false
        for (groupOffset, rawGroup) in groups.enumerated() {
            guard let group = rawGroup as? [String: Any] else { incomplete = true; continue }
            let rawName = (group["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let groupName = (rawName?.isEmpty == false ? rawName : nil) ?? "Antigravity"
            guard let buckets = group["buckets"] as? [Any] else { incomplete = true; continue }
            for (bucketOffset, rawBucket) in buckets.enumerated() {
                guard let bucket = rawBucket as? [String: Any] else { incomplete = true; continue }
                guard let fraction = number(bucket["remaining_fraction"]),
                      fraction >= -epsilon,
                      fraction <= 1.0 + epsilon else {
                    incomplete = true
                    continue
                }
                let remaining = min(1.0, max(0.0, fraction)) * 100.0
                let windowKind = bucket["window"] as? String
                let minutes: Double?
                switch windowKind {
                case "5h": minutes = 300
                case "weekly": minutes = 10080
                default: minutes = nil
                }
                let rawID = (bucket["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let id = (rawID?.isEmpty == false ? rawID : nil) ?? "agy:\(groupOffset + 1):\(bucketOffset + 1):\(windowKind ?? "unknown")"
                let resetsAt = parseDate(bucket["reset_time"])
                windows.append(QuotaWindow(id: id, bucket: groupName, label: groupName, remaining: remaining, durationMinutes: minutes, resetsAt: resetsAt))
            }
        }
        if windows.isEmpty { return UsageSnapshot(windows: [], fetchedAt: now, hasUnknownWindows: true) }
        return UsageSnapshot(windows: windows, fetchedAt: now, hasUnknownWindows: false, resetCredits: nil, incomplete: incomplete)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        let n = value.doubleValue
        return n.isFinite ? n : nil
    }

    private static func parseDate(_ value: Any?) -> Date? {
        if let n = number(value), n >= -62_135_596_800, n <= 253_402_300_799 {
            return Date(timeIntervalSince1970: n)
        }
        guard let s = value as? String, !s.isEmpty else { return nil }
        dateLock.lock(); defer { dateLock.unlock() }
        return isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }
}

public final class AntigravityCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handlers: [() -> Void] = []
    public init() {}
    public var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }
    public func cancel() {
        lock.lock()
        let already = cancelled
        cancelled = true
        let callbacks = handlers
        handlers.removeAll()
        lock.unlock()
        if !already {
            for callback in callbacks { callback() }
        }
    }
    func onCancel(_ handler: @escaping () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        handlers.append(handler)
        lock.unlock()
    }
}

public final class AntigravityClient: @unchecked Sendable {
    public static let defaultMaxOutputBytes = 512 * 1024
    private struct VersionCacheKey: Hashable {
        let path: String
        let size: UInt64
        let modifiedTime: TimeInterval
    }

    private let cacheLock = NSLock()
    private var versionCache: [VersionCacheKey: AntigravityVersion.SemVer] = [:]

    public init() {}

    public func fetch(
        path: String,
        versionTimeout: TimeInterval = 5,
        usageTimeout: TimeInterval = 30,
        prefixArguments: [String] = [],
        maxOutputBytes: Int = AntigravityClient.defaultMaxOutputBytes,
        cancelToken: AntigravityCancelToken? = nil,
        now: Date = Date()
    ) throws -> UsageSnapshot {
        if cancelToken?.isCancelled == true { throw AntigravityReaderError.cancelled }
        if prefixArguments.isEmpty && !FileManager.default.fileExists(atPath: path) {
            throw AntigravityReaderError.missing
        }
        let totalDeadline = Date().addingTimeInterval(usageTimeout)
        let versionDeadline = min(totalDeadline, Date().addingTimeInterval(min(versionTimeout, usageTimeout)))
        let version = try ensureVersion(path: path, deadline: versionDeadline, prefixArguments: prefixArguments, cancelToken: cancelToken)
        if !AntigravityVersion.isSupported(version) {
            throw AntigravityReaderError.updateRequired
        }
        let args = prefixArguments + ["usage", "--output-format", "json"]
        let run = try QuotaProcess.runProcess(path: path, arguments: args, deadline: totalDeadline, maxStdoutBytes: maxOutputBytes, cancelToken: cancelToken)
        if run.exitCode != 0 {
            let combined = run.stderr + "\n" + run.stdout
            throw AntigravityQuotaParser.classifyErrorText(combined) == .login ? AntigravityReaderError.login : AntigravityReaderError.unavailable
        }
        guard let rawData = run.stdout.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: rawData)) as? [String: Any] else {
            throw AntigravityReaderError.unavailable
        }
        let snapshot = try AntigravityQuotaParser.parse(json, now: now)
        if snapshot.state == .unavailable {
            throw AntigravityReaderError.unavailable
        }
        return snapshot
    }

    private func ensureVersion(path: String, deadline: Date, prefixArguments: [String], cancelToken: AntigravityCancelToken?) throws -> AntigravityVersion.SemVer {
        let key = buildCacheKey(path: path, prefixArguments: prefixArguments)
        cacheLock.lock()
        let cached = versionCache[key]
        cacheLock.unlock()
        if let cached { return cached }
        let args = prefixArguments + ["--version"]
        let run = try QuotaProcess.runProcess(path: path, arguments: args, deadline: deadline, maxStdoutBytes: QuotaProcess.maxErrorBytes, cancelToken: cancelToken)
        guard run.exitCode == 0,
              let parsed = AntigravityVersion.parse(run.stdout) ?? AntigravityVersion.parse(run.stderr) else {
            throw AntigravityReaderError.unavailable
        }
        cacheLock.lock()
        versionCache[key] = parsed
        cacheLock.unlock()
        return parsed
    }

    private func buildCacheKey(path: String, prefixArguments: [String]) -> VersionCacheKey {
        let keyPath = prefixArguments.isEmpty ? path : path + "\0" + prefixArguments.joined(separator: "\0")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path) {
            let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            let mod = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return VersionCacheKey(path: keyPath, size: size, modifiedTime: mod)
        }
        return VersionCacheKey(path: keyPath, size: 0, modifiedTime: 0)
    }

}

// Only the worker that spawned the group can signal and reap it.
enum QuotaProcess {
    static let maxErrorBytes = 64 * 1024
    // Grace window after parent exit so buffered stdout can finish draining even if a grandchild holds the pipe open.
    private static let postExitDrainGrace: TimeInterval = 0.15

    static func runProcess(
        path: String,
        arguments: [String],
        deadline: Date,
        maxStdoutBytes: Int,
        cancelToken: AntigravityCancelToken?,
        claudeDirectory: String? = nil,
        configDirectory: String? = nil
    ) throws -> (exitCode: Int32, stdout: String, stderr: String) {
        if cancelToken?.isCancelled == true { throw AntigravityReaderError.cancelled }
        if Date() >= deadline { throw AntigravityReaderError.unavailable }

        var stdoutFDs: [Int32] = [-1, -1]
        var stderrFDs: [Int32] = [-1, -1]
        guard pipe(&stdoutFDs) == 0 else { throw AntigravityReaderError.unavailable }
        guard pipe(&stderrFDs) == 0 else {
            Self.closeFD(&stdoutFDs[0]); Self.closeFD(&stdoutFDs[1])
            throw AntigravityReaderError.unavailable
        }
        defer {
            Self.closeFD(&stdoutFDs[0]); Self.closeFD(&stdoutFDs[1])
            Self.closeFD(&stderrFDs[0]); Self.closeFD(&stderrFDs[1])
        }
        for fd in [stdoutFDs[0], stdoutFDs[1], stderrFDs[0], stderrFDs[1]] {
            guard fcntl(fd, F_SETFD, FD_CLOEXEC) != -1 else { throw AntigravityReaderError.unavailable }
        }
        for fd in [stdoutFDs[0], stderrFDs[0]] {
            let flags = fcntl(fd, F_GETFL)
            guard flags != -1, fcntl(fd, F_SETFL, flags | O_NONBLOCK) != -1 else {
                throw AntigravityReaderError.unavailable
            }
        }

        var fileActions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&fileActions) == 0 else { throw AntigravityReaderError.unavailable }
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        guard posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0,
              posix_spawn_file_actions_adddup2(&fileActions, stdoutFDs[1], STDOUT_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&fileActions, stderrFDs[1], STDERR_FILENO) == 0 else {
            throw AntigravityReaderError.unavailable
        }
        for fd in [stdoutFDs[0], stdoutFDs[1], stderrFDs[0], stderrFDs[1]] where fd > STDERR_FILENO {
            guard posix_spawn_file_actions_addclose(&fileActions, fd) == 0 else {
                throw AntigravityReaderError.unavailable
            }
        }

        if let cwd = claudeDirectory, posix_spawn_file_actions_addchdir_np(&fileActions, cwd) != 0 {
            throw AntigravityReaderError.unavailable
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var env = ProcessInfo.processInfo.environment
        if claudeDirectory == nil { env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true" }
        if let configDirectory { env["CLAUDE_CONFIG_DIR"] = configDirectory }
        let exeDir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        env["PATH"] = [exeDir, "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")

        let childPid = try spawnGroup(path: path, arguments: arguments, environment: env, actions: &fileActions,
                                      cancelled: { cancelToken?.isCancelled == true })
        // Parent never writes to child pipes; close write ends immediately so EOF reflects child/grandchild writers.
        Self.closeFD(&stdoutFDs[1])
        Self.closeFD(&stderrFDs[1])

        // Only this worker signals and reaps. Cancellation is observed at least every poll slice.
        var ownsChild = true
        defer {
            if ownsChild { _ = Self.finishProcessGroup(childPid) }
        }

        var stdoutData = Data()
        var stderrData = Data()
        var errorScan = ClaudeQuotaParser.ChargeScan()
        var stdoutEOF = false
        var stderrEOF = false
        var overflowed = false
        var timedOut = false
        var parentExitedAt: Date?
        var readBuffer = [UInt8](repeating: 0, count: 8192)

        func drain(_ fd: Int32, isStdout: Bool) {
            // A continuous stderr writer must not starve stdout, cancellation or the deadline.
            for _ in 0..<8 {
                let n = read(fd, &readBuffer, readBuffer.count)
                if n > 0 {
                    if isStdout {
                        if stdoutData.count + n > maxStdoutBytes {
                            overflowed = true
                            stdoutData.append(readBuffer, count: n)
                            return
                        }
                        stdoutData.append(readBuffer, count: n)
                    } else {
                        if claudeDirectory != nil { errorScan.append(readBuffer.prefix(n)) }
                        if stderrData.count < Self.maxErrorBytes {
                            let remain = Self.maxErrorBytes - stderrData.count
                            stderrData.append(readBuffer, count: min(n, remain))
                        }
                    }
                } else if n == 0 {
                    if isStdout { stdoutEOF = true } else { stderrEOF = true }
                    return
                } else {
                    if errno == EAGAIN || errno == EWOULDBLOCK { return }
                    if errno == EINTR { continue }
                    if isStdout { stdoutEOF = true } else { stderrEOF = true }
                    return
                }
            }
        }

        var failed = false
        while true {
            if cancelToken?.isCancelled == true { break }
            if parentExitedAt == nil {
                // Keep the group leader's PID reserved until the last group signal.
                var info = siginfo_t()
                if waitid(P_PID, id_t(childPid), &info, WEXITED | WNOHANG | WNOWAIT) == 0 {
                    if info.si_pid == childPid { parentExitedAt = Date() }
                } else if errno != EINTR {
                    if errno == ECHILD { ownsChild = false }
                    failed = true
                    break
                }
            }
            if overflowed { break }
            if parentExitedAt != nil && stdoutEOF && stderrEOF {
                break
            }
            if let exitedAt = parentExitedAt, Date().timeIntervalSince(exitedAt) >= Self.postExitDrainGrace {
                // Drain any remaining buffered bytes before tearing down descendants still holding pipes open.
                if !stdoutEOF && stdoutFDs[0] >= 0 { drain(stdoutFDs[0], isStdout: true) }
                if !stderrEOF && stderrFDs[0] >= 0 { drain(stderrFDs[0], isStdout: false) }
                break
            }
            let now = Date()
            if now >= deadline {
                timedOut = true
                break
            }

            var pollFDs: [pollfd] = []
            if !stdoutEOF && stdoutFDs[0] >= 0 { pollFDs.append(pollfd(fd: stdoutFDs[0], events: Int16(POLLIN), revents: 0)) }
            if !stderrEOF && stderrFDs[0] >= 0 { pollFDs.append(pollfd(fd: stderrFDs[0], events: Int16(POLLIN), revents: 0)) }

            let remainingMs = max(1, Int32(min(50.0, deadline.timeIntervalSince(now) * 1000.0)))
            if pollFDs.isEmpty {
                Thread.sleep(forTimeInterval: min(0.01, max(0.001, deadline.timeIntervalSince(now))))
                continue
            }
            let ready = pollFDs.withUnsafeMutableBufferPointer { ptr in
                poll(ptr.baseAddress, nfds_t(ptr.count), remainingMs)
            }
            if ready > 0 {
                for pfd in pollFDs where pfd.revents != 0 {
                    if pfd.fd == stdoutFDs[0] {
                        drain(stdoutFDs[0], isStdout: true)
                    } else if pfd.fd == stderrFDs[0] {
                        drain(stderrFDs[0], isStdout: false)
                    }
                }
            }
        }

        let exitCode = ownsChild ? Self.finishProcessGroup(childPid) : -1
        ownsChild = false
        if claudeDirectory != nil {
            // Include pending pipe bytes and the chunk crossing the size limit, even during shutdown.
            if !stdoutEOF && !overflowed { drain(stdoutFDs[0], isStdout: true) }
            if !stderrEOF { drain(stderrFDs[0], isStdout: false) }
            if ClaudeQuotaParser.hasCharge(stdoutData) || errorScan.hasCharge {
                throw AntigravityReaderError.paused
            }
        }
        if cancelToken?.isCancelled == true { throw AntigravityReaderError.cancelled }
        if overflowed || timedOut || failed { throw AntigravityReaderError.unavailable }
        let stdout = String(decoding: stdoutData, as: UTF8.self)
        let stderr = String(decoding: stderrData, as: UTF8.self)
        return (exitCode, stdout, stderr)
    }

    private static func closeFD(_ fd: inout Int32) {
        if fd >= 0 {
            _ = close(fd)
            fd = -1
        }
    }

    static func spawnGroup(path: String, arguments: [String], environment: [String: String],
                           actions fileActions: inout posix_spawn_file_actions_t?, cancelled: () -> Bool) throws -> pid_t {
        var spawnAttr: posix_spawnattr_t?
        guard posix_spawnattr_init(&spawnAttr) == 0 else { throw AntigravityReaderError.unavailable }
        defer { posix_spawnattr_destroy(&spawnAttr) }
        let spawnFlags = Int16(POSIX_SPAWN_SETPGROUP) | Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
        guard posix_spawnattr_setflags(&spawnAttr, spawnFlags) == 0,
              posix_spawnattr_setpgroup(&spawnAttr, 0) == 0 else {
            throw AntigravityReaderError.unavailable
        }

        let cArgs: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        defer { for ptr in cArgs { free(ptr) } }
        guard !cArgs.dropLast().contains(where: { $0 == nil }) else { throw AntigravityReaderError.unavailable }
        let cEnv: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for ptr in cEnv { free(ptr) } }
        guard !cEnv.dropLast().contains(where: { $0 == nil }) else { throw AntigravityReaderError.unavailable }

        if cancelled() { throw AntigravityReaderError.cancelled }

        var childPid: pid_t = 0
        let spawnResult = posix_spawn(&childPid, path, &fileActions, &spawnAttr, cArgs, cEnv)
        guard spawnResult == 0, childPid > 0 else {
            if cancelled() { throw AntigravityReaderError.cancelled }
            throw FileManager.default.fileExists(atPath: path) ? AntigravityReaderError.unavailable : AntigravityReaderError.missing
        }
        return childPid
    }

    static func finishProcessGroup(_ pid: pid_t) -> Int32 {
        // All group signals (including existence checks) precede the only consuming wait.
        guard pid > 0 else { return -1 }
        var info = siginfo_t()
        while waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) != 0 {
            if errno != EINTR { return -1 }
        }
        let deadline = DispatchTime.now() + .milliseconds(600)
        if kill(-pid, SIGTERM) == 0 {
            let grace = DispatchTime.now() + .milliseconds(300)
            while kill(-pid, 0) == 0 && DispatchTime.now() < grace {
                Thread.sleep(forTimeInterval: 0.01)
            }
            if kill(-pid, 0) == 0 {
                _ = kill(-pid, SIGKILL)
                while kill(-pid, 0) == 0 && DispatchTime.now() < deadline {
                    Thread.sleep(forTimeInterval: 0.01)
                }
            }
        }
        var status: Int32 = 0
        repeat {
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { return (status & 0x7f) == 0 ? ((status >> 8) & 0xff) : -1 }
            if waited < 0 && errno != EINTR { return -1 }
            Thread.sleep(forTimeInterval: 0.01)
        } while DispatchTime.now() < deadline
        // A delayed exit must not block the caller or leave an unreaped child.
        DispatchQueue.global(qos: .utility).async {
            while waitpid(pid, nil, 0) < 0 && errno == EINTR {}
        }
        return -1
    }
}

public final class AntigravityService: CliQuotaService, @unchecked Sendable {
    public init(resolver: @escaping Resolver, fetcher: Fetcher? = nil, enabled: Bool = true,
                clock: @escaping @Sendable () -> Date = { Date() }) {
        let client = AntigravityClient()
        super.init(tool: .antigravity, resolver: resolver, fetcher: fetcher ?? { path, token in
            try client.fetch(path: path, cancelToken: token)
        }, enabled: enabled, clock: clock)
    }
    public init(demo: UsageSnapshot?, enabled: Bool = true) {
        super.init(tool: .antigravity, demo: demo, enabled: enabled)
    }
}

public class CliQuotaService: @unchecked Sendable {
    private let tool: QuotaToolId
    private let pauseStore: ClaudePauseStore?
    private var isPaused = false
    public var paused: Bool { lock.lock(); defer { lock.unlock() }; return isPaused }
    public func retryPauseSave() { pauseStore?.retry() }
    public typealias Resolver = @Sendable () -> String?
    public typealias Fetcher = @Sendable (String, AntigravityCancelToken) throws -> UsageSnapshot

    private let lock = NSLock()
    private let resolver: Resolver?
    private let fetcher: Fetcher?
    private let clock: @Sendable () -> Date
    private var activeCancel: AntigravityCancelToken?
    private var running: Task<Void, Never>?
    private let pendingRuns = DispatchGroup()
    private var generation = 0
    private var online = true
    private var sleeping = false
    private var stopped = false
    private var _enabled: Bool
    private var awaitingPath = false
    public var waitSeconds: Int {
        lock.lock(); defer { lock.unlock() }
        return RefreshPolicy.waitSeconds(now: clock(), lastAttempt: lastAttempt)
    }
    private var lastAttempt: Date?
    private var _consecutiveFailures = 0
    private var rawState: MeterState
    private var _snapshot: UsageSnapshot?
    private var _busy = false
    private var _onChange: (@Sendable () -> Void)?

    public var onChange: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onChange }
        set { lock.lock(); _onChange = newValue; lock.unlock() }
    }

    public var snapshot: UsageSnapshot? { lock.lock(); defer { lock.unlock() }; return _snapshot }
    public var enabled: Bool { lock.lock(); defer { lock.unlock() }; return _enabled }
    public var busy: Bool { lock.lock(); defer { lock.unlock() }; return _busy }
    public var consecutiveFailures: Int { lock.lock(); defer { lock.unlock() }; return _consecutiveFailures }

    public var state: MeterState {
        lock.lock(); defer { lock.unlock() }
        if !_enabled { return .disabled }
        if isPaused { return .paused }
        if resolver != nil, (rawState.isQuota || rawState == .incomplete), let snap = _snapshot, !snap.isFresh(at: clock()) {
            return .stale
        }
        return rawState
    }

    public var status: QuotaToolStatus {
        lock.lock()
        let en = _enabled
        let bz = _busy
        let snap = _snapshot
        let st: MeterState
        if !en {
            st = .disabled
        } else if isPaused {
            st = .paused
        } else if resolver != nil, (rawState.isQuota || rawState == .incomplete), let s = snap, !s.isFresh(at: clock()) {
            st = .stale
        } else {
            st = rawState
        }
        lock.unlock()
        let detail = st == .paused ? pauseStore?.detail : nil
        return QuotaToolStatus(id: tool, name: tool.displayName, enabled: en, busy: bz, state: st, snapshot: snap,
                               statusTitle: st.title(for: tool), statusDetail: detail ?? st.detail(for: tool))
    }

    init(tool: QuotaToolId, resolver: @escaping Resolver, fetcher: @escaping Fetcher, enabled: Bool,
         clock: @escaping @Sendable () -> Date, pauseStore: ClaudePauseStore? = nil) {
        self.tool = tool
        self.pauseStore = pauseStore
        self.isPaused = pauseStore?.paused ?? false
        self.resolver = resolver
        self.fetcher = fetcher
        self._enabled = enabled
        self.clock = clock
        self.rawState = enabled ? .loading : .disabled
    }

    private var demoState: MeterState = .missing
    init(tool: QuotaToolId, demo: UsageSnapshot?, enabled: Bool, demoState: MeterState? = nil) {
        self.tool = tool
        self.pauseStore = nil
        self.resolver = nil
        self.fetcher = nil
        self.clock = { Date() }
        self._enabled = enabled
        self._snapshot = demo
        let shown = demoState ?? demo?.state ?? .missing
        self.demoState = shown
        self.rawState = enabled ? shown : .disabled
    }

    @discardableResult
    public func refresh(manual: Bool = false, panelOpened: Bool = false) -> Task<Void, Never>? {
        let now = clock()
        lock.lock()
        guard let resolver, let fetcher,
              !stopped, _enabled, online, !sleeping, !awaitingPath, !_busy, !isPaused || manual,
              RefreshPolicy.shouldRefreshWithBackoff(
                now: now,
                lastAttempt: lastAttempt,
                fetchedAt: _snapshot?.fetchedAt,
                consecutiveFailures: _consecutiveFailures,
                panelOpened: panelOpened,
                manual: manual,
                signedOut: rawState == .login
              ) else {
            lock.unlock()
            return nil
        }
        _busy = true
        lastAttempt = now
        let cancelToken = AntigravityCancelToken()
        activeCancel = cancelToken
        generation += 1
        let requestID = generation
        let retryPaused = manual && isPaused
        let previous = running
        pendingRuns.enter()
        let task = Task<Void, Never>.detached(priority: .utility) { [weak self, pendingRuns] in
            defer { pendingRuns.leave() }
            if let previous { await previous.value }
            guard !cancelToken.isCancelled else { return }
            guard let self else { return }
            // A cancelled predecessor can still report a charge while we wait.
            if self.paused && !retryPaused {
                self.finish(requestID: requestID, retryPaused: false, outcome: .failure(AntigravityReaderError.cancelled))
                return
            }
            let lookupResult = await Self.resolveWithTimeout(resolver, timeout: 5, cancelToken: cancelToken)
            guard !cancelToken.isCancelled else { return }
            let outcome: Result<UsageSnapshot, Error>
            switch lookupResult {
            case .cancelled:
                return
            case .timedOut:
                outcome = .failure(AntigravityReaderError.unavailable)
            case .resolved(let path):
                if let path {
                    outcome = Result { try fetcher(path, cancelToken) }
                } else {
                    outcome = .failure(AntigravityReaderError.missing)
                }
            }
            self.finish(requestID: requestID, retryPaused: retryPaused, outcome: outcome)
        }
        running = task
        let notify = _onChange
        lock.unlock()
        notify?()
        return task
    }

    private enum LookupOutcome: Sendable { case resolved(String?), timedOut, cancelled }

    private final class LookupBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<LookupOutcome, Never>?
        init(_ continuation: CheckedContinuation<LookupOutcome, Never>) {
            self.continuation = continuation
        }
        func finish(_ outcome: LookupOutcome) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(returning: outcome)
        }
    }

    private static func resolveWithTimeout(_ resolver: @escaping Resolver, timeout: TimeInterval, cancelToken: AntigravityCancelToken) async -> LookupOutcome {
        if cancelToken.isCancelled { return .cancelled }
        return await withCheckedContinuation { continuation in
            let box = LookupBox(continuation)
            cancelToken.onCancel { box.finish(.cancelled) }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                box.finish(.timedOut)
            }
            DispatchQueue.global(qos: .utility).async {
                let found = resolver()
                box.finish(cancelToken.isCancelled ? .cancelled : .resolved(found))
            }
        }
    }

    private func finish(requestID: Int, retryPaused: Bool, outcome: Result<UsageSnapshot, Error>) {
        lock.lock()
        if case .failure(let error) = outcome, (error as? AntigravityReaderError) == .paused {
            isPaused = true
            _snapshot = nil
            pauseStore?.save(true)
        }
        guard requestID == generation else {
            let notify = _onChange
            lock.unlock()
            notify?()
            return
        }
        _busy = false
        activeCancel = nil
        if !stopped && _enabled {
            switch outcome {
            case .success(let snap):
                _snapshot = snap
                rawState = snap.state
                if snap.state.isQuota || snap.state == .incomplete {
                    if retryPaused { isPaused = false; pauseStore?.save(false) }
                    _consecutiveFailures = 0
                } else {
                    _consecutiveFailures = min(_consecutiveFailures + 1, 100)
                }
            case .failure(let error):
                if let readerError = error as? AntigravityReaderError {
                    if readerError != .cancelled {
                        rawState = readerError.meterState
                        _consecutiveFailures = min(_consecutiveFailures + 1, 100)
                    }
                } else {
                    rawState = .unavailable
                    _consecutiveFailures = min(_consecutiveFailures + 1, 100)
                }
            }
        }
        let notify = _onChange
        lock.unlock()
        notify?()
    }

    public func setEnabled(_ value: Bool, userAction: Bool = true) {
        var shouldRefresh = false
        var toCancel: AntigravityCancelToken?
        lock.lock()
        guard !stopped && (_enabled != value || awaitingPath) else { lock.unlock(); return }
        let retryPaused = !_enabled && value && userAction && isPaused
        _enabled = value
        awaitingPath = false
        toCancel = cancelLocked()
        if !_enabled {
            rawState = .disabled
        } else {
            _consecutiveFailures = 0
            rawState = resolver == nil ? demoState : (online ? .loading : .offline)
            shouldRefresh = resolver != nil && online && !sleeping
        }
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        notify?()
        if shouldRefresh { _ = refresh(manual: retryPaused) }
    }

    public func awaitPath() {
        var toCancel: AntigravityCancelToken?
        lock.lock()
        guard resolver != nil, !stopped else { lock.unlock(); return }
        toCancel = forgetPathLocked()
        awaitingPath = true
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        notify?()
    }

    public func reconnect() {
        var toCancel: AntigravityCancelToken?
        lock.lock()
        guard resolver != nil, !stopped else { lock.unlock(); return }
        toCancel = forgetPathLocked()
        awaitingPath = false
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        notify?()
        _ = refresh()
    }

    public func network(_ available: Bool) {
        var toCancel: AntigravityCancelToken?
        var shouldRefresh = false
        lock.lock()
        guard resolver != nil, !stopped else { lock.unlock(); return }
        online = available
        if !available {
            toCancel = cancelLocked()
            if _enabled { rawState = .offline }
        } else if _enabled {
            _consecutiveFailures = 0
            shouldRefresh = true
        }
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        notify?()
        if shouldRefresh { _ = refresh() }
    }

    public func sleep() {
        var toCancel: AntigravityCancelToken?
        lock.lock()
        sleeping = true
        toCancel = cancelLocked()
        let notify = _onChange
        lock.unlock()
        toCancel?.cancel()
        notify?()
    }

    public func wake() {
        var shouldRefresh = false
        lock.lock()
        sleeping = false
        lastAttempt = nil
        shouldRefresh = _enabled && online && !awaitingPath && resolver != nil
        lock.unlock()
        if shouldRefresh { _ = refresh() }
    }

    // A prior sleep, disconnect or disable may already have cleared the busy flag.
    public func stop(waitUpTo timeout: TimeInterval = 0) {
        let deadline = DispatchTime.now() + max(0, timeout)
        lock.lock()
        stopped = true
        let toCancel = cancelLocked()
        lock.unlock()
        toCancel?.cancel()
        guard timeout > 0 else { retryPauseSave(); return }
        guard pendingRuns.wait(timeout: deadline) == .success, let pauseStore else { return }
        // A cancelled run may just have queued a late charge. Retry a failed write
        // once, sharing the original deadline with both the run and the first write.
        guard pauseStore.wait(until: deadline) else { return }
        pauseStore.retry()
        pauseStore.wait(until: deadline)
    }

    public func stopAndWait(timeout: TimeInterval = 3) async {
        stop()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .utility).async { [self] in
                stop(waitUpTo: timeout)
                continuation.resume()
            }
        }
    }

    private func forgetPathLocked() -> AntigravityCancelToken? {
        let toCancel = cancelLocked()
        _consecutiveFailures = 0
        _snapshot = nil
        rawState = !_enabled ? .disabled : (online ? .loading : .offline)
        return toCancel
    }

    private func cancelLocked() -> AntigravityCancelToken? {
        generation += 1
        let toCancel = activeCancel
        activeCancel = nil
        _busy = false
        lastAttempt = nil
        return toCancel
    }
}
