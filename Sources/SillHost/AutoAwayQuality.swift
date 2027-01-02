import Foundation

/// The shared away stream sheds bits first, then pixels, then pictures. The saved quality is
/// only a ceiling. Each structural step starts a new pipeline; bitrate changes do not.
struct AutoAwayQuality {
    struct Limits: Equatable {
        var bitsPer60: Int
        var scale: Double
        var rates: [Int]
        var softwareEncoder = false
        var adaptiveCadence = false
    }

    struct Choice: Equatable {
        var bits: Int
        var scale: Double
        var fps: Int
    }

    struct CadenceLoad {
        var averageMs: Double
        var dropped: Int
    }

    struct Move {
        var from: Choice
        var to: Choice
        var why: String
    }

    private struct Shape {
        var scale: Double
        var fps: Int

        var floor: Int {
            if scale > 1 { return 3_200_000 }
            if scale > 0.67 { return 1_600_000 }
            return max(350_000, AutoBitrate.least * fps / 60)
        }
    }

    let limits: Limits
    private let shapes: [Shape]
    private var level = 0
    private var bits: AutoBitrate
    private var good = 0
    private var wait = AutoBitrate.firstWait
    private var trial: (before: Choice, seconds: Int, bad: [Bool])?
    private var settle = 0
    private var ages: [Int] = []
    private var openingMayRise: Bool
    /// The frame-rate ceiling congestion chose, independent of a temporarily lower requested rate.
    private var fpsCeiling: Int?
    private var fast = false
    private var cadenceGood = 0
    private var cadenceAge: Int?
    private var cadenceWait = 8
    private var cadenceCooldown = 0
    private var cadenceDropDue = false
    private var cadenceWasMoving = false
    private var adaptive: Bool { limits.adaptiveCadence && !limits.softwareEncoder && limits.rates.first == 120 }
    private var baseRate: Int { adaptive ? 60 : (limits.rates.first ?? 60) }
    var congestionFPS: Int? { fpsCeiling }

    init(limits: Limits, keeping old: AutoAwayQuality? = nil, protectOpening: Bool = false) {
        self.limits = limits
        openingMayRise = !limits.softwareEncoder && (old?.openingMayRise ?? protectOpening)
        if limits.softwareEncoder { wait = 2 * AutoBitrate.firstWait }
        let adaptive = limits.adaptiveCadence && !limits.softwareEncoder && limits.rates.first == 120
        let rate = adaptive ? 60 : (limits.rates.first ?? 60)
        let small = min(limits.scale, 0.67)
        var spatial = [limits.scale]
        if limits.scale > 1 { spatial.append(1) }
        if small < spatial.last! { spatial.append(small) }
        shapes = spatial.map { Shape(scale: $0, fps: rate) }
            + limits.rates.dropFirst().filter { $0 < rate }.map { Shape(scale: small, fps: $0) }
        let previous = old?.choice
        if let old, let previous {
            let ceiling = old.fpsCeiling ?? (!old.adaptive && previous.fps < old.baseRate ? previous.fps : nil)
            fast = adaptive && old.fast && ceiling == nil
            cadenceWait = old.cadenceWait
            cadenceCooldown = old.cadenceCooldown
            cadenceDropDue = fast && old.cadenceDropDue
            cadenceWasMoving = fast && old.cadenceWasMoving
            let wanted = ceiling.map { min(rate, $0) } ?? rate
            level = shapes.firstIndex { $0.scale <= previous.scale && $0.fps <= wanted } ?? shapes.count - 1
            let chosen = shapes[level]
            if let ceiling {
                fpsCeiling = chosen.fps < min(rate, ceiling) ? chosen.fps : ceiling
            } else {
                fpsCeiling = nil
            }
            wait = old.wait
            settle = AutoBitrate.settles
        } else if protectOpening {
            // A first keyframe has to cross before we know what the link really carries.
            // Start no larger than Standard. Software also cuts pixels to get the first
            // frame through under CPU load, without changing the requested cadence.
            let openingScale = Self.openingScale(ceiling: limits.scale, softwareEncoder: limits.softwareEncoder)
            level = shapes.firstIndex { $0.scale <= openingScale } ?? 0
            settle = AutoBitrate.settles
            fpsCeiling = nil
        } else {
            fpsCeiling = nil
        }
        let shape = shapes[level]
        let opening = previous?.bits ?? (protectOpening ? 1_600_000 : nil)
        let top = max(1, limits.bitsPer60 * (fast ? 120 : shape.fps) / 60)
        let floor = min(shape.floor, opening ?? shape.floor)
        if let old {
            bits = old.bits
            bits.follow(top: top, floor: floor)
        } else {
            bits = AutoBitrate(top: top, floor: floor, starting: opening)
        }
    }

