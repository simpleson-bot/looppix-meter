import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case hans = "zh-Hans", hant = "zh-Hant", english = "en"

    public static func resolve(_ preference: String?, system: String? = Locale.preferredLanguages.first) -> AppLanguage {
        if let chosen = AppLanguage(rawValue: preference?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") { return chosen }
        let parts = (system ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "_", with: "-").split(separator: "-")
        guard parts.first == "zh" else { return .english }
        for part in parts {
            if part == "hant" { return .hant }
            if part == "hans" { return .hans }
        }
        return parts.contains("tw") || parts.contains("hk") || parts.contains("mo") ? .hant : .hans
    }

    public var locale: Locale {
        switch self {
        case .hans: return Locale(identifier: "zh_CN")
        case .hant: return Locale(identifier: "zh_Hant_HK")
        case .english: return Locale(identifier: "en_US_POSIX")
        }
    }
    public var claudeSetup: String {
        let path = self == .english ? "en" : (self == .hant ? "zh-TW" : "zh-CN")
        return "https://code.claude.com/docs/\(path)/setup"
    }
}

public enum I18n {
    // Background indexing and network callbacks also read the current language.
    private final class Selection: @unchecked Sendable {
        let lock = NSLock()
        var value = AppLanguage.hans
    }
    private static let selection = Selection()
    public static var current: AppLanguage {
        get {
            selection.lock.lock()
            defer { selection.lock.unlock() }
            return selection.value
        }
        set {
            selection.lock.lock()
            selection.value = newValue
            selection.lock.unlock()
        }
    }

    static func asset(_ file: String) -> Data? {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(file),
           let data = try? Data(contentsOf: url) { return data }
        #if DEBUG
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets").appendingPathComponent(file)
        return try? Data(contentsOf: source)
        #else
        return nil
        #endif
    }

    private static let tables: [AppLanguage: [String: String]] = {
        var result: [AppLanguage: [String: String]] = [:]
        for language in AppLanguage.allCases {
            if let data = asset("i18n/\(language.rawValue).json"),
               let table = try? JSONDecoder().decode([String: String].self, from: data) {
                result[language] = table
            }
        }
        return result
    }()
    public static var validResources: Bool {
        guard let base = tables[.hans], !base.isEmpty else { return false }
        return AppLanguage.allCases.allSatisfy { language in
            guard let table = tables[language] else { return false }
            return Set(table.keys) == Set(base.keys) && !table.values.contains("")
        }
    }

    public static func t(_ key: String) -> String {
        if let text = tables[current]?[key], !text.isEmpty { return text }
        if let fallback = tables[.hans]?[key], !fallback.isEmpty { return fallback }
        return key
    }

    // Substitute once. Braces in names, paths and other user input are literal.
    public static func f(_ key: String, _ args: [String: Any]) -> String {
        let template = t(key)
        var result = "", rest = template[...]
        while let start = rest.firstIndex(of: "{"), let end = rest[start...].firstIndex(of: "}") {
            result += String(rest[..<start])
            let name = String(rest[rest.index(after: start)..<end])
            if let value = args[name] { result += String(describing: value) }
            else { result += String(rest[start...end]) }
            rest = rest[rest.index(after: end)...]
        }
        return result + String(rest)
    }

    public static func plural(_ key: String, _ count: Int, _ args: [String: Any] = [:]) -> String {
        f(key + (current == .english && count == 1 ? ".one" : ".other"), args)
    }

    public static func month(_ n: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return current == .english && (1...12).contains(n) ? names[n - 1] : String(n)
    }
    public static func clock(_ date: Date, calendar: Calendar = .current, seconds: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = seconds ? "HH:mm:ss" : "HH:mm"
        return formatter.string(from: date)
    }
    public static func dateTime(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return f("time.monthDayTime", ["month": month(parts.month ?? 0), "day": parts.day ?? 0,
                                      "time": clock(date, calendar: calendar)])
    }
    public static func reset(_ date: Date, now: Date, calendar: Calendar = .current, sentence: Bool = false) -> String {
        let today = calendar.isDate(date, inSameDayAs: now)
        let when = today ? clock(date, calendar: calendar) : dateTime(date, calendar: calendar)
        if today {
            return sentence ? f("quota.reset.todaySentence", ["time": when]) : f("quota.reset.today", ["time": when])
        }
        return sentence ? f("quota.reset.dateSentence", ["time": when]) : f("quota.reset.date", ["time": when])
    }

    public static func notes(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var sections: [AppLanguage: [String]] = [:]
        var active = AppLanguage.hans
        for line in normalized.components(separatedBy: "\n") {
            switch line.trimmingCharacters(in: .whitespacesAndNewlines) {
            case "--- 繁體中文 ---": active = .hant
            case "--- English ---": active = .english
            default: sections[active, default: []].append(line)
            }
        }
        for language in [current, .hans] {
            if let text = sections[language]?.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty { return text }
        }
        return normalized.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
