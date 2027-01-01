import Foundation

/// Whether a capture may be built from the catalog's last look at the windows and displays, or the
/// catalog looks again first; and the Desktop's one more try after a start that failed.
///
/// Found 2026-10-28 (sill-handoff's triage, glitch-wired-black-2026-10-28.md): Sill.app had run 36.5
/// hours with no device connected, and the catalog looks only while one is (WindowCatalog: "idle
/// means idle"), so its last look was from the session before. Meanwhile the dock's two displays had
/// turned off and on with the Mac's sleeps and come back under new IDs (21 at that look, 53 and 52
/// then). The first device's Desktop was built on display 21's SCDisplay, ScreenCaptureKit refused
/// it ("Start stream failed … The stream is nil"), the host sent "nothing streams", and the device,
/// which had just asked, did not ask again: a black screen. Any second pick would have streamed.
///
/// So before a capture is built from the catalog, `lookAgain` says whether the last look will do.
/// Not when its display is no longer among the displays macOS has active (gone: a dock, a monitor
/// switched off or plugged in again under a new ID; asleep counts too, which costs one look of about
/// 50 ms and nothing else), or there is none while macOS has one; not when there was no look yet;
/// not when the look is older than `staleAfterPolls` poll intervals (the catalog polls every 2 s
/// while a device is connected, so an older look means a spell with none, whatever the displays did
/// meanwhile). The age is on the clock that counts sleep (WindowCatalog's `lookAge`): a look from
/// before a night asleep is a night old. An empty list of displays (none active, or the call failed)
/// says nothing about the display, and the age decides.
///
/// Also when a window's thumbnail is taken again, and when it is sent (`takesThumbnail`, `sendsThumbnail`): until
/// 2026-12-23 every one taken went out, the same picture over and over, and each made a device draw its bar again.
///
/// Pure: Foundation only, checked on its own with swiftc (Tests/checks/catalog-look).
enum CatalogLook {
    /// Why the catalog looks again before a capture is built from it.
    enum Why: Equatable {
        /// The last look's display is not among the active displays now: gone, or asleep.
        case displayGone(UInt32)
        /// The last look had no display, and macOS has one now.
        case noDisplay
        /// No look yet: Screen Recording not granted at launch, or the first look still under way.
        case never
        /// The last look is this many seconds old: a spell with no device connected.
        case old(TimeInterval)
    }

    /// A look older than this many poll intervals is from a spell with no device: one late pass (a
    /// slow look, many thumbnails due) is not.
    static let staleAfterPolls: Double = 2

    /// Nil when the last look will do; else why the catalog looks again first. `age`: seconds since the
    /// last look (nil: none yet); `display`: its display's ID (nil: it had none); `displaysNow`: the
    /// displays macOS has active now; `pollInterval`: the catalog's, in seconds.
    static func lookAgain(age: TimeInterval?, display: UInt32?, displaysNow: [UInt32], pollInterval: TimeInterval) -> Why? {
        if !displaysNow.isEmpty {
            guard let display else { return .noDisplay }
            if !displaysNow.contains(display) { return .displayGone(display) }
        }
        guard let age else { return .never }
        return age > staleAfterPolls * pollInterval ? .old(age) : nil
    }

    /// The line when the look before the Desktop's start gave another display than the last look had:
    /// "Desktop: display 21 → 53 (the displays changed since the last look, 36 h ago)." Nil when it gave
    /// the same display, or none (that start has nothing to stream, as before), or the last look had
    /// none (nothing changed that a line could name).
    static func desktopLine(was: UInt32?, now: UInt32?, age: TimeInterval?) -> String? {
        guard let was, let now, was != now else { return nil }
        let since = age.map { "the displays changed since the last look, \(ageWords($0)) ago" } ?? "the displays changed since the last look"
        return "Desktop: display \(was) → \(now) (\(since))."
    }

    /// The one line before the Desktop's one more try, after a start that failed: "Could not start
    /// streaming the whole desktop: ‹error›. Looked at the displays again: trying once more on display
    /// 53." `display`: the display of the new look (nil: the test pattern, which has none). A second
    /// failure is the line as before ("Could not start streaming ‹source›: ‹error›"), and nothing streams.
    static func retryLine(source: String, error: String, display: UInt32?) -> String {
        let next = display.map { "Looked at the displays again: trying once more on display \($0)." } ?? "Trying once more."
        return "Could not start streaming \(source): \(error). \(next)"
    }

    /// An age as the lines give it: "0.4 s" under 10 s, then "12 s", "5 min", "36 h", "3 days".
    static func ageWords(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 10 { return "\((s * 10).rounded(.down) / 10) s" }
        if s < 60 { return "\(Int(s)) s" }
        if s < 3600 { return "\(Int(s / 60)) min" }
        if s < 48 * 3600 { return "\(Int(s / 3600)) h" }
        return "\(Int(s / 86400)) days"
    }

    // MARK: The windows' thumbnails

    /// How often a window whose title, app and size did not change is taken again. It was 6 s until 2026-12-31: every
    /// such capture is an SCScreenshotManager call that builds a new SCStream and makes replayd ask macOS's permission
    /// service again (about 340 asks a minute with 34 windows, measured from macOS's log), and one of those asks during a
    /// short permission-service fault raised the "would like to record this computer's screen and audio" window. 15 s cuts
    /// that load by about 2.5 times; new and changed windows are still taken at the next 2 s pass, never waiting for it.
    static let thumbnailInterval: TimeInterval = 15

