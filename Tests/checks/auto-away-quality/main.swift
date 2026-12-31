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
exit(failures == 0 ? 0 : 1)