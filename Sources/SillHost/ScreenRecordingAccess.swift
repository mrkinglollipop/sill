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

        /// Take a probe's answer and return what callers are told.
        mutating func record(_ probe: Bool, at now: Double) -> Bool {
            lastProbe = now
            if probe {
                answer = true
                pendingRefusalAt = nil
                return true
            }
            if answer == true {
                guard let pending = pendingRefusalAt else {
                    pendingRefusalAt = now          // first false after a true: keep saying true for now
                    return true
                }
                guard now - pending >= ScreenRecordingAccess.refusalConfirmation else { return true }
            }
            answer = false
            pendingRefusalAt = nil
            return false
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

    /// The shared answer, asking macOS only when the cached one is due. Never prompts.
    package func allowed() -> Bool { ask(force: false) }

    /// Ask macOS now, for a change that bears on the permission or an explicit look. Shares an in-flight check
    /// with every other caller; a false after a true still waits for confirmation.
    package func refresh() -> Bool { ask(force: true) }

    private func ask(force: Bool) -> Bool {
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
        let told = policy.record(got, at: at)
        condition.broadcast()
        condition.unlock()
        return told
    }
}
