import Foundation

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
        if preview && diagnostic { return .refused("预览只用虚构数据，--check 和 --check-usage 会读取这台 Mac 的真实数据，不能一起用。") }
        if arguments.contains("--scene") && !preview { return .refused("--scene 只能和预览一起用，例如 --preview green --scene claude。") }
        return diagnostic ? .diagnostic : preview ? .preview : .app
    }
}
