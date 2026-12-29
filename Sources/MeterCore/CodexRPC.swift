import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum ReaderError: Error, Equatable {
    case missing, launchFailed, login, timeout, processExited, invalidResponse, cancelled
}

// One bounded local JSON-RPC process per refresh. No token/config file parsing.
public final class CodexRPC: @unchecked Sendable {
    private let lock = NSLock()
    private let running = DispatchGroup()
    private let afterSpawn: (@Sendable (pid_t) -> Void)?
    private var cancelled = false
    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }
    public init() { afterSpawn = nil }
    init(afterSpawn: @escaping @Sendable (pid_t) -> Void) { self.afterSpawn = afterSpawn }

    public func cancel(waitForExit: Bool = false) {
        lock.lock(); cancelled = true; lock.unlock()
        if waitForExit { _ = running.wait(timeout: .now() + 0.75) }
    }
    public func fetch(path: String, timeout: TimeInterval = 20) throws -> UsageSnapshot {
        lock.lock()
        if cancelled { lock.unlock(); throw ReaderError.cancelled }
        running.enter()
        lock.unlock()
        defer { running.leave() }

        let input = Pipe(), output = Pipe()
        #if canImport(Darwin)
        // A server can close stdin after initialize but before our next write.
        // Suppress SIGPIPE on this pipe only, so FileHandle throws EPIPE and
        // the reader reports processExited instead of terminating the app.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw ReaderError.launchFailed }
        #endif
        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw ReaderError.launchFailed }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawn_file_actions_adddup2(&actions, input.fileHandleForReading.fileDescriptor, STDIN_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, STDOUT_FILENO) == 0,
              posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0 else {
            throw ReaderError.launchFailed
        }
        // A menu-bar app launched by Finder has a minimal PATH.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [URL(fileURLWithPath: path).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        let pid: pid_t
        do {
            pid = try QuotaProcess.spawnGroup(path: path, arguments: ["app-server", "--listen", "stdio://"],
                                               environment: env, actions: &actions, cancelled: { self.isCancelled })
        } catch {
            if isCancelled { throw ReaderError.cancelled }
            throw (error as? AntigravityReaderError) == .missing ? ReaderError.missing : ReaderError.launchFailed
        }
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        let inbox = Inbox()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { inbox.end() } else { inbox.append(data) }
        }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            try? input.fileHandleForWriting.close()
            _ = QuotaProcess.finishProcessGroup(pid)
            try? output.fileHandleForReading.close()
        }
        // Only this worker owns the group, including when cancellation raced the launch.
        afterSpawn?(pid)
        if isCancelled { throw ReaderError.cancelled }
        let deadline = Date().addingTimeInterval(timeout)
        func send(_ object: [String: Any]) throws {
            if isCancelled { throw ReaderError.cancelled }
            do {
                var data = try JSONSerialization.data(withJSONObject: object); data.append(10)
                try input.fileHandleForWriting.write(contentsOf: data)
            } catch {
                if isCancelled { throw ReaderError.cancelled }
                throw ReaderError.processExited
            }
        }
        func response(_ id: Int) throws -> [String: Any] {
            let message: [String: Any]
            do { message = try inbox.wait(id: id, deadline: deadline, pid: pid, cancelled: { self.isCancelled }) }
            catch {
                if isCancelled { throw ReaderError.cancelled }
                throw error
            }
            if isCancelled { throw ReaderError.cancelled }
            if let error = message["error"] as? [String: Any] {
                let text = (error["message"] as? String ?? "").lowercased()
                if ["auth", "login", "sign in", "unauthorized", "not logged"].contains(where: text.contains) { throw ReaderError.login }
                throw ReaderError.invalidResponse
            }
            guard let result = message["result"] as? [String: Any] else { throw ReaderError.invalidResponse }
            return result
        }
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "looppix_meter", "title": "Looppix Meter", "version": "0.10.0"]]])
        _ = try response(1)
        try send(["method": "initialized", "params": [:]])
        try send(["id": 2, "method": "account/rateLimits/read"])
        return UsageParser.parse(try response(2))
    }
}

private final class Inbox: @unchecked Sendable {
    private let condition = NSCondition()
    private var buffer = Data(), messages: [Int: [String: Any]] = [:], ended = false, oversized = false
    func append(_ data: Data) {
        condition.lock(); defer { condition.broadcast(); condition.unlock() }
        buffer.append(data)
        if buffer.count > 4_000_000 { oversized = true; buffer.removeAll(); return }
        while let index = buffer.firstIndex(of: 10) {
            let line = buffer.prefix(upTo: index); buffer.removeSubrange(...index)
            if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let id = object["id"] as? Int, id == 1 || id == 2 { messages[id] = object }
        }
    }
    func end() { condition.lock(); ended = true; condition.broadcast(); condition.unlock() }
    func wait(id: Int, deadline: Date, pid: pid_t, cancelled: () -> Bool) throws -> [String: Any] {
        condition.lock(); defer { condition.unlock() }
        var drainUntil: DispatchTime?
        while true {
            if cancelled() { throw ReaderError.cancelled }
            if let message = messages.removeValue(forKey: id) { return message }
            if oversized { throw ReaderError.invalidResponse }
            if ended { throw ReaderError.processExited }
            if Date() >= deadline { throw ReaderError.timeout }
            // A wrapper can exit while a descendant still holds stdout open. Leave
            // the PID reserved for group cleanup and allow buffered replies to arrive.
            if let drainUntil {
                if DispatchTime.now() >= drainUntil { throw ReaderError.processExited }
            } else {
                var info = siginfo_t()
                if waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0 {
                    if info.si_pid == pid { drainUntil = .now() + .milliseconds(150) }
                } else if errno != EINTR { throw ReaderError.processExited }
            }
            condition.wait(until: min(deadline, Date().addingTimeInterval(0.05)))
        }
    }
}
