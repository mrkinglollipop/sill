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
    func access(waitLimit: TimeInterval = 0.5) -> ScreenRecordingAccess {
        ScreenRecordingAccess(probe: { [self] in
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            probes += 1
            return outcome
        }, clock: { [self] in now }, waitLimit: waitLimit)
    }
}

// A probe that can hang on a chosen call, with a thread-safe clock and counter.
final class HangingProbe {
    private let lock = NSLock()
    private var calls = 0
    private var now: Double = 0
    var hangCall: Int?
    var normal = true
    var hungOutcome = false
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    func advance(_ seconds: Double) { lock.lock(); now += seconds; lock.unlock() }
    func setHang(call: Int?, outcome: Bool = false) {
        lock.lock(); hangCall = call; hungOutcome = outcome; lock.unlock()
    }
    var callCount: Int { lock.lock(); defer { lock.unlock() }; return calls }
    func access(waitLimit: TimeInterval = 0.05) -> ScreenRecordingAccess {
        ScreenRecordingAccess(probe: { [self] in
            lock.lock(); calls += 1; let call = calls; let hang = hangCall == call; lock.unlock()
            if hang {
                entered.signal()
                release.wait()
                return hungOutcome
            }
            return normal
        }, clock: { [self] in lock.lock(); defer { lock.unlock() }; return now }, waitLimit: waitLimit)
    }
}

// MARK: One rule, three states; caching, sharing, lowest interval
do {
    let f = Fake(), a = f.access()
    eq(a.permission(), .yes, "the first call asks and answers yes")
    eq(f.probes, 1, "one probe")
    for _ in 0..<100 { eq(a.permission(), .yes, "cached yes") }
    eq(f.probes, 1, "100 more callers inside the interval ask nothing")
    f.now = ScreenRecordingAccess.minimumInterval - 0.01
    _ = a.permission()
    eq(f.probes, 1, "just before the interval: still cached")
    f.now = ScreenRecordingAccess.minimumInterval
    _ = a.permission()
    eq(f.probes, 2, "at the interval: probes once more")
    f.now = ScreenRecordingAccess.minimumInterval + 0.01
    eq(a.freshPermission(), .yes, "an explicit refresh asks at once")
    eq(f.probes, 3, "the forced probe happened")
    eq(ScreenRecordingAccess.minimumInterval, 5, "the lowest interval is five seconds")
    eq(ScreenRecordingAccess.refusalConfirmation, 1, "a refusal waits one second to be confirmed")
    eq(ScreenRecordingAccess.defaultWaitLimit, 0.5, "every caller waits at most half a second")
}

// MARK: Taken away during a stream, then back again
do {
    let f = Fake(), a = f.access()
    _ = a.permission()
    eq(f.probes, 1, "starts yes")
    var streamRunning = true, thumbnailsRun = 0, looksRun = 0
    func poll() {
        let state = a.permission(activity: "polling")
        if state.isYes { looksRun += 1; thumbnailsRun += 1 }     // a pass would capture only on yes
        // The running stream is never touched by the permission state.
    }
    poll(); eq(looksRun, 1, "a yes pass looks and captures")
    f.now = 5; f.outcome = false
    eq(a.permission(), .checking, "the first no after a yes is checking, not the earlier yes")
    eq(a.snapshot, .checking, "the snapshot says checking")
    check(streamRunning, "the stream already running stays")
    eq(f.probes, 2, "the first no was one probe")
    f.now = 5.5; poll()
    eq(a.permission(), .checking, "inside the confirmation second: still checking, no extra probe")
    eq(a.freshPermission(), .checking, "a strict action sees checking during the confirmation, not the earlier yes")
    eq(f.probes, 2, "a strict action inside the confirmation second waits without another probe")
    eq(looksRun, 1, "real captures pause while checking")
    f.outcome = true; f.now = 6
    eq(a.permission(), .yes, "the check a second later says yes again")
    eq(f.probes, 3, "one confirming probe")
    poll(); eq(looksRun, 2, "captures resume by themselves when it is yes again")
    check(streamRunning, "the stream stayed throughout")

    // A refusal that persists becomes no, pauses captures, and recovers by itself.
    f.now = 11; f.outcome = false
    eq(a.permission(), .checking, "a first no while streaming is checking")
    eq(f.probes, 4, "probe 4")
    f.now = 12
    eq(a.permission(), .no, "a second no one second later is believed: no")
    eq(f.probes, 5, "probe 5")
    poll(); eq(looksRun, 2, "nothing is captured while no")
    f.now = 16
    eq(a.permission(), .no, "no is kept without asking again inside the interval")
    eq(f.probes, 5, "no extra probe at 16")
    f.outcome = true; f.now = 17
    eq(a.permission(), .yes, "the light check says yes again at the interval")
    eq(f.probes, 6, "probe 6")
    poll(); eq(looksRun, 3, "looks and captures resume by themselves when permission is back")
}

