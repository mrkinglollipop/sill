import Foundation
import CoreGraphics

/// The windows Sill moves off the Virtual Desktop when it goes, and back when it returns (docs/virtual-desktop-plan.md §7
/// as revised 2026-11-18, the plan's §6 kept; phase 2b). Noah, 2026-11-12, about #355: "Windows should return to the
/// display, size and position they were in before windowed mode": this file's test.
///
/// - **Out**, just before the Virtual Desktop goes (its grace, its switch, off console, never the main display, Quit): each
///   window on it (`isOn`), out of full screen first (`Access.leaveFullScreen`, at most 2 s; one that will not leave is
///   left to macOS), moved to the main display through Accessibility: the same place relative to the visible area
///   (`place`: the share of the room it has to move in, each way), its size kept, inside the area when it fits. What it
///   was and where it went is kept (`Book`). Synchronous, as the stage's moves, so Quit and the CLI's signals run them.
/// - **Back**, when the Virtual Desktop is made again in the same run of Sill: each window still open and still where Sill
///   put it, within WindowRestore's 2 points, goes back to its place on it, scaled into its new area when that changed (a
///   turned device, another device's size), and into full screen again if it was in full screen there as it went (Noah,
///   2026-12-25: a game "came out of full screen": the device had gone away and come back). One the person moved or resized on the Mac meanwhile is theirs and stays (a
///   window macOS moved by itself counts as moved: no fight); a closed one is forgotten; one in full screen now stays.
/// - **Memory only**, as WindowRestore's ledger: nothing after Quit, a crash or `kill -9` (after a crash the display goes
///   with the process and macOS moves its windows itself).
/// - Without Accessibility nothing is moved: the Virtual Desktop still works, and its windows go where macOS puts them.
///
/// Frames are global CG points with a top-left origin, as Accessibility and the window server give them. Pure: the moves
/// go through `Access` (WindowSizer.AXWindows on the Mac, a stand-in Mac in the check); Tests/checks/virtual-desktop.
enum DesktopWindowLedger {
    /// Where a window at `frame` in the visible area `from` goes in the visible area `to`: the same share of the room it
    /// has to move in, each way (flush right stays flush right, the middle the middle), in whole points, its size kept;
    /// inside `to` when it fits, else with its top-left corner at `to`'s (the title bar reachable, as WindowRestore.keep).
    /// The same area gives the frame back as it was.
    static func place(_ frame: CGRect, from: CGRect, to: CGRect) -> CGRect {
        if from == to { return frame }
        func axis(_ p: CGFloat, _ len: CGFloat, _ a0: CGFloat, _ alen: CGFloat, _ b0: CGFloat, _ blen: CGFloat) -> CGFloat {
            let room = alen - len
            let share = room > 0 ? min(max((p - a0) / room, 0), 1) : 0
            return (b0 + share * max(blen - len, 0)).rounded()
        }
        return CGRect(x: axis(frame.minX, frame.width, from.minX, from.width, to.minX, to.width),
                      y: axis(frame.minY, frame.height, from.minY, from.height, to.minY, to.height),
                      width: frame.width, height: frame.height)
    }

    /// Whether `frame` is on `display`: more of it there than on any of `displays` (each display's bounds), the window
    /// server's own sense of which display a window is on; nothing of it there, no.
    static func isOn(_ frame: CGRect, _ display: CGRect, among displays: [CGRect]) -> Bool {
        func share(_ d: CGRect) -> CGFloat {
            let i = d.intersection(frame)
            return i.isNull ? 0 : i.width * i.height
        }
        let mine = share(display)
        return mine > 0 && displays.allSatisfy { share($0) <= mine }
    }

    /// A window's identity: its window number and its process. A window number can be reused after a window closes; the
    /// process and window number together tell the window Sill put somewhere from another that took its number.
    struct WindowIdentity: Equatable, Hashable {
        var window: CGWindowID
        var pid: pid_t?
    }

    /// One window Sill moved off the Virtual Desktop.
    struct Entry: Equatable {
        /// Its frame on the Virtual Desktop as it went (out of full screen).
        var was: CGRect
        /// The Virtual Desktop's visible area then.
        var area: CGRect
        /// Where Sill put it on the main display, as the app took it (read back: an app keeps itself on screen, snaps).
        var put: CGRect
        /// It was in full screen there, and Sill took it out of it to move it.
        var fullScreen = false
    }

