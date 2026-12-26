import Foundation
import SQLite3

public enum ConversationTitles {
    /// Undocumented local metadata is optional. Read title only; never select message/credential/account columns.
    public static func read(codexHome: URL) -> [String: String] {
        let manager = FileManager.default
        let databases = ((try? manager.contentsOfDirectory(at: codexHome, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("state_") && $0.pathExtension == "sqlite" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
        for url in databases {
            var db: OpaquePointer?
            guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else { if let db { sqlite3_close(db) }; continue }
            defer { sqlite3_close(db) }
            sqlite3_busy_timeout(db, 150)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT id, title FROM threads", -1, &statement, nil) == SQLITE_OK else { continue }
            defer { sqlite3_finalize(statement) }
            var result: [String: String] = [:]
            while sqlite3_step(statement) == SQLITE_ROW {
                if let id = sqlite3_column_text(statement, 0), let title = sqlite3_column_text(statement, 1) {
                    let text = String(cString: title).replacingOccurrences(of: "\n", with: " ")
                    if !text.isEmpty { result[String(cString: id)] = String(text.prefix(160)) }
                }
            }
            return result
        }
        return [:]
    }
}