    /// The streamed window's thumbnail while its picture stands still: seldom, in case something changed that no frame told.
    static let stillThumbnailInterval: TimeInterval = 30

    /// Whether a window's thumbnail is taken again at this pass. `age`: seconds since the last one was taken, nil when
    /// none was since the devices last needed every one (one joined, the Mac was unlocked); `changed`: its title or size
    /// did since. A window not streamed: every `interval`. The streamed one (`streamed`): every pass while it changes, and
    /// every `stillThumbnailInterval` once it stood still, no frame of its picture having come since the thumbnail
    /// (`repaintedAt`, `takenAt`, by one clock; `repaintedAt` nil where no frame tells: every pass, as before).
    static func takesThumbnail(age: TimeInterval?, changed: Bool, interval: TimeInterval, streamed: Bool,
                               repaintedAt: TimeInterval?, takenAt: TimeInterval) -> Bool {
        guard let age, !changed else { return true }
        guard streamed else { return age >= interval }
        guard let repaintedAt, repaintedAt < takenAt else { return true }
        return age >= stillThumbnailInterval
    }

    /// Whether a due thumbnail takes turns under the per-pass cap rather than being taken at once: an unchanged
    /// window already stamped, or (after a connection) a window whose picture is already in memory and is being
    /// refreshed. A new window (no picture yet), a changed one, the streamed one or a retry is urgent and never held
    /// back, so a new window still appears at the very next pass.
    static func isTurnTakingThumbnail(hasStamp: Bool, sameInfo: Bool, hasCachedPicture: Bool, streamed: Bool,
                                      retrying: Bool) -> Bool {
        guard !streamed, !retrying else { return false }
        return hasStamp ? sameInfo : hasCachedPicture
    }

    /// Whether a thumbnail may be taken in this pass: at most `limit` turn-taking ones, so a pass does not make a
    /// screenshot of every listed window at once; an urgent one (`unchangedStatic: false`) is never held back.
    static func takesThumbnailSlot(unchangedStatic: Bool, used: Int, limit: Int) -> Bool {
        !unchangedStatic || used < limit
    }

    /// The order thumbnails are considered in: urgent windows first (a new or changed one appears at once), then the
    /// longest waiting before the shorter waited (so a window behind is not starved when there are more than the per-pass
    /// limit can serve), then front windows before windows behind, with the catalog's own order for ties or windows the
    /// window server did not list. On a connection's first pass every waiting age is the same, so the front windows go
    /// first; after it the oldest waiting goes first.
    static func orderedForThumbnails(_ ids: [UInt32], frontToBack: [UInt32], urgent: Set<UInt32> = [],
                                     waiting: [UInt32: TimeInterval] = [:]) -> [UInt32] {
        var rank: [UInt32: Int] = [:]
        for (i, id) in frontToBack.enumerated() where rank[id] == nil { rank[id] = i }
        var order: [UInt32: Int] = [:]
        for (i, id) in ids.enumerated() where order[id] == nil { order[id] = i }
        return ids.sorted { a, b in
            let ua = urgent.contains(a), ub = urgent.contains(b)
            if ua != ub { return ua }
            let wa = waiting[a] ?? 0, wb = waiting[b] ?? 0
            if wa != wb { return wa > wb }
            let ra = rank[a] ?? Int.max, rb = rank[b] ?? Int.max
            if ra != rb { return ra < rb }
            return (order[a] ?? Int.max) < (order[b] ?? Int.max)
        }
    }

    /// What a thumbnail picture was taken of: the window's identity and shape then. A picture already in memory is shown
    /// to a new device only when this still matches, so a reused window number or a changed window is not shown the old
    /// picture (another window's, or earlier content); it is taken afresh first.
    struct PictureIdentity: Equatable {
        var id: UInt32
        var title: String
        var appName: String
        var bundleID: String
        var width: Int
        var height: Int
    }

    static func sendsCachedPicture(_ cached: PictureIdentity?, matches current: PictureIdentity) -> Bool {
        cached == current
    }

    /// The Screen Recording refusal lines the install's automatic way back reads (Scripts/studio-release.py): the starts
    /// of the two are kept word for word. The momentary line says a no is being confirmed; the confirmed one puts the
    /// old version back.
    static func screenRecordingAnswerLine(confirmed: Bool, activity: String, when: String) -> String {
        if confirmed {
            return "Capture: macOS now answers the Screen Recording check no while \(activity), \(when)."
        }
        return "Capture: macOS answered the Screen Recording check no for a moment while \(activity), \(when)."
    }

    /// Whether a thumbnail just taken goes to the devices: not when it is byte for byte the last one, which they have,
    /// unless one of them has not had it (`first`).
    static func sendsThumbnail(_ picture: Data, last: Data?, first: Bool) -> Bool { first || picture != last }

    /// A Duration in seconds (the catalog's clock and its poll interval are Durations).
    static func seconds(_ d: Duration) -> TimeInterval {
        Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }
}