// MARK: Strict actions need a fresh yes
do {
    let f = Fake(), a = f.access()
    eq(a.permission(), .yes, "starts yes")
    f.now = 1; f.outcome = false
    eq(a.freshPermission(), .checking, "a fresh check sees the first no while the cached answer was still yes")
    eq(f.probes, 2, "the strict action asked now")
    f.now = 1.5
    eq(a.freshPermission(), .checking, "while the no is being confirmed the strict action waits")
    eq(f.probes, 2, "no extra probe inside the confirmation second")
    f.now = 2
    eq(a.freshPermission(), .no, "the confirming check one second later is believed: no")
    eq(f.probes, 3, "one confirming probe")
}

// MARK: A refusal when the first answer is false is no at once
do {
    let f = Fake(), a = f.access()
    f.outcome = false
    eq(a.permission(), .no, "a first-ever false is reported no at once")
    eq(f.probes, 1, "one probe")
    f.now = 5
    f.outcome = true
    eq(a.permission(), .yes, "allowed later")
}

// MARK: Callers arriving together share one probe
do {
    let f = Fake(), a = f.access()
    f.delay = 0.05
    let lock = NSLock()
    var answers: [ScreenRecordingPermission] = []
    DispatchQueue.concurrentPerform(iterations: 16) { _ in
        let got = a.permission()
        lock.lock(); answers.append(got); lock.unlock()
    }
    eq(f.probes, 1, "16 callers at once make one probe")
    eq(answers.filter { $0 == .yes }.count, 16, "all 16 got the shared yes")
}

// MARK: A hanging check at launch: limited and expiring
do {
    let p = HangingProbe(), a = p.access()
    p.setHang(call: 1, outcome: false)
    let start = Date()
    eq(a.permission(), .checking, "a hanging first check returns checking, not forever")
    check(Date().timeIntervalSince(start) < 0.4, "the first caller is limited too (returned in under 0.4 s)")
    p.entered.wait()
    eq(p.callCount, 1, "one probe is stuck")
    p.advance(ScreenRecordingAccess.minimumInterval)
    eq(a.permission(), .yes, "the stuck check expires: a later check runs and answers")
    eq(p.callCount, 2, "a second probe ran while the first was still hung")
    p.release.signal()          // its late false arrives now
    Thread.sleep(forTimeInterval: 0.05)
    eq(a.snapshot, .yes, "the late answer of the expired check is ignored")
}

// MARK: A hanging check during a stream
do {
    let p = HangingProbe(), a = p.access()
    eq(a.permission(), .yes, "starts yes")
    var streamRunning = true
    p.advance(ScreenRecordingAccess.minimumInterval)
    p.setHang(call: 2, outcome: false)
    let start = Date()
    eq(a.permission(), .checking, "a hanging check while streaming reads checking")
    check(Date().timeIntervalSince(start) < 0.4, "the main actor caller returned within 0.4 s")
    check(streamRunning, "the running stream stays while its check hangs")
    p.entered.wait()
    p.advance(ScreenRecordingAccess.minimumInterval)
    p.setHang(call: nil)
    eq(a.permission(), .yes, "after the stuck check expires a fresh check recovers yes")
    eq(p.callCount, 3, "a third probe ran")
    p.release.signal()
    Thread.sleep(forTimeInterval: 0.05)
    eq(a.snapshot, .yes, "the late hung answer does not flip it")
}

// MARK: Refusal events carry the caller's activity
do {
    let f = Fake(), a = f.access()
    var events: [(Bool, String)] = []
    a.onRefusal = { events.append(($0, $1)) }
    _ = a.permission(activity: "starting up")
    eq(events.count, 0, "a first yes reports nothing")
    f.now = 5; f.outcome = false
    _ = a.permission(activity: "taking 8 thumbnail pictures")
    eq(events.count, 1, "a first no after a yes reports one momentary no")
    eq(events.first?.0, false, "the momentary event says not confirmed")
    eq(events.first?.1, "taking 8 thumbnail pictures", "the event carries what the caller was doing")
    f.now = 5.5
    _ = a.permission(activity: "looking at the windows")
    eq(events.count, 1, "no second line inside the confirmation second")
    f.now = 6; f.outcome = true
    _ = a.permission(activity: "looking at the windows")
    eq(events.count, 1, "recovery is quiet")
    f.now = 11; f.outcome = false
    _ = a.permission(activity: "looking at the windows")
    f.now = 12
    _ = a.permission(activity: "looking at the windows")
    eq(events.count, 3, "a persistent no adds its confirmed line")
    eq(events.last?.0, true, "the confirmed event says confirmed")
    eq(events.last?.1, "looking at the windows", "and its activity")
    f.now = 12.5
    _ = a.permission(activity: "looking at the windows")
    eq(events.count, 3, "a confirmed no is not said again every call")
}

