import Foundation
import Darwin
import CryptoKit

public struct ClaudeTokens: Codable, Equatable, Sendable {
    public let uncached: Int64, cacheCreation: Int64, cacheRead: Int64, output: Int64
    public init(uncached: Int64 = 0, cacheCreation: Int64 = 0, cacheRead: Int64 = 0, output: Int64 = 0) {
        self.uncached = uncached; self.cacheCreation = cacheCreation; self.cacheRead = cacheRead; self.output = output
    }
    public var input: Int64 { uncached + cacheCreation + cacheRead }
    public var total: Int64 { input + output }
    public var cacheReadShare: Double? { input > 0 ? TaskUsageSummary.share(cacheRead, of: input) : nil }
    public var cachedShare: Double { TaskUsageSummary.share(cacheRead, of: total) }
    fileprivate var valid: Bool { [uncached,cacheCreation,cacheRead,output].allSatisfy { (0...100_000_000).contains($0) } }
    fileprivate func maxima(_ b: Self) -> Self {
        Self(uncached: max(uncached,b.uncached), cacheCreation: max(cacheCreation,b.cacheCreation),
             cacheRead: max(cacheRead,b.cacheRead), output: max(output,b.output))
    }
    public static func + (a: Self, b: Self) -> Self {
        Self(uncached: a.uncached + b.uncached, cacheCreation: a.cacheCreation + b.cacheCreation,
             cacheRead: a.cacheRead + b.cacheRead, output: a.output + b.output)
    }
}

public struct ClaudeProjectDay: Equatable, Sendable {
    /// Start of the local calendar day, in the zone used to scan.
    public let day: Date
    public let project: String
    public let tokens: ClaudeTokens
    public let messages: Int
    public init(day: Date, project: String, tokens: ClaudeTokens, messages: Int) {
        self.day = day; self.project = project; self.tokens = tokens; self.messages = messages
    }
}
public struct ClaudeUsageResult: Equatable, Sendable {
    public let rows: [ClaudeProjectDay]
    public let files: Int, skipped: Int, unreadable: Int
    public let bytesRead: Int64
    public var incomplete: Bool { skipped != 0 || unreadable != 0 }
    public var messages: Int { rows.reduce(0) { $0 + $1.messages } }
    public init(rows: [ClaudeProjectDay], files: Int = 0, skipped: Int = 0, unreadable: Int = 0, bytesRead: Int64 = 0) {
        self.rows = rows; self.files = files; self.skipped = skipped; self.unreadable = unreadable; self.bytesRead = bytesRead
    }
}
public struct ClaudeProject: Identifiable, Equatable, Sendable {
    public let id: String
    public let tokens: ClaudeTokens
    public let messages: Int
    public var name: String { TaskUsageSummary.projectName(id) }
    public var total: Int64 { tokens.total }
}

public enum ClaudeUsageSummary {
    public static func filter(_ rows: [ClaudeProjectDay], days: Int, now: Date = Date(), offsetDays: Int = 0,
                              calendar: Calendar = .current) -> [ClaudeProjectDay] {
        guard let end = calendar.date(byAdding: .day, value: -offsetDays, to: calendar.startOfDay(for: now)) else { return [] }
        let start = days == 0 ? Date.distantPast : calendar.date(byAdding: .day, value: 1-days, to: end) ?? end
        return rows.filter { $0.day >= start && $0.day <= end }
    }
    public static func sum(_ rows: [ClaudeProjectDay]) -> ClaudeTokens {
        rows.reduce(ClaudeTokens()) { $0 + $1.tokens }
    }
    public static func daily(_ rows: [ClaudeProjectDay]) -> [Date: ClaudeTokens] {
        Dictionary(grouping: rows, by: \.day).mapValues { sum($0) }
    }
    // Only normalize grouping keys. Never change a path used to open a file or the name shown to the user.
    static func folder(_ path: String) -> String {
        var s = path.precomposedStringWithCanonicalMapping
        if !s.hasPrefix("/") { s = s.replacingOccurrences(of: "\\", with: "/") }
        if s.hasPrefix("//?/") { s.removeFirst(4) }
        while s.last == "/" && s != "/" { s.removeLast() }
        return s.uppercased()
    }
    /// The one rule for "the same folder": grouping, opening, selecting and telling sources apart all use it.
    public static func sameProject(_ a: String, _ b: String) -> Bool { folder(a) == folder(b) }
    public static func projects(_ rows: [ClaudeProjectDay]) -> [ClaudeProject] {
        let groups = Dictionary(grouping: rows) { folder($0.project) }
        let items = groups.values.map { group in
            ClaudeProject(id: group[0].project, tokens: sum(group), messages: group.reduce(0) { $0 + $1.messages })
        }
        return items.sorted { $0.total == $1.total ? $0.id < $1.id : $0.total > $1.total }
    }
}

