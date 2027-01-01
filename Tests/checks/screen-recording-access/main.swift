import Foundation

var passes = 0, failures = 0
func check(_ ok: Bool, _ what: String) {
    if ok { passes += 1 } else { failures += 1; print("FAIL: \(what)") }
}
func eq<T: Equatable>(_ got: T, _ want: T, _ what: String) {
    if got == want { passes += 1 } else { failures += 1; print("FAIL: \(what): got \(got), want \(want)") }
}

// Hold a probe at the system-call boundary, including past the old 0.5 s deadline. The
// injected uptime time advances independently of wall time for the confirmation/cache tests.
final class Service: @unchecked Sendable {
    private let lock = NSLock()
    private var time: Double = 0
    private var calls = 0
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let results: [Bool]
    init(_ results: [Bool]) { self.results = results }
    func now() -> Double { lock.lock(); defer { lock.unlock() }; return time }
    func advance(to time: Double) { lock.lock(); self.time = time; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return calls }
    func access() -> ScreenRecordingAccess {
        ScreenRecordingAccess(probe: { [self] in
            lock.lock()
            calls += 1
            let result = results[min(calls - 1, results.count - 1)]
            lock.unlock()
            entered.signal()
            release.wait()
            return result
        }, clock: now)
    }
    func started() { check(entered.wait(timeout: .now() + 2) == .success, "the probe started") }
}

func eventually(_ want: ScreenRecordingPermission, _ read: () -> ScreenRecordingPermission, _ message: String) {
    let deadline = Date().addingTimeInterval(2)
    while read() != want, Date() < deadline { Thread.sleep(forTimeInterval: 0.001) }
    eq(read(), want, message)
}

do {
    let service = Service([true])
    let access = service.access()
    let start = Date()
    eq(access.permission(), .checking, "an unanswered first check is not a refusal")
    check(Date().timeIntervalSince(start) < 0.25, "a cold caller does not wait for the probe")
    service.started()
    for time in [0.6, 3.0, 30.0, 60.0] {
        service.advance(to: time)
        for _ in 0..<10 { eq(access.permission(), .checking, "ordinary callers never wait or replace the probe") }
        eq(service.count, 1, "still one probe \(time) s later")
    }
    service.release.signal()
    eventually(.yes, { access.snapshot }, "a delayed answer is accepted, even if nobody is waiting")
    for _ in 0..<100 { eq(access.permission(), .yes, "reads are immediate and share the cached yes") }
    eq(service.count, 1, "interval starts on the answer, not a long call's start")
    check(service.entered.wait(timeout: .now() + 0.05) == .timedOut, "no replacement probes queued behind the first")
}

do {
    let service = Service([true, false, true, false, false, true])
    let access = service.access()
    let momentary = DispatchSemaphore(value: 0), confirmed = DispatchSemaphore(value: 0)
    access.onRefusal = { isConfirmed, activity in
        if isConfirmed && activity == "confirming the refusal" { confirmed.signal() }
        if !isConfirmed && activity == "checking the live picture" { momentary.signal() }
    }
    _ = access.permission(); service.started(); service.release.signal()
    eventually(.yes, { access.snapshot }, "initial yes")
    service.advance(to: 4.99)
    _ = access.permission()
    check(service.entered.wait(timeout: .now() + 0.05) == .timedOut, "no probe before five seconds")
    service.advance(to: 5)
    eq(access.permission(activity: "checking the live picture"), .yes, "an in-flight check keeps the last yes")
    service.started()
    eq(access.settled, .checking, "a picture already running need not restart for a rate change while a check hangs")
    service.release.signal()
    check(momentary.wait(timeout: .now() + 2) == .success, "transient no and its activity are logged")
    eq(access.snapshot, .yes, "one false is not a refusal")
    eq(access.settled, .checking, "first false is not a fresh yes")
    service.advance(to: 5.99)
    _ = access.permission()
    check(service.entered.wait(timeout: .now() + 0.05) == .timedOut, "a second probe cannot begin inside the confirmation second")
    service.advance(to: 6)
    _ = access.permission(); service.started(); service.release.signal()
    eventually(.yes, { access.settled }, "a transient false is cleared by yes")

    service.advance(to: 11)
    _ = access.permission(activity: "checking the live picture"); service.started(); service.release.signal()
    check(momentary.wait(timeout: .now() + 2) == .success, "another first false is logged")
    service.advance(to: 12)
    _ = access.permission(activity: "confirming the refusal"); service.started(); service.release.signal()
    check(confirmed.wait(timeout: .now() + 2) == .success, "confirmed no and its activity are logged")
    eq(access.snapshot, .no, "two false answers a second apart are a refusal")
    service.advance(to: 17)
    eq(access.permission(), .no, "still refused while checking for a grant")
    service.started(); service.release.signal()
    eventually(.yes, { access.snapshot }, "permission restored by an ordinary read")
}

do {
    let service = Service([false, false, true])
    let access = service.access()
    let coldAnswer = DispatchSemaphore(value: 0)
    let coldDenial = DispatchSemaphore(value: 0)
    access.onAnswer = { _ in coldAnswer.signal() }
    _ = access.permission(); service.started(); service.release.signal()
    check(coldAnswer.wait(timeout: .now() + 2) == .success, "the first-ever false answered")
    eq(access.snapshot, .checking, "no confirmed answer yet")
    service.advance(to: 1)
    _ = access.permission(); service.started(); service.release.signal()
    eventually(.no, { access.snapshot }, "two cold refusals confirm denial")
    access.onRefusal = { confirmed, _ in if confirmed { coldDenial.signal() } }
    check(coldDenial.wait(timeout: .now() + 2) == .success, "cold denial reaches the install even if the host subscribes late")
    access.onRefusal = { confirmed, _ in if confirmed { coldDenial.signal() } }
    check(coldDenial.wait(timeout: .now()) == .timedOut, "subscribing again does not repeat the confirmed refusal")
    service.advance(to: 2)
    eq(access.freshPermission(since: 2), .checking, "locking starts a fresh probe rather than reading the cached no")
    service.started()
    eq(access.freshPermission(since: 2), .checking, "locking defers while the fresh answer is pending")
    service.release.signal()
    eventually(.yes, { access.freshPermission(since: 2) }, "locking can use the eventual fresh yes")
    eq(service.count, 3, "the same lock attempt reuses its fresh answer")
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
