import CoreGraphics
import Foundation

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
/// - **Shared**: every caller in the process (host, menu bar app, virtual stage) gets the same answer. A caller
///   that arrives while a check is in flight waits for that one answer instead of asking macOS again.
/// - **Lowest interval**: no new `CGPreflightScreenCaptureAccess()` call sooner than `minimumInterval` (5 s) after
///   the last one. `refresh()` is for a real change or an explicit look (menu opened, app became active, the
///   Permissions pane): it asks now.
/// - **A short refusal is survived**: a false answer after a true one is kept pending for `refusalConfirmation`
///   (1 s). Callers keep getting true meanwhile, and the refusal is only believed once a fresh check at least that
///   long after the first false also says false. One transient Disallow from macOS's permission service cannot
///   flip the menu, stop a display from being made or refuse a window.
/// - **Said in the log**: `onRefusal` is told when the answer turns from yes to a momentary no or a confirmed no,
///   with the activity of the caller that asked, so the host can print one line with the connection's age.
///
/// Pure apart from the default probe and clock, so Tests/checks/screen-recording-access checks it with a fake
/// probe and counts the calls per minute.
package final class ScreenRecordingAccess: @unchecked Sendable {
    package static let shared = ScreenRecordingAccess()

    /// The shortest time between two real `CGPreflightScreenCaptureAccess()` calls.
    package static let minimumInterval: TimeInterval = 5
    /// How long a false answer after a true one waits for a second false before it is believed.
    package static let refusalConfirmation: TimeInterval = 1
    /// A waiter for an in-flight check gives up after this long and keeps the last answer, so a stuck permission
    /// service cannot hold callers forever.
    static let waitLimit: TimeInterval = 1

    /// A probe's answer turning from yes to no: `momentaryNo` on the first false (the last answer is kept while it
    /// is confirmed), `confirmedNo` when a second false at least `refusalConfirmation` later makes it the answer.
    enum RefusalEvent: Equatable { case momentaryNo, confirmedNo }

    /// Set by the host to print the one line: `confirmed` is true for a confirmed no, false for a momentary one;
    /// `activity` is what the caller said it was doing. Never includes a window title.
    package var onRefusal: ((_ confirmed: Bool, _ activity: String) -> Void)?

    private struct Policy {
        private(set) var answer: Bool?
        private var lastProbe: Double = -.infinity
        private var pendingRefusalAt: Double?

        /// Whether a real probe is due at `now`. `force` is an explicit look or a change.
        func due(at now: Double, force: Bool) -> Bool {
            if force || answer == nil { return true }
            if let pending = pendingRefusalAt { return now - pending >= ScreenRecordingAccess.refusalConfirmation }
            return now - lastProbe >= ScreenRecordingAccess.minimumInterval
        }

        /// Take a probe's answer and return what callers are told and any refusal event worth a log line.
        mutating func record(_ probe: Bool, at now: Double) -> (answer: Bool, event: RefusalEvent?) {
            lastProbe = now
            if probe {
                answer = true
                pendingRefusalAt = nil
                return (true, nil)
            }
            if answer == true {
                guard let pending = pendingRefusalAt else {
                    pendingRefusalAt = now          // first false after a true: keep saying true for now
                    return (true, .momentaryNo)
                }
                guard now - pending >= ScreenRecordingAccess.refusalConfirmation else { return (true, nil) }
                answer = false
                pendingRefusalAt = nil
                return (false, .confirmedNo)
            }
            answer = false
            pendingRefusalAt = nil
            return (false, nil)
        }
    }

    private let condition = NSCondition()
    private var policy = Policy()
    private var probing = false
    private let probe: () -> Bool
    private let clock: () -> Double

    init(probe: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
         clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.probe = probe
        self.clock = clock
    }

    /// The shared answer, asking macOS only when the cached one is due. Never prompts. `activity` is what the
    /// caller is doing, for the refusal line.
    package func allowed(activity: String = "checking Screen Recording permission") -> Bool {
        ask(force: false, activity: activity)
    }

    /// Ask macOS now, for a change that bears on the permission or an explicit look. Shares an in-flight check
    /// with every other caller; a false after a true still waits for confirmation.
    package func refresh(activity: String = "refreshing Sill's permissions") -> Bool {
        ask(force: true, activity: activity)
    }

    private func ask(force: Bool, activity: String) -> Bool {
        condition.lock()
        if probing {
            let deadline = Date().addingTimeInterval(Self.waitLimit)
            while probing && condition.wait(until: deadline) {}
            // Share the check that was in flight, or (if it did not answer in time) the last answer it left.
            let shared = policy.answer ?? false
            condition.unlock()
            return shared
        }
        let now = clock()
        if !policy.due(at: now, force: force) {
            let cached = policy.answer ?? false
            condition.unlock()
            return cached
        }
        probing = true
        condition.unlock()
        let got = probe()
        let at = clock()
        condition.lock()
        probing = false
        let result = policy.record(got, at: at)
        condition.broadcast()
        condition.unlock()
        if let event = result.event { onRefusal?(event == .confirmedNo, activity) }
        return result.answer
    }
}