    static func openingScale(ceiling: Double, softwareEncoder: Bool) -> Double {
        min(ceiling, softwareEncoder ? 0.67 : 1)
    }

    var choice: Choice {
        let shape = shapes[level]
        return Choice(bits: bits.bits, scale: shape.scale, fps: fast && shape.fps == 60 ? 120 : shape.fps)
    }

    /// Congestion holds survive a lower viewport request. An adaptive cadence hold does not
    /// become a congestion hold merely because the viewer is opening at 60.
    var heldFPS: Int? {
        if adaptive { return choice.fps }
        if fpsCeiling != nil { return min(choice.fps, shapes[0].fps) }
        return choice.fps == shapes[0].fps ? nil : choice.fps
    }

    /// As in the upstream AutoFrameRate draft, keep only even rates for a 60 Hz screen. 80 is
    /// possible as a step from 120 only if both ends can actually use it (e.g. ProMotion).
    static func rateSteps(top: Int, screens: [Int], canUse80: Bool) -> [Int] {
        let slow = screens.contains { $0 > 0 && $0 < 80 }
        let rates = top == 80 ? [40] : [80, 60, 40, 30].filter {
            if $0 == 80 { return canUse80 && !slow }
            return $0 != 40 || !slow
        }
        return [top] + rates.filter { $0 < top }
    }

    mutating func restarted() {
        settle = AutoBitrate.settles
        good = 0
        bits.restarted()
        cadenceGood = 0
        cadenceAge = nil
    }

    /// Retry a small first frame after a software watchdog stop. Keep any lower choices
    /// already made for the link, and wait longer before another size change.
    mutating func softwareEncoderStalled() {
        guard limits.softwareEncoder else { return }
        let small = shapes.firstIndex { $0.scale <= 0.67 } ?? level
        trial = nil
        wait = min(AutoBitrate.mostWait, 2 * wait)
        _ = step(to: max(level, small), bits: min(choice.bits, 1_600_000), reason: "software encoder stalled")
    }

    /// Remember a fall the elective gate could not admit, not an old upward proposal.
    mutating func deferCadenceFallback(from proposed: Self) {
        if fast && !proposed.fast && proposed.cadenceCooldown > 0 { cadenceDropDue = true }
    }

    /// A different source may have a different encode cost. Keep the congestion holds,
    /// but do not use the previous picture's proof to open this one at 120.
    mutating func newPicture() {
        cadenceWasMoving = false
        guard adaptive, fast else { return }
        fast = false
        cadenceDropDue = false
        bits.follow(top: limits.bitsPer60, floor: min(shapes[level].floor, choice.bits))
    }

    private mutating func setFast(_ high: Bool, reason: String) -> Move {
        let old = choice
        fast = high
        if high { fpsCeiling = nil }   // fresh proof supersedes a 60 fps congestion hold
        cadenceDropDue = false
        let shape = shapes[level]
        bits = AutoBitrate(top: max(1, limits.bitsPer60 * choice.fps / 60),
                           floor: min(shape.floor, old.bits), starting: old.bits)
        good = 0
        cadenceGood = 0
        cadenceAge = nil
        if !high {
            cadenceWait = min(AutoBitrate.mostWait, 2 * cadenceWait)
            cadenceCooldown = cadenceWait
        }
        return Move(from: old, to: choice, why: reason)
    }

