import Foundation

/// Default Computer on the client (DefaultMacPolicy): its choice; opening it on a cold launch and on a
/// return to the front after a stay in the background; trying home and Remote Access in turn, the other
/// at once and waiting only after both failed; pausing in the background; retrying at once on return or
/// a path change; and stopping it. It follows the existing connect path, one dial at a time, and leaves
/// a fallback/reconnect already dialling the same Mac to that dial.
extension StreamClient {
    /// Whether this process already looked at opening the default Mac on a cold launch: once.
    private static var defaultLaunchClaimed = false

    #if DEBUG
    /// A test run starts a fresh process.
    static func resetDefaultLaunchForTests() { defaultLaunchClaimed = false }
    #endif

    /// The saved Mac this device opens to, if it is still saved and usable.
    var defaultMac: String? {
        DefaultMacPolicy.stored(defaultMacID, savedIDs: Set(savedMacs.map(\.macID)))
    }

    /// Set or clear the default Mac (a saved Mac's ID, or nil). Kept on this device alone.
    func setDefaultMac(_ macID: String?) {
        let next = macID.flatMap { savedMac($0) != nil ? $0 : nil }
        guard next != defaultMacID else { return }
        defaultMacID = next
        if !defaultMacSeeded {
            SavedLists.defaultMac.store(next, from: self)
        }
        if defaultOpening != nil, defaultOpening?.macID != next {
            endDefaultLaunch(cancelDial: !connected)
        }
        #if DEBUG
        print("default: " + (next.map { "default Mac is \(displayName($0)) (\($0))" } ?? "no default Mac"))
        #endif
    }

    /// On a cold launch: open to the default Mac by itself, at home first and Remote Access after,
    /// unless the person opened Sill through a widget, link or shortcut that chose a Mac, or the
    /// first-time setup is up. Called once, when the connect screen appears.
    func startDefaultLaunchIfNeeded(setupShows: Bool) {
        guard !Self.defaultLaunchClaimed, !setupShows else { return }
        Self.defaultLaunchClaimed = true
        guard !defaultLaunchOverridden,
              connection == nil, remoteDial == nil, reconnect == nil, reconnectAtReturn == nil else { return }
        guard let stored = defaultMac, let mac = savedMac(stored),
              DefaultMacPolicy.usable(revoked: mac.revoked == true, newKey: mac.newKey == true, hasPin: mac.fingerprintData != nil) else { return }
        let overridden = quickOpening != nil || pendingLink != nil || pairing != .idle || homeAsk != nil
        guard DefaultMacPolicy.shouldBegin(stored: stored, usable: true, setup: setupShows, override: overridden, connected: connected) else { return }
        beginDefaultLaunch(macID: stored, now: ProcessInfo.processInfo.systemUptime)
        #if DEBUG
        print("default: opening to \(displayName(stored)) (\(stored)) on this launch")
        #endif
    }

    /// Sill went to the background: record when, pause the retries, and stop looking until it is back
    /// in front. Anything already dialling finishes or is left to the other reconnect that owns it.
    func defaultAppBackgrounded() {
        let now = ProcessInfo.processInfo.systemUptime
        if defaultBackgroundAt == nil { defaultBackgroundAt = now }
        defaultLaunchCheck?.cancel()
        defaultLaunchCheck = nil
        if defaultOpening != nil, reconnect != nil {
            reconnectCheck?.cancel()
            reconnectCheck = nil
        }
        #if DEBUG
        if let a = defaultOpening { print("default: \(a.name) paused in the background") }
        #endif
    }

    /// Sill came back to the front. With an opening under way, try at once. With the list showing,
    /// no session, no dial and no reconnect of its own, and at least a minute in the background,
    /// treat the return as an opening too. A quick switch away, or leaving a Mac with Sill in front,
    /// does not.
    func defaultAppBecameActive(setupShows: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let began = defaultBackgroundAt else { return }
        defaultBackgroundAt = nil
        guard !defaultLaunchOverridden else { return }
        let stayed = now - began
        if defaultOpening != nil {
            resumeDefaultLaunchOnReturn(now: now)
            return
        }
        guard let stored = defaultMac, let mac = savedMac(stored),
              DefaultMacPolicy.usable(revoked: mac.revoked == true, newKey: mac.newKey == true, hasPin: mac.fingerprintData != nil) else { return }
        let overridden = quickOpening != nil || pendingLink != nil || pairing != .idle || homeAsk != nil
        let open = DefaultMacPolicy.shouldOpenOnReturn(backgroundFor: stayed, stored: stored, usable: true,
                                                       setup: setupShows, override: overridden, connected: connected,
                                                       session: session != nil, connecting: connection != nil || remoteDial != nil,
                                                       reconnecting: reconnect != nil, awaitingReconnect: reconnectAtReturn != nil,
                                                       windowShown: windowPlace == .shown)
        guard open else { return }
        beginDefaultLaunch(macID: stored, now: now)
        #if DEBUG
        print("default: back in front after \(Int(stayed)) s; opening to \(displayName(stored)) (\(stored))")
        #endif
    }

