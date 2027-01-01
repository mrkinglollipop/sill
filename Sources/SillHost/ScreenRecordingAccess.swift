import CoreGraphics
import Foundation

package enum ScreenRecordingPermission: Equatable, Sendable {
    case yes
    case checking
    case no
}

/// One preflight per process at a time, off the main thread. Callers get the last confirmed answer
/// without waiting. Even a very late answer counts; a hung call never spawns another call behind it.
/// ScreenCaptureKit itself enforces permission. Sill only uses the preflight to avoid needless
/// capture requests when macOS has confirmed a refusal, not to authorize viewing.
package final class ScreenRecordingAccess: @unchecked Sendable {
    package static let shared = ScreenRecordingAccess()
    package static let minimumInterval: TimeInterval = 5
    package static let refusalConfirmation: TimeInterval = 1

    private let lock = NSLock()
    private let probe: () -> Bool
    private let clock: () -> Double
    private let queue = DispatchQueue(label: "me.saffer.sill.screen-recording-check", qos: .userInitiated)
    private var confirmed: ScreenRecordingPermission = .checking
    private var probing = false
    private var firstNoAt: Double?
    private var startedAt: Double = -.infinity
    private var answeredAt: Double = -.infinity
    private var unreportedDenial: String?
    private var refusalHandler: ((Bool, String) -> Void)?
    private var answerHandler: ((ScreenRecordingPermission) -> Void)?

    // Copied under the lock, called outside it. The host logs refusals; the menu updates its row.
    package var onRefusal: ((Bool, String) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return refusalHandler }
        set {
            lock.lock()
            refusalHandler = newValue
            let pending = unreportedDenial
            if newValue != nil { unreportedDenial = nil }
            lock.unlock()
            if let pending { newValue?(true, pending) }
        }
    }

    package var onAnswer: ((ScreenRecordingPermission) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return answerHandler }
        set { lock.lock(); answerHandler = newValue; lock.unlock() }
    }

    init(probe: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
         clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.probe = probe
        self.clock = clock
    }

    /// Never prompts or blocks on macOS; schedules a preflight if due.
    package func permission(activity: String = "checking Screen Recording permission") -> ScreenRecordingPermission {
        lock.lock(); defer { lock.unlock() }
        askIfDue(activity: activity)
        return confirmed
    }

    package var snapshot: ScreenRecordingPermission {
        lock.lock(); defer { lock.unlock() }
        return confirmed
    }

    /// An optional change need not interrupt a working picture while the service is slow or confirming a refusal.
    /// Read only: don't start a new probe every time the optional change is reconsidered.
    var settled: ScreenRecordingPermission {
        lock.lock(); defer { lock.unlock() }
        return probing || firstNoAt != nil ? .checking : confirmed
    }

    /// A screenless auto-lock needs an answer from a preflight started at or after this lock attempt began.
    /// Reading this repeatedly for the same attempt doesn't keep asking macOS.
    func freshPermission(since: Double, activity: String = "checking Screen Recording permission before locking") -> ScreenRecordingPermission {
        lock.lock(); defer { lock.unlock() }
        if !probing, firstNoAt == nil, startedAt >= since { return confirmed }
        askIfDue(activity: activity, force: startedAt < since)
        return .checking
    }

    /// Called with the lock held. Only the confirmation or an actual lock attempt can bypass the normal interval.
    private func askIfDue(activity: String, force: Bool = false) {
        guard !probing else { return }
        let now = clock()
        if let firstNoAt {
            guard now - firstNoAt >= Self.refusalConfirmation else { return }
        } else {
            guard force || now - answeredAt >= Self.minimumInterval else { return }
        }
        probing = true
        startedAt = now
        queue.async { [self] in
            let allowed = probe()
            finish(allowed, activity: activity)
        }
    }

    private func finish(_ allowed: Bool, activity: String) {
        lock.lock()
        answeredAt = clock()
        probing = false
        var refusal: Bool?
        if allowed {
            confirmed = .yes
            firstNoAt = nil
            unreportedDenial = nil
        } else if confirmed != .no {
            if firstNoAt == nil {
                firstNoAt = answeredAt
                if confirmed == .yes { refusal = false }
                confirmNo(after: answeredAt, activity: activity)
            } else {
                refusal = true
                // The menu can start preflight before the coordinator installs its log handler.
                if refusalHandler == nil { unreportedDenial = activity }
                confirmed = .no
                firstNoAt = nil
            }
        }
        let answer = confirmed, onRefusal = refusalHandler, onAnswer = answerHandler
        lock.unlock()
        if let refusal { onRefusal?(refusal, activity) }
        onAnswer?(answer)
    }

    /// Confirm a first false even on an idle host, without starting a polling timer.
    private func confirmNo(after first: Double, activity: String) {
        queue.asyncAfter(deadline: .now() + Self.refusalConfirmation) { [weak self] in
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            guard self.firstNoAt == first else { return }
            self.askIfDue(activity: activity)
        }
    }

}