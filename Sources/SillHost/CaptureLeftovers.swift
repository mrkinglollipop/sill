import Foundation

/// Every stream Sill gives up on: one whose start answered after Sill stopped waiting for it, or one it stopped
/// waiting to stop. Holds the stream until macOS confirms the stop or says it is not running (SCStreamErrorDomain
/// −3808, attemptToStopStreamState: “already stopped or doesn't exist”), asks again with growing pauses when a stop
/// fails or does not answer, counts what is still open, and says the truth with that count. A still-wanted start that
/// answers within `lateGrace` of Sill giving up on it is used instead of stopped.
///
/// Pure: Foundation only; the caller owns the clock, the stop calls and the state's locks
/// (`CaptureLeftoverOwner` runs one for picture and sound). Checked with swiftc (Tests/checks/capture-restart).
struct CaptureLeftovers<Stream: AnyObject, Key: Equatable> {
    /// Pauses after a stop that failed or did not answer before the next stop try: growing, then every 30 s.
    static var delays: [TimeInterval] { [0.5, 1, 2, 4, 8, 15, 30] }
    /// How long one stop ask is waited for before it counts as not answered.
    static var stopAnswer: TimeInterval { 3 }
    /// How long after Sill stopped waiting for a start a still-wanted one may answer and be used instead of stopped.
    static var lateGrace: TimeInterval { 3 }
    /// ScreenCaptureKit's own error for a stop of a stream that is already stopped or does not exist.
    static var errorDomain: String { "com.apple.ScreenCaptureKit.SCStreamErrorDomain" }
    static var notRunningCode: Int { -3808 }

    /// Whether `error` says the stream was not running (already stopped or gone).
    static func notRunning(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == Self.errorDomain && e.code == Self.notRunningCode
    }

    /// One owned stream: what it is, whose lines it writes (`tag`: "Capture" or "Audio"), and where its stop stands.
    private struct Owned {
        let id: Int
        let stream: Stream
        let key: Key?
        let tag: String
        var stage: Stage
    }

    private enum Stage {
        /// Sill stopped waiting for the start; macOS has not answered it. `graceUntil`: the end of the time a
        /// still-wanted start may be used; `claimed`: a new start is waiting for that answer now.
        case awaitingStart(graceUntil: Double, claimed: Bool)
        /// macOS answered the start (the stream runs) and Sill is stopping it. `attempts`: stops asked;
        /// `next`: when the next stop is due, nil while one is asked and its answer awaited.
        case stopping(attempts: Int, next: Double?)
    }

    /// A stop Sill should ask macOS for now.
    struct Ask {
        let id: Int
        let stream: Stream
        let attempt: Int
    }

    /// A new start's wait for a still-wanted unanswered start.
    enum Claim: Equatable {
        case none
        case wait(id: Int, for: TimeInterval)
    }

    /// What became of the start of an owned stream when macOS answered it.
    enum StartAnswer {
        /// Still wanted: the new start uses it.
        case used(Stream)
        /// Still wanted: its start failed with this error.
        case failed(Error)
        /// Not wanted: ask macOS to stop it now.
        case stopNow(Ask)
        /// Nobody waited for it (or Sill was quitting): nothing more to do.
        case dropped
    }

    private var owned: [Owned] = []
    private var nextID = 0
    private var quitting = false
    private var quitTag = "Capture"

    /// How many streams Sill still holds.
    var open: Int { owned.count }
    /// Whether Sill still holds this stream.
    func holds(_ id: Int) -> Bool { owned.contains { $0.id == id } }
    /// When the next scheduled stop retry is due; nil while none is scheduled.
    var nextDue: Double? {
        guard !quitting else { return nil }
        return owned.compactMap { entry -> Double? in
            guard case .stopping(_, let next) = entry.stage else { return nil }
            return next
        }.min()
    }

    // MARK: Keeping a stream

    /// Sill stopped waiting for `stream`'s start (5 s): keep it until macOS answers the start, and stop it then.
    /// `key` names what is wanted, for a new start's `claim`; nil when no new start can use it.
    mutating func keepAwaitingStart(_ stream: Stream, key: Key?, tag: String, at now: Double) -> (id: Int, lines: [String]) {
        nextID += 1
        let id = nextID
        owned.append(Owned(id: id, stream: stream, key: key, tag: tag,
                           stage: .awaitingStart(graceUntil: now + Self.lateGrace, claimed: false)))
        return (id, ["\(tag): keeping a stream whose start Sill stopped waiting for until macOS answers (\(Self.openWords(owned.count)))."])
    }

