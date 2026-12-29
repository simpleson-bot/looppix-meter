import Foundation
import MeterCore

// What the options of a start ask for, decided before anything is opened.
// A preview shows made-up data only. --check and --check-usage read this Mac for real, so the two never go together.
enum LaunchMode: Equatable {
    case app, preview, diagnostic
    case refused(String)

    private static let previews = ["--preview", "--render-previews", "--surface-demo", "--analysis-demo"]
    private static let diagnostics = ["--check", "--check-usage"]

    static func of(_ arguments: [String]) -> LaunchMode {
        let preview = previews.contains { arguments.contains($0) }
        let diagnostic = diagnostics.contains { arguments.contains($0) }
        if preview && diagnostic { return .refused(I18n.t("mac.launch.mixed")) }
        if arguments.contains("--scene") && !preview { return .refused(I18n.t("mac.launch.scene")) }
        return diagnostic ? .diagnostic : preview ? .preview : .app
    }
}