    /// What becomes of a window Sill moved off when the Virtual Desktop returns.
    enum Back: Equatable {
        /// Closed meanwhile: forgotten.
        case gone
        /// In full screen now: the person's, left.
        case fullScreen
        /// Not at Sill's size now: resized on the Mac, left.
        case resized
        /// At Sill's size, elsewhere: moved on the Mac (or by macOS), left.
        case moved
        /// Back to this frame on the Virtual Desktop: its own, scaled into the area it has now.
        case put(CGRect)
    }

    /// The window `e` describes, at `current` now (nil: gone), and the Virtual Desktop's visible area now.
    static func back(_ e: Entry, current: CGRect?, fullScreen: Bool, area: CGRect) -> Back {
        guard let current else { return .gone }
        if fullScreen { return .fullScreen }
        if !WindowRestore.same(current.size, e.put.size) { return .resized }
        if !WindowRestore.same(current.origin, e.put.origin) { return .moved }
        return .put(place(e.was, from: e.area, to: area))
    }

    /// The windows Sill moved off, by window ID, each with what moves it (`Handle`: a WindowSizer.Placement on the Mac,
    /// anything in the check). In memory only.
    struct Book<Handle> {
        struct Item {
            var entry: Entry
            let handle: Handle
            /// The window this entry is for (window number and process), when the book was told; nil from older callers.
            var identity: WindowIdentity?
        }
        private(set) var items: [CGWindowID: Item] = [:]

        var isEmpty: Bool { items.isEmpty }
        var count: Int { items.count }

        /// Window `id` was moved off (a later move of the same window replaces the earlier).
        mutating func movedOut(_ id: CGWindowID, handle: Handle, entry: Entry, identity: WindowIdentity? = nil) {
            items[id] = Item(entry: entry, handle: handle, identity: identity)
        }

        /// Every window it holds, in window ID order, taken out: each is brought back or forgotten.
        mutating func takeAll() -> [(id: CGWindowID, item: Item)] {
            let out = items.keys.sorted().compactMap { id in items[id].map { (id: id, item: $0) } }
            items = [:]
            return out
        }

        /// What the book holds for `id`, without taking it out (a display resized in place). With `identity`, a window
        /// number now belonging to another process is not this window: nil, so it is treated as a new window.
        func entry(for id: CGWindowID, identity: WindowIdentity? = nil) -> Entry? {
            guard let item = items[id] else { return nil }
            if let stored = item.identity, let identity, stored != identity { return nil }
            return item.entry
        }

        /// The identity recorded for `id`, if any.
        func identity(for id: CGWindowID) -> WindowIdentity? { items[id]?.identity }

        /// Records where Sill has now put `id` (a resize in place, keeping its original place and area).
        mutating func record(_ id: CGWindowID, handle: Handle, entry: Entry, identity: WindowIdentity? = nil) {
            items[id] = Item(entry: entry, handle: handle, identity: identity)
        }

        /// Forgets `id`: closed, now the person's, or left alone.
        mutating func forget(_ id: CGWindowID) { items.removeValue(forKey: id) }
    }

    /// WindowRestore's reads and writes (Accessibility on the Mac, a stand-in in the check), and one more.
    protocol Access: WindowRestore.Access {
        /// Takes the window out of full screen (Accessibility's AXFullScreen), waiting at most 2 s for it, as the stage's
        /// `leaveFullScreenIfNeeded`: true once it is out.
        mutating func leaveFullScreen(_ w: W) -> Bool
        /// Asks the window into full screen where it is (AXFullScreen), without waiting for it: true if its app said yes.
        mutating func goFullScreen(_ w: W) -> Bool
        /// The process and window number `w` stands for now, when it can say (window numbers are reused after a close).
        func windowIdentity(_ w: W) -> WindowIdentity?
    }

    /// What became of one window as it went.
    enum Went: Equatable {
        /// Moved to the main display, at this frame as the app took it.
        case moved(CGRect)
        /// It stayed in full screen: left to macOS.
        case fullScreen
        /// Accessibility did not move it (the app refused, or did not answer): left to macOS.
        case refused
        /// No frame: closed meanwhile, or its app does not answer.
        case gone
    }

