import Foundation

/// The capture owner's ledger. A stream occupies its lane from admission until a failed start
/// or a confirmed stop. An abandoned stream never runs for a caller again. The caller owns the
/// lock and supplies monotonic time (the timing checks use a virtual clock).
struct CaptureLeftovers<Stream: AnyObject> {
    static var delays: [TimeInterval] { [0.5, 1, 2, 4, 8, 15, 30] }
    static var stopAnswer: TimeInterval { 3 }
    static var startWaitCap: TimeInterval { 60 }
    static var errorDomain: String { "com.apple.ScreenCaptureKit.SCStreamErrorDomain" }
    static var notRunningCode: Int { -3808 }

    static func notRunning(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == Self.errorDomain && e.code == Self.notRunningCode
    }

    enum Lane: String {
        case picture = "Capture"
        case audio = "Audio"
    }

    struct Deferred: Error, CustomStringConvertible {
        var description: String { "macOS is still settling earlier capture requests" }
    }

    private struct Owned {
        let id: Int
        let stream: Stream
        let lane: Lane
        var tag: String { lane.rawValue }
        var stage: Stage = .starting
        var issued = false
        var sampled = false
        var answeredStart = false
        // A late -3808 from a stop asked *before* the start answer cannot confirm a stop,
        // even when the reply is delivered after the start answer.
        var firstStopAfterStartAnswer: Int?
    }

    private enum Stage {
        case starting, running, abandoned
        case stopping(attempts: Int, next: Double?)
    }

    private struct Backoff {
        var failures = 0
        var until = 0.0
    }

    struct Ask {
        let id: Int
        let stream: Stream
        let attempt: Int
    }

    struct Update {
        var result: Result<Void, Error>?
        var runningFailure: Error?
        var ask: Ask?
        var lines: [String] = []
    }

    private var owned: [Owned] = []
    private var backoffs: [Lane: Backoff] = [:]
    private var startTimeouts: [Lane: Int] = [:]
    private var nextID = 0
    private struct Probes {
        var next: Double
        var tries = 0
    }
    private var probes: [Lane: Probes] = [:]
    private var lastPictureProgress = 0.0
    private var pictureDemandSince: Double?

    private(set) var quitting = false

    /// Leftovers only; a stream the caller is starting or using is not a leftover.
    var open: Int {
        owned.filter { entry in
            switch entry.stage {
            case .starting, .running: return false
            case .abandoned, .stopping: return true
            }
        }.count
    }
    var held: Int { owned.count }
    func holds(_ id: Int) -> Bool { owned.contains { $0.id == id } }
    func id(of stream: Stream) -> Int? { owned.first { $0.stream === stream }?.id }

    var nextDue: Double? {
        guard !quitting else { return nil }
        return owned.compactMap { entry -> Double? in
            guard case .stopping(_, let next) = entry.stage else { return nil }
            return next
        }.min()
    }

    private func keptPicture(_ entry: Owned, keeping: Stream?) -> Bool {
        guard entry.lane == .picture, entry.stream === keeping else { return false }
        if case .running = entry.stage { return true }
        return false
    }

    private func atCapacity(_ lane: Lane, keeping: Stream? = nil) -> Bool {
        // Two picture slots allow a retry beside one unanswered start. Sound cannot use either,
        // and normally waits for its first unanswered start. A compatibility recovery reserves
        // its existing running picture, rather than spending a start slot on that picture.
        let entries = owned.filter { $0.lane == lane && !keptPicture($0, keeping: keeping) }
        return entries.count >= 2 || (lane == .audio && entries.contains { !$0.answeredStart })
    }

    /// Retention does not bar a fresh start forever. Try past the normal limit of each lane
    /// after 15 s, 30 s, then once a minute. Old streams remain owned.
    func canStart(_ lane: Lane, at now: Double, keeping: Stream? = nil) -> Bool {
        guard !quitting, now >= (backoffs[lane]?.until ?? 0) else { return false }
        let active = owned.contains { entry in
            guard entry.lane == lane, !keptPicture(entry, keeping: keeping) else { return false }
            switch entry.stage {
            case .starting, .running: return true
            case .abandoned, .stopping: return false
            }
        }
        if keeping != nil {
            guard lane == .picture, !active, owned.contains(where: { keptPicture($0, keeping: keeping) }) else { return false }
        }
        if !atCapacity(lane, keeping: keeping) { return true }
        guard let probe = probes[lane], now >= probe.next else { return false }
        return !active
    }