    /// The network path changed while the default opening is trying: try at once. A dial already in
    /// flight is not raced; its end is followed by an immediate retry.
    func defaultLaunchPathChanged() {
        guard var a = defaultOpening, !connected else { return }
        let now = ProcessInfo.processInfo.systemUptime
        a = DefaultMacPolicy.nudged(a, now: now)
        defaultOpening = a
        if let r = reconnect {
            guard r.macID == a.macID else { endDefaultLaunch(cancelDial: false); return }
            if connection != nil || remoteDial != nil {
                a.retryNow = true
                defaultOpening = a
                scheduleDefaultLaunchCheck()
                return
            }
            reviveDefaultReconnect(r)
            scheduleDefaultLaunchCheck()
            return
        }
        if connection != nil || remoteDial != nil {
            scheduleDefaultLaunchCheck()
            return
        }
        advanceDefaultLaunch()
    }

    /// The person chose another Mac, opened a link, started pairing, or tapped Stop: the launch's
    /// default opening ends here. With `cancelDial`, its own dial (or the fallback/reconnect it
    /// started) is let go quietly too.
    func endDefaultLaunch(cancelDial: Bool = true) {
        guard defaultOpening != nil else { return }
        #if DEBUG
        if let a = defaultOpening { print("default: stopped opening to \(a.name) after \(a.attempts) try\(a.attempts == 1 ? "" : "s")") }
        #endif
        defaultOpening = nil
        defaultLaunchCheck?.cancel()
        defaultLaunchCheck = nil
        if cancelDial, !connected {
            reconnect = nil
            reconnectCheck?.cancel()
            reconnectCheck = nil
            cancelDefaultDial()
        }
    }

    /// A deliberate choice outranks the default for this window’s lifetime.
    func overrideDefaultLaunch() {
        defaultLaunchOverridden = true
        reconnectAtReturn = nil
        endDefaultLaunch()
    }

    /// Stop, on the banner: ends the launch's opening and goes back to the ordinary connect screen.
    func stopDefaultLaunch() {
        guard let a = defaultOpening else { return }
        overrideDefaultLaunch()
        setStatus(DefaultMacPolicy.Copy.stopped(name: a.name), kind: .message)
        #if DEBUG
        print("default: Stop tapped")
        #endif
    }

    /// The launch's default opening connected: done for this launch.
    func defaultLaunchConnected() {
        guard let a = defaultOpening else { return }
        defaultOpening = nil
        defaultLaunchCheck?.cancel()
        defaultLaunchCheck = nil
        #if DEBUG
        print("default: connected to \(a.name) after \(a.attempts) try\(a.attempts == 1 ? "" : "s")")
        #endif
    }

    /// This window's saved Macs loaded, and the default joins them (in its own key).
    func joinDefaultMac() {
        guard !defaultMacSeeded else { return }
        defaultMacID = SavedLists.defaultMac.join(self) { [weak self] in
            self?.defaultMacID = $0
        }
    }

    /// A saved Mac was forgotten or replaced: the default follows or goes.
    func defaultMacForgotten(_ macID: String) {
        if defaultMacID == macID { setDefaultMac(nil) }
    }

    func defaultMacCarried(from old: String, to new: String) {
        if let moved = DefaultMacPolicy.carried(defaultMacID, from: old, to: new), moved != defaultMacID {
            setDefaultMac(moved)
        }
    }

    /// Called whenever the rows change or a check comes due: notices a dial that ended, and dials the
    /// next route or schedules the next quiet try.
    func continueDefaultLaunch() {
        advanceDefaultLaunch()
    }

