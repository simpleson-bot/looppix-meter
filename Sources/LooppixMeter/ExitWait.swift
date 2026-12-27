import Foundation

// Quitting waits for the programs this app started, off the main thread and never longer than the limit.
enum ExitWait {
    // Arm this before any stop work. The main queue serializes the deadline and
    // the normal completion, even if they arrive in the same run-loop turn.
    @MainActor final class Reply {
        private var send: (() -> Void)?
        init(deadline: DispatchTime, send: @escaping () -> Void) {
            self.send = send
            DispatchQueue.main.asyncAfter(deadline: deadline) { self.finish() }
        }
        func finish() {
            let action = send
            send = nil
            action?()
        }
    }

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
        await run(parts, job: nil, deadline: .now() + limit)
    }
    static func run(_ parts: [@Sendable () -> Void], job: Task<Void, Never>?, deadline: DispatchTime) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = Gate(continuation)
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: deadline) { gate.open() }
            let group = DispatchGroup()
            if let job {
                group.enter()
                Task {
                    await job.value
                    group.leave()
                }
            }
            for part in parts {
                DispatchQueue.global(qos: .userInitiated).async(group: group) { part() }
            }
            group.notify(queue: DispatchQueue.global(qos: .userInitiated)) { gate.open() }
        }
    }
}
