import Foundation
import ScreenCaptureKit

/// One owner from the first ask to the last confirmation. Start and stop invocations run outside the
/// coordinator and ledger locks; a blocked ScreenCaptureKit call does not hold up a pick or quit.
final class CaptureLeftoverOwner: @unchecked Sendable {
    static let shared = CaptureLeftoverOwner()
    typealias Book = CaptureLeftovers<SCStream>

    final class Start: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<Void, Error>?
        private var continuation: CheckedContinuation<Void, Error>?
        let deadline: DispatchTime
        let timeout: AnswerWithin.NoAnswer
        let late: ((TimeInterval) -> Void)?

        init(seconds: TimeInterval, what: String, late: ((TimeInterval) -> Void)?) {
            deadline = .now() + seconds
            timeout = AnswerWithin.NoAnswer(what: what, seconds: seconds)
            self.late = late
        }

        func answer(_ result: Result<Void, Error>) {
            let c = lock.withLock {
                self.result = result
                defer { continuation = nil }
                return continuation
            }
            c?.resume(with: result)
        }

        func wait() async throws {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                let early = lock.withLock {
                    if result == nil { continuation = c }
                    return result
                }
                if let early { c.resume(with: early) }
            }
        }
    }

    private struct Entry {
        let of: CaptureAsk.Of
        let stream: SCStream
        // Keep the output/delegate alive after the caller releases it. A sample or a delegate
        // stop may be the only evidence macOS sends, especially for an abandoned audio start.
        let output: AnyObject
        let start: Start
        let runningFailure: ((Error) -> Void)?
        var waiting = true
        var timedOut = false
        var reportedLate = false
    }

    private struct Work {
        var lines: [String] = []
        var reply: (Start, Result<Void, Error>)?
        var stop: (Book.Ask, CaptureAsk.Of)?
        var runningFailure: (((Error) -> Void), Error)?
        var released: Entry?
    }

    private let lock = NSLock()
    private var book = Book()
    private var entries: [Int: Entry] = [:]
    private var stopInvocations: Set<Int> = []
    private var wakeAt: Double?
    private var quitDeadline: DispatchTime?
    private let startQueue = DispatchQueue(label: "sill.capture.start", qos: .userInitiated, attributes: .concurrent)
    private let stopQueue = DispatchQueue(label: "sill.capture.stop", qos: .userInitiated, attributes: .concurrent)
    private let write: (String) -> Void

    init(write: @escaping (String) -> Void = { HostLog.shared.append($0) }) {
        self.write = write
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    func canStartPicture(keeping: SCStream? = nil) -> Bool {
        lock.withLock { book.canStart(.picture, at: Self.now, keeping: keeping) }
    }
    func pictureDemand(_ on: Bool) { lock.withLock { book.pictureDemand(on, at: Self.now) } }
    func pictureStalled() -> Bool { lock.withLock { book.pictureStalled(at: Self.now) } }

    func start(_ stream: SCStream, output: AnyObject, lane: Book.Lane, of: CaptureAsk.Of, again: Bool,
               seconds: TimeInterval, what: String, late: ((TimeInterval) -> Void)? = nil,
               keeping: SCStream? = nil,
               runningFailure: ((Error) -> Void)? = nil) throws -> Start {
        let (admitted, start) = try lock.withLock {
            guard !book.quitting else { throw CancellationError() }
            let start = Start(seconds: book.startWait(for: lane, base: seconds), what: what, late: late)
            guard let admitted = book.admit(stream, lane: lane, at: Self.now, keeping: keeping) else { throw Book.Deferred() }
            entries[admitted.id] = Entry(of: of, stream: stream, output: output, start: start, runningFailure: runningFailure)
            return (admitted, start)
        }
        let id = admitted.id
        admitted.lines.forEach(write)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: start.deadline) { [weak self] in
            self?.timedOutStart(id)
        }
        startQueue.async { [self] in
            guard lock.withLock({ DispatchTime.now() < start.deadline && book.issue(id) }) else { return }
            stream.askStart(of, again: again) { [weak self] error in self?.startAnswered(id, error: error) }
        }
        return start
    }

    func abandon(_ stream: SCStream) {
        perform(lock.withLock {
            guard let id = book.id(of: stream) else { return Work() }
            return work(book.abandon(id, error: CancellationError(), at: Self.now), id: id)
        })
    }

    /// Sample output and recording evidence are separate: an abandoned stream can prove it needs
    /// stopping, but its sample is never delivered to the current encoder.
    func sampled(_ stream: SCStream) -> Bool {
        let (accepted, actions): (Bool, [Work]) = lock.withLock {
            guard let id = book.id(of: stream) else { return (false, []) }
            if let entry = entries[id], entry.waiting, DispatchTime.now() >= entry.start.deadline {
                let expired = work(book.abandon(id, error: entry.start.timeout, at: Self.now), id: id)
                return (false, [expired, work(book.sampled(id), id: id)])
            }
            return (book.acceptsSamples(stream), [work(book.sampled(id), id: id)])
        }
        actions.forEach(perform)
        return accepted
    }

    /// A complete picture may be shown before the start callback. Only a stream
    /// still waiting inside its monotonic deadline is adopted; an abandoned stream stays cleanup.
    func completeFrame(_ stream: SCStream) {
        let action: Work? = lock.withLock {
            guard let id = book.id(of: stream) else { return nil }
            if let entry = entries[id], entry.waiting, DispatchTime.now() >= entry.start.deadline {
                return work(book.abandon(id, error: entry.start.timeout, at: Self.now), id: id)
            }
            return work(book.frameCompleted(id, at: Self.now), id: id)
        }
        if let action { perform(action) }
    }

    func stopped(_ stream: SCStream, error: Error) {
        perform(lock.withLock {
            guard let id = book.id(of: stream) else { return Work() }
            return work(book.stopped(id, error: error, at: Self.now), id: id)
        })
    }

    private func timedOutStart(_ id: Int) {
        perform(lock.withLock {
            guard let entry = entries[id], entry.waiting else { return Work() }
            return work(book.abandon(id, error: entry.start.timeout, at: Self.now), id: id)
        })
    }

    private func startAnswered(_ id: Int, error: Error?) {
        var late: ((TimeInterval) -> Void)?
        var behind: TimeInterval = 0
        let actions: [Work] = lock.withLock {
            guard let entry = entries[id] else { return [] }
            let now = DispatchTime.now()
            var actions: [Work] = []
            // A busy host may not schedule its timer until after the reply. The monotonic deadline,
            // not the timer's position in a queue, decides what counts as late.
            if now >= entry.start.deadline {
                if entry.waiting {
                    actions.append(work(book.abandon(id, error: entry.start.timeout, at: Self.now), id: id))
                }
                if entries[id]?.timedOut == true, entries[id]?.reportedLate == false {
                    entries[id]?.reportedLate = true
                    late = entry.start.late
                    behind = Double(now.uptimeNanoseconds - entry.start.deadline.uptimeNanoseconds) / 1_000_000_000
                }
            }
            actions.append(work(book.startAnswered(id, error: error, at: Self.now), id: id))
            return actions
        }
        actions.forEach(perform)
        late?(behind)
    }

    /// Under the ledger lock, take the effects and their metadata before another callback can
    /// change the entry. Apply them outside the lock.
    private func work(_ update: Book.Update, id: Int) -> Work {
        var action = Work(lines: update.lines)
        if let entry = entries[id] {
            if let result = update.result, entry.waiting {
                action.reply = (entry.start, result)
                entries[id]?.waiting = false
                if case .failure(let error) = result, error is AnswerWithin.NoAnswer {
                    entries[id]?.timedOut = true
                }
            }
            if let ask = update.ask { action.stop = (ask, entry.of) }
            if let error = update.runningFailure, let notify = entry.runningFailure { action.runningFailure = (notify, error) }
        }
        if !book.holds(id) { action.released = entries.removeValue(forKey: id) }
        return action
    }

    private func perform(_ work: Work) {
        work.lines.forEach(write)
        if let (ask, of) = work.stop { send(ask, of: of) }
        if let (notify, error) = work.runningFailure { notify(error) }
        if let (start, result) = work.reply { start.answer(result) }
        withExtendedLifetime(work.released) {}   // do not release the stream or its delegate under the owner lock
    }

    private func answered(_ id: Int, attempt: Int, error: Error?) {
        perform(lock.withLock { work(Book.Update(lines: book.answered(id, attempt: attempt, error: error, at: Self.now)), id: id) })
        scheduleNext()
    }

    private func timedOut(_ id: Int, attempt: Int) {
        perform(lock.withLock { work(Book.Update(lines: book.timedOut(id, attempt: attempt, at: Self.now)), id: id) })
        scheduleNext()
    }

    private func send(_ ask: Book.Ask, of: CaptureAsk.Of) {
        let id = ask.id, attempt = ask.attempt
        stopQueue.async { [self] in
            let (stillHeld, invoke) = lock.withLock {
                guard book.holds(id), quitDeadline.map({ DispatchTime.now() < $0 }) != false else { return (false, false) }
                return (true, stopInvocations.insert(id).inserted)
            }
            guard stillHeld else { return }
            DispatchQueue.global().asyncAfter(deadline: .now() + Book.stopAnswer) { [weak self] in
                self?.timedOut(id, attempt: attempt)
            }
            // Retry a missing completion, but never pile blocked invocations onto the same stream.
            guard invoke else { return }
            defer { _ = lock.withLock { stopInvocations.remove(id) } }
            ask.stream.askStop(of) { [weak self] error in
                self?.answered(id, attempt: attempt, error: error)
            }
        }
    }

    private func scheduleNext() {
        let now = Self.now
        let due: Double? = lock.withLock {
            guard let next = book.nextDue else { wakeAt = nil; return nil }
            if let wakeAt, wakeAt <= next { return nil }
            wakeAt = next
            return next
        }
        guard let due else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + max(0, due - now)) { [weak self] in self?.wake() }
    }

    private func wake() {
        let actions: [Work] = lock.withLock {
            wakeAt = nil
            return book.due(at: Self.now).map { work(Book.Update(ask: $0), id: $0.id) }
        }
        actions.forEach(perform)
        scheduleNext()
    }

    /// Seal admission when Quit is requested, even if the app needs time to leave full screen.
    /// At final shutdown the caller sets the one deadline for waiting on stops and flushing logs.
    func beginQuit(within seconds: TimeInterval? = nil) {
        let (actions, open): ([Work], Int?) = lock.withLock {
            if let seconds, quitDeadline == nil { quitDeadline = .now() + max(0, seconds) }
            guard !book.quitting else { return ([], nil) }
            wakeAt = nil
            let updates = book.beginQuit(at: Self.now)
            return (updates.map { work($0.update, id: $0.id) }, book.open)
        }
        actions.forEach(perform)
        if let open { write("Capture: Sill is quitting with \(open) capture streams left to settle.") }
    }

    func finishQuit() {
        guard let deadline = lock.withLock({ quitDeadline }) else { return }
        // Allow the final count to reach the log even when a stream uses up the entire stop wait.
        let reportAt = DispatchTime(uptimeNanoseconds: deadline.uptimeNanoseconds - min(50_000_000, deadline.uptimeNanoseconds))
        while DispatchTime.now() < reportAt && lock.withLock({ book.held != 0 }) {
            Thread.sleep(forTimeInterval: 0.005)
        }
        let (lines, released) = lock.withLock {
            let released = entries
            entries.removeAll()
            return (book.quitFinished(), released)
        }
        lines.forEach(write)
        withExtendedLifetime(released) {}
        let flushed = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            HostLog.shared.flush()
            flushed.signal()
        }
        _ = flushed.wait(timeout: deadline)
    }
}
