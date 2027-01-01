import Foundation

/// ScreenCaptureKit and log I/O edges only. The real owner, locks, queues and ledger are compiled unchanged.
enum CaptureAsk { enum Of { case picture } }

final class SCStream: @unchecked Sendable {
    private let lock = NSLock()
    private var startReply: ((Error?) -> Void)?
    private var stopReply: ((Error?) -> Void)?
    let startAsked = DispatchSemaphore(value: 0)
    let stopAsked = DispatchSemaphore(value: 0)
    var stopBlocked: DispatchSemaphore?

    func askStart(_ of: CaptureAsk.Of, again: Bool, _ answer: @escaping (Error?) -> Void) {
        lock.withLock { startReply = answer }
        startAsked.signal()
    }

    func askStop(_ of: CaptureAsk.Of, _ answer: @escaping (Error?) -> Void) {
        lock.withLock { stopReply = answer }
        stopAsked.signal()
        if let stopBlocked { _ = stopBlocked.wait(timeout: .now() + 3) }
    }

    func answerStart(_ error: Error? = nil) { lock.withLock { startReply }?(error) }
    func answerStop(_ error: Error? = nil) { lock.withLock { stopReply }?(error) }
}

final class HostLog: @unchecked Sendable {
    static let shared = HostLog()
    private let lock = NSLock()
    private var blocked: DispatchSemaphore?
    func append(_ text: String) {}
    func holdFlush(_ until: DispatchSemaphore) { lock.withLock { blocked = until } }
    func flush() {
        if let wait = lock.withLock({ blocked }) { _ = wait.wait(timeout: .now() + 3) }
    }
}