    /// `stream` ran and Sill is letting go of it: keep it and ask macOS to stop it now.
    mutating func keepStopping(_ stream: Stream, tag: String, at now: Double) -> (lines: [String], ask: Ask) {
        nextID += 1
        let id = nextID
        owned.append(Owned(id: id, stream: stream, key: nil, tag: tag, stage: .stopping(attempts: 1, next: nil)))
        return (["\(tag): keeping a stream until macOS confirms its stop (\(Self.openWords(owned.count)))."],
                Ask(id: id, stream: stream, attempt: 1))
    }

    // MARK: A still-wanted start

    /// A new start for `key` is about to be asked: was a stream's start given up on still waiting within its grace?
    /// If so, wait for its answer for at most that time instead of asking macOS for another start.
    mutating func claim(_ key: Key, at now: Double) -> Claim {
        guard !quitting else { return .none }
        guard let i = owned.firstIndex(where: { entry in
            guard entry.key == key, case .awaitingStart(let until, let claimed) = entry.stage else { return false }
            return !claimed && until > now
        }) else { return .none }
        guard case .awaitingStart(let until, _) = owned[i].stage else { return .none }
        owned[i].stage = .awaitingStart(graceUntil: until, claimed: true)
        return .wait(id: owned[i].id, for: until - now)
    }

    /// The claimed start did not answer within its grace: leave it open to be stopped when it answers; the new start goes on.
    mutating func claimTimedOut(_ id: Int, at now: Double) -> [String] {
        guard let i = owned.firstIndex(where: { $0.id == id }),
              case .awaitingStart(let until, let claimed) = owned[i].stage, claimed else { return [] }
        owned[i].stage = .awaitingStart(graceUntil: until, claimed: false)
        return ["\(owned[i].tag): the late start still hasn’t answered; starting a new stream while it stays open (\(Self.openWords(owned.count)))."]
    }

    /// Line for a new start while streams Sill gave up on are still open: nil when none are.
    func starting(_ tag: String) -> [String] {
        owned.isEmpty ? [] : ["\(tag): starting a new stream; \(Self.openWords(owned.count))."]
    }

    /// macOS answered the start of stream `id` after Sill stopped waiting.
    mutating func startAnswered(_ id: Int, error: Error?, at now: Double) -> (answer: StartAnswer, lines: [String]) {
        guard let i = owned.firstIndex(where: { $0.id == id }),
              case .awaitingStart(_, let claimed) = owned[i].stage else { return (.dropped, []) }
        let entry = owned[i]
        if let error {
            owned.remove(at: i)
            let line = "\(entry.tag): that stream’s start answered after Sill stopped waiting and failed (\(Self.codeWords(error))); nothing to stop (\(Self.openWords(owned.count)))."
            return (claimed ? .failed(error) : .dropped, [line])
        }
        if claimed {
            owned.remove(at: i)
            let line = "\(entry.tag): that stream’s start answered after Sill stopped waiting and is still wanted; using it (\(Self.openWords(owned.count)))."
            return (.used(entry.stream), [line])
        }
        owned[i].stage = .stopping(attempts: 1, next: nil)
        let ask = Ask(id: entry.id, stream: entry.stream, attempt: 1)
        return (.stopNow(ask),
                ["\(entry.tag): that stream’s start answered after Sill stopped waiting; stopping it (\(Self.openWords(owned.count)))."])
    }

    // MARK: Stopping

    /// The stop retries that are due now. Each returned ask is a new attempt, whose answer `answered` takes.
    mutating func due(at now: Double) -> [Ask] {
        guard !quitting else { return [] }
        var asks: [Ask] = []
        for i in owned.indices {
            guard case .stopping(let attempts, let next) = owned[i].stage, let next, next <= now else { continue }
            let attempt = attempts + 1
            owned[i].stage = .stopping(attempts: attempt, next: nil)
            asks.append(Ask(id: owned[i].id, stream: owned[i].stream, attempt: attempt))
        }
        return asks
    }

