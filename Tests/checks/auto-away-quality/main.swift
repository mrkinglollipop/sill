import Foundation

var failures = 0
func check(_ condition: Bool, _ title: String) {
    print("\(condition ? "ok" : "FAIL") \(title)")
    if !condition { failures += 1 }
}

let limits = AutoAwayQuality.Limits(bitsPer60: 4_000_000, scale: 2, rates: [120, 80, 60, 30])
let short = AutoBitrate.Second(link: .init(sent: 12, withheld: 108, taken: 25_000, waiting: 12_000, heard: true),
                               ageMs: 330, carriedKbps: 200, cameKbps: nil)
let good = AutoBitrate.Second(link: .init(sent: 120, withheld: 0, taken: 1_000_000, waiting: 0, heard: true),
                              ageMs: 80, carriedKbps: nil, cameKbps: nil)
let idle = AutoBitrate.Second(link: .init(sent: 0, withheld: 0, taken: 0, waiting: 0, heard: true),
                              ageMs: nil, carriedKbps: nil, cameKbps: nil)
let missing = AutoBitrate.Second(link: .init(sent: 0, withheld: 120, taken: 0, waiting: 12_000, heard: false),
                                 ageMs: nil, carriedKbps: nil, cameKbps: nil, crossed: false)
var rule = AutoAwayQuality(limits: limits)
let opening = AutoAwayQuality(limits: limits, protectOpening: true)
check(opening.choice.fps == 120 && opening.choice.scale == 1 && opening.choice.bits == 1_600_000,
      "an unmeasured away link starts with a smaller keyframe instead of capping motion")
check(opening.limits == limits, "a protected opening does not replace saved quality")
check(opening.heldFPS == nil, "startup at the requested cadence does not cap a later viewport increase")
let saved = rule.choice
for _ in 0..<90 { _ = rule.close(missing, keyframe: 0) }
check(rule.choice == saved, "a disconnected link cannot change quality")
var past = [rule.choice]
for _ in 0..<150 {
    if let move = rule.close(short, keyframe: 10_000), move.from != move.to { past.append(move.to) }
}
check(past.count > 4, "a sustained very weak link backs down the ladder")
check(past.dropFirst().first.map { $0.bits < saved.bits && $0.scale == saved.scale && $0.fps == saved.fps } == true,
      "sharpness is given up before frame size or rate")
let firstSmaller = past.firstIndex { $0.scale < saved.scale }
let firstSlower = past.firstIndex { $0.fps < saved.fps }
check(firstSmaller != nil && firstSlower != nil && firstSmaller! < firstSlower!, "picture size is given up before rate")
check(past.filter { $0.fps < saved.fps }.allSatisfy { $0.scale == past.last?.scale }, "all frame rate steps are at the smallest picture")
check(rule.choice.fps == 30 && rule.heldFPS == 30, "last rung keeps the lowest offered rate")
let low = rule.choice
for _ in 0..<90 { _ = rule.close(idle, keyframe: 0) }
check(rule.choice == low, "an idle source is not evidence of spare capacity")
for _ in 0..<5 { _ = rule.close(good, keyframe: 10_000) }
check(rule.choice == low, "a few good seconds are not enough to make a structural trial")
var rose: AutoAwayQuality.Choice?
for _ in 0..<100 {
    if let move = rule.close(good, keyframe: 10_000), move.to.fps > low.fps { rose = move.to; break }
}
check(rose?.scale == low.scale && rose?.bits == low.bits, "the first structural recovery restores rate without raising picture load")
for _ in 0..<8 { _ = rule.close(short, keyframe: 10_000) }
check(rule.choice == low, "a failed rate trial rolls back to the exact last working choice")
for _ in 0..<29 { _ = rule.close(good, keyframe: 10_000) }
check(rule.choice == low, "retry waits longer after a failed trial")
var modest = AutoAwayQuality(limits: .init(bitsPer60: 1_000_000, scale: 1, rates: [60, 30]))
let original = modest.choice
for _ in 0..<80 { _ = modest.close(good, keyframe: 0) }
check(modest.choice == original && modest.limits.bitsPer60 == 1_000_000, "a healthy link never raises or rewrites the saved ceiling")
check(AutoAwayQuality.rateSteps(top: 120, screens: [120, 120], canUse80: true) == [120, 80, 60, 40, 30],
      "80 is a possible rung for compatible displays")
check(AutoAwayQuality.rateSteps(top: 120, screens: [120, 60], canUse80: true) == [120, 60, 30],
      "an attached 60 Hz screen rules out 80 and 40")
check(AutoAwayQuality.rateSteps(top: 120, screens: [120, 120], canUse80: false) == [120, 60, 40, 30],
      "an iPad does not get the iPhone-only 80 Hz rung")
