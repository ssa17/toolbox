import Foundation

/// Synchronized handshake state between an event tap's `install()` caller and its
/// background run-loop thread, preventing races or tap leaks if startup times out.
final class EventTapStartState: @unchecked Sendable {
    private let lock = NSLock()
    private var _succeeded = false
    private var _timedOut = false

    var succeeded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _succeeded
    }

    func markSucceededIfNotTimedOut() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if _timedOut {
            return false
        }
        _succeeded = true
        return true
    }

    func markTimedOutAndReadSucceeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        _timedOut = true
        return _succeeded
    }

    static func awaitStartup(
        semaphore: DispatchSemaphore,
        startState: EventTapStartState,
        timeoutSeconds: TimeInterval = 5.0
    ) -> Bool {
        let waitResult = semaphore.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            return startState.markTimedOutAndReadSucceeded()
        }
        return startState.succeeded
    }
}
