import Foundation

var passes = 0, failures = 0
func check(_ ok: Bool, _ what: String) {
    if ok { passes += 1 } else { failures += 1; print("FAIL: \(what)") }
}
func eq<T: Equatable>(_ got: T, _ want: T, _ what: String) {
    if got == want { passes += 1 } else { failures += 1; print("FAIL: \(what): got \(got), want \(want)") }
}

// A fake permission service and clock; the probe counts how many times macOS would really be asked.
final class Fake {
    var now: Double = 0
    var outcome = true
    var probes = 0
    var delay: TimeInterval = 0
    func access() -> ScreenRecordingAccess {
        ScreenRecordingAccess(probe: { [self] in
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            probes += 1
            return outcome
        }, clock: { [self] in now })
    }
}

// MARK: Cached and shared
do {
    let f = Fake(), a = f.access()
    eq(a.allowed(), true, "the first call asks and answers true")
    eq(f.probes, 1, "one probe")
    for _ in 0..<100 { eq(a.allowed(), true, "cached true") }
    eq(f.probes, 1, "100 more callers inside the interval ask nothing")
    f.now = ScreenRecordingAccess.minimumInterval - 0.01
    _ = a.allowed()
    eq(f.probes, 1, "just before the interval: still cached")
    f.now = ScreenRecordingAccess.minimumInterval
    _ = a.allowed()
    eq(f.probes, 2, "at the interval: probes once more")
    f.now = ScreenRecordingAccess.minimumInterval + 0.01
    _ = a.refresh()
    eq(f.probes, 3, "an explicit refresh asks at once")
    eq(ScreenRecordingAccess.minimumInterval, 5, "the lowest interval is five seconds")
    eq(ScreenRecordingAccess.refusalConfirmation, 1, "a refusal waits one second to be confirmed")
}

// MARK: A short refusal is survived
do {
    let f = Fake(), a = f.access()
    _ = a.allowed()
    eq(f.probes, 1, "starts allowed")
    f.now = 5
    f.outcome = false
    eq(a.allowed(), true, "the first false after a true still says true")
    eq(f.probes, 2, "the probe happened")
    f.now = 5.5
    eq(a.allowed(), true, "inside the confirmation second: still true, no extra probe")
    eq(f.probes, 2, "no probe during the confirmation second")
    f.outcome = true
    f.now = 6
    eq(a.allowed(), true, "the check a second later says true again")
    eq(f.probes, 3, "one confirming probe")
    f.now = 11
    f.outcome = true
    eq(a.allowed(), true, "still allowed after the fault")
    eq(f.probes, 4, "normal cadence resumes (five seconds after the last probe at 6 s)")

    // A refusal that persists is believed after the confirmation second.
    f.now = 16
    f.outcome = false
    eq(a.allowed(), true, "once more the first false is kept pending")
    eq(f.probes, 5, "the first false probe was made")
    f.now = 16.9
    eq(a.allowed(), true, "still pending before a second has passed")
    eq(f.probes, 5, "no extra probe before the confirmation second")
    f.now = 17
    eq(a.allowed(), false, "a second false one second later is believed")
    eq(f.probes, 6, "the confirming probe was made")
    f.now = 22
    f.outcome = true
    eq(a.allowed(), true, "a grant later is seen")
    eq(f.probes, 7, "the later probe was made at the interval")
}

// MARK: A refusal when the first answer is false is not delayed
do {
    let f = Fake(), a = f.access()
    f.outcome = false
    eq(a.allowed(), false, "a first-ever false is reported at once")
    eq(f.probes, 1, "one probe")
    f.now = 5
    f.outcome = true
    eq(a.allowed(), true, "allowed later")
}

// MARK: Callers arriving together share one probe
do {
    let f = Fake(), a = f.access()
    f.delay = 0.05
    let lock = NSLock()
    var answers: [Bool] = []
    DispatchQueue.concurrentPerform(iterations: 16) { _ in
        let got = a.allowed()
        lock.lock(); answers.append(got); lock.unlock()
    }
    eq(f.probes, 1, "16 callers at once make one probe")
    eq(answers.filter { $0 }.count, 16, "all 16 got the shared answer")
}