let changed = AutoAwayQuality(limits: .init(bitsPer60: limits.bitsPer60, scale: limits.scale, rates: [60, 30]), keeping: rule)
check(changed.choice.fps <= 60 && changed.choice.scale <= rule.choice.scale && changed.choice.bits <= rule.choice.bits,
      "a lower rate requested during congestion preserves the spatial and bitrate limits")

// MARK: Item 3 - real capture activity and video bytes, still pictures left out

let repaintShort = AutoBitrate.Second(link: .init(sent: 27, withheld: 3, taken: 300_000, waiting: 12_000, heard: true),
                                      ageMs: 330, carriedKbps: 300, cameKbps: nil, crossed: true,
                                      capturedFrames: 30, videoBytes: 300_000)
var repaintRule = AutoAwayQuality(limits: limits)
let repaintStart = repaintRule.choice
var repaintMoved = false
for _ in 0..<6 {
    if let move = repaintRule.close(repaintShort, keyframe: 10_000), move.from != move.to { repaintMoved = true }
}
check(repaintMoved && repaintRule.choice.bits < repaintStart.bits,
      "a 30 fps repaint on a 120 fps stream counts as motion, not a fixed third of the rate")

let stillSample = AutoBitrate.Second(link: .init(sent: 12, withheld: 108, taken: 300_000, waiting: 12_000, heard: true),
                                     ageMs: 330, carriedKbps: 300, cameKbps: nil, crossed: true,
                                     capturedFrames: 0, videoBytes: 300_000)
var stillRule = AutoAwayQuality(limits: limits)
let stillStart = stillRule.choice
for _ in 0..<20 { _ = stillRule.close(stillSample, keyframe: 10_000) }
check(stillRule.choice == stillStart,
      "a still picture (no captured frames) is left out even when frames are withheld")

var videoUsed = AutoBitrate(top: 4_000_000, floor: 750_000, starting: 1_000_000)
let audioHeavy = AutoBitrate.Second(link: .init(sent: 60, withheld: 0, taken: 5_000_000, waiting: 0, heard: true),
                                    ageMs: 80, carriedKbps: nil, cameKbps: nil,
                                    capturedFrames: 60, videoBytes: 10_000)
var videoClimbed = false
for _ in 0..<10 {
    if let move = videoUsed.close(audioHeavy, load: .init(fps: 60, keyframe: 0, running: 1_000_000)), move.to > move.from {
        videoClimbed = true
    }
}
check(!videoClimbed && videoUsed.bits == 1_000_000,
      "audio and catalog bytes alone are not proof the picture used its bitrate")

// MARK: Item 4 - requested rate changes keep the congestion ceiling

var rateHold = AutoAwayQuality(limits: limits)
var reached60 = false
for _ in 0..<200 {
    _ = rateHold.close(short, keyframe: 10_000)
    if rateHold.choice.fps == 60 { reached60 = true; break }
}
let heldAt60 = rateHold.choice
check(reached60 && heldAt60.fps == 60, "a weak link holds the stream at 60 fps under a 120 fps request")
let lowLimits = AutoAwayQuality.Limits(bitsPer60: limits.bitsPer60, scale: limits.scale, rates: [60, 30])
let lowPower = AutoAwayQuality(limits: lowLimits, keeping: rateHold)
check(lowPower.choice.fps == 60 && lowPower.limits == lowLimits,
      "a temporary 60 fps request keeps the held choice and the explicit settings")
let rateBack = AutoAwayQuality(limits: limits, keeping: lowPower)
check(rateBack.choice.fps == 60,
      "requesting 120 fps again keeps the congestion frame-rate ceiling")
check(rateBack.choice.scale <= heldAt60.scale && rateBack.choice.bits <= heldAt60.bits,
      "the restored choice does not add picture size or bits in the same move")

var healthyRate = AutoAwayQuality(limits: limits, protectOpening: true)
let lowHealthy = AutoAwayQuality(limits: lowLimits, keeping: healthyRate)
let backHealthy = AutoAwayQuality(limits: limits, keeping: lowHealthy)
check(backHealthy.choice.fps == 120, "a temporary lower request alone does not become a congestion rate hold")

let slowCarrier = AutoBitrate.Second(link: .init(sent: 100, withheld: 20, taken: 300_000, waiting: 12_000, heard: true),
                                     ageMs: 330, carriedKbps: 6_000, cameKbps: nil, crossed: true,
                                     capturedFrames: 120, videoBytes: 300_000)
