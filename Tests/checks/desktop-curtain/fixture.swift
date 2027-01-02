import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

typealias CGWindowID = UInt32
typealias CGDirectDisplayID = UInt32

struct SCWindow {
    var windowID: UInt32
    var owningApplication: SCRunningApplication? = nil
}
struct SCRunningApplication { var processID: Int }
struct SCShareableContent {
    var applications: [SCRunningApplication]
    var windows: [SCWindow] = []
}
struct SCDisplay {
    let displayID: UInt32
    var width: CGFloat = 1000, height: CGFloat = 800
}
struct SCContentFilter {
    var display: SCDisplay
    var excluded: [UInt32]
    var excepted: [UInt32] = []
    var excludesOwnApp = false
    init(display: SCDisplay, excludingWindows: [SCWindow]) {
        self.display = display
        excluded = excludingWindows.map(\.windowID)
    }
    init(display: SCDisplay, excludingApplications: [SCRunningApplication], exceptingWindows: [SCWindow]) {
        self.init(display: display, excludingWindows: [])
        excludesOwnApp = !excludingApplications.isEmpty
        excepted = exceptingWindows.map(\.windowID)
    }
}
final class SCStream {
    var asked: [SCContentFilter] = []
    var replies: [(Error?) -> Void] = []
    func updateContentFilter(_ filter: SCContentFilter, completionHandler: @escaping (Error?) -> Void) {
        asked.append(filter)
        replies.append(completionHandler)
    }
    func updateContentFilter(_ filter: SCContentFilter) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            updateContentFilter(filter) { error in
                if let error { c.resume(throwing: error) } else { c.resume() }
            }
        }
    }
}
final class Capture {
    let streamLock = NSLock()
    var streams = (current: SCStream?.none, other: 0)
    var filterStream: SCStream? { streams.current }
    static let filterAnswer: TimeInterval = 0.4
    // CAPTURE PRODUCTION
}
enum OwnApp {
    enum DesktopFilter {
        case allWindows(except: Set<CGWindowID>)
        case excludingOwnApp
    }
    // OWN PRODUCTION
}
enum CaptureScale {
    static func effective(knob: CGFloat, displayScale: CGFloat?) -> CGFloat { 1 }
}
typealias WindowCatalog = Catalog

@MainActor
final class Catalog {
    struct Refresh { var permissionRefusal: NSError? = nil }
    var refresh = Refresh()
    func refreshWindows() async -> Refresh { refresh }
    static let ownPID = 123
    static var content: SCShareableContent?
    static func shareableContent(excludingDesktopWindows: Bool, onScreenWindowsOnly: Bool, timeout: TimeInterval) async -> SCShareableContent? { content }
    var clientCount = 1
    var display: SCDisplay? = SCDisplay(displayID: 7)
    var mainOnly = false
    var desktopDisplayUUID: String? = "stop"
    var desktopDisplayID: UInt32? { display?.displayID }
    var desktopCandidates: [(id: UInt32, uuid: String)] { [(7, "stop")] }
    var ownApplication: SCRunningApplication?
    var windows: [SCWindow] = []
    var duringLook: (() async -> Void)?
    func ownWindows(_ ids: Set<CGWindowID>) async -> [SCWindow] {
        await duringLook?()
        return windows.filter { ids.contains($0.windowID) }
    }
    func ownWindow(_ id: CGWindowID) async -> SCWindow? { SCWindow(windowID: id) }
    static func isOwn(_ window: SCWindow) -> Bool { window.owningApplication?.processID == ownPID }
    func chooseDesktopDisplay(_ stop: String?) { desktopDisplayUUID = stop }
    func read(_ content: SCShareableContent) {
        // CATALOG APPLICATION
    }
    // CATALOG PRODUCTION
}

final class RecordingAccess {
    enum Answer { case checking, no }
    var snapshot: Answer = .checking
    func permission(activity: String) -> Answer { snapshot }
}

enum Source: Equatable { case none, desktop, window(UInt32) }
enum Why { case other(caller: String), openPanel(device: String) }
enum PickPanel {
    enum Why { case noDisplay, notListed, noDesktop }
    static func line(device: String, display: String, back: String?) -> String { "in the Desktop picture" }
}
struct Lock: Equatable { var locked = false }
final class Curtain {
    var curtainWindowNumbers: Set<UInt32> = []
    func stepped() {}
}
final class Files {
    var visible: [Bool] = []
    func pickShown(_ connection: AnyObject, transfer: UInt32, inPicture: Bool) { visible.append(inPicture) }
}