    /// Further starts for the same outstanding picture wish wait longer: 10 s first, then
    /// 20 s, 40 s and at most 60 s. Sound keeps its own wait unchanged.
    func startWait(for lane: Lane, base: TimeInterval) -> TimeInterval {
        guard lane == .picture else { return base }
        var wait = base
        let cap = max(base, Self.startWaitCap)
        for _ in 0..<min(startTimeouts[lane] ?? 0, 10) {
            wait = min(wait * 2, cap)
        }
        return wait
    }

    mutating func pictureDemand(_ on: Bool, at now: Double) {
        if on {
            if pictureDemandSince == nil { pictureDemandSince = now }
        } else {
            pictureDemandSince = nil
            startTimeouts[.picture] = 0
            if !atCapacity(.picture) { backoffs[.picture] = nil }
        }
    }

    func pictureStalled(at now: Double) -> Bool {
        guard !quitting, probes[.picture] != nil, let demand = pictureDemandSince else { return false }
        guard !owned.contains(where: { entry in
            guard entry.lane == .picture else { return false }
            if case .running = entry.stage { return true }
            return false
        }) else { return false }
        return now - max(demand, lastPictureProgress) >= 300
    }

    private mutating func refreshPressure(_ lane: Lane, at now: Double) {
        guard atCapacity(lane) else {
            probes[lane] = nil
            return
        }
        let leftovers = owned.filter {
            guard $0.lane == lane else { return false }
            switch $0.stage {
            case .abandoned, .stopping: return true
            case .starting, .running: return false
            }
        }.count
        if leftovers >= (lane == .picture ? 2 : 1), probes[lane] == nil {
            probes[lane] = Probes(next: now + 15)
        }
    }

    mutating func admit(_ stream: Stream, lane: Lane, at now: Double, keeping: Stream? = nil) -> (id: Int, lines: [String])? {
        guard canStart(lane, at: now, keeping: keeping) else { return nil }
        var probe = probes[lane]
        if atCapacity(lane, keeping: keeping), let tries = probe?.tries {
            probe = Probes(next: now + (tries == 0 ? 30 : 60), tries: min(2, tries + 1))
            probes[lane] = probe
        } else {
            probe = nil
        }
        nextID += 1
        owned.append(Owned(id: nextID, stream: stream, lane: lane))
        if probe != nil { return (nextID, ["\(lane.rawValue): probing while earlier streams settle (\(Self.openWords(open)))."]) }
        return (nextID, open == 0 ? [] : ["\(lane.rawValue): starting a new stream; \(Self.openWords(open))."])
    }

    /// If cancellation beats the worker, no call is sent and there is nothing to clean up.
    mutating func issue(_ id: Int) -> Bool {
        guard !quitting, let i = owned.firstIndex(where: { $0.id == id }),
              case .starting = owned[i].stage, !owned[i].issued else { return false }
        owned[i].issued = true
        return true
    }

    func acceptsSamples(_ stream: Stream) -> Bool {
        guard !quitting, let entry = owned.first(where: { $0.stream === stream }) else { return false }
        switch entry.stage {
        case .starting, .running: return true
        case .abandoned, .stopping: return false
        }
    }

    mutating func sampled(_ id: Int) -> Update {
        guard let i = owned.firstIndex(where: { $0.id == id }), !owned[i].sampled else { return Update() }
        owned[i].sampled = true
        guard case .abandoned = owned[i].stage else { return Update() }
        return stop(i, because: "that abandoned stream sent a sample; stopping it")
    }