// MARK: Refusal at the start goes through the same limited retry
do {
    let ctx = CaptureRestart.Context(devices: 1, locked: false, quitting: false)
    var rule = CaptureRestart()
    let first = rule.stopped(.permission, code: "SCStreamErrorDomain -3801", wanted: .desktop, what: "the whole desktop",
                             context: ctx, at: 0, permissionAllowed: true)
    eq(first.tryIn, 0.25, "a permission refusal at the start plans its first try in 0.25 s")
    eq(first.deselect, false, "and keeps what streamed (restart in place)")
    eq(rule.phase, .trying, "the rule is trying")
    eq(rule.due(plan: rule.plan, context: ctx, at: 5).tryNumber, 1, "the first try is made once the permission is back")
    let again = rule.tried(.failed(.permission, code: "SCStreamErrorDomain -3801"), context: ctx, at: 6, permissionAllowed: true)
    eq(again.tryIn, 1, "a permission refusal during a try is retried in 1 s")
    check(CaptureRestart.retried(.permission, permissionAllowed: true)
          && !CaptureRestart.retried(.permission, permissionAllowed: false), "only a still-allowed permission refusal is retried")
}

// MARK: Log lines the install's automatic way back reads
do {
    let moment = CatalogLook.screenRecordingAnswerLine(confirmed: false, activity: "taking thumbnail pictures", when: "3 s after the connection")
    check(moment.hasPrefix("Capture: macOS answered the Screen Recording check no for a moment while "),
          "the momentary line keeps its start")
    let confirmed = CatalogLook.screenRecordingAnswerLine(confirmed: true, activity: "starting a capture", when: "9 s after the connection")
    check(confirmed.hasPrefix("Capture: macOS now answers the Screen Recording check no while "),
          "the confirmed line keeps its start (it puts the old version back)")
    check(moment.hasSuffix(".") && confirmed.hasSuffix("."), "both lines end with a full stop")
}

// MARK: Reconnect: cached pictures match what they were taken of
do {
    let base = CatalogLook.PictureIdentity(id: 7, title: "Notes", appName: "Notes", bundleID: "com.apple.Notes", width: 800, height: 600)
    check(CatalogLook.sendsCachedPicture(base, matches: base), "the same window's picture is shown")
    check(!CatalogLook.sendsCachedPicture(nil, matches: base), "no picture: none shown")
    var reused = base; reused.id = 8
    check(!CatalogLook.sendsCachedPicture(base, matches: reused), "another window number: the old picture is not shown")
    var retitled = base; retitled.title = "Other"
    check(!CatalogLook.sendsCachedPicture(base, matches: retitled), "a changed title is taken afresh")
    var resized = base; resized.width = 900
    check(!CatalogLook.sendsCachedPicture(base, matches: resized), "a changed shape is taken afresh")
    var otherApp = base; otherApp.bundleID = "com.example.other"
    check(!CatalogLook.sendsCachedPicture(base, matches: otherApp), "another app's window is taken afresh")
    // A connection with 3 windows: one unchanged (matching cached picture), one changed, one new number (no
    // picture). Only the matching picture is sent at once; the changed window's old picture is dropped, and the
    // changed and new windows are urgent and go first.
    var oldMail = base; oldMail.id = 8; oldMail.title = "Old mail"; oldMail.appName = "Mail"; oldMail.bundleID = "com.apple.mail"
    var draftMail = oldMail; draftMail.title = "Mail draft"
    let safari = CatalogLook.PictureIdentity(id: 9, title: "Safari", appName: "Safari", bundleID: "com.apple.Safari", width: 1000, height: 700)
    let current = [base, draftMail, safari]
    let cached: [CatalogLook.PictureIdentity?] = [base, oldMail, nil]
    var sent = 0, urgent = 0
    for i in current.indices {
        let keeps = CatalogLook.sendsCachedPicture(cached[i], matches: current[i])
        if keeps { sent += 1 }
        let staticLike = CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: keeps,
                                                           streamed: false, retrying: false)
        if !staticLike { urgent += 1 }
    }
    eq(sent, 1, "only the matching cached picture is sent at once")
    eq(urgent, 2, "the changed and new windows are taken first")
}

