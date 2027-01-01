import CoreGraphics
import Foundation

/// Sill's own display for a Mac with no screen (the Mac's only display, HeadlessDesktopPolicy) sized to the device in
/// use: the same rule as the Virtual Desktop's follow (VirtualDesktopSize.device(space:screen:refused:factor:) and
/// Follow), with the device known by its lasting identity across connections.
///
/// - **Owner**: the last device that asked for the Desktop (desktopAsker: a pick of it, its connect's own request, a
///   step), or the first device when the display is made with none. A device that merely connects, or sends only its
///   viewport, does not take it over while the owner is connected.
/// - **Lasting identity**: a paired key's fingerprint, or an unpaired device's model description (the device's hello
///   or stats): a reconnect on a new connection is the same device, so a short disconnect keeps its size and needs no
///   change on the way back.
/// - **Short disconnect**: the owner stays for `ownerGrace` seconds (30, as Sill.app keeps the Virtual Desktop), even
///   while another device is connected. Once it has been gone that long and another device is connected, that device
///   (the one whose viewport came last) takes over; when nobody is connected the size stays as it is, and the owner
///   stays its own.
/// - **When it fits**: the owner's viewport arriving, on a reconnect, when another device takes over (asked for the
///   Desktop), on a turn, a fold (the room and panel changing, VirtualDesktopSize.cause), or a new Desktop Size
///   (factor): the same settle, spacing and in-place follow as the Virtual Desktop. A size macOS refuses (the caller's
///   `failed`) is not asked again this run: the display stays at the size it had and carries on.
///
/// Pure (CoreGraphics, Foundation); checked by Tests/checks/virtual-desktop.
struct HeadlessFit: Equatable {
    struct Device: Equatable {
        var space: CGSize
        var room: CGSize?
        var screen: VirtualDesktopSize.Screen?
        var factor: Double
        var lastAt: Double
    }

    /// The owner stays its own for this long after its last connection leaves, as the Virtual Desktop does (Sill.app's 30 s).
    static let ownerGrace: Double = 30

    private(set) var display: VirtualDesktopSize.Size
    private(set) var owner: String?
    private(set) var devices: [String: Device] = [:]
    private(set) var follow: VirtualDesktopSize.Follow
    /// Sizes macOS refused this run (`VirtualDesktopSize.id`): the display keeps the size it has instead.
    private(set) var refused: Set<String> = []
    /// When the owner was first seen missing from the connected devices (nil: connected).
    private(set) var ownerMissingSince: Double?

    init(display: VirtualDesktopSize.Size, owner: String? = nil, at now: Double) {
        self.display = display
        self.owner = owner
        follow = VirtualDesktopSize.Follow(made: display, at: now)
    }

    /// The device's last viewport, remembered without changing whose size the display takes (priming a new model, a
    /// device that is merely connected).
    mutating func remember(_ key: String, space: CGSize, room: CGSize?, screen: VirtualDesktopSize.Screen?,
                           factor: Double, at now: Double) {
        devices[key] = Device(space: space, room: room, screen: screen, factor: factor, lastAt: now)
    }

    /// The size the display should have for `key` now: its device's size (VirtualDesktopSize.device), or the size the
    /// display has when that size was refused this run, or none before the device sent a viewport.
    func target(_ key: String) -> VirtualDesktopSize.Size? {
        guard let d = devices[key], let raw = VirtualDesktopSize.device(space: d.space, screen: d.screen, factor: d.factor) else {
            return nil
        }
        return refused.contains(VirtualDesktopSize.id(raw)) ? display : raw
    }

    /// The connected devices' latest viewport: the one whose viewport came last (ties by key for a stable choice).
    private func latestDevice(among keys: Set<String>) -> String? {
        var best: (key: String, at: Double)?
        for k in keys {
            guard let d = devices[k] else { continue }
            if let b = best {
                if d.lastAt > b.at || (d.lastAt == b.at && k < b.key) { best = (k, d.lastAt) }
            } else {
                best = (k, d.lastAt)
            }
        }
        return best?.key
    }

    /// The device to take over when the owner is gone and the grace has passed: the connected device whose viewport
    /// came last, else a connected one not yet heard (its viewport will come), ties by key.
    private func candidate(among keys: Set<String>) -> String? {
        latestDevice(among: keys) ?? keys.sorted().first
    }

    /// The connected devices now, at `now`: the owner's absence is timed; past the grace another connected device takes
    /// over (immediately, as a device switch), and with none connected nothing changes.
    mutating func tick(connected keys: Set<String>, now: Double) {
        if let o = owner {
            if keys.contains(o) {
                ownerMissingSince = nil
            } else if keys.isEmpty {
                if ownerMissingSince == nil { ownerMissingSince = now }
            } else {
                let since: Double
                if let s = ownerMissingSince { since = s } else { ownerMissingSince = now; since = now }
                if now >= since + Self.ownerGrace, let pick = candidate(among: keys), pick != o {
                    owner = pick
                    ownerMissingSince = nil
                    if let s = target(pick) { follow.saw(s, cause: .device, at: now) }
                }
            }
        } else if let pick = candidate(among: keys) {
            owner = pick
            ownerMissingSince = nil
            if let s = target(pick) { follow.saw(s, cause: .device, at: now) }
        }
    }

