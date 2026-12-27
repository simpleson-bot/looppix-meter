import Foundation

public enum UpdateState: Equatable, Sendable {
    case disabled, idle, checking, current, available, failed, cancelled
}

@MainActor public protocol UpdateSettings: AnyObject {
    var autoCheckUpdates: Bool { get set }
    var skippedUpdateBuild: Int { get set }
}

@MainActor private final class SavedUpdateSettings: UpdateSettings {
    var autoCheckUpdates: Bool {
        get { UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoCheckUpdates") }
    }
    var skippedUpdateBuild: Int {
        get { UserDefaults.standard.integer(forKey: "skippedUpdateBuild") }
        set { UserDefaults.standard.set(newValue, forKey: "skippedUpdateBuild") }
    }
}

/// All calls and change notifications run on the main actor. Only the client performs I/O.
@MainActor public final class UpdateService {
    public private(set) var state: UpdateState
    public private(set) var message: String
    public private(set) var release: UpdateRelease?
    public private(set) var lastChecked: Date?
    public private(set) var autoCheck: Bool
    public var onChange: (@MainActor () -> Void)?
    public var enabled: Bool { state != .disabled }
    public var busy: Bool { running != nil || state == .checking }
    public var shouldNotify: Bool { release.map { $0.build != skipped } ?? false }
    public var downloadURL: URL? { preview ? nil : release?.releasePageURL }

    private let installed: Int?
    private let settings: UpdateSettings?
    private let preview: Bool
    private let now: @MainActor () -> Date
    private let load: @MainActor () async throws -> UpdateRelease
    private var skipped: Int
    private var online = true
    private var sleeping = false
    private var stopped = false
    private var due: Date?
    private var automatic = false
    private var timer: Task<Void, Never>?
    private var running: Task<Void, Never>?

    public convenience init(version: String?, build: Int?, settings: UpdateSettings? = nil, preview: Bool = false) {
        self.init(version: version, build: build, settings: settings, preview: preview, now: { Date() },
                  load: { try await UpdateClient.check() })
    }

    init(version: String?, build: Int?, settings: UpdateSettings?, preview: Bool = false,
         now: @escaping @MainActor () -> Date, load: @escaping @MainActor () async throws -> UpdateRelease) {
        self.preview = preview
        self.now = now
        self.load = load
        let store: UpdateSettings? = preview ? nil : (settings ?? SavedUpdateSettings())
        self.settings = store
        autoCheck = store?.autoCheckUpdates ?? true
        skipped = store?.skippedUpdateBuild ?? 0
        if let version, UpdateManifest.validVersion(version), let build, build > 0, build <= Int32.max {
            installed = build
            state = .idle
            message = ""
        } else {
            installed = nil
            state = .disabled
            message = "无法读取当前应用版本，已停用更新检查。"
        }
    }

    deinit {
        timer?.cancel()
        running?.cancel()
    }

    public func start(online: Bool) {
        guard !stopped, !preview, enabled, due == nil else { return }
        self.online = online
        due = now().addingTimeInterval(30)
        schedule()
    }

    public func network(_ available: Bool) {
        guard online != available else { return }
        online = available
        availabilityChanged()
    }

    public func sleep(_ value: Bool) {
        guard sleeping != value else { return }
        sleeping = value
        availabilityChanged()
    }

    private func availabilityChanged() {
        if !online || sleeping { interrupt() }
        schedule()
    }

    public func setAutoCheck(_ enabled: Bool) {
        guard !stopped, enabled != autoCheck else { return }
        autoCheck = enabled
        settings?.autoCheckUpdates = enabled
        if !enabled && automatic { interrupt() }
        schedule()
        onChange?()
    }

    public func skip() {
        guard !stopped, !busy, let release else { return }
        skipped = release.build
        settings?.skippedUpdateBuild = skipped
        self.release = nil
        set(.idle, "已跳过此版本。")
    }

    public func check() {
        guard !stopped, enabled, !busy else { return }
        if preview {
            lastChecked = now()
            if let release { set(.available, "可更新到 " + release.version) }
            else { set(.current, "已是最新版本。") }
        } else if !online || sleeping {
            set(.failed, "网络不可用，请稍后重试。")
        } else {
            begin(auto: false)
        }
    }

    public func stop() {
        stopped = true
        timer?.cancel()
        timer = nil
        interrupt()
    }

    // Re-evaluate the wall clock on wake/reconnect, including when an earlier request was interrupted.
    func schedule() {
        timer?.cancel()
        timer = nil
        guard !preview, !stopped, enabled, autoCheck, !busy, online, !sleeping, let due else { return }
        let delay = due.timeIntervalSince(now())
        if delay <= 0 {
            begin(auto: true)
        } else {
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(min(delay, 86_400))) } catch { return }
                guard !Task.isCancelled else { return }
                self?.schedule()
            }
        }
    }

    private func interrupt() {
        guard let running else { return }
        running.cancel()
        self.running = nil
        due = now()
        let manual = !automatic
        automatic = false
        if manual { set(.cancelled, stopped ? "已停止检查。" : "网络中断或电脑休眠，已停止检查。") }
        else { onChange?() }
    }

    private func begin(auto: Bool) {
        timer?.cancel()
        timer = nil
        automatic = auto
        due = now().addingTimeInterval(86_400)
        running = Task { [weak self, load] in
            // Cancellation belongs to this specific task, even when a later check has already started.
            let result: Result<UpdateRelease, Error>
            do {
                try Task.checkCancellation()
                result = .success(try await load())
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled, let self else { return }
            self.finish(result, auto: auto)
        }
        if auto { onChange?() }
        else { set(.checking, "正在检查更新…") }
    }

    private func finish(_ result: Result<UpdateRelease, Error>, auto: Bool) {
        running = nil
        automatic = false
        defer { schedule() }
        switch result {
        case .success(let candidate):
            guard let installed else { return }
            lastChecked = now()
            release = candidate.build > installed && !(auto && candidate.build == skipped) ? candidate : nil
            if let release { set(.available, "可更新到 " + release.version) }
            else if auto { set(.idle, "") }
            else { set(.current, "已是最新版本。") }
        case .failure(let error):
            if auto { onChange?() }
            else { set(.failed, ((error as? UpdateError) ?? .connection).rawValue) }
        }
    }

    private func set(_ state: UpdateState, _ message: String) {
        self.state = state
        self.message = message
        onChange?()
    }

    /// The preview never opens a download URL, accesses settings or starts a request.
    @discardableResult public func simulate(_ state: UpdateState, message: String = "") -> Bool {
        guard preview, !stopped else { return false }
        release = nil
        skipped = 0
        lastChecked = nil
        let text: String
        switch state {
        case .available:
            release = UpdateRelease(version: "1.2.3", build: 42, publishedAt: now(), notes: "模拟更新说明\n体验改进",
                                    releasePageURL: URL(string: "about:blank")!)
            lastChecked = now()
            text = "可更新到 1.2.3"
        case .current: lastChecked = now(); text = "已是最新版本。"
        case .checking: text = "正在检查更新…"
        case .disabled: text = "更新功能尚未启用。"
        case .failed: text = UpdateError.missing.rawValue
        case .cancelled: text = "已取消。"
        case .idle: text = ""
        }
        set(state, message.isEmpty ? text : message)
        return true
    }
}