    /// The next look at the launch's opening: notices a dial that ended and makes a due try.
    func checkDefaultLaunch() {
        defaultLaunchCheck = nil
        advanceDefaultLaunch()
    }

    // MARK: - Carrying it out

    private func beginDefaultLaunch(macID: String, now: Double) {
        let name = displayName(macID)
        defaultOpening = DefaultMacPolicy.begin(macID: macID, name: name, now: now)
        setStatus(DefaultMacPolicy.Copy.opening(name: name), kind: .message)
        continueDefaultLaunch()
    }

    /// Return to the front with an opening under way: try at once. A dial in flight is followed by an
    /// immediate retry if it fails; one owned by a reconnect has its retry position reset.
    private func resumeDefaultLaunchOnReturn(now: Double) {
        guard var a = defaultOpening else { return }
        a = DefaultMacPolicy.nudged(a, now: now)
        defaultOpening = a
        if let r = reconnect {
            guard r.macID == a.macID else { endDefaultLaunch(cancelDial: false); return }
            if connection != nil || remoteDial != nil {
                a.retryNow = true
                defaultOpening = a
                scheduleDefaultLaunchCheck()
                return
            }
            reviveDefaultReconnect(r)
            scheduleDefaultLaunchCheck()
            return
        }
        if connection != nil || remoteDial != nil {
            scheduleDefaultLaunchCheck()
            return
        }
        advanceDefaultLaunch()
    }

    /// One pass of the opening: wait while a dial is in flight, notice its failed end, pick the next
    /// route (the other at once, or the wait only after every available route failed), and schedule
    /// the next look. Paused in the background and while another dial owns the same Mac.
    private func advanceDefaultLaunch() {
        guard var a = defaultOpening else { return }
        if connected { defaultLaunchConnected(); return }
        if quickOpening != nil || pendingLink != nil || pairing != .idle || homeAsk != nil {
            endDefaultLaunch(cancelDial: true)
            return
        }
        if let mac = savedMac(a.macID), !DefaultMacPolicy.usable(revoked: mac.revoked == true, newKey: mac.newKey == true, hasPin: mac.fingerprintData != nil) {
            endDefaultLaunch(cancelDial: true)
            return
        }
        guard !appInBackground else { return }
        let now = ProcessInfo.processInfo.systemUptime

        // A reconnect/automatic fallback dialling the same Mac owns the line: one dial at a time.
        if let r = reconnect {
            guard r.macID == a.macID else { endDefaultLaunch(cancelDial: false); return }
            if connection != nil || remoteDial != nil {
                if a.phase == .dialling {
                    a = DefaultMacPolicy.delegatedFallback(a, now: now, why: nil, inFlight: true)
                    defaultOpening = a
                }
                scheduleDefaultLaunchCheck()
                return
            }
            if a.phase == .dialling {
                a = DefaultMacPolicy.delegatedFallback(a, now: now, why: status, inFlight: false)
                defaultOpening = a
                #if DEBUG
                print("default: \(a.name) unreachable after the reconnect’s fallback; still trying quietly")
                #endif
            }
            if a.retryNow {
                a.retryNow = false
                defaultOpening = a
                reviveDefaultReconnect(r)
            }
            scheduleDefaultLaunchCheck()
            return
        }

        // The reconnect that owned the line ended without a session: take the retries back at once.
        if a.delegated {
            a = DefaultMacPolicy.retakingAfterDelegate(a, now: now)
            defaultOpening = a
        }

        if a.phase == .dialling {
            if connection != nil || remoteDial != nil {
                defaultOpening = a
                scheduleDefaultLaunchCheck()
                return
            }
            let why = status
            a = DefaultMacPolicy.failed(a, now: now, why: why)
            if why == DefaultMacPolicy.Copy.opening(name: a.name) {
                setStatus(DefaultMacPolicy.Copy.unreachable(name: a.name), kind: .message)
                a.failureText = status
            }
            let (after, retryAtOnce) = DefaultMacPolicy.afterRetryNow(a)
            a = after
            if retryAtOnce { a = DefaultMacPolicy.ready(a) }
            defaultOpening = a
            #if DEBUG
            print("default: \(a.name) did not answer on try \(a.attempts) (\(a.lastRoute.map { "\($0)" } ?? "?")); "
                  + (retryAtOnce ? "trying at once (path or return)"
                                 : (a.failedRoutes.contains(.home) && a.failedRoutes.contains(.remote) ? "both ways failed" : "other way next")))
            #endif
        }

        // Not dialling: wait for the next due time, or pick a route now.
        if let at = a.nextTryAt, now < at, !a.retryNow {
            defaultOpening = a
            scheduleDefaultLaunchCheck()
            return
        }
        if a.nextTryAt != nil { a = DefaultMacPolicy.ready(a) }
        defaultOpening = a

        let rows = macs.map { row in
            (macID: row.savedID, remote: row.route == .remote,
             pinned: row.savedID == a.macID && homeDecision(row, macID: a.macID, tap: true) == .pinned)
        }
        let mac = savedMac(a.macID)
        let canRemote = mac.map { SavedMacs.hasAddress($0, now: Date().timeIntervalSince1970) && $0.revoked != true && $0.newKey != true } ?? false
        switch DefaultMacPolicy.step(rows: rows, macID: a.macID, canRemote: canRemote, failedRoutes: a.failedRoutes) {
        case .waitForRow:
            defaultOpening = a
            scheduleDefaultLaunchCheck()
        case .bothFailed:
            a = DefaultMacPolicy.exhausted(a, now: now)
            defaultOpening = a
            #if DEBUG
            print("default: \(a.name) unreachable on both ways (round \(a.cycles)); next try in \(DefaultMacPolicy.wait(afterCycle: a.cycles)) s")
            #endif
            scheduleDefaultLaunchCheck()
        case .dial(let choice, let route):
            // One dial at a time: never beside a connection or a remote dial already in flight.
            guard connection == nil, remoteDial == nil else { scheduleDefaultLaunchCheck(); return }
            a = DefaultMacPolicy.dialling(a, route: route, now: now)
            defaultOpening = a
            let failureText = a.failureText
            switch choice {
            case .row(let i):
                guard macs.indices.contains(i) else { defaultOpening = a; scheduleDefaultLaunchCheck(); return }
                connect(to: macs[i], quick: true)
            case .remoteSaved:
                dialSaved(a.macID, why: .tap)
            }
            if a.failed, let failureText, !connected { status = failureText }
            #if DEBUG
            let how = route == .home ? "home" : "Remote"
            print("default: \(a.name) try \(a.attempts) via \(how)\(a.failed ? " (quiet)" : "")")
            #endif
            scheduleDefaultLaunchCheck()
        }
    }