// MARK: Counts per simulated minute
do {
    let f = Fake(), a = f.access()
    var callers = 0
    var t = 0.0
    while t < 60 {
        f.now = t
        _ = a.allowed()
        callers += 1
        t += 0.5          // two asks a second, as the status model does while a device streams
    }
    eq(callers, 120, "120 callers in the minute")
    eq(f.probes, 12, "only 12 real probes in the minute (one every five seconds)")
    print("Screen recording permission probes per minute: 120 callers -> \(f.probes) probes (was 120 without sharing)")

    // 34 windows whose title, app and size do not change, one pass every 2 s, for a minute; a pass takes at most
    // 8 unchanged static ones, and a new window (no stamp yet) never waits for a slot.
    func thumbnails(interval: TimeInterval, cap: Int) -> Int {
        var last: [Int: Double] = [:]
        var taken = 0
        var now = 0.0
        while now < 60 {
            var staticThisPass = 0
            for id in 0..<34 {
                let age = last[id].map { now - $0 }
                guard CatalogLook.takesThumbnail(age: age, changed: false, interval: interval, streamed: false,
                                                 repaintedAt: nil, takenAt: 0) else { continue }
                let unchangedStatic = age != nil
                guard CatalogLook.takesThumbnailSlot(unchangedStatic: unchangedStatic, used: staticThisPass, limit: cap) else { continue }
                if unchangedStatic { staticThisPass += 1 }
                last[id] = now
                taken += 1
            }
            now += 2
        }
        return taken
    }
    let before = thumbnails(interval: 6, cap: 34)          // the old code: every window due together, no cap
    let after = thumbnails(interval: CatalogLook.thumbnailInterval, cap: 8)
    eq(CatalogLook.thumbnailInterval, 15, "the catalog takes static thumbnails every 15 s")
    print("Thumbnail captures per minute (34 static windows): \(after) at \(Int(CatalogLook.thumbnailInterval)) s with at most 8 a pass (was \(before) at 6 s, uncapped)")
    check(after * 2 < before + 1, "15 s takes well under half the captures of 6 s")
    check(CatalogLook.takesThumbnail(age: nil, changed: false, interval: CatalogLook.thumbnailInterval, streamed: false,
                                     repaintedAt: nil, takenAt: 0), "a new window is taken at the very next pass")
    check(CatalogLook.takesThumbnail(age: 0.1, changed: true, interval: CatalogLook.thumbnailInterval, streamed: false,
                                     repaintedAt: nil, takenAt: 0), "a changed window is taken at the very next pass")
    check(CatalogLook.takesThumbnailSlot(unchangedStatic: false, used: 8, limit: 8), "a new or changed window is not held back by the static cap")
    check(!CatalogLook.takesThumbnailSlot(unchangedStatic: true, used: 8, limit: 8), "an unchanged static window waits once the pass is full")
}

// MARK: Refusal events carry the caller's activity
do {
    let f = Fake(), a = f.access()
    var events: [(Bool, String)] = []
    a.onRefusal = { events.append(($0, $1)) }
    _ = a.allowed(activity: "starting up")
    eq(events.count, 0, "a first yes reports nothing")
    f.now = 5; f.outcome = false
    _ = a.allowed(activity: "taking 8 thumbnail pictures")
    eq(events.count, 1, "a first no after a yes reports one momentary no")
    eq(events.first?.0, false, "the momentary event says not confirmed")
    eq(events.first?.1, "taking 8 thumbnail pictures", "the event carries what the caller was doing")
    f.now = 5.5
    _ = a.allowed(activity: "looking at the windows")
    eq(events.count, 1, "no second line inside the confirmation second")
    f.now = 6; f.outcome = true
    _ = a.allowed(activity: "looking at the windows")
    eq(events.count, 1, "recovery is quiet")
    f.now = 11; f.outcome = false
    _ = a.allowed(activity: "looking at the windows")
    f.now = 12
    _ = a.allowed(activity: "looking at the windows")
    eq(events.count, 3, "a persistent no adds its confirmed line")
    eq(events.last?.0, true, "the confirmed event says confirmed")
    eq(events.last?.1, "looking at the windows", "and its activity")
    f.now = 12.5
    _ = a.allowed(activity: "looking at the windows")
    eq(events.count, 3, "a confirmed no is not said again every call")
}