    /// macOS answered stop `attempt` of stream `id`: nil stopped it; SCStreamErrorDomain −3808 says it wasn't running;
    /// any other error failed the stop.
    mutating func answered(_ id: Int, attempt: Int, error: Error?, at now: Double) -> [String] {
        guard let i = owned.firstIndex(where: { $0.id == id }),
              case .stopping(let attempts, let next) = owned[i].stage else { return [] }
        let entry = owned[i]
        if error == nil || Self.notRunning(error!) {
            owned.remove(at: i)
            let line: String
            if let error, Self.notRunning(error) {
                line = "\(entry.tag): macOS says the stream Sill had given up on wasn’t running (\(Self.codeWords(error)); \(Self.openWords(owned.count)))."
            } else {
                line = "\(entry.tag): macOS stopped the stream Sill had given up on (stop \(attempt); \(Self.openWords(owned.count)))."
            }
            return [line]
        }
        // A failure from an older attempt, already timed out: the current attempt's answer decides.
        guard attempt == attempts, next == nil else { return [] }
        let error = error!
        if quitting {
            return ["\(entry.tag): stopping the stream failed while Sill is quitting (\(Self.codeWords(error)); \(Self.openWords(owned.count)))."]
        }
        let delay = Self.delay(after: attempts)
        owned[i].stage = .stopping(attempts: attempts, next: now + delay)
        return ["\(entry.tag): stopping the stream failed (\(Self.codeWords(error))); trying again in \(Self.words(delay)) (\(Self.openWords(owned.count)))."]
    }

    /// Stop `attempt` of stream `id` did not answer in `stopAnswer`: try again after a growing pause.
    mutating func timedOut(_ id: Int, attempt: Int, at now: Double) -> [String] {
        guard let i = owned.firstIndex(where: { $0.id == id }),
              case .stopping(let attempts, let next) = owned[i].stage,
              attempt == attempts, next == nil else { return [] }
        let entry = owned[i]
        if quitting {
            return ["\(entry.tag): macOS did not answer stopping the stream while Sill is quitting (\(Self.openWords(owned.count)))."]
        }
        let delay = Self.delay(after: attempts)
        owned[i].stage = .stopping(attempts: attempts, next: now + delay)
        return ["\(entry.tag): macOS did not answer stopping the stream in \(Self.words(Self.stopAnswer)); trying again in \(Self.words(delay)) (\(Self.openWords(owned.count)))."]
    }

    // MARK: Quitting

    /// Sill is quitting: ask a stop for every stream still held that has none in flight, and schedule no more retries.
    mutating func beginQuit(tag: String, at now: Double) -> (lines: [String], asks: [Ask]) {
        guard !quitting else { return ([], []) }
        quitting = true
        quitTag = tag
        if owned.isEmpty {
            return (["\(tag): Sill is quitting; no capture streams were still open."], [])
        }
        var asks: [Ask] = []
        for i in owned.indices {
            switch owned[i].stage {
            case .awaitingStart:
                owned[i].stage = .stopping(attempts: 1, next: nil)
                asks.append(Ask(id: owned[i].id, stream: owned[i].stream, attempt: 1))
            case .stopping(let attempts, let next):
                if next != nil {
                    let attempt = attempts + 1
                    owned[i].stage = .stopping(attempts: attempt, next: nil)
                    asks.append(Ask(id: owned[i].id, stream: owned[i].stream, attempt: attempt))
                }
            }
        }
        return (["\(tag): Sill is quitting with \(Self.openWords(owned.count)); stopping them."], asks)
    }

    /// Sill is about to end: the line saying how many streams were still open, and letting go of them.
    mutating func quitFinished(at now: Double) -> [String] {
        let count = owned.count
        let tag = quitTag
        owned.removeAll()
        quitting = false
        if count == 0 {
            return ["\(tag): every capture stream stopped before Sill quit."]
        }
        return ["\(tag): Sill quit with \(Self.openWords(count))."]
    }

    // MARK: Words

    private static func delay(after attempts: Int) -> TimeInterval {
        delays[min(max(attempts - 1, 0), delays.count - 1)]
    }

    private static func openWords(_ count: Int) -> String {
        count == 0 ? "no streams still open" : count == 1 ? "1 stream still open" : "\(count) streams still open"
    }

    static func words(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s == s.rounded() { return "\(Int(s)) s" }
        return "\((s * 100).rounded() / 100) s"
    }

    static func codeWords(_ error: Error) -> String {
        let e = error as NSError
        let short = e.domain.split(separator: ".").last.map(String.init) ?? e.domain
        return "\(short.isEmpty ? e.domain : short) \(e.code)"
    }
}
