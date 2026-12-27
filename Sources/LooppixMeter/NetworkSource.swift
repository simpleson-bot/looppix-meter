import Foundation
import Network

// Tells the model whether this Mac is online. Only the real app listens to the system; checks hand in their own.
protocol NetworkSource: AnyObject {
    // Whether there is a connection, and what tells one route from another. Called on any thread.
    func start(_ changed: @escaping @Sendable (Bool, String?) -> Void)
    func cancel()
}

final class SystemNetworkSource: NetworkSource {
    private let monitor = NWPathMonitor()
    func start(_ changed: @escaping @Sendable (Bool, String?) -> Void) {
        monitor.pathUpdateHandler = { path in
            let available = path.status == .satisfied
            changed(available, available ? SystemNetworkSource.routeSignature(for: path) : nil)
        }
        monitor.start(queue: DispatchQueue(label: "studio.looppix.meter.network"))
    }
    func cancel() { monitor.cancel() }
    private static func routeSignature(for path: NWPath) -> String {
        let interfaces = path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
        let gateways = path.gateways.map { "\($0)" }.sorted().joined(separator: ",")
        return "\(interfaces)|\(gateways)"
    }
}

// Never reports anything, so the model stays online until it is told otherwise.
final class SilentNetworkSource: NetworkSource {
    func start(_ changed: @escaping @Sendable (Bool, String?) -> Void) {}
    func cancel() {}
}