    /// One window on the Virtual Desktop, whose visible area is `area`, out to the main display's `mainArea`: out of full
    /// screen first, its frame read then, moved by `place`, read back, and kept in `book` once it moved. `wasFull`: it was in
    /// full screen before the caller took it out.
    static func moveOut<A: Access>(_ id: CGWindowID, _ w: A.W, area: CGRect, mainArea: CGRect, on a: inout A,
                                   into book: inout Book<A.W>, wasFull: Bool = false) -> Went {
        let full = wasFull || a.isFullScreen(w)
        if a.isFullScreen(w), !a.leaveFullScreen(w) { return .fullScreen }
        guard let frame = a.frame(w) else { return .gone }
        let target = place(frame, from: area, to: mainArea)
        guard a.put(w, at: target) else { return .refused }
        let took = a.frame(w) ?? target
        book.movedOut(id, handle: w, entry: Entry(was: frame, area: area, put: took, fullScreen: full), identity: a.windowIdentity(w))
        return .moved(took)
    }

    /// Every window on the Virtual Desktop out (`moveOut`, in the order given): how many moved, of how many, for the
    /// removal's line (VirtualDesktopLife.removedLine). `full`: those in full screen there as it began to go.
    static func moveAllOut<A: Access>(_ windows: [(id: CGWindowID, w: A.W)], area: CGRect, mainArea: CGRect, on a: inout A,
                                      into book: inout Book<A.W>, full: Set<CGWindowID> = []) -> (moved: Int, of: Int) {
        var moved = 0
        for (id, w) in windows {
            if case .moved = moveOut(id, w, area: area, mainArea: mainArea, on: &a, into: &book, wasFull: full.contains(id)) { moved += 1 }
        }
        return (moved, windows.count)
    }

    /// What `bringBack` did, for its line.
    struct BackCount: Equatable {
        var of = 0
        var back = 0
        var moved = 0
        var resized = 0
        var closed = 0
        var fullScreen = 0
        /// Not moved: its app did not answer, or refused.
        var failed = 0
        /// Of those back, the ones asked into full screen again.
        var again = 0
    }

    /// The Virtual Desktop is back, its visible area `area`: every window `book` holds goes back (`back`) or is left, and
    /// the book is emptied either way. A window the window server still lists whose app gives no frame (a beach ball) is
    /// left where it is. Those that were in full screen there come last, each asked into it again: its Space covers the
    /// desktop, and Accessibility moves nothing on a desktop that does not show.
    static func bringBack<A: Access>(_ book: inout Book<A.W>, area: CGRect, on a: inout A) -> BackCount {
        var n = BackCount()
        let items = book.takeAll()
        for (_, item) in items.filter({ !$0.item.entry.fullScreen }) + items.filter({ $0.item.entry.fullScreen }) {
            n.of += 1
            let w = item.handle
            if let stored = item.identity, let now = a.windowIdentity(w), stored != now { n.closed += 1; continue }   // its number was reused
            let current = a.frame(w)
            if current == nil, a.isListed(w) { n.failed += 1; continue }
            switch back(item.entry, current: current, fullScreen: current != nil && a.isFullScreen(w), area: area) {
            case .gone: n.closed += 1
            case .fullScreen: n.fullScreen += 1
            case .resized: n.resized += 1
            case .moved: n.moved += 1
            case .put(let frame):
                guard a.put(w, at: frame) else { n.failed += 1; continue }
                n.back += 1
                if item.entry.fullScreen, a.goFullScreen(w) { n.again += 1 }
            }
        }
        return n
    }

    /// What resizing the only display in place did to the windows on it, for its line: fitted to the new area, already
    /// in their place there, or left alone.
    struct RefitCount: Equatable {
        var of = 0
        var moved = 0
        var kept = 0
        var left = 0
        var fullScreen = 0
        var gone = 0
        var failed = 0
    }