// MARK: Ordering, the cap and the first 15 seconds of a connection
do {
    eq(CatalogLook.orderedForThumbnails([3, 1, 2], frontToBack: [2, 3, 1]), [2, 3, 1], "front windows first")
    eq(CatalogLook.orderedForThumbnails([3, 1, 2], frontToBack: [2, 3, 1], urgent: [1]), [1, 2, 3], "urgent windows first, then front to back")
    eq(CatalogLook.orderedForThumbnails([5, 4], frontToBack: [2, 1]), [5, 4], "windows the window server did not list keep the catalog order")
    check(CatalogLook.isTurnTakingThumbnail(hasStamp: true, sameInfo: true, hasCachedPicture: true, streamed: false, retrying: false), "an unchanged window takes turns")
    check(CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: true, streamed: false, retrying: false), "a picture already in memory being refreshed takes turns")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: false, streamed: false, retrying: false), "a new window is urgent")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: true, sameInfo: false, hasCachedPicture: true, streamed: false, retrying: false), "a changed window is urgent")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: true, sameInfo: true, hasCachedPicture: true, streamed: true, retrying: false), "the streamed window is urgent")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: true, streamed: false, retrying: true), "a retry is urgent")

    // 34 windows, a picture for each already in memory from the last session, a connection at t=0, passes every 2 s.
    func first15(cachedPictures: Bool, spreadCachedPictures: Bool) -> (sentAtOnce: Int, screenshots: Int, firstSecond: Int, mostInOnePass: Int, looks: Int) {
        let ids = Array(0..<34)
        let front = ids.reversed().map { UInt32($0) }
        var stamps: [Int: Double] = [:]
        var sentAtOnce = 0, screenshots = 0, firstSecond = 0, most = 0, looks = 0
        if cachedPictures && spreadCachedPictures { sentAtOnce = ids.count }
        var now = 0.0
        while now < 15 {
            looks += 1
            var staticThisPass = 0, inPass = 0
            let order = CatalogLook.orderedForThumbnails(ids.map { UInt32($0) }, frontToBack: front)
            for u in order {
                let id = Int(u)
                let age = stamps[id].map { now - $0 }
                guard CatalogLook.takesThumbnail(age: age, changed: age == nil, interval: CatalogLook.thumbnailInterval, streamed: false,
                                                 repaintedAt: nil, takenAt: 0) else { continue }
                let staticLike: Bool
                if spreadCachedPictures {
                    staticLike = CatalogLook.isTurnTakingThumbnail(hasStamp: age != nil, sameInfo: age != nil,
                                                                   hasCachedPicture: cachedPictures, streamed: false, retrying: false)
                } else {
                    staticLike = false          // before this fix: no cache considered, every window urgent
                }
                guard CatalogLook.takesThumbnailSlot(unchangedStatic: staticLike, used: staticThisPass, limit: 8) else { continue }
                if staticLike { staticThisPass += 1 }
                stamps[id] = now
                screenshots += 1; inPass += 1
                if now < 1 { firstSecond += 1 }
            }
            most = max(most, inPass)
            now += 2
        }
        return (sentAtOnce, screenshots, firstSecond, most, looks)
    }
    let before = first15(cachedPictures: true, spreadCachedPictures: false)
    let after = first15(cachedPictures: true, spreadCachedPictures: true)
    let cold = first15(cachedPictures: false, spreadCachedPictures: true)
    eq(before.screenshots, 34, "before: 34 screenshots in the first 15 s")
    eq(before.firstSecond, 34, "before: all 34 in the first second")
    eq(before.mostInOnePass, 34, "before: all 34 in one pass")
    eq(before.looks, 8, "before: 8 shareable-content looks in 15 s")
    eq(after.sentAtOnce, 34, "after: 34 pictures already in memory sent at once")
    eq(after.screenshots, 34, "after: the 34 fresh screenshots still happen over the 15 s")
    eq(after.firstSecond, 8, "after: only 8 screenshots in the first second")
    eq(after.mostInOnePass, 8, "after: at most 8 fresh screenshots in one pass")
    eq(after.looks, 8, "after: the same 8 shareable-content looks")
    eq(after.sentAtOnce + after.screenshots + after.looks, 34 + 34 + 8, "after: 34 cached sends, 34 screenshots, 8 looks")
    eq(before.screenshots + before.looks, after.screenshots + after.looks, "the same total capture access checks, spread out")
    eq(cold.firstSecond, 34, "a host with no cached pictures still takes its 34 at once (cold start)")
    print("First 15 s of a connection (34 windows): before 34 screenshots all in the first pass (34 by 1 s), 8 looks, 42 capture access checks; after 34 cached pictures sent at once, 34 fresh screenshots (8/8/8/8/2 over passes 0-8 s, max 8 a pass), 8 looks, 42 capture access checks; Screen Recording preflight <=3 in 15 s either way.")
}

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