@MainActor
final class Fixture {
    let capture = Capture(), catalog = Catalog(), darken = Curtain(), files = Files()
    let connection = NSObject()
    var lockReading = Lock()
    var lockAllowed: (display: Bool, actsOnWindows: Bool) { (!lockReading.locked, !lockReading.locked) }
    var active = Source.desktop, switching = false, shuttingDown = false, placeholderStreams = false, synthetic = false
    var desktopStreamDisplay: UInt32? = 7
    var desktopStreamPoints: CGSize? = CGSize(width: 1000, height: 800)
    var picks = 0, selectionRevision = 0
    var selecting: (target: Source, why: Why, device: AnyObject?)?
    var startingAgain: Source?
    var interruptibleRestarts = 0
    var desktopFilterCurtain: Set<UInt32>? = []
    struct PicturePlan { var filter: SCContentFilter? }
    var picturePlan: PicturePlan?
    weak var failedDesktopFilterStream: SCStream?
    var updatingDesktopFilter = false, desktopFilterUpdateAgain = false
    var captureScale: CGFloat = 1
    var selected: [Source] = []
    let recordingAccess: RecordingAccess? = RecordingAccess()
    var permissionRetries: [Int] = []
    func beginPermissionRetry(for source: Source, error: Error) async {
        permissionRetries.append((error as NSError).code)
    }
    var desktopAsker: ObjectIdentifier?
    var restartClock: TimeInterval { clock() }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var connections: [ObjectIdentifier: NSObject] = [:]
    var pending = true
    struct PickShow {
        let device: ObjectIdentifier
        let transfer: UInt32
        var window: SCWindow?
        var on: UInt32
        var back: Source?
        var stop: (String, String?)?
    }
    var pickShow: PickShow?
    func filesPickIs(_ id: ObjectIdentifier, _ transfer: UInt32) -> Bool { pending }
    func deviceName(_ connection: AnyObject) -> String { "fixture" }
    func sourceName(_ source: Source) -> String { "saved source" }
    func displayWords(_ id: UInt32) -> String { "display \(id)" }
    func endPickShow(_ id: ObjectIdentifier, _ transfer: UInt32, failed: Bool) { pickShow = nil }
    func leaveFilesPick(_ id: ObjectIdentifier, _ transfer: UInt32, _ why: PickPanel.Why) -> Bool {
        files.visible.append(false)
        return true
    }
    func pickPanelFollows() { if let d = desktopStreamDisplay { pickShow?.on = d } }
    func evenPixels(_ value: CGFloat) -> Int { Int(value) }
    static func displayScale(of: SCContentFilter) -> CGFloat? { 1 }
    init() {
        capture.streams.current = SCStream()
        connections[ObjectIdentifier(connection)] = connection
    }
    func canServePicturePick(_ source: Source, device: AnyObject?) -> Bool {
        guard let device else { return true }
        let id = ObjectIdentifier(device)
        guard connections[id] === device else { return false }
        if lockReading.locked, case .window = source { return false }
        return true
    }
    func handlePick(_ source: Source, why: Why? = nil, caller: String = #function,
                    device: AnyObject? = nil) async {
        guard canServePicturePick(source, device: device), !switching else { return }
        picks += 1
        await select(source, bringForward: true, why: why, caller: caller, device: device)
    }
    func select(_ source: Source, bringForward: Bool = false, why: Why? = nil,
                elective: Bool = false, caller: String = #function, device: AnyObject? = nil) async {
        guard !switching, !shuttingDown, canServePicturePick(source, device: device) else { return }
        let why = why ?? .other(caller: caller)
        selectionRevision += 1
        selected.append(source)
        if startingAgain == .desktop { interruptibleRestarts += 1 }
        selecting = (source, why, device)
        defer { selecting = nil }
        if source == .desktop {
            switching = true
            active = await desktopCapture() == nil ? .none : .desktop
            capture.streams.current = active == .desktop ? SCStream() : nil
            switching = false
        } else {
            active = source
        }
    }
    // COORDINATOR PRODUCTION
}

