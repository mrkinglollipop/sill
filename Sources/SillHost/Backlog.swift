import Foundation

/// What a device's connection has not taken yet, and when a device is too far behind to keep: at home and away, every
/// route (docs/steps/2026-11-29-home-pacing.md). Pure (Foundation only), checked with swiftc (Tests/checks/home-pacing).
///
/// What a connection "has not taken" is Network.framework's own queue, in Sill's memory: `.contentProcessed` comes once
/// the kernel has a message's last byte, so the kernel's send buffer and the network's queues come on top, unseen.
///
/// - `FrameTimes`: when each frame a connection has not taken was handed to it. The oldest one's wait is the ceiling's
///   (`oldestWait`); at home the time cap (`HomePacing.homeLate`) reads it as `lateWait`, which counts a frame's wait
///   from when the keyframe ahead of it was taken, if that is later: a keyframe takes as long as the link needs for its
///   size (a Retina one a second on a phone's hotspot), and the frames behind it are not late for that.
/// - The ceiling (`eviction`): a device whose connection holds more than `ceilingBytes`, at any time, or whose oldest
///   frame not taken has waited more than `ceilingWait` at home or `remoteCeilingWait` away (after its grace), is
///   dropped. Beside it the drain backstop, as since the first commit: no frame taken for `deadAfter` at home or
///   `remoteDeadAfter` away, after its grace. StreamServer drops a device once, with one line (`line`), cancels its
///   connection and queues nothing more for it; the device reconnects as from any drop. Until 2026-11-29 only the drain
///   backstop dropped a device, which a slow but live link never meets, and it printed its line again at every frame
///   until the cancel was through (issue #359: 258 lines in 4 s, 12 GB queued).
package enum Backlog {
    // MARK: The numbers (docs/steps/2026-11-29-home-pacing.md has the measurements behind them)

    /// The drain backstop at home: no frame taken for this long, once `graceAfterConnect` has passed since the device
    /// was admitted (the catalog and the first keyframe), is a device that stopped reading (app killed, device asleep).
    /// Time-based rather than a frame count: a slow decoder or the connect burst can hold many frames and be alive.
    package static let deadAfter: TimeInterval = 4
    package static let graceAfterConnect: TimeInterval = 8
    /// The same away, where a keyframe takes seconds on a slow uplink (1.5 MB at 2 Mbit/s: 6 s).
    package static let remoteDeadAfter: TimeInterval = 15
    package static let remoteGrace: TimeInterval = 15
    /// The ceiling on what one connection may hold: twice the largest frame a device takes
    /// (StreamMessage.maxFramePayload, 32 MiB). The pacing keeps a queue to a few megabytes; this is the backstop for
    /// what it lets through whatever is queued (a restarted stream's first keyframe, the catalog, thumbnails).
    package static let ceilingBytes = 64 << 20
    /// The ceiling on how long the oldest frame may wait, after the grace: at home ten times `HomePacing.homeLate` and
    /// past the drain backstop; away twice `remoteDeadAfter`, and above the most remote pacing holds on a 0.3 Mbit/s
    /// link (its budget, its hold cap and a keyframe: about 24 s, issue #427).
    package static let ceilingWait: TimeInterval = 10
    package static let remoteCeilingWait: TimeInterval = 30

    // MARK: Too far behind

    package enum Eviction: Equatable {
        /// No frame taken for this many seconds: a device that stopped reading (the drain backstop).
        case notDraining(seconds: Int)
        /// Past the ceiling: its connection holds `bytes`, its oldest frame has waited `wait` seconds.
        case tooFarBehind(bytes: Int, wait: TimeInterval)
    }

    /// Whether a device is dropped now, and why: its connection holds more than `ceilingBytes` (at any time); or, once
    /// its grace has passed since it was admitted (`connectedFor`), no frame was taken for longer than its route's drain
    /// backstop (`noFrameTakenFor`: StreamServer's drain clock, nil with nothing waiting), or its oldest frame not
    /// taken has waited longer than its route's ceiling (`oldestFrameWait`, `FrameTimes.oldestWait`).
    package static func eviction(away: Bool, connectedFor: TimeInterval, noFrameTakenFor: TimeInterval?,
                                 bytes: Int, oldestFrameWait: TimeInterval) -> Eviction? {
        if bytes > ceilingBytes { return .tooFarBehind(bytes: bytes, wait: oldestFrameWait) }
        guard connectedFor > (away ? remoteGrace : graceAfterConnect) else { return nil }
        if let quiet = noFrameTakenFor, quiet > (away ? remoteDeadAfter : deadAfter) { return .notDraining(seconds: Int(quiet)) }
        if oldestFrameWait > (away ? remoteCeilingWait : ceilingWait) { return .tooFarBehind(bytes: bytes, wait: oldestFrameWait) }
        return nil
    }

    /// The one line a dropped device gets: "Client not draining for 4 s, dropping: 192.168.1.20:52114", as since the
    /// first commit, or "Client too far behind (64.1 MB queued for it, its oldest frame waiting 3 s), dropping: …".
    package static func line(_ e: Eviction, endpoint: String) -> String {
        switch e {
        case .notDraining(let seconds):
            return "Client not draining for \(seconds) s, dropping: \(endpoint)"
        case .tooFarBehind(let bytes, let wait):
            return "Client too far behind (\(megabytes(bytes)) queued for it, its oldest frame waiting \(Int(wait)) s), dropping: \(endpoint)"
        }
    }

    /// 67_200_000 → "67.2 MB" (10^6 bytes, as LinkJudge's lines count them), 900_000 → "0.9 MB".
    package static func megabytes(_ n: Int) -> String {
        let tenths = Int((Double(n) / 100_000).rounded())
        return "\(tenths / 10).\(tenths % 10) MB"
    }

    /// Away video may fill the path's flight (one round trip), plus this much serialization
    /// time. A keyframe can be larger than that: it must cross whole before the decoder can
    /// show anything, so only its followers spend the allowance while it crosses.
    package struct RemoteQueue {
        package static let allowance: TimeInterval = 0.2
        private static let startingBits = 8_000_000
        private static let sampleTime: TimeInterval = 0.25
        private static let busyBytes = 16_384

        private var deltaBytes: Int?
        private var sample: (at: TimeInterval, reached: Int)?
        private(set) var carriedBits: Int?
        private var carriedAt = -TimeInterval.infinity

        func recentCarriedKbps(at now: TimeInterval) -> Int? {
            now - carriedAt <= 4 ? carriedBits.map { $0 / 1000 } : nil
        }
        private var reportedRTT: [(at: TimeInterval, seconds: TimeInterval)] = []
        package init() {}

        /// Measure ACK progress only while bytes wait, not when the source is still or sparse.
        /// A silent sample is not a capacity reading; the elapsed wait decides what to drop.
        package mutating func observe(handed: Int, reached: Int?, now: TimeInterval) {
            // ACKs from bytes merely in flight measure what we chose to encode, not link
            // capacity. Require work queued beyond a round trip before sampling a busy path.
            let flight = Double(carriedBits ?? Self.startingBits) / 8 * roundTrip(now: now)
            guard let reached, Double(handed - reached) >= flight + Double(Self.busyBytes) else {
                sample = nil
                return
            }
            guard let was = sample else { sample = (now, reached); return }
            let elapsed = now - was.at
            guard elapsed >= Self.sampleTime else { return }
            sample = (now, reached)
            guard reached > was.reached else { return }
            let bits = Int(min(1_000_000_000, Double(reached - was.reached) * 8 / elapsed))
            // Cut at once when the link slows. A short burst of delayed ACKs must not open the
            // queue at once, but a faster link can earn more room in several samples.
            let next = max(128_000, bits)
            carriedBits = carriedBits.map { min(next, $0 + $0 / 4) } ?? next
            carriedAt = now
        }

        package mutating func report(rttMs: Int, now: TimeInterval) {
            guard rttMs >= 0 else { return }
            reportedRTT.removeAll { now - $0.at > 10 }
            reportedRTT.append((now, Double(rttMs) / 1000))
        }

        func measuredRoundTrip(now: TimeInterval) -> TimeInterval? {
            reportedRTT.filter { now - $0.at <= 10 }.map(\.seconds).min()
        }

        package func roundTrip(now: TimeInterval) -> TimeInterval {
            min(0.35, measuredRoundTrip(now: now) ?? 0.15)
        }

        package mutating func sentDelta(bytes: Int) {
            deltaBytes = deltaBytes.map { ($0 * 3 + bytes) / 4 } ?? bytes
        }

        package func sourceHasRoom(waiting: Int, keyframeBytes: Int, wait: TimeInterval, rtt: TimeInterval,
                                   videoDrained: Bool = false) -> Bool {
            // An oversized estimate means one frame at a time, not a permanent hold. Only
            // the drained-video exception below can admit it behind audio or keep-alives.
            let reserve = min(2 * (deltaBytes ?? 8192), Int(budget(rtt: rtt)))
            return fits(waiting: waiting, frame: reserve, keyframeBytes: keyframeBytes, wait: wait, rtt: rtt,
                        videoDrained: videoDrained)
        }

        package func readyForKeyframe(waiting: Int, rtt: TimeInterval) -> Bool {
            let flight = Double(carriedBits ?? Self.startingBits) / 8 * max(0, rtt)
            return Double(waiting) <= flight + 4096
        }

        private func budget(rtt: TimeInterval) -> Double {
            Double(carriedBits ?? Self.startingBits) / 8 * (Self.allowance + max(0, rtt))
        }

        package func fits(waiting: Int, frame: Int, keyframeBytes: Int, wait: TimeInterval, rtt: TimeInterval,
                          videoDrained: Bool = false) -> Bool {
            guard wait <= Self.allowance else { return false }
            let queued = max(0, waiting - keyframeBytes)
            // As with a completely idle connection, let one frame measure the link once the
            // prior video is gone. Audio and keep-alives mean total waiting need not reach zero.
            // A large control transfer still has to drain first.
            return queued == 0 || Double(queued + frame) <= budget(rtt: rtt)
                || (videoDrained && readyForKeyframe(waiting: waiting, rtt: rtt))
        }
    }
    /// An opening lower bound from the picture and catalog bytes we already send. Count only
    /// eligible bytes the device acknowledged, over the *whole* time since handing them over.
    /// Do not subtract the RTT or infer capacity from idle time, local completions or other bytes.
    struct OpeningACK {
        private struct Span {
            var sent: TimeInterval
            var begin: Int
            var end: Int
        }

        private static let window: TimeInterval = 8
        private static let youngest: TimeInterval = 0.10
        private static let oldest: TimeInterval = 1.5
        private var began: TimeInterval?
        private var firstEnd = 0
        private var firstAckAfter: TimeInterval?
        private var spans: [Span] = []
        private var sampledAt: TimeInterval = -.infinity
        private var provedAt: TimeInterval = -.infinity
        private var recentRate: (kbps: Int, at: TimeInterval)?

        func recentKbps(at now: TimeInterval) -> Int? {
            recentRate.flatMap { now - $0.at <= 6 ? $0.kbps : nil }
        }

        mutating func sent(begin: Int, end: Int, at now: TimeInterval, firstPicture: Bool = false) {
            if firstPicture {
                guard began == nil else { return }
                began = now
                firstEnd = end
            }
            guard let began, now - began <= Self.window, begin < end else { return }
            spans.removeAll { now - $0.sent > Self.oldest }
            spans.append(Span(sent: now, begin: begin, end: end))
            if spans.count > 128 { spans.removeFirst(spans.count - 128) }
        }

        mutating func observe(reached: Int?, rtt: TimeInterval?, at now: TimeInterval) {
            guard let began, now - began <= Self.window, let reached, reached >= 0 else { return }
            if firstAckAfter == nil, reached >= firstEnd { firstAckAfter = now - began }
            guard let firstAckAfter, let rtt, rtt > 0, firstAckAfter >= rtt / 2,
                  now - sampledAt >= 0.04 else { return }
            sampledAt = now
            spans.removeAll { now - $0.sent > Self.oldest }
            var arrived = 0
            var best = 0
            for span in spans.reversed() {
                let received = max(0, min(span.end, reached) - span.begin)
                arrived += received
                let elapsed = now - span.sent
                if elapsed >= max(Self.youngest, rtt / 2), arrived >= 65_536 {
                    best = max(best, Int(Double(arrived) * 8 / elapsed / 1000))
                }
            }
            if best >= 4_000 { provedAt = now }
            if best > 0, best >= (recentKbps(at: now) ?? 0) { recentRate = (best, now) }
        }

        func proven(at now: TimeInterval) -> Bool {
            guard let began, now - began <= Self.window else { return false }
            return now - provedAt <= Self.oldest
        }
    }

    // MARK: The frames a connection has not taken

    /// When each frame a connection has not taken yet was handed to it, oldest first, by a clock that never steps
    /// (seconds of system uptime). A connection takes its messages in order, so the frame taken is always the oldest one
    /// still there.
    package struct FrameTimes: Equatable {
        private struct Frame: Equatable { var at: TimeInterval; var keyframe: Bool }
        private var times: [Frame] = []
        private var head = 0
        /// When the last keyframe it took was taken: the frames behind it count their wait for the time cap from then.
        private var keyframeTakenAt = -TimeInterval.infinity

        package init() {}

        /// Frames handed over and not taken.
        package var count: Int { times.count - head }

        /// A frame was handed to the connection at `t`.
        package mutating func handed(at t: TimeInterval, keyframe: Bool) { times.append(Frame(at: t, keyframe: keyframe)) }

        /// The oldest was taken at `t` (its `.contentProcessed`).
        package mutating func taken(at t: TimeInterval) {
            guard head < times.count else { return }
            if times[head].keyframe { keyframeTakenAt = t }
            head += 1
            if head == times.count {
                times.removeAll(keepingCapacity: true)
                head = 0
            } else if head >= 1024 {
                times.removeFirst(head)
                head = 0
            }
        }

        /// How long the oldest frame not taken has waited at `now`; 0 with none. The ceiling's.
        package func oldestWait(now: TimeInterval) -> TimeInterval {
            head < times.count ? max(0, now - times[head].at) : 0
        }

        /// The same counted from when the keyframe ahead of it was taken, if that is later; 0 with none. The time cap's
        /// (`HomePacing.homeLate`): the frames that queued behind a keyframe while the link took it start their clock once
        /// it is taken.
        package func lateWait(now: TimeInterval) -> TimeInterval {
            head < times.count ? max(0, now - max(times[head].at, keyframeTakenAt)) : 0
        }
    }
}
