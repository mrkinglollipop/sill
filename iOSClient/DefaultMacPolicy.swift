import Foundation

/// Default Computer: the Mac this device opens to by itself on a cold launch or when Sill returns to
/// the list in front after a stay in the background, kept on this device (`Sill.defaultMac`, a saved
/// Mac's ID), and how the launch tries its two ways in. Pure (Foundation alone), checked by
/// Tests/checks/default-mac.
enum DefaultMacPolicy {
    static let key = "Sill.defaultMac"

    // MARK: - The stored choice

    /// The stored Mac ID, if it is a Mac this device still has saved.
    static func stored(_ raw: String?, savedIDs: Set<String>) -> String? {
        guard let raw, !raw.isEmpty, savedIDs.contains(raw) else { return nil }
        return raw
    }

    /// A Mac the launch may open to: saved, its key known, not removed or made again.
    static func usable(revoked: Bool, newKey: Bool, hasPin: Bool) -> Bool {
        !revoked && !newKey && hasPin
    }

    /// The default carried from a retired record to the record that replaces it (a Mac set up
    /// again), as groups and names are.
    static func carried(_ current: String?, from old: String, to new: String) -> String? {
        current == old ? new : current
    }

    /// After a tap in the Mac's menu: the same Mac again clears the default, another sets it.
    static func choosing(_ id: String?, default current: String?) -> String? {
        current == id ? nil : id
    }

    // MARK: - Opening on launch and on return

    enum Route: Equatable { case home, remote }
    enum Phase: Equatable { case waiting, dialling, unreachable }

    /// One launch's opening of the default Mac. Times are systemUptime.
    struct Attempt: Equatable {
        var macID: String
        var name: String
        /// `waiting`: no row to dial yet; `dialling`: a try is in flight; `unreachable`: between
        /// tries (at once for the other route, or after the wait when both failed).
        var phase: Phase = .waiting
        /// A complete round of the Mac's available routes failed: the banner says it could not be reached
        /// and stays so over every quiet try, until it connects or the person stops it.
        var failed = false
        /// The routes that failed in the current round. The first of home and Remote Access is tried,
        /// then the other at once; only when none is left is the wait scheduled.
        var failedRoutes: Set<Route> = []
        /// Completed failed rounds, for the waits 5, 10, 20, then every 30 s.
        var cycles = 0
        /// The route of the try in flight or last failed.
        var lastRoute: Route?
        /// Dials this opening started itself (not those a reconnect or fallback made for the same Mac).
        var attempts = 0
        /// A network path change or a return to the front asked for the next try at once: the wait is
        /// skipped, and a dial already in flight is followed by an immediate retry instead of one.
        var retryNow = false
        /// Another way of reaching the same Mac (a reconnect's automatic fallback) is dialling: this
        /// opening watches it and starts no dial of its own while it runs.
        var delegated = false
        var failureText: String?
        /// When the next quiet try is due; nil while a try is due now or waiting for a row.
        var nextTryAt: Double?
    }

    /// Waits after a failed round: 5, 10, 20, then every 30 s, for as long as the banner shows.
    static let retryWait: [Double] = [5, 10, 20, 30]
    /// A return to the front counts as an opening only after at least this long in the background.
    static let returnAfter: Double = 60

    static func begin(macID: String, name: String, now: Double) -> Attempt {
        Attempt(macID: macID, name: name)
    }

    /// Whether a cold launch may open to the default Mac: one is stored and usable, and nothing the
    /// person opened Sill through already says which Mac to go to (a widget, link or shortcut, a
    /// pairing link, the first-time setup), and no session is up.
    static func shouldBegin(stored: String?, usable: Bool, setup: Bool, override: Bool, connected: Bool) -> Bool {
        guard let stored, !stored.isEmpty, usable else { return false }
        return !setup && !override && !connected
    }

    /// Whether a return to the front after a stay in the background opens to the default Mac. The
    /// connect screen must be showing with no session, no dial and no reconnect of its own under way,
    /// and the stay must have lasted at least `returnAfter`; a quick switch to another app, or leaving
    /// a Mac with Sill in front, does not open it.
    static func shouldOpenOnReturn(backgroundFor: Double, stored: String?, usable: Bool, setup: Bool, override: Bool,
                                   connected: Bool, session: Bool, connecting: Bool, reconnecting: Bool,
                                   awaitingReconnect: Bool, windowShown: Bool) -> Bool {
        guard let stored, !stored.isEmpty, usable else { return false }
        return backgroundFor >= returnAfter && !setup && !override && !connected && !session
            && !connecting && !reconnecting && !awaitingReconnect && windowShown
    }

    // MARK: - Which route, and when

    enum Choice: Equatable {
        /// Dial the row at this index of the connect screen's rows.
        case row(Int)
        /// Dial the saved Mac's Remote Access addresses directly: its home row stayed listed after it
        /// failed, so the Remote row never appeared, and the saved addresses are the other way in.
        case remoteSaved
    }

    enum Step: Equatable {
        /// No route is listed or known yet: wait for the browsers.
        case waitForRow
        /// Dial this route now.
        case dial(Choice, Route)
        /// Every available route failed in this round: schedule the wait.
        case bothFailed
    }

