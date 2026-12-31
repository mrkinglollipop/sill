import Foundation

/// Default Computer: the Mac this device opens to by itself on a cold launch, kept on this device
/// (`Sill.defaultMac`, a saved Mac's ID), and the launch's quiet tries. Pure (Foundation alone),
/// checked by Tests/checks/default-mac.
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

    // MARK: - Opening on launch

    enum Route: Equatable { case home, remote }
    enum Phase: Equatable { case waiting, dialling, unreachable }

    /// One launch's quiet opening of the default Mac. Times are systemUptime.
    struct Attempt: Equatable {
        var macID: String
        var name: String
        var phase: Phase = .waiting
        var attempts = 0
        var lastRoute: Route?
        /// This try started while an earlier one had failed: the status line stays the failure's.
        var quiet = false
        /// The failure line the dial's end left, restored over a quiet retry's own "Connecting…".
        var failureText: String?
        /// When the next quiet try is due; nil when none is scheduled.
        var nextTryAt: Double?
    }

    /// Quiet retries wait as an automatic reconnect's do, and stop after as many tries: the list
    /// stays in front all along, and a tap, Stop or a link ends it.
    static let retryWait: [Double] = [5, 10, 20, 30]
    static let maxAttempts = 12

    static func begin(macID: String, name: String, now: Double) -> Attempt {
        Attempt(macID: macID, name: name)
    }

    /// Whether a launch may open to the default Mac at all: one is stored and usable, and nothing
    /// the person opened Sill through already says which Mac to go to (a widget, link or shortcut,
    /// a pairing link, the first-time setup), and no session is up.
    static func shouldBegin(stored: String?, usable: Bool, setup: Bool, override: Bool, connected: Bool) -> Bool {
        guard let stored, !stored.isEmpty, usable else { return false }
        return !setup && !override && !connected
    }

    enum Choice: Equatable {
        /// No row to dial yet: wait for the browsers (a home row, or the Remote row after the
        /// network's first seconds).
        case wait
        /// Dial the row at this index of the connect screen's rows.
        case row(Int)
        /// Dial the saved Mac's Remote Access addresses directly: its home row stayed listed after
        /// it failed, so the Remote row never appeared, and the saved addresses are the other way in.
        case remoteSaved
    }

    /// Which row of the connect screen to dial now: the Mac's home row (pinned to its saved key)
    /// before its Remote row, at home first and Remote Access next; after a home try failed, Remote
    /// Access first (the row, or the saved addresses directly) even while the home row still shows.
    /// `lastRoute`: the try before this one, nil at first; `canRemote`: the saved Mac has addresses
    /// Remote Access may use. `rows`: `(savedID, remote, pinned)` as the screen has them.
    static func choice(rows: [(macID: String?, remote: Bool, pinned: Bool)], macID: String, lastRoute: Route?, canRemote: Bool) -> Choice {
        let home = rows.firstIndex { $0.macID == macID && !$0.remote && $0.pinned }
        let remote = rows.firstIndex { $0.macID == macID && $0.remote }
        func remoteFirst() -> Choice {
            if let remote { return .row(remote) }
            return canRemote ? .remoteSaved : (home.map(Choice.row) ?? .wait)
        }
        func homeFirst() -> Choice {
            if let home { return .row(home) }
            if let remote { return .row(remote) }
            return .wait
        }
        switch lastRoute {
        case .none: return homeFirst()
        case .home?: return remoteFirst()
        case .remote?:
            if let home { return .row(home) }
            if let remote { return .row(remote) }
            return canRemote ? .remoteSaved : .wait
        }
    }

    /// A try starts.
    static func dialling(_ a: Attempt, route: Route, now: Double) -> Attempt {
        var next = a
        next.quiet = a.phase == .unreachable
        next.phase = .dialling
        next.attempts += 1
        next.lastRoute = route
        next.nextTryAt = nil
        return next
    }

    /// The try ended without connecting: say so, and schedule the next quiet try while tries remain.
    static func failed(_ a: Attempt, now: Double, why: String?) -> Attempt {
        var next = a
        next.phase = .unreachable
        next.quiet = false
        if let why, !why.isEmpty { next.failureText = why }
        next.nextTryAt = next.attempts < maxAttempts ? now + wait(after: next.attempts) : nil
        return next
    }

    static func wait(after attempts: Int) -> Double {
        retryWait[min(max(attempts, 1), retryWait.count) - 1]
    }

    static func canRetry(_ a: Attempt, now: Double) -> Bool {
        guard a.phase == .unreachable, a.attempts < maxAttempts, let at = a.nextTryAt else { return false }
        return now >= at
    }

    /// Whether tries are left: the banner says so while the next one waits.
    static func stillTrying(_ a: Attempt) -> Bool {
        a.attempts < maxAttempts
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
        static func unreachable(name: String, stillTrying: Bool) -> String {
            stillTrying ? String(localized: "Couldn’t reach \(name). Still trying quietly.")
                        : String(localized: "Couldn’t reach \(name).")
        }
        static func note(failed: Bool, stillTrying: Bool) -> String {
            if !failed { return String(localized: "At home first, then remotely.") }
            return stillTrying ? String(localized: "Tap another Mac or Stop.")
                               : String(localized: "Tap it to try again, or pick another Mac.")
        }
        static func footnote(device: String) -> String {
            String(localized: "When you open Sill, it connects to this Mac by itself, at home or away, and keeps trying quietly if it can’t be reached. Leaving a Mac shows the list. A widget, link or shortcut for another Mac opens that one instead.")
        }
        static func stopped(name: String) -> String { String(localized: "Stopped opening to \(name).") }
    }
}
