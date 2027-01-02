import CoreGraphics
import Foundation

/// The serial size loop compares the live device's viewport with its last completed attempt. Display
/// notifications alone do not create a new request (including when a person sets a different mode).
struct HeadlessFit {
    struct Target: Equatable {
        var device: String
        var size: VirtualDesktopSize.Size
        var screen: VirtualDesktopSize.Screen?
        var factor: Double
    }

    private var attempted: Target?
    private var issued: Target?
    private(set) var fitted: Target?
    private(set) var changedAt: Double
    private var observed: VirtualDesktopSize.Size?
    private var manualOwner: String?

    init(at now: Double, actual: VirtualDesktopSize.Size? = nil, fitted: Target? = nil) {
        attempted = fitted
        self.fitted = fitted
        observed = actual?.scale == 2 ? actual : fitted?.size
        changedAt = now
    }

    /// A timer belongs to the working capture's geometry, not the device that asked for a mode.
    /// A catalog reply, a working fallback, or a different capture ends that disagreement.
    struct Unlisted {
        static let wait: TimeInterval = 15

        private var working: VirtualDesktopSize.Size?
        private var due: Double?

        mutating func deadline(for size: VirtualDesktopSize.Size?, at now: Double) -> Double? {
            if size != working {
                working = size
                due = size == nil ? nil : now + Self.wait
            }
            return due
        }

        mutating func tried(at now: Double) { due = now + 60 }
    }

    static func inputRect(captured: CGSize?, live: CGRect) -> CGRect? {
        live.size == captured && !live.isEmpty ? live : nil
    }

    /// Remember modes actually sent to WindowServer even if a source/lock change interrupts the readback.
    mutating func sent(_ target: Target) { issued = target }

    mutating func restored(_ actual: VirtualDesktopSize.Size?) {
        if actual?.scale == 2 { observed = actual }
    }

    func needs(_ wanted: Target) -> Bool { wanted != attempted && wanted.device != manualOwner }

    /// While idle, an unrelated stable mode is the person's choice. A late landing of the last
    /// mode we asked macOS for is not; it takes that device's capture cap when it really lands.
    mutating func saw(_ actual: VirtualDesktopSize.Size, listed: Bool = true) {
        guard actual.scale == 2 else { return }
        if let issued, actual == issued.size {
            if listed { fitted = issued }
        } else if let attempted, actual == attempted.size {
            if listed { fitted = attempted }
        } else if actual != observed {
            manualOwner = attempted?.device
        }
        observed = actual
    }

    mutating func finished(_ target: Target, actual: VirtualDesktopSize.Size?, listed: Bool = true, at now: Double) {
        if attempted?.device != target.device { manualOwner = nil }
        attempted = target
        if actual?.scale == 2 { observed = actual }
        // Never confirm an intermediate 1x mode or lose the last working device's pixel budget.
        if listed, actual == target.size, actual?.scale == 2 { fitted = target }
        changedAt = now
    }
}

/// The pauses before trying again to make Sill's display for a Mac with no screen after a make failed: 2, 5, 15 and
/// 30 seconds, then about once a minute while the stand-in is in use. The picture stays on macOS's stand-in meanwhile;
/// a retry makes no second display while one exists. Pure; checked by Tests/checks/virtual-desktop.
struct HeadlessMakeRetry: Equatable {
    static let pauses: [Double] = [2, 5, 15, 30]
    static let slow: Double = 60
    private(set) var attempt = 0

    /// The seconds to wait before the next try: the fast pauses, then `slow` every time while the stand-in is in use.
    mutating func next(pauses: [Double] = Self.pauses, slow: Double = Self.slow) -> Double {
        let delay = attempt < pauses.count ? pauses[attempt] : slow
        attempt += 1
        return delay
    }

    mutating func reset() { attempt = 0 }
}