/// Only decode the metadata we use. No content, title, or tool payload enters the index.
private struct ClaudeRecord: Decodable {
    struct Message: Decodable {
        struct Counts: Decodable {
            let input_tokens: Int64, cache_creation_input_tokens: Int64, cache_read_input_tokens: Int64, output_tokens: Int64
        }
        let id: String?
        let usage: Counts
    }
    enum CodingKeys: String, CodingKey { case type, cwd, timestamp, requestId, message }
    let sample: Sample?
    let key: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: .type) == "assistant" else { sample = nil; key = nil; return }
        let project = try c.decode(String.self, forKey: .cwd)
        let time = try c.decode(String.self, forKey: .timestamp)
        let message = try c.decode(Message.self, forKey: .message)
        let u = message.usage
        let tokens = ClaudeTokens(uncached: u.input_tokens, cacheCreation: u.cache_creation_input_tokens,
                                  cacheRead: u.cache_read_input_tokens, output: u.output_tokens)
        func identifier(_ raw: String?) throws -> String {
            guard let raw else { return "" }
            guard raw.utf16.count <= 1024 else { throw CocoaError(.fileReadCorruptFile) }
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : raw
        }
        let id = try identifier(message.id)
        let request = try identifier(c.decodeIfPresent(String.self, forKey: .requestId))
        guard !id.isEmpty || !request.isEmpty, tokens.valid, Sample.validProject(project), time.contains("T"),
              let at = TaskLogState.date(time) else { throw CocoaError(.fileReadCorruptFile) }
        key = digest(Data("\(id.utf16.count):\(id)\(request)".utf8))
        sample = Sample(at: at, project: project.precomposedStringWithCanonicalMapping, tokens: tokens)
    }
}

private func digest(_ data: Data) -> String {
    let hex = Array("0123456789abcdef".utf8)
    var bytes: [UInt8] = []
    for b in SHA256.hash(data: data) { bytes.append(hex[Int(b >> 4)]); bytes.append(hex[Int(b & 15)]) }
    return String(decoding: bytes, as: UTF8.self)
}

private struct Sample: Codable {
    let at: Date
    let project: String
    var tokens: ClaudeTokens
    static func validProject(_ path: String) -> Bool {
        guard path.utf16.count <= 32767, path.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        return path.hasPrefix("/") || path.range(of: #"^[A-Za-z]:[/\\]"#, options: .regularExpression) != nil
    }
    func merged(_ other: Sample) -> Sample {
        var first = at < other.at || (at == other.at && project < other.project) ? self : other
        first.tokens = tokens.maxima(other.tokens)
        return first
    }
}

private struct ClaudeCursor: Codable {
    var inode: UInt64
    var birth: String
    var modified: String
    var size: Int64
    var offset: Int64 = 0
    var skipped = 0
    var samples: [String: Sample] = [:]
    var fingerprint = ""
    var valid: Bool {
        guard offset >= 0, offset <= size, skipped >= 0, Int64(skipped) <= offset - Int64(samples.count),
              fingerprint.count == 32, fingerprint.allSatisfy(\.isHexDigit) else { return false }
        return samples.allSatisfy { key, value in
            (64...80).contains(key.count) && key.allSatisfy(\.isHexDigit) && Sample.validProject(value.project) && value.tokens.valid
        }
    }
    mutating func consume(_ data: Data, decoder: JSONDecoder) {
        let line = data.starts(with: [239,187,191]) ? Data(data.dropFirst(3)) : data
        if line.allSatisfy({ $0 == 13 }) { return }
        guard let r = try? decoder.decode(ClaudeRecord.self, from: line) else { skipped += 1; return }
        guard var key = r.key, let sample = r.sample else { return }
        // Keep different times separate until the as-of filter has run.
        if let prior = samples[key], prior.at != sample.at {
            key += String(sample.at.timeIntervalSinceReferenceDate.bitPattern, radix: 16)
        }
        samples[key] = samples[key]?.merged(sample) ?? sample
    }
}
private struct ClaudeCache: Codable {
    let version: Int
    let projects: String
    let files: [String: ClaudeCursor]
}

private func checkUsageCancellation(_ token: ClaudeCancelToken?) throws {
    if token?.isCancelled == true || Task.isCancelled { throw CancellationError() }
}

/// A single serial worker owns the index. Scans publish only a completed traversal.
public final class ClaudeUsageIndex {
    public static var defaultCacheURL: URL { ClaudeStorage.directory.appendingPathComponent("claude-usage-mac-v1.json") }
    private let home: URL
    private let cacheURL: URL?
    private let uptime: () -> TimeInterval
    private var source: String?
    private var files: [String: ClaudeCursor] = [:]
    private var nextWrite: TimeInterval = 0
    public private(set) var pendingWrite = false
    private var summary: [ClaudeProjectDay]?
    private var summarizedAt = Date.distantPast
    private var nextSample: Date?
    private var zone: TimeZone?
    private let decoder = JSONDecoder()
    public init(configDirectory: URL, cacheURL: URL? = nil, uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        home = configDirectory; self.cacheURL = cacheURL; self.uptime = uptime
    }

