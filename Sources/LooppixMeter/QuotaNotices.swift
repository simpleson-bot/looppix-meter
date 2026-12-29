import Foundation
import MeterCore
import UserNotifications

// The words of a quota notice, the same as in QuotaNotice.cs on Windows.
struct QuotaNotice: Equatable, Sendable {
    let title: String
    let body: String

    static func format(_ alerts: [QuotaAlert], now: Date = Date(), calendar: Calendar = .current) -> QuotaNotice? {
        guard let first = alerts.first else { return nil }
        if alerts.count > 1 {
            let titles = alerts.map { title($0) }
            return QuotaNotice(title: I18n.plural("notice.multiTitle", alerts.count, ["n": alerts.count]), body: titles.joined(separator: "\n"))
        }
        if first.kind == .recovered { return QuotaNotice(title: title(first), body: I18n.t("notice.recoveredBody")) }
        return QuotaNotice(title: title(first), body: I18n.f("notice.bodyWithReset", ["body": warning(first, now: now), "reset": reset(first.window, now: now, calendar: calendar)]).trimmingCharacters(in: .whitespaces))
    }
    private static func warning(_ alert: QuotaAlert, now: Date) -> String {
        if alert.kind == .critical { return I18n.t("notice.criticalBody") }
        if let estimate = alert.estimate, estimate.runsOutAt > now {
            return I18n.f("notice.paceBody", ["runsOut": estimate.runsOutText(now: now)])
        }
        return I18n.t("notice.watchBody")
    }
    private static func reset(_ window: QuotaWindow, now: Date, calendar: Calendar) -> String {
        guard let date = window.resetsAt else { return "" }
        return I18n.reset(date, now: now, calendar: calendar, sentence: true)
    }
    private static func title(_ alert: QuotaAlert) -> String {
        if alert.kind == .recovered {
            return I18n.f("notice.recoveredTitle", ["tool": alert.tool.displayName, "group": group(alert), "period": alert.window.periodText])
        }
        return I18n.f("notice.lowTitle", ["tool": alert.tool.displayName, "group": group(alert), "period": alert.window.periodText,
                                          "percent": short(alert.window.remaining)])
    }
    private static func group(_ alert: QuotaAlert) -> String {
        let window = alert.window
        switch alert.tool {
        case .antigravity: return AntigravityGroups.displayName(window.bucket) + " "
        case .claude: return ClaudeGroups.name(window).map { $0 + " " } ?? ""
        case .codex: return window.bucket == "codex" ? "" : window.label + " "
        }
    }
    // One decimal at most, and none when it is zero.
    private static func short(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

enum NoticeAccess: Sendable { case undecided, allowed, denied }

// Everything that touches the notification centre goes through here. Previews and checks use none or a fake one.
@MainActor protocol QuotaNotifier: AnyObject {
    var onOpen: ((QuotaToolId) -> Void)? { get set }
    // Only looks; never brings up the system's question.
    func access() async -> NoticeAccess
    // Asks for permission the first time there is something to say. False: the notice did not go out.
    func deliver(_ notice: QuotaNotice, tool: QuotaToolId) async -> Bool
}

// The centre answers on a thread of its own, so these callbacks stay outside the main actor.
private enum NoticeCenter {
    static func access() async -> NoticeAccess {
        await withCheckedContinuation { (continuation: CheckedContinuation<NoticeAccess, Never>) in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                switch settings.authorizationStatus {
                case .notDetermined: continuation.resume(returning: .undecided)
                case .denied: continuation.resume(returning: .denied)
                default: continuation.resume(returning: .allowed)
                }
            }
        }
    }
    static func ask() async -> NoticeAccess {
        await withCheckedContinuation { (continuation: CheckedContinuation<NoticeAccess, Never>) in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
                continuation.resume(returning: granted ? .allowed : .denied)
            }
        }
    }
    static func send(_ notice: QuotaNotice, tool: String) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.userInfo = ["tool": tool]
            let request = UNNotificationRequest(identifier: "quota-" + UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request) { error in continuation.resume(returning: error == nil) }
        }
    }
}

@MainActor final class SystemQuotaNotifier: NSObject, QuotaNotifier, UNUserNotificationCenterDelegate {
    var onOpen: ((QuotaToolId) -> Void)?
    // A bare `swift run` has no bundle, and the notification centre stops such a program.
    private let available: Bool

    override init() {
        available = Bundle.main.bundleIdentifier != nil
        super.init()
        if available { UNUserNotificationCenter.current().delegate = self }
    }
    func access() async -> NoticeAccess {
        guard available else { return .denied }
        return await NoticeCenter.access()
    }
    func deliver(_ notice: QuotaNotice, tool: QuotaToolId) async -> Bool {
        guard available else { return false }
        var allowed = await NoticeCenter.access()
        if allowed == .undecided { allowed = await NoticeCenter.ask() }
        guard allowed == .allowed else { return false }
        return await NoticeCenter.send(notice, tool: tool.rawValue)
    }
    private func open(_ name: String?) {
        guard let tool = name.flatMap({ QuotaToolId(rawValue: $0) }) else { return }
        onOpen?(tool)
    }
    // The centre calls these from a thread of its own.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let name = response.notification.request.content.userInfo["tool"] as? String
        Task { @MainActor [weak self] in self?.open(name) }
        completionHandler()
    }
}