    /// What to dial now. Home before Remote Access; after one fails, the other at once with no wait;
    /// only when every available route has failed does the round end. `failedRoutes` is this round's
    /// failures, `canRemote` whether the saved Mac has Remote Access addresses to dial directly.
    static func step(rows: [(macID: String?, remote: Bool, pinned: Bool)], macID: String, canRemote: Bool,
                     failedRoutes: Set<Route>) -> Step {
        let home = rows.firstIndex { $0.macID == macID && !$0.remote && $0.pinned }
        let remoteRow = rows.firstIndex { $0.macID == macID && $0.remote }
        // Before any try, wait for the browser's rows (home, or the Remote row after the network's first
        // seconds); once a route has failed, its saved Remote Access addresses are the other way in at once.
        let remote: Choice? = remoteRow.map(Choice.row) ?? (canRemote && !failedRoutes.isEmpty ? .remoteSaved : nil)
        if let home, !failedRoutes.contains(.home) { return .dial(.row(home), .home) }
        if let remote, !failedRoutes.contains(.remote) { return .dial(remote, .remote) }
        if home != nil || remote != nil { return .bothFailed }
        return .waitForRow
    }

    /// A try starts.
    static func dialling(_ a: Attempt, route: Route, now: Double) -> Attempt {
        var next = a
        next.phase = .dialling
        next.attempts += 1
        next.lastRoute = route
        next.nextTryAt = nil
        return next
    }

    /// The try ended without connecting: mark its route failed and say so, without waiting yet.
    static func failed(_ a: Attempt, now: Double, why: String?) -> Attempt {
        var next = a
        if let last = next.lastRoute { next.failedRoutes.insert(last) }
        next.phase = .unreachable
        next.nextTryAt = nil
        if let why, !why.isEmpty { next.failureText = why }
        return next
    }

    /// Every available route failed in this round: wait (5, 10, 20, then every 30 s).
    static func exhausted(_ a: Attempt, now: Double) -> Attempt {
        var next = a
        next.failed = true
        next.cycles += 1
        next.phase = .unreachable
        next.nextTryAt = now + wait(afterCycle: next.cycles)
        return next
    }

    static func wait(afterCycle cycle: Int) -> Double {
        retryWait[min(max(cycle, 1), retryWait.count) - 1]
    }

    /// A new round starts: the routes may be tried again in order.
    static func ready(_ a: Attempt) -> Attempt {
        var next = a
        next.failedRoutes = []
        next.nextTryAt = nil
        return next
    }

    /// Whether a try is due now. A try in flight is never due (one dial at a time).
    static func due(_ a: Attempt, now: Double) -> Bool {
        guard a.phase != .dialling else { return false }
        guard let at = a.nextTryAt else { return true }
        return now >= at
    }

    /// A return to the front or a network path change: try at once. A try already in flight is not
    /// raced; the flags say to retry at once after it ends, rather than wait a failed round.
    static func nudged(_ a: Attempt, now: Double) -> Attempt {
        var next = a
        if next.phase == .dialling {
            next.retryNow = true
            return next
        }
        next.failedRoutes = []
        next.nextTryAt = now
        return next
    }

    /// A dial that ended with retryNow set (path changed or returned while it was in flight): the
    /// round starts afresh at once. Returns the attempt and whether a retry is due now.
    static func afterRetryNow(_ a: Attempt) -> (Attempt, Bool) {
        guard a.retryNow else { return (a, false) }
        var next = a
        next.retryNow = false
        next.failedRoutes = []
        next.nextTryAt = nil
        return (next, true)
    }

    /// Another way of reaching the same Mac took over after our home try failed (an automatic
    /// fallback): it has already tried Remote Access too, so this opening counts each route once,
    /// marks the Mac unreachable when that dial ends, and starts no dial while the other way runs.
    static func delegatedFallback(_ a: Attempt, now: Double, why: String?, inFlight: Bool) -> Attempt {
        var next = a
        if let last = next.lastRoute { next.failedRoutes.insert(last) }
        next.delegated = true
        if inFlight {
            next.phase = .dialling
            return next
        }
        next.failedRoutes.insert(.remote)
        next.phase = .unreachable
        next.failed = true
        next.cycles = max(next.cycles, 1)
        next.nextTryAt = nil
        if let why, !why.isEmpty { next.failureText = why }
        return next
    }

    /// The other way stopped: this opening takes the retries back at once.
    static func retakingAfterDelegate(_ a: Attempt, now: Double) -> Attempt {
        var next = a
        next.delegated = false
        next.phase = .unreachable
        next.failedRoutes = []
        next.nextTryAt = now
        return next
    }

    // MARK: - Words

    enum Copy {
        static var title: String { String(localized: "Default Computer") }
        static var setMenu: String { String(localized: "Set as Default Computer") }
        static var selectedMenu: String { String(localized: "Default Computer") }
        static var none: String { String(localized: "None") }
        static var stop: String { String(localized: "Stop") }
        static func stopLabel(name: String) -> String { String(localized: "Stop opening to \(name)") }
        static func opening(name: String) -> String { String(localized: "Opening \(name)…") }
        static func unreachable(name: String) -> String { String(localized: "Couldn’t reach \(name). Still trying quietly.") }
        static func note(failed: Bool) -> String {
            failed ? String(localized: "Tap another Mac or Stop.")
                   : String(localized: "At home first, then remotely.")
        }
        static func footnote(device: String) -> String {
            String(localized: "When you open Sill, it connects to this Mac by itself, at home or away, and keeps trying quietly if it can’t be reached. Leaving a Mac shows the list. A widget, link or shortcut for another Mac opens that one instead.")
        }
        static func stopped(name: String) -> String { String(localized: "Stopped opening to \(name).") }
    }
}