    /// Called once per second in motion with the most constrained watching device's link.
    mutating func close(_ second: AutoBitrate.Second, keyframe: Int, openingHasRoom: Bool = false,
                        cadenceHasRoom: Bool = false, cadenceLoad: CadenceLoad? = nil) -> Move? {
        // A 30 fps repaint is motion even on a 120 fps capture. A gap measured
        // across the end of a still picture, however, isn't a late moving picture.
        let motion = (second.capturedFrames ?? 0) >= max(15, min(choice.fps, 60) / 3)
        let movingGap = cadenceWasMoving && motion && second.cadenceGap
        cadenceWasMoving = motion
        let short = LinkJudge.isShort(second.link)
        if adaptive {
            if cadenceCooldown > 0 { cadenceCooldown -= 1 }
            let encoderPressed = cadenceLoad.map { $0.dropped >= 3 || $0.averageMs > 1000 / 120.0 } == true
            if fast, cadenceDropDue || movingGap || (motion && (short || encoderPressed)) {
                let reason = cadenceDropDue ? "deferred cadence fallback" : encoderPressed
                    ? "encoder pressure at 120 fps" : "picture gap or short link at 120 fps"
                return setFast(false, reason: reason)
            }
        }
        if settle > 0 { settle -= 1; return nil }
        guard second.link.heard, second.crossed, AutoBitrate.hasActivity(second, fps: choice.fps) else {
            good = 0
            cadenceGood = 0
            cadenceAge = nil
            return nil
        }
        let before = choice
        if let age = second.ageMs { ages = (ages + [age]).suffix(AutoBitrate.bestOver) }
        let late = second.ageMs.map { $0 > min(ages.min() ?? $0, AutoBitrate.bestMost) + AutoBitrate.lateBy } ?? false
        let bad = late || short
        if adaptive, !fast, before.fps == 60, cadenceCooldown == 0, trial == nil, motion, !bad,
           !second.cadenceGap, cadenceHasRoom, let age = second.ageMs, age <= AutoBitrate.bestMost,
           let cadenceLoad, cadenceLoad.dropped == 0, cadenceLoad.averageMs <= 0.9 * 1000 / 120.0 {
            cadenceGood = cadenceAge.map { abs(age - $0) <= 30 ? cadenceGood + 1 : 1 } ?? 1
            cadenceAge = age
            if cadenceGood >= AutoBitrate.calm { return setFast(true, reason: "steady picture and room for 120 fps") }
        } else {
            cadenceAge = nil
            cadenceGood = 0
        }
        let used = Double(AutoBitrate.pictureBytes(second)) * 8 >= AutoBitrate.used * Double(before.bits)
        // A fast link is not enough while the software encoder cannot deliver most of
        // the repaints. A window repainting at 30 still counts when nearly all 30 cross.
        let repaints = min(before.fps, second.capturedFrames ?? before.fps)
        let encodingSteadily = !limits.softwareEncoder || second.link.sent >= max(1, 3 * repaints / 4)
        good = !bad && used && encodingSteadily ? good + 1 : 0

        // This one larger step spends only room established by startup traffic already sent.
        // With no qualified measurement the usual ladder still sees exactly the same second.
        if openingMayRise, bad { openingMayRise = false }
        if openingMayRise, used, let age = second.ageMs, age <= AutoBitrate.bestMost,
           openingHasRoom, before.bits == 1_600_000,
           bits.openWithRoom(upTo: 3_500_000) {
            openingMayRise = false
            good = 0
            return Move(from: before, to: choice, why: "startup traffic showed room")
        }

        if var probe = trial {
            probe.bad = (probe.bad + [bad]).suffix(AutoBitrate.down.of)
            if probe.bad.filter({ $0 }).count >= AutoBitrate.down.bad {
                trial = nil
                wait = min(AutoBitrate.mostWait, wait * 2)
                return step(to: level + 1, bits: probe.before.bits, reason: "trial failed; next in \(wait) good seconds")
            }
            probe.seconds = bad ? 0 : probe.seconds + 1
            trial = probe.seconds >= AutoBitrate.triedFor ? nil : probe
            return nil
        }

        if let move = bits.close(second, load: .init(fps: before.fps, keyframe: keyframe, running: before.bits), allowRise: level == 0) {
            good = 0
            if move.from != move.to {
                openingMayRise = false
                return Move(from: before, to: choice, why: AutoBitrate.reason(move.why))
            }
            if case .least = move.why, level + 1 < shapes.count {
                return step(to: level + 1, bits: before.bits, reason: "still late at this picture's lowest bitrate")
            }
        }

        guard level > 0, good >= wait else { return nil }
        let move = step(to: level - 1, bits: before.bits, reason: "steady for \(wait) seconds; trying")
        trial = (before, 0, [])
        return move
    }

    private mutating func step(to newLevel: Int, bits start: Int, reason: String) -> Move {
        let old = choice
        openingMayRise = false
        let oldLevel = level
        level = newLevel
        let shape = shapes[level]
        let rate = baseRate
        if shape.fps < rate { fast = false }
        if level > oldLevel {
            if shape.fps < rate {
                fpsCeiling = fpsCeiling.map { min($0, shape.fps) } ?? shape.fps
            }
        } else if level < oldLevel, shape.fps > old.fps {
            fpsCeiling = shape.fps == rate ? nil : shape.fps
        }
        // Do not add bandwidth and pixels or rate in the same structural trial.
        bits = AutoBitrate(top: max(1, limits.bitsPer60 * choice.fps / 60),
                           floor: min(shape.floor, start), starting: start)
        good = 0
        cadenceGood = 0
        cadenceAge = nil
        settle = AutoBitrate.settles
        return Move(from: old, to: choice, why: reason)
    }
}