    public static func resolveProjects(_ config: URL) -> String? {
        guard config.isFileURL, ClaudeLocator.directory(config.path) else { return nil }
        let projects = config.appendingPathComponent("projects")
        guard let resolved = realpath(projects.path, nil) else { return nil }
        defer { free(resolved) }
        let path = String(cString: resolved)
        return ClaudeLocator.directory(path) ? path : nil
    }
    private func load(_ root: String, _ token: ClaudeCancelToken?) throws -> [String: ClaudeCursor] {
        guard let cacheURL, let data = try? ClaudeStorage.read(cacheURL),
              let cache = try? decoder.decode(ClaudeCache.self, from: data),
              cache.version == 1, cache.projects == root else { return [:] }
        for (name, cursor) in cache.files {
            try checkUsageCancellation(token)
            guard name.lowercased().hasSuffix(".jsonl"), cursor.valid else { return [:] }
        }
        return cache.files
    }
    public func flush(cancelToken: ClaudeCancelToken? = nil) throws {
        try checkUsageCancellation(cancelToken)
        guard pendingWrite, let cacheURL, let source else { return }
        nextWrite = 0
        do {
            let data = try JSONEncoder().encode(ClaudeCache(version: 1, projects: source, files: files))
            try checkUsageCancellation(cancelToken)
            try ClaudeStorage.write(data, to: cacheURL, cancel: cancelToken)
            nextWrite = uptime() + 15
            pendingWrite = false
        } catch is CancellationError { throw CancellationError() }
        catch { /* Retry on the next scan, even without new bytes. */ }
    }

    private func fingerprint(_ file: FileHandle, _ offset: Int64) throws -> String {
        let head = min(4096, offset), tail = min(4096, offset - head)
        var data = Data()
        for (start, length) in [(Int64(0), head), (offset - tail, tail)] where length > 0 {
            try file.seek(toOffset: UInt64(start))
            guard let block = try file.read(upToCount: Int(length)), block.count == Int(length) else { throw CocoaError(.fileReadUnknown) }
            data.append(block)
        }
        return String(digest(data).prefix(32))
    }

    private func readFile(_ path: String, old: ClaudeCursor?, bytes: inout Int64,
                          token: ClaudeCancelToken?) throws -> ClaudeCursor? {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_nlink == 1, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            throw CocoaError(.fileReadUnknown)
        }
        let size = info.st_size
        let birth = "\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)"
        let modified = "\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)"
        var cursor = ClaudeCursor(inode: info.st_ino, birth: birth, modified: modified, size: size)
        if let old, old.inode == info.st_ino, old.birth == birth {
            if old.size == size && old.modified == modified { return nil }
            if old.size < size, try fingerprint(file, old.offset) == old.fingerprint {
                cursor = old
                cursor.size = size
                cursor.modified = modified
            }
        }
        var position = cursor.offset
        try file.seek(toOffset: UInt64(position))
        var line = Data(), oversized = false
        while position < size {
            try checkUsageCancellation(token)
            let count = Int(min(128 * 1024, size - position))
            guard let block = try file.read(upToCount: count), !block.isEmpty else { throw CocoaError(.fileReadUnknown) }
            position += Int64(block.count)
            bytes += Int64(block.count)
            var start = block.startIndex
            while start < block.endIndex {
                let lf = block[start...].firstIndex(of: 10)
                let end = lf ?? block.endIndex
                if line.count + end - start > 16 * 1024 * 1024 { oversized = true }
                if !oversized { line.append(block[start..<end]) }
                guard let lf else { break }
                if oversized { cursor.skipped += 1 } else { cursor.consume(line, decoder: decoder) }
                oversized = false
                line.removeAll(keepingCapacity: true)
                start = lf + 1
                cursor.offset = position - Int64(block.endIndex - start)
            }
        }
        cursor.fingerprint = try fingerprint(file, cursor.offset)
        return cursor
    }

