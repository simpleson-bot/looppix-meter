import Foundation

// Quitting waits for the programs this app started, off the main thread and never longer than the limit.
enum ExitWait {
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Never>?
        init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }
        func open() {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume()
        }
    }
    static func run(_ parts: [@Sendable () -> Void], limit: TimeInterval) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = Gate(continuation)
            let group = DispatchGroup()
            for part in parts {
                DispatchQueue.global(qos: .userInitiated).async(group: group) { part() }
            }
            group.notify(queue: DispatchQueue.global(qos: .userInitiated)) { gate.open() }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + limit) { gate.open() }
        }
    }
}