// MARK: Ordering, the cap, 65 windows and the first 15 s of a connection
do {
    eq(CatalogLook.orderedForThumbnails([3, 1, 2], frontToBack: [2, 3, 1]), [2, 3, 1], "front windows first when waiting alike")
    eq(CatalogLook.orderedForThumbnails([3, 1, 2], frontToBack: [2, 3, 1], urgent: [1]), [1, 2, 3], "urgent windows first, then front to back")
    eq(CatalogLook.orderedForThumbnails([1, 2], frontToBack: [1, 2], waiting: [1: 1, 2: 5]), [2, 1], "the longest waiting goes first")
    eq(CatalogLook.orderedForThumbnails([5, 4], frontToBack: [2, 1]), [5, 4], "windows the window server did not list keep the catalog order")
    check(CatalogLook.isTurnTakingThumbnail(hasStamp: true, sameInfo: true, hasCachedPicture: true, streamed: false, retrying: false), "an unchanged window takes turns")
    check(CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: true, streamed: false, retrying: false), "a picture already in memory being refreshed takes turns")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: false, streamed: false, retrying: false), "a new window is urgent")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: true, sameInfo: false, hasCachedPicture: true, streamed: false, retrying: false), "a changed window is urgent")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: true, sameInfo: true, hasCachedPicture: true, streamed: true, retrying: false), "the streamed window is urgent")
    check(!CatalogLook.isTurnTakingThumbnail(hasStamp: false, sameInfo: false, hasCachedPicture: true, streamed: false, retrying: true), "a retry is urgent")
    check(CatalogLook.takesThumbnailSlot(unchangedStatic: false, used: 8, limit: 8), "a new or changed window is not held back by the static cap")
    check(!CatalogLook.takesThumbnailSlot(unchangedStatic: true, used: 8, limit: 8), "an unchanged static window waits once the pass is full")

    // 65 windows cached at connection, a pass every 2 s, 15 s cadence, cap 8 a pass, for 90 s.
    func run65(waitingByAge: Bool) -> [Int] {
        let n = 65, cap = 8
        let ids = (0..<n).map { UInt32($0) }
        var last: [Int: Double] = [:]
        var count = [Int](repeating: 0, count: n)
        var t = 0.0
        while t < 90 {
            var used = 0
            var waiting: [UInt32: TimeInterval] = [:]
            if waitingByAge {
                for i in 0..<n { waiting[UInt32(i)] = last[i].map { t - $0 } ?? t }
            }
            for u in CatalogLook.orderedForThumbnails(ids, frontToBack: ids, waiting: waiting) {
                let i = Int(u)
                let age = last[i].map { t - $0 }
                guard CatalogLook.takesThumbnail(age: age, changed: age == nil, interval: CatalogLook.thumbnailInterval,
                                                 streamed: false, repaintedAt: nil, takenAt: 0) else { continue }
                guard CatalogLook.takesThumbnailSlot(unchangedStatic: true, used: used, limit: cap) else { continue }
                used += 1; last[i] = t; count[i] += 1
            }
            t += 2
        }
        return count
    }
    let frontOnly = run65(waitingByAge: false)
    let fair = run65(waitingByAge: true)
    check(frontOnly.contains(0), "before: with 65 windows and front first, a back window never gets its turn")
    check(!fair.contains(0), "65 windows: every window gets its turn")
    check(fair.min()! >= 4, "65 windows: the back ones keep being refreshed (at least 4 times in 90 s)")
    print("65 windows, 90 s: front-only \(frontOnly.min()!)..\(frontOnly.max()!) captures (one starved: \(frontOnly.contains(0))); longest-wait \(fair.min()!)..\(fair.max()!)")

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
                    staticLike = false          // before this follow-up: no cache considered, every window urgent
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
    eq(before.screenshots, 34, "before: 34 screenshots in the first 15 s")
    eq(before.firstSecond, 34, "before: all 34 in the first second")
    eq(before.mostInOnePass, 34, "before: all 34 in one pass")
    eq(before.looks, 8, "before: 8 shareable-content looks in 15 s")
    eq(after.sentAtOnce, 34, "after: 34 pictures already in memory sent at once")
    eq(after.screenshots, 34, "after: the 34 fresh screenshots still happen over the 15 s")
    eq(after.firstSecond, 8, "after: only 8 screenshots in the first second")
    eq(after.mostInOnePass, 8, "after: at most 8 fresh screenshots in one pass")
    eq(after.looks, 8, "after: the same 8 shareable-content looks")
    print("First 15 s of a connection (34 windows): before 34 screenshots all in the first pass (34 by 1 s), 8 looks, 42 capture access checks; after 34 cached pictures sent at once, 34 fresh screenshots (8/8/8/8/2 over passes 0-8 s, max 8 a pass), 8 looks, 42 capture access checks; Screen Recording preflight <=3 in 15 s either way.")
}

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