    public func scan(now: Date = Date(), timeZone: TimeZone = .current, cancelToken: ClaudeCancelToken? = nil) throws -> ClaudeUsageResult {
        try checkUsageCancellation(cancelToken)
        return try scan(root: Self.resolveProjects(home), now: now, timeZone: timeZone, token: cancelToken)
    }

    fileprivate func scan(root: String?, now: Date, timeZone: TimeZone, token: ClaudeCancelToken?) throws -> ClaudeUsageResult {
        try checkUsageCancellation(token)
        if source != root {
            let restored: [String: ClaudeCursor]
            if let root { restored = try load(root, token) } else { restored = [:] }
            source = root
            summary = nil
            nextWrite = 0
            pendingWrite = false
            files = restored
        }
        guard let root else { return ClaudeUsageResult(rows: []) }
        var current: [String: ClaudeCursor] = [:]
        var changed = false, unreadable = 0
        var bytes: Int64 = 0
        // Only the two roots may be links. O_NOFOLLOW_ANY also covers ancestor swaps after enumeration.
        func visit(_ folder: String) throws {
            try checkUsageCancellation(token)
            let fd = open(folder, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_DIRECTORY)
            guard fd >= 0 else { unreadable += 1; return }
            var volume = statfs()
            guard fstatfs(fd, &volume) == 0, (volume.f_flags & UInt32(MNT_LOCAL)) != 0 else {
                close(fd); unreadable += 1; return
            }
            guard let directory = fdopendir(fd) else { close(fd); unreadable += 1; return }
            defer { closedir(directory) }
            while true {
                try checkUsageCancellation(token)
                errno = 0
                guard let entry = readdir(directory) else {
                    if errno != 0 { unreadable += 1 }
                    break
                }
                let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                    String(cString: UnsafeRawPointer(pointer).assumingMemoryBound(to: CChar.self))
                }
                guard name != "." && name != ".." else { continue }
                let path = folder + "/" + name
                var info = stat()
                guard lstat(path, &info) == 0 else { unreadable += 1; continue }
                let kind = info.st_mode & mode_t(S_IFMT)
                if kind == mode_t(S_IFDIR) { try visit(path); continue }
                guard kind == mode_t(S_IFREG), name.lowercased().hasSuffix(".jsonl") else { continue }
                let prior = files[path]
                do {
                    if let next = try readFile(path, old: prior, bytes: &bytes, token: token) {
                        current[path] = next
                        changed = true
                    } else { current[path] = prior }
                } catch is CancellationError { throw CancellationError() }
                catch {
                    unreadable += 1
                    current[path] = prior
                }
            }
        }
        try visit(root)
        try checkUsageCancellation(token)
        if changed || current.count != files.count {
            files = current
            summary = nil
            pendingWrite = cacheURL != nil
        }
        if pendingWrite && uptime() >= nextWrite { try flush(cancelToken: token) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let due = nextSample.map { now >= $0 } ?? false
        if summary == nil || zone != timeZone || now < summarizedAt || due || !calendar.isDate(now, inSameDayAs: summarizedAt) {
            var unique: [String: Sample] = [:]
            var future: Date?
            for cursor in files.values {
                try checkUsageCancellation(token)
                for (id, sample) in cursor.samples {
                    try checkUsageCancellation(token)
                    if sample.at > now {
                        future = min(future ?? sample.at, sample.at)
                        continue
                    }
                    let key = String(id.prefix(64))
                    unique[key] = unique[key]?.merged(sample) ?? sample
                }
            }
            struct Group: Hashable { let day: Date; let project: String }
            var groups: [Group: (tokens: ClaudeTokens, count: Int)] = [:]
            for sample in unique.values {
                try checkUsageCancellation(token)
                let key = Group(day: calendar.startOfDay(for: sample.at), project: sample.project)
                let prior = groups[key] ?? (ClaudeTokens(), 0)
                groups[key] = (prior.0 + sample.tokens, prior.1 + 1)
            }
            let rows = groups.map { key, value in
                ClaudeProjectDay(day: key.day, project: key.project, tokens: value.tokens, messages: value.count)
            }
            summary = rows.sorted { $0.day == $1.day ? $0.project < $1.project : $0.day < $1.day }
            summarizedAt = now
            zone = timeZone
            nextSample = future
        }
        try checkUsageCancellation(token)
        let skipped = files.values.reduce(0) { $0 + $1.skipped }
        return ClaudeUsageResult(rows: summary ?? [], files: files.count, skipped: skipped, unreadable: unreadable, bytesRead: bytes)
    }
}

