import CoreGraphics
import Foundation

/// What Sill knows about its Screen Recording permission right now.
///
/// - `yes`: the last check said yes, and no refusal is waiting to be confirmed.
/// - `checking`: a check is in flight or has not finished (it may be stuck), or a first "no" after a "yes" is being
///   confirmed. It is not a fresh yes: an action that needs certainty (locking the Mac, creating a display) waits, and
///   real ScreenCaptureKit calls pause so a permission-service fault is not asked again while it is unwell.
/// - `no`: a check was confirmed refused. Real captures pause; only the light check keeps asking until it says yes.
package enum ScreenRecordingPermission: Equatable, Sendable {
    case yes
    case checking
    case no

    /// Only a confirmed yes allows an action that must not run without the permission.
    package var isYes: Bool { self == .yes }
}

/// Screen Recording permission for this process (`CGPreflightScreenCaptureAccess()`), asked once and its answer
/// shared by every caller.
///
/// Why it exists: Sill Studio asked macOS's permission service constantly. On 2026-12-31 it sent about 560
/// `TCCAccessRequest` calls a minute while a device streamed (the status model re-read permissions on every status
/// snapshot change), and each thumbnail `SCScreenshotManager.captureImage` made replayd ask again, about 340 times a
/// minute. When macOS's permission service briefly failed to look up programs (16:56:38, 18:55:35 and 18:56:26), a
/// check returned Disallow, replayd treated it as a refusal and raised the "would like to record this computer's
/// screen and audio" window although Screen Recording was on. Fewer asks mean fewer collisions with such a fault,
/// and a short refusal must not make Sill think the permission is gone.
///
/// The rules:
/// - **One rule, three states**: every caller asks `permission(activity:)` for `yes`, `checking` or `no`;
///   `freshPermission(activity:)` asks now for an action that needs a fresh yes (creating a display, locking the Mac).
///   `snapshot` reads the state without starting a check.
/// - **Shared**: every caller in the process gets the same answer. A caller that arrives while a check is in flight
///   waits (at most `waitLimit`) for that one answer instead of asking macOS again.
/// - **Lowest interval**: no new real `CGPreflightScreenCaptureAccess()` call sooner than `minimumInterval` (5 s)
///   after the last attempt, unless a check is being forced for an explicit look or a strict action, or a refusal's
///   confirmation second has passed.
/// - **A short refusal is survived**: a first false answer after a true one is `checking`, not `yes` and not `no`.
///   The refusal is only believed once a fresh check at least `refusalConfirmation` (1 s) later also says false. A
///   strict action waits while it is `checking`; captures pause.
/// - **A hung check cannot hold anyone**: every probe runs off the caller's thread (never blocking the main actor's
///   work inside the probe) and every caller, the first included, waits at most `waitLimit`. A check that has not
///   answered by then expires and its late answer is ignored; a later check may start fresh.
/// - **Said in the log**: `onRefusal` is told when the answer turns from yes to a momentary no or a confirmed no,
///   with the activity of the caller that asked, so the host can print one line with the connection's age.
///
/// Pure apart from the default probe and clock, so Tests/checks/screen-recording-access checks it with a fake
/// probe and clock.
package final class ScreenRecordingAccess: @unchecked Sendable {
    package static let shared = ScreenRecordingAccess()

    /// The shortest time between two real probes (measured from the start of the last attempt).
    package static let minimumInterval: TimeInterval = 5
    /// How long a first false answer after a true one waits for a second false before it is believed.
    package static let refusalConfirmation: TimeInterval = 1
    /// The longest any caller, the first included, waits for a probe. A probe still running after this is expired.
    package static let defaultWaitLimit: TimeInterval = 0.5

    /// A probe's answer turning from yes to no: `momentaryNo` on the first false (state becomes `checking` while it
    /// is confirmed), `confirmedNo` when a second false at least `refusalConfirmation` later makes it `no`.
    enum RefusalEvent: Equatable { case momentaryNo, confirmedNo }

    /// Set by the host to print the one line: `confirmed` is true for a confirmed no, false for a momentary one;
    /// `activity` is what the caller said it was doing. Never includes a window title.
    package var onRefusal: ((_ confirmed: Bool, _ activity: String) -> Void)?

    private struct Policy {
        /// Last confirmed answer; nil before the first answer.
        var confirmed: Bool?
        /// When the first false after a true arrived, while a confirming check is owed.
        var pendingRefusalAt: Double?
        /// When the last attempt started, for the minimum interval.
        var lastAttemptAt: Double = -.infinity
        /// A probe timed out and its answer is unknown; a confirmed yes is not a fresh yes until another succeeds.
        var unresolved = false

        /// Whether a probe is due at `now`. `force` is an explicit look or an action needing a fresh yes.
        func due(at now: Double, force: Bool) -> Bool {
            // While a first no is being confirmed, every caller (a strict action included) waits for the confirming check.
            if let pending = pendingRefusalAt { return now - pending >= ScreenRecordingAccess.refusalConfirmation }
            if force { return true }
            return now - lastAttemptAt >= ScreenRecordingAccess.minimumInterval
        }

        var state: ScreenRecordingPermission {
            if pendingRefusalAt != nil { return .checking }
            if confirmed == true { return unresolved ? .checking : .yes }
            if confirmed == false { return .no }
            return .checking
        }

        mutating func begin(at now: Double) {
            lastAttemptAt = now
        }

        mutating func record(_ probe: Bool, at now: Double) -> RefusalEvent? {
            unresolved = false
            if probe {
                confirmed = true
                pendingRefusalAt = nil
                return nil
            }
            if confirmed == true {
                guard let pending = pendingRefusalAt else {
                    pendingRefusalAt = now          // first false after a true: checking again, not yes, not no
                    return .momentaryNo
                }
                guard now - pending >= ScreenRecordingAccess.refusalConfirmation else { return nil }
                confirmed = false
                pendingRefusalAt = nil
                return .confirmedNo
            }
            confirmed = false
            pendingRefusalAt = nil
            return nil
        }

        /// A probe did not answer in time: its result is ignored, and a previous yes is no longer fresh.
        mutating func expire() {
            unresolved = true
        }
    }

    private let condition = NSCondition()
    private var policy = Policy()
    private var probing = false
    private var probeGeneration: UInt64 = 0
    private let probe: () -> Bool
    private let clock: () -> Double
    private let waitLimit: TimeInterval
    private let queue = DispatchQueue(label: "me.saffer.sill.screen-recording-check", qos: .userInitiated, attributes: .concurrent)

    init(probe: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
         clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime },
         waitLimit: TimeInterval = ScreenRecordingAccess.defaultWaitLimit) {
        self.probe = probe
        self.clock = clock
        self.waitLimit = waitLimit
    }

    /// The state now, asking macOS only when the cached answer is due (and never longer than `waitLimit`). Never
    /// prompts. `activity` is what the caller is doing, for the refusal line.
    package func permission(activity: String = "checking Screen Recording permission") -> ScreenRecordingPermission {
        ask(force: false, activity: activity)
    }

    /// Ask macOS now for an action that needs a fresh yes (creating a display, locking the Mac). Never returns
    /// `yes` without a probe that said yes; a first false is `checking` while it is confirmed, a stuck probe is
    /// `checking`, and a confirmed refusal is `no`.
    package func freshPermission(activity: String = "checking Screen Recording permission now") -> ScreenRecordingPermission {
        ask(force: true, activity: activity)
    }

    /// The state as it stands, without starting or waiting for a probe.
    package var snapshot: ScreenRecordingPermission {
        condition.lock()
        let state = policy.state
        condition.unlock()
        return state
    }

    private func ask(force: Bool, activity: String) -> ScreenRecordingPermission {
        let deadline = Date().addingTimeInterval(waitLimit)
        condition.lock()
        if probing {
            let generation = probeGeneration
            while probing && probeGeneration == generation {
                if !condition.wait(until: deadline) { break }
            }
            if probing && probeGeneration == generation {
                expireProbeLocked()
            }
            let state = policy.state
            condition.unlock()
            return state
        }
        let now = clock()
        if !policy.due(at: now, force: force) {
            let state = policy.state
            condition.unlock()
            return state
        }
        probing = true
        probeGeneration &+= 1
        let generation = probeGeneration
        policy.begin(at: now)
        condition.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            let got = self.probe()
            let at = self.clock()
            self.finish(got: got, at: at, generation: generation, activity: activity)
        }
        condition.lock()
        while probing && probeGeneration == generation {
            if !condition.wait(until: deadline) { break }
        }
        if probing && probeGeneration == generation {
            expireProbeLocked()
        }
        let state = policy.state
        condition.unlock()
        return state
    }

    /// On `condition` held: the in-flight probe has not answered in time; let a later call start a fresh probe and
    /// ignore this one's late result.
    private func expireProbeLocked() {
        probing = false
        probeGeneration &+= 1
        policy.expire()
        condition.broadcast()
    }

    private func finish(got: Bool, at now: Double, generation: UInt64, activity: String) {
        condition.lock()
        guard probing, probeGeneration == generation else {
            condition.unlock()
            return          // a late answer after its wait expired; dropped
        }
        probing = false
        let event = policy.record(got, at: now)
        // Say it before callers wake, so the line is out before the call that saw the answer returns.
        if let event { onRefusal?(event == .confirmedNo, activity) }
        condition.broadcast()
        condition.unlock()
    }
}