let bitrateLimits = AutoAwayQuality.Limits(bitsPer60: 4_000_000, scale: 1, rates: [120, 60])
var bitrateHold = AutoAwayQuality(limits: bitrateLimits)
for _ in 0..<2 { _ = bitrateHold.close(slowCarrier, keyframe: 0) }
let heldBits = bitrateHold.choice.bits
check(heldBits > 4_000_000 && heldBits < 8_000_000, "a slow link holds the bitrate between the 60 and 120 fps tops")
let lowBitsLimits = AutoAwayQuality.Limits(bitsPer60: 4_000_000, scale: 1, rates: [60, 30])
let lowBits = AutoAwayQuality(limits: lowBitsLimits, keeping: bitrateHold)
check(lowBits.choice.bits == 4_000_000 && lowBits.choice.fps == 60,
      "a temporary 60 fps request caps the stream at its 4 Mbps top")
let restoredBits = AutoAwayQuality(limits: bitrateLimits, keeping: lowBits)
check(restoredBits.choice.bits == heldBits && restoredBits.choice.fps == 120,
      "requesting 120 fps again restores the held bitrate ceiling, not the temporary top")
let tighter = AutoAwayQuality(limits: .init(bitsPer60: 2_000_000, scale: 1, rates: [120, 60]), keeping: restoredBits)
check(tighter.choice.bits == 4_000_000 && tighter.limits.bitsPer60 == 2_000_000,
      "a lower explicit bitrate ceiling still caps the preserved hold")

// Only acknowledged opening traffic may buy the larger first bitrate step.
let startupLimits = AutoAwayQuality.Limits(bitsPer60: 8_000_000, scale: 1, rates: [60])
let startupMotion = AutoBitrate.Second(link: .init(sent: 60, withheld: 0, taken: 200_000, waiting: 0, heard: true),
                                      ageMs: 80, carriedKbps: nil, cameKbps: nil,
                                      capturedFrames: 60, videoBytes: 180_000)
var startupFast = AutoAwayQuality(limits: startupLimits, protectOpening: true)
var startupPlain = AutoAwayQuality(limits: startupLimits, protectOpening: true)
var startupWeak = AutoAwayQuality(limits: startupLimits, protectOpening: true)
for _ in 0..<3 {
    _ = startupFast.close(startupMotion, keyframe: 2_600, openingHasRoom: true)
    _ = startupPlain.close(startupMotion, keyframe: 2_600)
    _ = startupWeak.close(startupMotion, keyframe: 2_600, openingHasRoom: false)
}
check(startupFast.choice == .init(bits: 3_500_000, scale: 1, fps: 60),
      "a proven 4 Mbps opening takes a 3.5 Mbps step without changing cadence or size")
check(startupWeak.choice == startupPlain.choice && startupPlain.choice.bits == 1_600_000,
      "a weak or unmeasured opening stays on the ordinary ladder")
var startupStill = startupMotion
startupStill.capturedFrames = 0
var startupStillRule = AutoAwayQuality(limits: startupLimits, protectOpening: true)
for _ in 0..<3 { _ = startupStillRule.close(startupStill, keyframe: 2_600, openingHasRoom: true) }
check(startupStillRule.choice.bits == 1_600_000, "early startup ACKs alone cannot raise a still picture")

// The software fallback has less encoder headroom. It gets the small picture without
// changing cadence or the saved ceiling, and a new session is a deliberate, rare trial.
let softwareLimits = AutoAwayQuality.Limits(bitsPer60: 4_000_000, scale: 1, rates: [60, 30], softwareEncoder: true)
let softwareSmall = AutoAwayQuality.Choice(bits: 1_600_000, scale: 0.67, fps: 60)
var software = AutoAwayQuality(limits: softwareLimits, protectOpening: true)
check(software.choice == softwareSmall && software.limits == softwareLimits && software.heldFPS == nil,
      "software opens small at 1.6 Mbps and the requested rate, without changing settings")
for _ in 0..<29 { _ = software.close(startupMotion, keyframe: 2_600, openingHasRoom: true) }
check(software.choice == softwareSmall, "software does not rush a new session even with opening ACK headroom")
_ = software.close(idle, keyframe: 0)
var softwareFallingBehind = startupMotion
softwareFallingBehind.link.sent = 12
for _ in 0..<35 { _ = software.close(softwareFallingBehind, keyframe: 2_600) }
check(software.choice == softwareSmall, "software must actually deliver its repaints before trying more pixels")
for _ in 0..<29 { _ = software.close(startupMotion, keyframe: 2_600) }
check(software.choice == softwareSmall, "software needs 30 consecutive steady seconds before growing")
_ = software.close(startupMotion, keyframe: 2_600)
check(software.choice == .init(bits: 1_600_000, scale: 1, fps: 60),
      "the existing structural trial grows pixels without increasing bitrate or cadence")
