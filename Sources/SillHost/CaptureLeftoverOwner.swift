import Darwin
import Foundation
import ScreenCaptureKit
import StreamProtocol

/// What a picture start is for: a new start for the same key may wait a little for a previous unanswered start still
/// wanted and use it instead of stopping it and asking macOS for another.
struct CaptureStartKey: Equatable {
    let source: StreamSource
    let of: CaptureAsk.Of
    let width: Int
    let height: Int
    let fps: Int
    let displayHz: Double?
    let sillsDisplay: Bool
    let showsCursor: Bool
    let sourceRect: CGRect?
    let hdr: HDRChoice
}

/// Holds a late start answer until the stream has a number in the leftover owner: the wait can run out just before the
/// timeout path hands the stream over.
final class PendingLateStartAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var id: Int?
    private var pending: Result<Void, Error>?
    private let deliver: (Int, Error?) -> Void

    init(deliver: @escaping (Int, Error?) -> Void) {
        self.deliver = deliver
    }

    /// macOS answered the start: deliver it now, or as soon as `attach` gives the stream its number.
    func answer(_ result: Result<Void, Error>) {
        var id: Int?
        lock.lock()
        id = self.id
        if id == nil { pending = result }
        lock.unlock()
        if let id { deliver(id, Self.error(result)) }
    }

    func attach(_ id: Int) {
        var result: Result<Void, Error>?
        lock.lock()
        self.id = id
        result = pending
        pending = nil
        lock.unlock()
        if let result { deliver(id, Self.error(result)) }
    }

    private static func error(_ result: Result<Void, Error>) -> Error? {
        if case .failure(let error) = result { return error }
        return nil
    }
}

/// One owner for every ScreenCaptureKit stream Sill gives up on, picture and sound: it holds each stream until macOS
/// confirms the stop or says it wasn't running (SCStreamErrorDomain −3808), retries with growing pauses
/// (CaptureLeftovers), and writes what happened with how many are still open to Sill's log alone (the CLI's stdout stays
/// as it was). A still-wanted start answers within CaptureLeftovers.lateGrace: the new start uses it rather than
/// stopping it. A new start never waits for streams being stopped. At Sill's quit every held stream is stopped, waiting
/// at most the caller's limit, and the count left is said.
final class CaptureLeftoverOwner: @unchecked Sendable {
    static let shared = CaptureLeftoverOwner()

    enum Claimed {
        case none
        case used(SCStream)
        case failed(Error)
    }

    private typealias Book = CaptureLeftovers<SCStream, CaptureStartKey>
    private let lock = NSLock()
    private var book = Book()
    private var ofs: [Int: CaptureAsk.Of] = [:]
    private var waiters: [Int: CheckedContinuation<Claimed, Never>] = [:]
    private var wakeAt: Double?
    private let write: (String) -> Void

