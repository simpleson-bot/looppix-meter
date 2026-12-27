import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct UsageIndexResult: Sendable {
    public let tasks: [SettledTask]
    public let activeCount: Int
    public let fileCount: Int
    public let skippedRecords: Int
    public let unreadableFiles: Int
    public let bytesRead: UInt64

    public init(tasks: [SettledTask], activeCount: Int = 0, fileCount: Int = 0, skippedRecords: Int = 0,
                unreadableFiles: Int = 0, bytesRead: UInt64 = 0) {
        self.tasks = tasks; self.activeCount = activeCount; self.fileCount = fileCount
        self.skippedRecords = skippedRecords; self.unreadableFiles = unreadableFiles; self.bytesRead = bytesRead
    }
}
private struct LogCursor: Codable {
    var inode: UInt64 = 0, offset: UInt64 = 0
    var droppingLongLine = false
    var state = TaskLogState()
}
private struct IndexCache: Codable {
    static let currentVersion = 5
    var version = currentVersion
    var files: [String: LogCursor] = [:]
}

/// Use only on a serial worker queue. Streaming scan, then incremental tails; does not launch Codex or make network requests.
public final class UsageIndex: @unchecked Sendable {
    private let lock = NSLock()
    public let codexHome: URL
    private let cacheURL: URL?
    private var cache = IndexCache()
    private var pendingWrite = false
    public init(codexHome: URL, cacheURL: URL? = nil) {
        self.codexHome = codexHome; self.cacheURL = cacheURL
        if let cacheURL, let data = try? Data(contentsOf: cacheURL), let saved = try? JSONDecoder().decode(IndexCache.self, from: data), saved.version == IndexCache.currentVersion {
            cache = saved
        } else if let cacheURL, FileManager.default.fileExists(atPath: cacheURL.path) {
            pendingWrite = true
        }
    }
    /// The file belongs to this user alone from its first byte on. Never touches one that is already there.
    static func writePrivate(_ data: Data, to url: URL) throws {
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
    }
    public func scan() -> UsageIndexResult {
        lock.lock(); defer { lock.unlock() }
        let manager = FileManager.default
        var urls: [URL] = []
        for name in ["sessions", "archived_sessions"] {
            if let files = manager.enumerator(at: codexHome.appendingPathComponent(name), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in files where url.pathExtension == "jsonl" {
                    if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { urls.append(url) }
                }
            }
        }
        var unreadable = 0
        var bytes: UInt64 = 0
        let valid = Set(urls.map(\.path))
        // Removed history should disappear from statistics too.
        for key in Array(cache.files.keys) where !valid.contains(key) { cache.files.removeValue(forKey: key); pendingWrite = true }
        for url in urls.sorted(by: { $0.path < $1.path }) {
            do {
                let attrs = try manager.attributesOfItem(atPath: url.path)
                let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
                let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
                var cursor = cache.files[url.path] ?? LogCursor()
                if cursor.inode != inode || cursor.offset > size { cursor = LogCursor(); cursor.inode = inode }
                let initialOffset = cursor.offset
                guard size > cursor.offset else {
                    if cache.files[url.path]?.inode != cursor.inode || cache.files[url.path]?.offset != cursor.offset { cache.files[url.path] = cursor; pendingWrite = true }; continue
                }
                let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
                try handle.seek(toOffset: cursor.offset)
                var buffer = Data(), readPosition = cursor.offset
                let limit = 2 * 1024 * 1024
                while readPosition < size {
                    let block = try handle.read(upToCount: Int(min(1024 * 1024, size - readPosition))) ?? Data()
                    if block.isEmpty { break }
                    bytes += UInt64(block.count); readPosition += UInt64(block.count)
                    var start = block.startIndex
                    while start < block.endIndex {
                        let end = block[start...].firstIndex(of: 10)
                        let segmentEnd = end ?? block.endIndex
                        if !cursor.droppingLongLine {
                            if buffer.count + (segmentEnd - start) <= limit { buffer.append(block[start..<segmentEnd]) }
                            else {
                                let prefix = String(decoding: buffer.prefix(256), as: UTF8.self)
                                if ["token_count", "task_started", "task_complete", "turn_aborted", "session_meta", "turn_context"].contains(where: { prefix.contains("\"" + $0 + "\"") }) { cursor.state.malformedRecords += 1; cursor.state.pending?.partial = true }
                                buffer.removeAll(keepingCapacity: true); cursor.droppingLongLine = true
                            }
                        }
                        if let end {
                            if !cursor.droppingLongLine { cursor.state.consume(buffer) }
                            buffer.removeAll(keepingCapacity: true); cursor.droppingLongLine = false
                            cursor.offset = readPosition - UInt64(block.endIndex - end - 1)
                            start = end + 1
                        } else { start = block.endIndex }
                    }
                }
                // Re-read an unfinished line next time. Oversized lines may safely resume while discarding.
                if cursor.droppingLongLine { cursor.offset = readPosition }
                if cursor.offset != initialOffset || cache.files[url.path] == nil { pendingWrite = true; cache.files[url.path] = cursor }
            } catch { unreadable += 1 }
        }
        if pendingWrite, let cacheURL {
            let folder = cacheURL.deletingLastPathComponent()
            let temp = folder.appendingPathComponent(cacheURL.lastPathComponent + "." + UUID().uuidString + ".tmp")
            defer { if pendingWrite { try? manager.removeItem(at: temp) } }
            do {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let encoded = try JSONEncoder().encode(cache)
                try Self.writePrivate(encoded, to: temp)
                if rename(temp.path, cacheURL.path) == 0 {
                    pendingWrite = false
                }
            } catch { /* Keep pendingWrite = true so the next scan retries even without new log bytes. */ }
        }
        let states = cache.files.values.map(\.state)
        return UsageIndexResult(tasks: TaskUsageSummary.deduplicated(states.flatMap { Array($0.tasks.values) }), activeCount: Set(states.compactMap { $0.pending?.id }).count, fileCount: urls.count, skippedRecords: states.reduce(0) { $0 + $1.malformedRecords }, unreadableFiles: unreadable, bytesRead: bytes)
    }
}