    mutating func startAnswered(_ id: Int, error: Error?, at now: Double) -> Update {
        guard let i = owned.firstIndex(where: { $0.id == id }), !owned[i].answeredStart else { return Update() }
        let entry = owned[i]
        if entry.lane == .picture { lastPictureProgress = now }
        defer { refreshPressure(entry.lane, at: now) }
        let full = atCapacity(entry.lane)
        owned[i].answeredStart = true
        if full && !atCapacity(entry.lane) { backoffs[entry.lane]?.until = now }
        switch entry.stage {
        case .running:
            // A frame let this stream run before the actual reply. A later failure must
            // end that picture; keep ownership until macOS confirms the recording stopped.
            guard let error else { return Update() }
            var update = stop(i, because: "the start failed after sending samples; stopping it")
            update.runningFailure = error
            return update
        case .stopping:
            return Update()
        case .starting:
            if let error {
                var update = Update()
                if entry.sampled {
                    update = stop(i, because: "the start failed after sending samples; stopping it")
                } else {
                    remove(at: i, now: now)
                }
                update.result = .failure(error)
                return update
            }
            owned[i].stage = .running
            backoffs[entry.lane] = nil
            startTimeouts[entry.lane] = 0
            return Update(result: .success(()))
        case .abandoned:
            if let error {
                remove(at: i, now: now)
                return Update(lines: ["\(entry.tag): that abandoned start failed (\(Self.codeWords(error))); nothing to stop (\(Self.openWords(open)))."])
            }
            return stop(i, because: "that abandoned start answered; stopping it")
        }
    }

    /// A complete frame can be shown before macOS answers the start. Only a stream still
    /// starting is adopted; the actual reply still decides start failure and stop ordering.
    mutating func frameCompleted(_ id: Int, at now: Double) -> Update {
        guard let i = owned.firstIndex(where: { $0.id == id }), !owned[i].answeredStart,
              case .starting = owned[i].stage else { return Update() }
        let entry = owned[i]
        if entry.lane == .picture { lastPictureProgress = now }
        owned[i].sampled = true
        owned[i].stage = .running
        backoffs[entry.lane] = nil
        startTimeouts[entry.lane] = 0
        refreshPressure(entry.lane, at: now)
        return Update(result: .success(()))
    }

    /// Timeout, supersession, normal stop or quit. Fail the original wait now, retaining the
    /// stream if macOS could still be starting it.
    mutating func abandon(_ id: Int, error: Error, at now: Double) -> Update {
        guard let i = owned.firstIndex(where: { $0.id == id }) else { return Update() }
        let entry = owned[i]
        defer { refreshPressure(entry.lane, at: now) }
        if error is CancellationError { startTimeouts[entry.lane] = 0 }
        switch entry.stage {
        case .abandoned, .stopping: return Update()
        case .running: return stop(i, because: "keeping a stream until macOS confirms its stop")
        case .starting:
            if !entry.issued {
                remove(at: i, now: now)
                return Update(result: .failure(error))
            }
            if !quitting, error is AnswerWithin.NoAnswer {
                var backoff = backoffs[entry.lane] ?? Backoff()
                backoff.failures = min(backoff.failures + 1, Self.delays.count)
                backoff.until = now + Self.delay(after: backoff.failures)
                backoffs[entry.lane] = backoff
                startTimeouts[entry.lane, default: 0] += 1
            }
            owned[i].stage = .abandoned
            var update = entry.sampled
                ? stop(i, because: "that abandoned stream already sent samples; stopping it")
                : Update(lines: ["\(entry.tag): keeping a stream whose start Sill stopped waiting for (\(Self.openWords(open)))."])
            update.result = .failure(error)
            return update
        }
    }

    mutating func stopped(_ id: Int, error: Error, at now: Double) -> Update {
        guard let i = owned.firstIndex(where: { $0.id == id }) else { return Update() }
        let entry = owned[i]
        if entry.lane == .picture { lastPictureProgress = now }
        remove(at: i, now: now)
        switch entry.stage {
        case .starting: return Update(result: .failure(error))
        case .running: return Update()
        case .abandoned, .stopping:
            return Update(lines: ["\(entry.tag): macOS reported the abandoned stream stopped (\(Self.codeWords(error)); \(Self.openWords(open)))."])
        }
    }

