import Foundation

/// Default Computer on the client (DefaultMacPolicy): its choice, its launch opening the saved Mac
/// by the same rows and dials a tap uses, its quiet changes of route, and stopping it.
extension StreamClient {
    /// Whether this process already looked at opening the default Mac: a cold launch does, once.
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
        guard let stored = defaultMac, let mac = savedMac(stored),
              DefaultMacPolicy.usable(revoked: mac.revoked == true, newKey: mac.newKey == true, hasPin: mac.fingerprintData != nil) else { return }
        let overridden = quickOpening != nil || pendingLink != nil || pairing != .idle || homeAsk != nil
        guard DefaultMacPolicy.shouldBegin(stored: stored, usable: true, setup: setupShows, override: overridden, connected: connected) else { return }
        let name = displayName(stored)
        let now = ProcessInfo.processInfo.systemUptime
        defaultOpening = DefaultMacPolicy.begin(macID: stored, name: name, now: now)
        setStatus(DefaultMacPolicy.Copy.opening(name: name), kind: .message)
        #if DEBUG
        print("default: opening to \(name) (\(stored)) on this launch")
        #endif
        scheduleDefaultLaunchCheck()
    }

    /// The person chose another Mac, opened a link, started pairing, or tapped Stop: the launch's
    /// default opening ends here. With `cancelDial`, its own dial in flight is let go quietly too.
    func endDefaultLaunch(cancelDial: Bool = true) {
        guard defaultOpening != nil else { return }
        #if DEBUG
        if let a = defaultOpening { print("default: stopped opening to \(a.name) after \(a.attempts) try\(a.attempts == 1 ? "" : "s")") }
        #endif
        defaultOpening = nil
        defaultLaunchCheck?.cancel()
        defaultLaunchCheck = nil
        if cancelDial, !connected { cancelDefaultDial() }
    }

    /// Stop, on the banner: ends the launch's opening and goes back to the ordinary connect screen.
    func stopDefaultLaunch() {
        guard let a = defaultOpening else { return }
        endDefaultLaunch(cancelDial: true)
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
        print("default: connected to \(a.name) on try \(a.attempts)")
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

    /// Called whenever the rows change or a check comes due: dial the default Mac's row when one is
    /// there, notice a dial that ended, and make the next quiet try.
    func continueDefaultLaunch() {
        guard var a = defaultOpening else { return }
        if connected { defaultLaunchConnected(); return }
        if quickOpening != nil || pendingLink != nil || pairing != .idle || homeAsk != nil {
            endDefaultLaunch(cancelDial: true)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if a.phase == .unreachable, !DefaultMacPolicy.canRetry(a, now: now) { return }
        if a.phase == .waiting || a.phase == .unreachable {
            guard DefaultMacPolicy.canRetry(a, now: now) || a.phase == .waiting else { return }
            let rows = macs.map { row in
                (macID: row.savedID, remote: row.route == .remote,
                 pinned: row.savedID == a.macID && homeDecision(row, macID: a.macID, tap: true) == .pinned)
            }
            let mac = savedMac(a.macID)
            let canRemote = mac.map { SavedMacs.hasAddress($0, now: Date().timeIntervalSince1970) && $0.revoked != true && $0.newKey != true } ?? false
            let choice = DefaultMacPolicy.choice(rows: rows, macID: a.macID, lastRoute: a.lastRoute, canRemote: canRemote)
            switch choice {
            case .wait:
                return
            case .row(let i):
                guard macs.indices.contains(i) else { return }
                let row = macs[i]
                a = DefaultMacPolicy.dialling(a, route: row.route == .remote ? .remote : .home, now: now)
                defaultOpening = a
                let failedStatus = a.failureText
                connect(to: row, quick: true)
                if a.quiet, let failedStatus, !connected { status = failedStatus }
                scheduleDefaultLaunchCheck()
            case .remoteSaved:
                a = DefaultMacPolicy.dialling(a, route: .remote, now: now)
                defaultOpening = a
                let failedStatus = a.failureText
                dialSaved(a.macID, why: .tap)
                if a.quiet, let failedStatus, !connected { status = failedStatus }
                scheduleDefaultLaunchCheck()
            }
        }
    }

    /// The next look at the launch's opening: notices a dial that ended and makes a due quiet try.
    func checkDefaultLaunch() {
        defaultLaunchCheck = nil
        guard var a = defaultOpening else { return }
        if connected { defaultLaunchConnected(); return }
        let now = ProcessInfo.processInfo.systemUptime
        if a.phase == .dialling, connection == nil, remoteDial == nil {
            let why = status
            a = DefaultMacPolicy.failed(a, now: now, why: why)
            defaultOpening = a
            if why == DefaultMacPolicy.Copy.opening(name: a.name) {
                setStatus(DefaultMacPolicy.Copy.unreachable(name: a.name, stillTrying: DefaultMacPolicy.stillTrying(a)), kind: .message)
                a.failureText = status
                defaultOpening = a
            }
            #if DEBUG
            print("default: \(a.name) did not answer on try \(a.attempts) (\(a.lastRoute.map { "\($0)" } ?? "?")); "
                  + (a.nextTryAt.map { _ in "next in \(DefaultMacPolicy.wait(after: a.attempts)) s" } ?? "no more tries"))
            #endif
        }
        continueDefaultLaunch()
        scheduleDefaultLaunchCheck()
    }

    /// The next look at the launch's opening: often enough to notice a dial's end, at the quiet
    /// retry's due time while it waits, and not at all once the tries are spent (Stop or a tap still ends it).
    private func scheduleDefaultLaunchCheck() {
        defaultLaunchCheck?.cancel()
        guard let a = defaultOpening else { defaultLaunchCheck = nil; return }
        let now = ProcessInfo.processInfo.systemUptime
        let delay: Double
        switch a.phase {
        case .dialling: delay = 0.25
        case .waiting: delay = 1
        case .unreachable:
            guard let at = a.nextTryAt else { defaultLaunchCheck = nil; return }
            delay = at > now ? at - now : 1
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