public struct ClaudeUsageState: Sendable {
    public let result: ClaudeUsageResult?
    public let busy: Bool
    public let indexedAt: Date?
    public init(result: ClaudeUsageResult? = nil, busy: Bool = false, indexedAt: Date? = nil) {
        self.result = result; self.busy = busy; self.indexedAt = indexedAt
    }
    public var empty: Bool { result?.messages == 0 && !incomplete }
    public var incomplete: Bool { result?.incomplete == true }
    public func gap(days: Int, now: Date = Date(), enabled: Bool = true, disabledByUser: Bool = false, searching: Bool = false) -> String? {
        if !enabled { return disabledByUser ? I18n.t("usage.claude.off") : (searching ? I18n.t("usage.claude.searching") : I18n.t("usage.claude.notFound")) }
        guard let result else { return I18n.t("usage.claude.indexing") }
        if result.messages == 0 { return incomplete ? I18n.t("usage.claude.unreadable") : I18n.t("usage.claude.noLogs") }
        if ClaudeUsageSummary.sum(ClaudeUsageSummary.filter(result.rows, days: days, now: now)).total > 0 { return nil }
        return days == 0 ? I18n.t("usage.claude.noUsageAll") : days == 1 ? I18n.t("usage.claude.noUsageToday") : I18n.plural("usage.claude.noUsageDays", days, ["n": days])
    }
}

/// Separate worker, independent of CLI availability. Select nil on sleep/disable and reselect on wake.
public final class ClaudeUsageMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "Looppix.ClaudeUsage", qos: .utility)
    private let cacheURL: URL?
    private let clock: @Sendable () -> Date
    private let changed: @Sendable () -> Void
    private var current = ClaudeUsageState()
    private var selected: URL?
    private var active: ClaudeCancelToken?
    private var stopped = false
    // Only accessed on queue.
    private var index: ClaudeUsageIndex?
    private var root: String?
    public var state: ClaudeUsageState { lock.lock(); defer { lock.unlock() }; return current }

    public init(cacheURL: URL? = ClaudeUsageIndex.defaultCacheURL, clock: @escaping @Sendable () -> Date = { Date() },
                changed: @escaping @Sendable () -> Void) {
        self.cacheURL = cacheURL; self.clock = clock; self.changed = changed
    }
    public func select(_ directory: URL?) {
        lock.lock()
        guard !stopped, directory != selected else { lock.unlock(); return }
        selected = directory
        active?.cancel()
        current = ClaudeUsageState(busy: directory != nil)
        let token = ClaudeCancelToken()
        active = directory == nil ? nil : token
        queue.async { [self] in
            finish()
            guard let directory, !token.isCancelled else { return }
            index = ClaudeUsageIndex(configDirectory: directory, cacheURL: cacheURL)
            poll(directory, token)
        }
        lock.unlock()
    }
    private func finish() {
        try? index?.flush()
        index = nil
        root = nil
    }
    private func poll(_ directory: URL, _ token: ClaudeCancelToken) {
        guard !token.isCancelled, let index else { return }
        let path = ClaudeUsageIndex.resolveProjects(directory)
        if root != path {
            lock.lock()
            guard active === token else { lock.unlock(); return }
            current = ClaudeUsageState(busy: true)
            root = path
            lock.unlock()
            changed()
        }
        let result: ClaudeUsageResult
        do { result = try index.scan(root: path, now: clock(), timeZone: .current, token: token) }
        catch is CancellationError { return }
        catch { result = ClaudeUsageResult(rows: [], unreadable: 1) }
        guard !token.isCancelled else { return }
        if path == ClaudeUsageIndex.resolveProjects(directory) {
            lock.lock()
            guard active === token else { lock.unlock(); return }
            let old = current.result
            let notify = current.busy || old?.files != result.files || old?.skipped != result.skipped ||
                old?.unreadable != result.unreadable || old?.rows != result.rows
            if notify { current = ClaudeUsageState(result: result, indexedAt: clock()) }
            lock.unlock()
            if notify { changed() }
        }
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in self?.poll(directory, token) }
    }
    @discardableResult
    public func stop(waitUpTo timeout: TimeInterval = 3) -> Bool {
        let done = DispatchSemaphore(value: 0)
        lock.lock()
        stopped = true
        active?.cancel()
        active = nil
        selected = nil
        current = ClaudeUsageState()
        queue.async { [self] in finish(); done.signal() }
        lock.unlock()
        return done.wait(timeout: .now() + timeout) == .success
    }
}