    private mutating func stop(_ i: Int, because: String) -> Update {
        let entry = owned[i]
        owned[i].stage = .stopping(attempts: 1, next: nil)
        if entry.answeredStart { owned[i].firstStopAfterStartAnswer = 1 }
        return Update(ask: Ask(id: entry.id, stream: entry.stream, attempt: 1),
                      lines: ["\(entry.tag): \(because) (\(Self.openWords(open)))."])
    }

    private mutating func remove(at i: Int, now: Double) {
        let lane = owned[i].lane
        let full = atCapacity(lane)
        owned.remove(at: i)
        refreshPressure(lane, at: now)
        if full && !atCapacity(lane) { backoffs[lane]?.until = now }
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
            if owned[i].answeredStart, owned[i].firstStopAfterStartAnswer == nil {
                owned[i].firstStopAfterStartAnswer = attempt
            }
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
        let knownStarted = entry.firstStopAfterStartAnswer.map { attempt >= $0 } ?? false
        if error == nil || (knownStarted && Self.notRunning(error!)) {
            if entry.lane == .picture { lastPictureProgress = now }
            remove(at: i, now: now)
            let line: String
            if let error, Self.notRunning(error) {
                line = "\(entry.tag): macOS says the stream Sill had given up on wasn’t running (\(Self.codeWords(error)); \(Self.openWords(open)))."
            } else {
                line = "\(entry.tag): macOS stopped the stream Sill had given up on (stop \(attempt); \(Self.openWords(open)))."
            }
            return [line]
        }
        // A failure from an older attempt, already timed out: the current attempt's answer decides.
        guard attempt == attempts, next == nil else { return [] }
        let error = error!
        if quitting {
            return ["\(entry.tag): stopping the stream failed while Sill is quitting (\(Self.codeWords(error)); \(Self.openWords(open)))."]
        }
        let delay = Self.delay(after: attempts)
        owned[i].stage = .stopping(attempts: attempts, next: now + delay)
        return ["\(entry.tag): stopping the stream failed (\(Self.codeWords(error))); trying again in \(Self.words(delay)) (\(Self.openWords(open)))."]
    }

    /// Stop `attempt` of stream `id` did not answer in `stopAnswer`: try again after a growing pause.
    mutating func timedOut(_ id: Int, attempt: Int, at now: Double) -> [String] {
        guard let i = owned.firstIndex(where: { $0.id == id }),
              case .stopping(let attempts, let next) = owned[i].stage,
              attempt == attempts, next == nil else { return [] }
        let entry = owned[i]
        if quitting {
            return ["\(entry.tag): macOS did not answer stopping the stream while Sill is quitting (\(Self.openWords(open)))."]
        }
        let delay = Self.delay(after: attempts)
        owned[i].stage = .stopping(attempts: attempts, next: now + delay)
        return ["\(entry.tag): macOS did not answer stopping the stream in \(Self.words(Self.stopAnswer)); trying again in \(Self.words(delay)) (\(Self.openWords(open)))."]
    }

    // MARK: Quitting

    /// No speculative stop of an unanswered start that has not sent samples:
    /// at that point -3808 proves nothing about a later start.
    mutating func beginQuit(at now: Double) -> [(id: Int, update: Update)] {
        guard !quitting else { return [] }
        quitting = true
        var updates: [(Int, Update)] = []
        for id in owned.map(\.id) {
            guard let i = owned.firstIndex(where: { $0.id == id }) else { continue }
            if case .stopping(let attempts, let next) = owned[i].stage, next != nil {
                let attempt = attempts + 1
                owned[i].stage = .stopping(attempts: attempt, next: nil)
                if owned[i].answeredStart, owned[i].firstStopAfterStartAnswer == nil {
                    owned[i].firstStopAfterStartAnswer = attempt
                }
                updates.append((id, Update(ask: Ask(id: id, stream: owned[i].stream, attempt: attempt))))
            } else {
                updates.append((id, abandon(id, error: CancellationError(), at: now)))
            }
        }
        return updates
    }

    mutating func quitFinished() -> [String] {
        let count = open
        owned.removeAll()
        if count == 0 { return ["Capture: every capture stream stopped before Sill quit."] }
        return ["Capture: Sill quit with \(Self.openWords(count))."]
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