    init(write: @escaping (String) -> Void = { HostLog.shared.append($0) }) {
        self.write = write
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Streams Sill still holds: unanswered starts and stops not yet confirmed.
    var openCount: Int { lock.withLock { book.open } }

    /// Say when a new start is made while old streams are still open.
    func starting(tag: String) {
        let lines = lock.withLock { book.starting(tag) }
        lines.forEach(write)
    }

    /// Sill stopped waiting for `stream`'s start: keep it until macOS answers, and stop it then. Returns the stream's
    /// number for `startAnswered`.
    @discardableResult
    func keepAwaitingStart(_ stream: SCStream, of: CaptureAsk.Of, key: CaptureStartKey?, tag: String) -> Int {
        let now = Self.now
        let (id, lines): (Int, [String]) = lock.withLock {
            let (id, lines) = book.keepAwaitingStart(stream, key: key, tag: tag, at: now)
            ofs[id] = of
            return (id, lines)
        }
        lines.forEach(write)
        return id
    }

    /// `stream` ran and Sill is letting go of it: keep it and ask macOS to stop it now, without waiting for the answer.
    func keepStopping(_ stream: SCStream, of: CaptureAsk.Of, tag: String) {
        let now = Self.now
        let (lines, ask): ([String], Book.Ask) = lock.withLock {
            let (lines, ask) = book.keepStopping(stream, tag: tag, at: now)
            ofs[ask.id] = of
            return (lines, ask)
        }
        lines.forEach(write)
        send(ask, of: of)
    }

    /// A new picture start for `key`: if an unanswered start for it is still within its grace, wait for that answer
    /// (at most the grace) instead of asking macOS for another start.
    func claim(_ key: CaptureStartKey) async -> Claimed {
        await withCheckedContinuation { (cont: CheckedContinuation<Claimed, Never>) in
            let now = Self.now
            var wait: (id: Int, seconds: TimeInterval)?
            let waitNow: Bool = lock.withLock {
                switch book.claim(key, at: now) {
                case .none:
                    return false
                case .wait(let id, let seconds):
                    waiters[id] = cont
                    wait = (id, seconds)
                    return true
                }
            }
            guard waitNow, let wait = wait else {
                cont.resume(returning: Claimed.none)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + max(0, wait.seconds)) { [weak self] in
                self?.claimTimedOut(wait.id)
            }
        }
    }

    /// macOS answered the start of stream `id` after Sill stopped waiting for it.
    func startAnswered(_ id: Int, error: Error?) {
        let now = Self.now
        var ask: Book.Ask?
        var of: CaptureAsk.Of?
        var waiter: CheckedContinuation<Claimed, Never>?
        var resumed: Claimed?
        let lines: [String] = lock.withLock {
            let (answer, lines) = book.startAnswered(id, error: error, at: now)
            switch answer {
            case .used(let stream):
                waiter = waiters.removeValue(forKey: id)
                resumed = Claimed.used(stream)
            case .failed(let error):
                waiter = waiters.removeValue(forKey: id)
                resumed = Claimed.failed(error)
            case .stopNow(let a):
                ask = a
                of = ofs[id]
            case .dropped:
                break
            }
            if !book.holds(id) {
                ofs[id] = nil
                waiters[id] = nil
            }
            return lines
        }
        lines.forEach(write)
        if let ask, let of { send(ask, of: of) }
        if let waiter, let resumed { waiter.resume(returning: resumed) }
    }

    private func claimTimedOut(_ id: Int) {
        let now = Self.now
        var waiter: CheckedContinuation<Claimed, Never>?
        let lines: [String] = lock.withLock {
            let lines = book.claimTimedOut(id, at: now)
            waiter = waiters.removeValue(forKey: id)
            return lines
        }
        lines.forEach(write)
        waiter?.resume(returning: .none)
    }

    private func answered(_ id: Int, attempt: Int, error: Error?) {
        let now = Self.now
        let lines: [String] = lock.withLock {
            let lines = book.answered(id, attempt: attempt, error: error, at: now)
            if !book.holds(id) { ofs[id] = nil }
            return lines
        }
        lines.forEach(write)
        scheduleNext()
    }

    private func timedOut(_ id: Int, attempt: Int) {
        let now = Self.now
        let lines: [String] = lock.withLock { book.timedOut(id, attempt: attempt, at: now) }
        lines.forEach(write)
        scheduleNext()
    }

    private func send(_ ask: Book.Ask, of: CaptureAsk.Of) {
        let id = ask.id, attempt = ask.attempt
        ask.stream.askStop(of) { [weak self] error in
            self?.answered(id, attempt: attempt, error: error)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + Book.stopAnswer) { [weak self] in
            self?.timedOut(id, attempt: attempt)
        }
    }

    private func scheduleNext() {
        let now = Self.now
        let due: Double? = lock.withLock {
            guard let next = book.nextDue else {
                wakeAt = nil
                return nil
            }
            if let wakeAt, wakeAt <= next { return nil }
            wakeAt = next
            return next
        }
        guard let due else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + max(0, due - now)) { [weak self] in
            self?.wake()
        }
    }

    private func wake() {
        let now = Self.now
        let work: [(Book.Ask, CaptureAsk.Of)] = lock.withLock {
            wakeAt = nil
            return book.due(at: now).compactMap { ask in
                guard let of = ofs[ask.id] else { return nil }
                return (ask, of)
            }
        }
        for (ask, of) in work { send(ask, of: of) }
        scheduleNext()
    }

    /// Sill is quitting: ask a stop for every held stream and wait at most `seconds` for macOS to confirm; write how
    /// many were still open. Returns that number.
    @discardableResult
    func stopAllForQuit(within seconds: TimeInterval) -> Int {
        let now = Self.now
        let (lines, work, abandoned): ([String], [(Book.Ask, CaptureAsk.Of)], [CheckedContinuation<Claimed, Never>]) = lock.withLock {
            let (lines, asks) = book.beginQuit(tag: "Capture", at: now)
            wakeAt = nil
            let pairs = asks.compactMap { ask -> (Book.Ask, CaptureAsk.Of)? in
                guard let of = ofs[ask.id] else { return nil }
                return (ask, of)
            }
            // A start waiting for a still-wanted late start will not use it now: Sill is quitting.
            let waiting = Array(waiters.values)
            waiters.removeAll()
            return (lines, pairs, waiting)
        }
        lines.forEach(write)
        abandoned.forEach { $0.resume(returning: .none) }
        for (ask, of) in work { send(ask, of: of) }
        let deadline = Self.now + max(0, seconds)
        while Self.now < deadline {
            if lock.withLock({ book.open == 0 }) { break }
            usleep(10_000)
        }
        let (endLines, remaining): ([String], Int) = lock.withLock {
            let remaining = book.open
            let endLines = book.quitFinished(at: Self.now)
            ofs.removeAll()
            waiters.removeAll()
            wakeAt = nil
            return (endLines, remaining)
        }
        endLines.forEach(write)
        HostLog.shared.flush()
        return remaining
    }
}