    /// Reuse the reliability branch's entire home-attempt reset, not just its counter.
    private func reviveDefaultReconnect(_ previous: Reconnect) {
        var next = previous
        next.nextRemoteAt = 0
        next.restartHomeAttempts()
        reconnect = next
        reconnectCheck?.cancel()
        reconnectCheck = nil
        _ = reconnectIfListed()
    }

    /// The next look: often enough to notice a dial's end, at the quiet retry's due time, paused in the
    /// background, and not at all without an opening.
    private func scheduleDefaultLaunchCheck() {
        defaultLaunchCheck?.cancel()
        guard let a = defaultOpening, !appInBackground else { defaultLaunchCheck = nil; return }
        let now = ProcessInfo.processInfo.systemUptime
        let delay: Double
        switch a.phase {
        case .dialling: delay = 0.25
        case .waiting: delay = 1
        case .unreachable:
            if let at = a.nextTryAt, at > now { delay = at - now }
            else { delay = a.delegated ? 0.5 : 1 }
        }
        let work = DispatchWorkItem { [weak self] in self?.checkDefaultLaunch() }
        defaultLaunchCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Let go of the default opening's own dial in flight, quietly: the connect screen stays as it was.
    private func cancelDefaultDial() {
        cancelRemoteDial()
        guard let c = connection, !connected else { return }
        connection = nil
        c.cancel()
        tearDown(status: status, restartSearch: false)
        updateDiscovery()
    }
}

extension SavedLists {
    /// This device's default Mac: a saved Mac's ID, or nothing.
    static let defaultMac = StoredList<String?>(
        read: { UserDefaults.standard.string(forKey: DefaultMacPolicy.key) },
        write: { id in
            if let id { UserDefaults.standard.set(id, forKey: DefaultMacPolicy.key) }
            else { UserDefaults.standard.removeObject(forKey: DefaultMacPolicy.key) }
        })
}