    /// The display these windows are on changed, in place, from `oldArea` to `area` (a Mac with no screen's only display,
    /// resized for another device or a turn): each window still where Sill last put it goes to the same share of the new
    /// area (`place`, its size kept; one larger than the new area keeps its title bar at its top-left), and the book keeps
    /// where it was on its own area, so returning to that area (another device, a turn back) puts it back exactly where it
    /// was (`back`). A window the person moved or resized meanwhile is theirs and stays; one in full screen is left; a new
    /// window is fitted from `oldArea` and kept too. `oldArea`, the windows and their frames are read BEFORE the resize
    /// (on this Mac's only display the old area cannot be read after it); `w` is each window's handle.
    static func refit<A: Access>(_ windows: [(id: CGWindowID, w: A.W, frame: CGRect)], from oldArea: CGRect, to area: CGRect,
                                 on a: inout A, into book: inout Book<A.W>) -> RefitCount {
        var n = RefitCount()
        // A window the book holds that was closed meanwhile is dropped, so its number is not taken for it.
        let here = Set(windows.map { $0.id })
        for (id, item) in book.items where !here.contains(id) {
            if a.frame(item.handle) == nil, !a.isListed(item.handle) { book.forget(id) }
        }
        for (id, w, frame) in windows {
            n.of += 1
            guard let current = a.frame(w) else { n.gone += 1; book.forget(id); continue }
            if a.isFullScreen(w) { n.fullScreen += 1; book.forget(id); continue }
            let identity = a.windowIdentity(w) ?? book.identity(for: id)
            var held = book.entry(for: id, identity: identity)
            if held == nil, book.identity(for: id) != nil { book.forget(id) }   // a reused window number: the old place is not this window's
            if held == nil, let e = book.entry(for: id) { held = e }             // an entry recorded without identity: as before
            if let e = held {
                switch back(e, current: current, fullScreen: false, area: area) {
                case .gone: n.gone += 1; book.forget(id)
                case .fullScreen: n.fullScreen += 1; book.forget(id)
                case .resized, .moved: n.left += 1; book.forget(id)
                case .put(let target):
                    if WindowRestore.same(current, target) {
                        n.kept += 1
                        book.record(id, handle: w, entry: Entry(was: e.was, area: e.area, put: current, fullScreen: e.fullScreen), identity: identity)
                    } else if a.put(w, at: target) {
                        let took = a.frame(w) ?? target
                        n.moved += 1
                        book.record(id, handle: w, entry: Entry(was: e.was, area: e.area, put: took, fullScreen: e.fullScreen), identity: identity)
                    } else { n.failed += 1; book.forget(id) }
                }
            } else {
                let target = place(frame, from: oldArea, to: area)
                if WindowRestore.same(current, target) {
                    n.kept += 1
                    book.record(id, handle: w, entry: Entry(was: frame, area: oldArea, put: current), identity: identity)
                } else if a.put(w, at: target) {
                    let took = a.frame(w) ?? target
                    n.moved += 1
                    book.record(id, handle: w, entry: Entry(was: frame, area: oldArea, put: took), identity: identity)
                } else { n.failed += 1 }
            }
        }
        return n
    }

    /// "Headless display: 3 of 3 windows moved to fit the new display (1 was moved or resized on the Mac)."; nil when
    /// there was no window.
    static func refitLine(_ n: RefitCount) -> String? {
        guard n.of > 0 else { return nil }
        let head = n.moved == 0 ? "no window needed moving"
            : "\(n.moved) of \(n.of) windows moved to fit the new display"
        var notes: [String] = []
        if n.left > 0 { notes.append("\(n.left) \(n.left == 1 ? "was" : "were") moved or resized on the Mac") }
        if n.fullScreen > 0 { notes.append("\(n.fullScreen) \(n.fullScreen == 1 ? "is" : "are") in full screen") }
        if n.gone > 0 { notes.append("\(n.gone) \(n.gone == 1 ? "was" : "were") closed") }
        if n.failed > 0 { notes.append("\(n.failed) could not be moved") }
        return "Headless display: \(head)" + (notes.isEmpty ? "." : " (\(notes.joined(separator: ", "))).")
    }

    /// "Virtual Desktop: 2 of 3 windows back in their places (1 was moved on the Mac)."; nil when the book was empty.
    static func backLine(_ n: BackCount) -> String? {
        guard n.of > 0 else { return nil }
        var notes: [String] = []
        let changed = n.moved + n.resized
        if changed > 0 {
            let how = n.resized == 0 ? "moved" : n.moved == 0 ? "resized" : "moved or resized"
            notes.append("\(changed) \(changed == 1 ? "was" : "were") \(how) on the Mac")
        }
        if n.closed > 0 { notes.append("\(n.closed) \(n.closed == 1 ? "was" : "were") closed") }
        if n.fullScreen > 0 { notes.append("\(n.fullScreen) \(n.fullScreen == 1 ? "is" : "are") in full screen") }
        if n.failed > 0 { notes.append("\(n.failed) could not be moved") }
        let head = n.back == n.of
            ? (n.of == 1 ? "1 window back in its place" : "\(n.of) windows back in their places")
            : "\(n.back) of \(n.of) windows back in their places"
        let again = n.again > 0 ? ", \(n.again) in full screen again" : ""
        return "Virtual Desktop: \(head)\(again)" + (notes.isEmpty ? "." : " (\(notes.joined(separator: ", "))).")
    }
}

extension DesktopWindowLedger.Access {
    /// A stand-in (or a host's said windows) with no process to tell: no identity, so window numbers are trusted.
    func windowIdentity(_ w: W) -> DesktopWindowLedger.WindowIdentity? { nil }
}