@main
@MainActor
struct Check {
    static var failed = 0
    static func check(_ condition: Bool, _ name: String) {
        if !condition { failed += 1 }
        print("\(condition ? "ok  " : "FAIL") \(name)")
    }
    static func eventually(_ condition: () -> Bool, within seconds: Double = 0.25) async -> Bool {
        let end = ProcessInfo.processInfo.systemUptime + seconds
        while !condition(), ProcessInfo.processInfo.systemUptime < end { try? await Task.sleep(for: .milliseconds(2)) }
        return condition()
    }
    static func raised() -> Fixture {
        let f = Fixture()
        f.darken.curtainWindowNumbers = [42]
        f.catalog.windows = [SCWindow(windowID: 42)]
        return f
    }
    static func main() async {
        let broken = NSError(domain: "fake", code: 1)
        let hung = raised()
        let stuckStream = hung.capture.filterStream!
        hung.curtainWindowsChanged()
        _ = await eventually { stuckStream.asked.count == 1 }
        check(await eventually({ hung.selected == [.desktop] }, within: 1.5), "no callback restarts the affected Desktop without wedging")
        if let answer = stuckStream.replies.first { answer(nil) }
        try? await Task.sleep(for: .milliseconds(10))
        check(hung.selected == [.desktop] && hung.desktopFilterCurtain == [42], "the late callback cannot restart or overwrite the replacement")

        for newer in ["window", "lock", "display", "new capture"] {
            for failure in [false, true] {
                let f = raised()
                let stream = f.capture.filterStream!
                f.curtainWindowsChanged()
                guard await eventually({ stream.asked.count == 1 }) else { check(false, "started update"); continue }
                switch newer {
                case "window": f.active = .window(11)
                case "lock": f.lockReading.locked = true
                case "display": f.catalog.display = SCDisplay(displayID: 8)
                default: f.capture.streams.current = SCStream(); f.desktopFilterCurtain = []
                }
                f.darken.curtainWindowNumbers = []
                stream.replies[0](failure ? broken : nil)
                _ = await eventually { !f.updatingDesktopFilter }
                check(f.selected.isEmpty && f.desktopFilterCurtain?.isEmpty != false, "\(newer) supersedes the old update (\(failure ? "failure" : "success"))")
            }
        }

        for newer in ["window", "lock", "display"] {
            let f = raised()
            let stream = f.capture.filterStream!
            var madeLook = false
            f.catalog.duringLook = {
                madeLook = true
                switch newer {
                case "window": f.active = .window(11)
                case "lock": f.lockReading.locked = true
                default: f.catalog.display = SCDisplay(displayID: 8)
                }
                f.darken.curtainWindowNumbers = []
            }
            f.curtainWindowsChanged()
            let settled = await eventually({ madeLook && !f.updatingDesktopFilter }, within: 0.8)
            check(settled && stream.asked.isEmpty && f.selected.isEmpty, "\(newer) change while looking up the filter never reaches the old stream")
        }
        let toggle = raised()
        toggle.picturePlan = Fixture.PicturePlan(filter: nil)
        let stream = toggle.capture.filterStream!
        toggle.curtainWindowsChanged()
        if await eventually({ stream.asked.count == 1 }) {
            toggle.darken.curtainWindowNumbers = []
            toggle.curtainWindowsChanged()
            stream.replies[0](nil)
        }
        let restoring = await eventually { stream.asked.count == 2 }
        if restoring { stream.replies[1](nil) }
        _ = await eventually { !toggle.updatingDesktopFilter }
        check(restoring && stream.asked.last?.excluded == [] && toggle.desktopFilterCurtain?.isEmpty == true,
              "lowering the curtain during a pending update restores all windows on the same stream")
        check(toggle.picturePlan?.filter?.excluded == [],
              "a subsequent compatible picture starts from the currently committed curtain filter")

        let cached = raised()
        cached.catalog.windows = []
        let app = SCRunningApplication(processID: Catalog.ownPID)
        cached.catalog.read(SCShareableContent(applications: [app]))
        cached.catalog.read(SCShareableContent(applications: []))
        Catalog.content = nil
        cached.pickShow = Fixture.PickShow(device: ObjectIdentifier(cached.connection), transfer: 1, window: SCWindow(windowID: 9), on: 7)
        let plan = await cached.desktopCapture()
        check(plan?.filter.excludesOwnApp == true, "both lookups miss but the last own-application reference preserves the picture")
        check(plan?.filter.excepted == [9], "even the whole-app fallback leaves the Get Files panel in the picture")

        let ongoing = raised()
        ongoing.catalog.windows = []
        var looks = 0
        ongoing.catalog.duringLook = { looks += 1 }
        let live = ongoing.capture.filterStream!
        Catalog.content = nil
        ongoing.curtainWindowsChanged()
        let retried = await eventually({ looks >= 2 }, within: 1)
        check(retried && ongoing.selected.isEmpty && live.asked.isEmpty && !ongoing.switching,
              "repeated missing lookups do not restart or block selection during a running stream")
        ongoing.catalog.windows = [SCWindow(windowID: 42)]
        let back = await eventually({ live.asked.count == 1 }, within: 2)
        if back { live.replies[0](nil) }
        _ = await eventually { !ongoing.updatingDesktopFilter }
        check(back && ongoing.desktopFilterCurtain == [42], "running Desktop installs the curtain filter when the lookup recovers")
        let cold = raised()
        cold.active = .none
        cold.catalog.windows = []
        await cold.select(.desktop, why: .other(caller: "fixture"))
        check(cold.active == .none, "cold lookup outage does not publish a known black capture")
        cold.catalog.windows = [SCWindow(windowID: 42, owningApplication: app)]
        Catalog.content = SCShareableContent(applications: [app])
        check(await eventually({ cold.active == .desktop }, within: 3), "cold Desktop starts itself when either lookup comes back")

        let refused = raised()
        refused.active = .none
        refused.catalog.display = nil
        refused.catalog.refresh.permissionRefusal = NSError(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain", code: -3801)
        await refused.select(.desktop, why: .other(caller: "fixture"))
        check(refused.permissionRetries == [-3801] && refused.active == .none,
              "a refused Desktop census enters permission recovery")
        refused.catalog.display = SCDisplay(displayID: 7)
        check(!(await eventually({ refused.selected.count > 1 }, within: 0.6)),
              "a refused census does not leave a competing cold-filter retry")

        for vanishesDuringLook in [true, false] {
            let f = raised()
            f.active = .none
            Catalog.content = nil
            if vanishesDuringLook { f.catalog.duringLook = { f.catalog.display = nil } }
            else { f.catalog.display = nil }
            await f.select(.desktop, why: .other(caller: "fixture"))
            check(f.active == .none, "a missing display is not announced as streaming")
            f.catalog.duringLook = nil
            f.catalog.display = SCDisplay(displayID: 7)
            check(await eventually({ f.active == .desktop }, within: 1),
                  "Desktop resumes when a display \(vanishesDuringLook ? "lost during the lookup" : "absent at the first look") returns")
        }

        let dock = raised()
        dock.active = .none
        dock.catalog.windows = []
        Catalog.content = nil
        await dock.select(.desktop, why: .other(caller: "fixture"))
        dock.picks += 1        // bringOutOfDock failed, so handlePick never called select
        dock.catalog.windows = [SCWindow(windowID: 42)]
        check(await eventually({ dock.active == .desktop }, within: 1), "a failed attempt to unminimize a window does not cancel Desktop recovery")
        check(dock.interruptibleRestarts == 1, "the automatic Desktop retry is interruptible by a different source pick")

        let chose = raised()
        chose.active = .none
        chose.catalog.windows = []
        await chose.select(.desktop, why: .other(caller: "fixture"))
        await chose.select(.window(11), why: .other(caller: "fixture"))
        chose.catalog.windows = [SCWindow(windowID: 42)]
        try? await Task.sleep(for: .milliseconds(400))
        check(chose.selected == [.desktop, .window(11)], "a new selection cancels the older Desktop retry")
        let stalled = Fixture()
        stalled.switching = true
        // The baseline waits its real five seconds; the fixed waitForSwitch also accepts an injected monotonic clock.
        var tick = 0.0
        stalled.clock = { tick += 31; return tick }
        _ = await stalled.showFilesPick(device: ObjectIdentifier(stalled.connection), transfer: 1, window: 5, display: 7)
        check(stalled.files.visible == [false] && stalled.pickShow == nil, "busy Desktop never says a chooser was shown before its own select")
        let slow = Fixture()
        slow.switching = true
        let request = Task { await slow.showFilesPick(device: ObjectIdentifier(slow.connection), transfer: 1, window: 5, display: 7) }
        try? await Task.sleep(for: .milliseconds(25))
        check(slow.files.visible.isEmpty, "the device has no visibility claim while the earlier restart is still busy")
        slow.switching = false
        _ = await request.value
        check(slow.files.visible == [true] && slow.selected == [.desktop], "once the earlier restart settles, the chooser owns its own restart")
        let ready = Fixture()
        _ = await ready.showFilesPick(device: ObjectIdentifier(ready.connection), transfer: 1, window: 5, display: 7)
        check(ready.files.visible == [true] && ready.selected == [.desktop], "chooser reports visible only after its Desktop restart")
        print("Desktop curtain and Get Files: \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