    /// A viewport from `key` for its space (panel), room, screen and Desktop Size factor at `now`: remembered; if that
    /// device is the owner (or none is yet), the display follows its size by the same cause and timing as the Virtual
    /// Desktop. A device that is not the owner only has its viewport remembered.
    mutating func viewport(_ key: String, space: CGSize, room: CGSize?, screen: VirtualDesktopSize.Screen?,
                           factor: Double, connected keys: Set<String>, at now: Double) {
        let prior = devices[key]
        devices[key] = Device(space: space, room: room, screen: screen, factor: factor, lastAt: now)
        if owner == nil {
            owner = key
            ownerMissingSince = nil
            if let s = target(key) { follow.saw(s, cause: .device, at: now) }
            return
        }
        guard owner == key else {
            tick(connected: keys, now: now)
            return
        }
        if keys.contains(key) { ownerMissingSince = nil }
        let cause: VirtualDesktopSize.Cause
        if let prior {
            if prior.factor != factor {
                cause = .density
            } else {
                cause = VirtualDesktopSize.cause(roomBefore: prior.room, room: room, panelBefore: prior.space, panel: space)
            }
        } else {
            cause = .device
        }
        if let s = target(key) { follow.saw(s, cause: cause, at: now) }
    }

    /// The device asked for the Desktop (a pick, its connect's own request, a step): it is the one the display fits now,
    /// even if another device was using it; the same in-place follow takes it there.
    mutating func asked(_ key: String, connected keys: Set<String>, at now: Double) {
        guard keys.contains(key) else { return }
        owner = key
        ownerMissingSince = nil
        if let s = target(key) { follow.saw(s, cause: .device, at: now) }
    }

    /// The follow due at `now` (VirtualDesktopSize.Follow.due).
    func due(now: Double) -> VirtualDesktopSize.Follow.Due { follow.due(now: now) }

    /// When to look again with no follow due now: a follow waiting out its settle, or the owner's grace ending while
    /// another device is connected. Nil: nothing to wait for.
    func nextWake(connected keys: Set<String>, now: Double) -> Double? {
        var wake: Double?
        if case .wait(let until) = follow.due(now: now) { wake = until }
        if let o = owner, !keys.contains(o), !keys.isEmpty, let since = ownerMissingSince {
            wake = min(wake ?? .infinity, since + Self.ownerGrace)
        }
        return wake == .infinity ? nil : wake
    }

    /// A follow to `size` began.
    mutating func started(_ size: VirtualDesktopSize.Size) { follow.started(size) }

    /// The display took `size` (it reads `size` now): the size it has and the follow's own.
    mutating func took(_ size: VirtualDesktopSize.Size, at now: Double) {
        display = size
        follow.took(size, at: now)
    }

    /// macOS refused `size` in place and the display is back at `actual`: it stays there, `size` is not asked again
    /// this run, and a newer size the owner has meanwhile is queued after the spacing.
    mutating func failed(to size: VirtualDesktopSize.Size, actual: VirtualDesktopSize.Size, at now: Double) {
        refused.insert(VirtualDesktopSize.id(size))
        display = actual
        follow = VirtualDesktopSize.Follow(made: actual, at: now)
        if let o = owner, let s = target(o), s != actual { follow.saw(s, cause: .device, at: now) }
    }

    /// The display changed outside a follow (made anew, macOS removed and Sill made it again, a real screen went or came
    /// back): the size it has now, keeping the owner and the devices remembered.
    mutating func reset(display size: VirtualDesktopSize.Size, at now: Double) {
        display = size
        follow = VirtualDesktopSize.Follow(made: size, at: now)
        refused.removeAll()
        ownerMissingSince = nil
    }
}

/// The pauses before trying again to make Sill's display for a Mac with no screen after a make failed (2, 5, 15
/// and 30 seconds), then no more until the next connection. The picture stays on macOS's stand-in meanwhile; a
/// retry makes no second display while one exists. Pure; checked by Tests/checks/virtual-desktop.
struct HeadlessMakeRetry: Equatable {
    static let pauses: [Double] = [2, 5, 15, 30]
    private(set) var attempt = 0

    /// The seconds to wait before the next try, or nil when the tries are spent until the next connection.
    mutating func next(pauses: [Double] = Self.pauses) -> Double? {
        guard attempt < pauses.count else { return nil }
        let delay = pauses[attempt]
        attempt += 1
        return delay
    }

    /// The next connection starts its own tries.
    mutating func reset() { attempt = 0 }
}
