import Foundation

public enum CodexLocator {
    private static let bundledExecutables = [
        "Contents/Resources/codex",
        "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
    ]
    // Parameters also allow path tests to use a completely isolated fake home,
    // without depending on this developer's installed Codex or reading auth files.
    public static func find(custom: String? = nil,
                            home: String = FileManager.default.homeDirectoryForCurrentUser.path,
                            searchPath: String = ProcessInfo.processInfo.environment["PATH"] ?? "",
                            systemApplications: [String] = ["/Applications/Codex.app", "/Applications/ChatGPT.app"]) -> String? {
        var candidates = [custom].compactMap { $0 } + systemApplications
        candidates += ["\(home)/Applications/Codex.app", "\(home)/Applications/ChatGPT.app"]
        candidates += searchPath.split(separator: ":").map { "\($0)/codex" }
        candidates += ["\(home)/.local/bin/codex", "\(home)/.npm-global/bin/codex", "\(home)/.volta/bin/codex"]
        for relative in [".nvm/versions/node", ".local/share/fnm/node-versions", ".fnm/node-versions", ".local/share/mise/installs/node"] {
            let root = URL(fileURLWithPath: home).appendingPathComponent(relative)
            let versions = ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
                .filter { !$0.hasPrefix(".") }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for version in versions.prefix(100) {
                candidates += [root.appendingPathComponent(version + "/bin/codex").path,
                               root.appendingPathComponent(version + "/installation/bin/codex").path]
            }
        }
        candidates += ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        return candidates.lazy.compactMap { resolve($0) }.first
    }
    // Accept the application itself in the file picker, so people don't have to
    // navigate hidden bundle internals or install another copy of the CLI.
    public static func resolve(_ path: String) -> String? {
        guard !path.isEmpty else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &directory) else { return nil }
        if directory.boolValue {
            guard url.pathExtension.lowercased() == "app" else { return nil }
            return bundledExecutables.lazy.map { url.appendingPathComponent($0).path }.first(where: executable)
        }
        return executable(expanded) ? expanded : nil
    }
    private static func executable(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory)
            && !directory.boolValue && FileManager.default.isExecutableFile(atPath: path)
    }
}
