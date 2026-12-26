import AppKit
import MeterCore

@MainActor enum CodexApplications {
    static var paths: [String] {
        let ids = ["com.openai.codex", "com.openai.chat"]
        // A running app's actual bundle location also works for renamed apps,
        // external drives and App Translocation. No disk-wide scan is needed.
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier.map(ids.contains) == true }
            .compactMap { $0.bundleURL?.path }
        let registered = ids.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return running + registered + ["/Applications/Codex.app", "/Applications/ChatGPT.app",
                                       "\(home)/Applications/Codex.app", "\(home)/Applications/ChatGPT.app"]
    }
    static func find(custom: String? = nil) -> String? {
        CodexLocator.find(custom: custom, systemApplications: paths)
    }
}
