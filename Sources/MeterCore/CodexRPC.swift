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
    private var current: Process?
    private var activeInbox: Inbox?
    private var cancelled = false
    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }
    public init() {}
    public func cancel(waitForExit: Bool = false) {
        lock.lock(); cancelled = true; let process = current; let inbox = activeInbox; lock.unlock()
        inbox?.cancel()
        if let process, process.isRunning { process.terminate() }
        if waitForExit, let process {
            let deadline = Date().addingTimeInterval(0.75)
            while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            if process.processIdentifier > 0 { process.waitUntilExit() }
        }
    }
    public func fetch(path: String, timeout: TimeInterval = 20) throws -> UsageSnapshot {
        let process = Process(), input = Pipe(), output = Pipe()
        #if canImport(Darwin)
        // A server can close stdin after initialize but before our next write.
        // Suppress SIGPIPE on this pipe only, so FileHandle throws EPIPE and
        // the reader reports processExited instead of terminating the app.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw ReaderError.launchFailed }
        #endif
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.standardInput = input; process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // A menu-bar app launched by Finder has a minimal PATH.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [URL(fileURLWithPath: path).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        process.environment = env
        let inbox = Inbox()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { inbox.end() } else { inbox.append(data) }
        }
        process.terminationHandler = { _ in inbox.end() }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            try? input.fileHandleForWriting.close()
            if process.isRunning {
                process.terminate()
                let end = Date().addingTimeInterval(0.5)
                while process.isRunning && Date() < end { Thread.sleep(forTimeInterval: 0.01) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            if process.processIdentifier > 0 { process.waitUntilExit() }
            try? output.fileHandleForReading.close()
            lock.lock(); if current === process { current = nil; activeInbox = nil }; lock.unlock()
        }
        lock.lock()
        if cancelled { lock.unlock(); throw ReaderError.cancelled }
        current = process; activeInbox = inbox
        do { try process.run(); lock.unlock() } catch {
            lock.unlock()
            throw FileManager.default.fileExists(atPath: path) ? ReaderError.launchFailed : ReaderError.missing
        }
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
            do { message = try inbox.wait(id: id, deadline: deadline) }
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
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "looppix_meter", "title": "Looppix Meter", "version": "0.9.8"]]])
        _ = try response(1)
        try send(["method": "initialized", "params": [:]])
        try send(["id": 2, "method": "account/rateLimits/read"])
        return UsageParser.parse(try response(2))
    }
}

private final class Inbox: @unchecked Sendable {
    private let condition = NSCondition()
    private var buffer = Data(), messages: [Int: [String: Any]] = [:], ended = false, oversized = false, cancelled = false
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
    func cancel() { condition.lock(); cancelled = true; condition.broadcast(); condition.unlock() }
    func wait(id: Int, deadline: Date) throws -> [String: Any] {
        condition.lock(); defer { condition.unlock() }
        while true {
            if cancelled { throw ReaderError.cancelled }
            if let message = messages.removeValue(forKey: id) { return message }
            if oversized { throw ReaderError.invalidResponse }
            if ended { throw ReaderError.processExited }
            if Date() >= deadline { throw ReaderError.timeout }
            condition.wait(until: min(deadline, Date().addingTimeInterval(0.2)))
        }
    }
}
