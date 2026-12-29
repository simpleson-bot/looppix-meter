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
    private var messageText: () -> String = { "" }
    public var message: String { messageText() }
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
        } else {
            installed = nil
            state = .disabled
            messageText = { I18n.t("mac.update.disabled") }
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
        set(.idle) { I18n.t("update.msg.skipped") }
    }

    public func check() {
        guard !stopped, enabled, !busy else { return }
        if preview {
            lastChecked = now()
            if let release { set(.available) { I18n.t("mac.update.available") + release.version } }
            else { set(.current) { I18n.t("update.msg.current") } }
        } else if !online || sleeping {
            set(.failed) { I18n.t("update.msg.offline") }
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
        if manual {
            let ended = stopped
            set(.cancelled) { ended ? I18n.t("mac.update.stopped") : I18n.t("mac.update.interrupted") }
        } else { onChange?() }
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
        else { set(.checking) { I18n.t("update.status.checking") } }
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
            if let release { set(.available) { I18n.t("mac.update.available") + release.version } }
            else if auto { set(.idle) { "" } }
            else { set(.current) { I18n.t("update.msg.current") } }
        case .failure(let error):
            if auto { onChange?() }
            else {
                let reason = (error as? UpdateError) ?? .connection
                set(.failed) { reason.rawValue }
            }
        }
    }

    private func set(_ state: UpdateState, _ message: @escaping () -> String) {
        self.state = state
        messageText = message
        onChange?()
    }

    /// The preview never opens a download URL, accesses settings or starts a request.
    @discardableResult public func simulate(_ state: UpdateState, message: String = "") -> Bool {
        guard preview, !stopped else { return false }
        release = nil
        skipped = 0
        lastChecked = nil
        let text: () -> String
        switch state {
        case .available:
            release = UpdateRelease(version: "1.2.3", build: 42, publishedAt: now(), notes: I18n.t("mac.update.demo"),
                                    releasePageURL: URL(string: "about:blank")!)
            lastChecked = now()
            text = { I18n.t("mac.update.sample") }
        case .current: lastChecked = now(); text = { I18n.t("update.msg.current") }
        case .checking: text = { I18n.t("update.status.checking") }
        case .disabled: text = { I18n.t("update.msg.disabled") }
        case .failed: text = { UpdateError.missing.rawValue }
        case .cancelled: text = { I18n.t("update.msg.cancelled") }
        case .idle: text = { "" }
        }
        set(state) { message.isEmpty ? text() : message }
        return true
    }
}
