import Foundation
import Darwin

enum ClaudeStorage {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Looppix Meter")
    }

    static func prepare(_ dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard ClaudeLocator.local(dir.path), lstat(dir.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == geteuid() else { throw CocoaError(.fileWriteNoPermission) }
    }
    static func read(_ url: URL) throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw CocoaError(.fileReadNoPermission)
        }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), info.st_uid == geteuid(),
              info.st_nlink == 1, ClaudeLocator.local(url.path) else { throw CocoaError(.fileReadNoPermission) }
        return try file.readToEnd() ?? Data()
    }
    static func write(_ data: Data, to url: URL, cancel: ClaudeCancelToken? = nil) throws {
        let dir = url.deletingLastPathComponent()
        try prepare(dir)
        let tmp = dir.appendingPathComponent(UUID().uuidString + ".tmp")
        let fd = open(tmp.path, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { unlink(tmp.path) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
        if cancel?.isCancelled == true { throw CancellationError() }
        guard rename(tmp.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}

/// An independently readable setting. UserDefaults cannot distinguish a corrupt domain from a new installation.
public final class ClaudePauseStore: @unchecked Sendable {
    private struct Setting: Codable { let paused: Bool }
    private let lock = NSLock()
    private let url: URL
    private let marker: URL
    private let queue = DispatchQueue(label: "studio.looppix.meter.pause")
    private let writes = DispatchGroup()
    private let write: @Sendable (Data, URL) throws -> Void
    private var value = false, uncertain = false, saveFailed = false, pending = false
    private var revision = 0, writing = false

    public convenience init(directory: URL? = nil, settingsUnreadable: Bool = false) {
        self.init(directory: directory, settingsUnreadable: settingsUnreadable) { try ClaudeStorage.write($0, to: $1) }
    }
    init(directory: URL?, settingsUnreadable: Bool = false, write: @escaping @Sendable (Data, URL) throws -> Void) {
        self.write = write
        let dir = directory ?? ClaudeStorage.directory
        url = dir.appendingPathComponent("claude-pause.json")
        marker = dir.appendingPathComponent("claude-paused")
        if settingsUnreadable { value = true; uncertain = true; return }
        do {
            if let data = try ClaudeStorage.read(url) { value = try JSONDecoder().decode(Setting.self, from: data).paused }
            var info = stat()
            if lstat(marker.path, &info) == 0 { value = true }
            else if errno != ENOENT { throw CocoaError(.fileReadUnknown) }
        } catch {
            value = true
            uncertain = true
        }
    }
    public var paused: Bool { lock.lock(); defer { lock.unlock() }; return value }
    public var pendingWrite: Bool { lock.lock(); defer { lock.unlock() }; return pending }
    public var detail: String {
        lock.lock(); defer { lock.unlock() }
        var message = uncertain ? I18n.t("quota.detail.claude.pauseUncertain") : MeterState.paused.detail(for: .claude)
        if saveFailed { message = I18n.t("mac.pauseFailed") + message }
        return message
    }
    func save(_ paused: Bool) {
        lock.lock(); defer { lock.unlock() }
        value = paused
        pending = true
        saveFailed = false
        enqueueLocked()
    }
    func retry() {
        lock.lock(); defer { lock.unlock() }
        if pending && !writing { enqueueLocked() }
    }
    @discardableResult
    func wait(until deadline: DispatchTime) -> Bool {
        writes.wait(timeout: deadline) == .success
    }
    // Submit under the short state lock so queue order matches the in-memory changes.
    // No file operation takes that lock, including marker creation on failure.
    private func enqueueLocked() {
        revision += 1
        let id = revision, paused = value
        writing = true
        queue.async(group: writes) { [self] in
            var saved = false, backup = false
            do {
                try write(JSONEncoder().encode(Setting(paused: paused)), url)
                if !paused && unlink(marker.path) != 0 && errno != ENOENT { throw CocoaError(.fileWriteUnknown) }
                saved = true
            } catch {
                if paused {
                    let fd = open(marker.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
                    if fd >= 0 { close(fd); backup = true }
                    else if errno == EEXIST { backup = true }
                }
            }
            lock.lock(); defer { lock.unlock() }
            guard id == revision else { return }
            writing = false
            pending = !saved
            saveFailed = !saved && !backup
            if saved && !paused { uncertain = false }
        }
    }
}