software.softwareEncoderStalled()
check(software.choice == softwareSmall, "software watchdog retry opens small again")
for _ in 0..<(AutoBitrate.settles + 59) { _ = software.close(startupMotion, keyframe: 2_600) }
check(software.choice == softwareSmall, "a software stall delays the next growth trial")
let rebuiltSoftware = AutoAwayQuality(limits: softwareLimits, keeping: software)
check(rebuiltSoftware.choice == softwareSmall, "a software quality rebuild keeps the small picture")
_ = software.close(startupMotion, keyframe: 2_600)
check(software.choice.scale == 1, "a software stall does not permanently prevent growth")
var unchangedHardware = AutoAwayQuality(limits: startupLimits, protectOpening: true)
unchangedHardware.softwareEncoderStalled()
check(unchangedHardware.choice == .init(bits: 1_600_000, scale: 1, fps: 60),
      "nothing changes in hardware when the software rule is called")
var cappedSoftware = AutoAwayQuality(limits: .init(bitsPer60: 1_200_000, scale: 0.5, rates: [60], softwareEncoder: true), protectOpening: true)
check(cappedSoftware.choice == .init(bits: 1_200_000, scale: 0.5, fps: 60),
      "software opening respects lower bitrate and pixel ceilings")
cappedSoftware.softwareEncoderStalled()
check(cappedSoftware.choice == .init(bits: 1_200_000, scale: 0.5, fps: 60),
      "a watchdog restart does not raise a lower bitrate or pixel limit")
func checkAdaptiveCadence() {
    let adaptive = AutoAwayQuality.Limits(bitsPer60: 8_000_000, scale: 1, rates: [120, 60, 30],
                                          adaptiveCadence: true)
    var quality = AutoAwayQuality(limits: adaptive, protectOpening: true)
    check(quality.choice.fps == 60 && quality.heldFPS == 60, "an adaptive away opening uses 60 fps")
    func second(ready: Bool = true, age: Int? = 70, gap: Bool = false,
                drops: Int = 0, ms: Double = 4, captured: Int? = nil) -> AutoAwayQuality.Move? {
        var reading = AutoBitrate.Second(link: .init(sent: quality.choice.fps, withheld: 0, taken: 100_000,
                                                     waiting: 0, heard: true),
                                           ageMs: age, carriedKbps: nil, cameKbps: nil,
                                           capturedFrames: captured ?? quality.choice.fps, videoBytes: 100_000)
        reading.cadenceGap = gap
        return quality.close(reading, keyframe: 0, cadenceHasRoom: ready,
                             cadenceLoad: .init(averageMs: ms, dropped: drops))
    }
    for _ in 0..<9 { _ = second(ready: false) }
    check(quality.choice.fps == 60, "picture age alone does not prove room for 120")
    for _ in 0..<9 { _ = second(age: nil) }
    check(quality.choice.fps == 60, "stale or missing age cannot promote")
    for _ in 0..<9 { _ = second(ms: 11) }
    check(quality.choice.fps == 60, "an encoder above the 120 fps budget cannot promote")
    var rise: AutoAwayQuality.Move?
    for _ in 0..<6 where rise == nil { rise = second() }
    check(rise?.to.fps == 120 && rise?.from.scale == rise?.to.scale && rise?.from.bits == rise?.to.bits,
          "after steady reports and measured room, promote cadence without size or bitrate")
    let runningHigh = quality
    _ = second(captured: 0)
    check(second(gap: true) == nil && quality.choice.fps == 120,
          "the first repaint after a still picture is not a delivery gap")
    quality = runningHigh
    _ = second(captured: 30)
    check(second(gap: true, captured: 30)?.to.fps == 60,
          "a moving 30 fps source at 120 still falls back on a receive gap")
    quality = runningHigh
    let rejected = second(gap: true)
    check(rejected?.to.fps == 60 && rejected?.from.scale == rejected?.to.scale,
          "one receiver gap drops cadence at the same size")
    let lowProposal = quality
    quality = runningHigh
    quality.deferCadenceFallback(from: lowProposal)
    check(quality.choice.fps == 120, "a denied elective change leaves the running capture untouched")
    check(second()?.to.fps == 60, "a denied fallback stays due even after the gap has passed")
    for _ in 0..<7 { _ = second() }
    check(quality.choice.fps == 60, "a first failure prevents immediate retrial")
    for _ in 0..<15 where quality.choice.fps == 60 { _ = second() }
    check(quality.choice.fps == 120, "steady delivery earns another try after a wait")
    let busy = second(drops: 12, ms: 11)
    check(busy?.to.fps == 60 && busy?.from.scale == busy?.to.scale, "encoder pressure sheds cadence without shrinking a fresh picture")
    for _ in 0..<25 { _ = second() }
    check(quality.choice.fps == 60, "each failure lengthens the wait before the next trial")
}
checkAdaptiveCadence()

exit(failures == 0 ? 0 : 1)
