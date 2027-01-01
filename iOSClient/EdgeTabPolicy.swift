import CoreGraphics
import Foundation

/// Full screen's Edge tab (the approved "Edge" design, docs/steps/2026-12-31-fullscreen-edge-tab.md): the one
/// thing of Sill's that lies on the picture while the controls are hidden. A 44 × 44 pt tab at the screen's
/// edge whose menu opens beside it: Keyboard, Apps, Screens, Settings.
///
/// The rules here are pure (CoreGraphics and Foundation only), checked by `Tests/checks/edge-tab`: where the
/// tab rests and how a drag snaps to the nearest safe edge; its place remembered per device and layout
/// (`EdgeTab.Place`, `edgeTabPlaceKey`); keeping clear of the camera, the fold, rounded corners, the home
/// indicator and the software keyboard (`keepOuts`, `Field`, `bounds`, `nearestSafe`, `safeOnEdge`); the menu
/// and the Screens panel beside the thumb and clear of the same (`menu`, `panel`); a touch of 8 pt or more as
/// a drag, not a tap (`Drag`); who owns a touch at its landing (`hit`, `claims`); the 3.5 s idle fade; and the
/// Screens list and the steps to the stop tapped (`screenRows`, `displaySteps`). The look, gesture and glue
/// are EdgeTab.swift; StreamScreen puts it on the screen and RevealEdgePan asks `claims`.
enum EdgeTab {
    // MARK: The numbers (the approved mockup's)

    /// The tab's touch target, square and at least 44 pt: `target` pt each side.
    static let target: CGFloat = 44
    /// Half the target: how far its centre is from the edge, and from the edges of what it keeps clear of.
    static let half: CGFloat = 22
    /// The gap between the screen's edge and the target's outer side.
    static let edgeInset: CGFloat = 10
    /// The centre's nearest place to any screen edge: `edgeInset + half`.
    static let margin: CGFloat = edgeInset + half
    /// Travel at which a touch on the tab is a drag, not a tap (the mockup: under 8 pt is a tap).
    static let dragTravel: CGFloat = 8
    /// Idle time before the fill fades.
    static let idleDelay: Double = 3.5
    /// The fill's fade, in seconds.
    static let fadeSeconds: Double = 0.2
    /// The menu's and the panel's arrival, in seconds (the mockup's 140 ms ease-out).
    static let menuSeconds: Double = 0.14
    /// The cap's press squash, in seconds.
    static let pressSeconds: Double = 0.13
    /// The gap between the tab and its menu.
    static let menuGap: CGFloat = 7
    /// The menu's and the panel's least distance from the screen's edges, its safe area, and the keyboard.
    static let menuInset: CGFloat = 7
    /// The menu's padding round its rows.
    static let menuPadding: CGFloat = 4
    static let menuCorner: CGFloat = 16
    /// A menu row: at least 44 pt tall, its corner, its horizontal padding, its icon and the gap to its label.
    static let rowHeight: CGFloat = 44
    static let rowCorner: CGFloat = 11
    static let rowPadding: CGFloat = 9
    static let iconSize: CGFloat = 18
    static let rowGap: CGFloat = 8
    /// The tray variant's row height and widest width.
    static let trayHeight: CGFloat = 63
    static let trayWidest: CGFloat = 310
    /// The Screens panel's widest width, its corner and its least height.
    static let panelWidth: CGFloat = 260
    static let panelCorner: CGFloat = 16
    static let panelLeastHeight: CGFloat = 82
    /// The cap: a short pill on a top or bottom edge, a tall one on a side; its corner radii.
    static let cap = CGSize(width: 38, height: 24)
    static let sideCap = CGSize(width: 25, height: 40)
    static let capCorner: CGFloat = 10
    static let sideCapCorner: CGFloat = 8
    static let sideCapInnerCorner: CGFloat = 12
    /// The dots or close glyph's box.
    static let glyph: CGFloat = 19
    /// Upright, the tab rests in the black bar under a picture when that bar is at least this tall (44 + 2 × 7);
    /// `lowerBarOffset` below the picture's bottom edge: 9 pt clear and half the target.
    static let lowerBarGap: CGFloat = 58
    static let lowerBarOffset: CGFloat = 31
    /// How little or much of an edge a remembered place or a snap takes.
    static let minFraction: Double = 0.06
    static let maxFraction: Double = 0.94
    /// Before any choice: the right edge, low, beside the thumb.
    static let defaultPlace = Place(edge: .right, fraction: 0.70)
    /// The menu's height under which the two-column compact variant is tried first (the mockup's 193).
    static let compactUnder: CGFloat = 193

    // MARK: Edges and remembered places

    /// Where the tab snaps: one of the screen's four edges.
    enum Edge: String, CaseIterable, Equatable {
        case left, right, top, bottom

        var isVertical: Bool { self == .left || self == .right }
    }

    /// A place on an edge: which edge, and how far along it (the fraction of the centre bounds).
    struct Place: Equatable {
        var edge: Edge
        var fraction: Double

        init(edge: Edge, fraction: Double) {
            self.edge = edge
            self.fraction = fraction
        }

        /// Kept within `minFraction`…`maxFraction`, and a finite number.
        var kept: Place {
            let f = fraction.isFinite ? fraction : EdgeTab.defaultPlace.fraction
            return Place(edge: edge, fraction: min(max(f, EdgeTab.minFraction), EdgeTab.maxFraction))
        }

        /// How it is stored: `right:0.7000`.
        var encoded: String { "\(edge.rawValue):\(String(format: "%.4f", kept.fraction))" }

        /// From `encoded`; nil for nothing kept or a value this build does not know.
        init?(encoded raw: String) {
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let edge = Edge(rawValue: parts[0]), let f = Double(parts[1]), f.isFinite else { return nil }
            self.init(edge: edge, fraction: min(max(f, EdgeTab.minFraction), EdgeTab.maxFraction))
        }
    }

    /// The layout a place is remembered for: each pose of the Duo by itself, else the device's idiom and
    /// which way round it is. The device itself is the app's own storage (UserDefaults is per device).
    static func layoutKey(pose: String?, size: CGSize, isPad: Bool) -> String {
        if let pose, !pose.isEmpty, pose != "unknown" { return "duo-\(pose)" }
        return (isPad ? "pad-" : "phone-") + (size.width > size.height ? "landscape" : "portrait")
    }

    /// The UserDefaults key a layout's place is kept under.
    static func storeKey(_ layout: String) -> String { "Sill.edgeTabPlace.\(layout)" }

    /// What is kept: the stored place when it parses, else `fallback`.
    static func storedPlace(_ raw: String?, fallback: Place = EdgeTab.defaultPlace) -> Place {
        raw.flatMap(Place.init(encoded:)) ?? fallback
    }

    // MARK: The field: what the tab and its menu must keep clear of

    /// The safe-area insets full screen measures by (points): the camera housing, the rounded corners, the home
    /// indicator.
    struct Insets: Equatable {
        var top: CGFloat = 0
        var left: CGFloat = 0
        var bottom: CGFloat = 0
        var right: CGFloat = 0

        init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
            self.top = top; self.left = left; self.bottom = bottom; self.right = right
        }
    }

    /// What the placement sees, all in the screen's points: the screen, its safe area, the picture drawn, what
    /// must not be covered (camera, island, fold, home indicator, corner curves) and the software keyboard.
    struct Field: Equatable {
        var screen: CGSize
        var insets: Insets = Insets()
        /// The picture drawn (the video, letterboxed in its room): `.zero` when none is known.
        var picture: CGRect = .zero
        var keepOuts: [CGRect] = []
        /// The software keyboard's frame while it shows, nil when down.
        var keyboard: CGRect? = nil
    }

    /// The keep-outs: the camera and its box (or the Duo's inner camera), the Dynamic Island, the fold, the
    /// home indicator's band, the top safe-area band, the four corner curves where the side insets are both
    /// present (a phone on its side), and the keyboard while it shows.
    static func keepOuts(screen: CGSize, insets: Insets, camera: [CGRect] = [], island: CGRect? = nil,
                         fold: CGRect? = nil, keyboard: CGRect? = nil) -> [CGRect] {
        var rects: [CGRect] = []
        func add(_ r: CGRect) {
            guard r.width > 0, r.height > 0, r.minX.isFinite, r.minY.isFinite, r.maxX.isFinite, r.maxY.isFinite else { return }
            rects.append(r)
        }
        camera.forEach(add)
        if let island { add(island) }
        if let fold { add(fold) }
        if insets.top > 0 { add(CGRect(x: 0, y: 0, width: screen.width, height: insets.top)) }
        if insets.bottom > 0 { add(CGRect(x: 0, y: screen.height - insets.bottom, width: screen.width, height: insets.bottom)) }
        if insets.left > 0, insets.right > 0 {
            let c = min(insets.left, insets.right)
            add(CGRect(x: 0, y: 0, width: c, height: c))
            add(CGRect(x: screen.width - c, y: 0, width: c, height: c))
            add(CGRect(x: 0, y: screen.height - c, width: c, height: c))
            add(CGRect(x: screen.width - c, y: screen.height - c, width: c, height: c))
        }
        if let keyboard { add(keyboard) }
        return rects
    }

    /// The fold's band down the middle of the Duo's inner display, as the mockup draws it (40 pt): the screen's
    /// longer side, whichever way round it is held.
    static func foldBand(screen: CGSize, band: CGFloat = 40) -> CGRect {
        screen.width > screen.height
            ? CGRect(x: screen.width / 2 - band / 2, y: 0, width: band, height: screen.height)
            : CGRect(x: 0, y: screen.height / 2 - band / 2, width: screen.width, height: band)
    }

    // MARK: Bounds, safe places and snapping

    /// Where a target's centre may be: `margin` from each screen edge, and `margin` above the keyboard while it
    /// shows (so the target's outer side stays 10 pt above it).
    struct Bounds: Equatable {
        var left: CGFloat
        var right: CGFloat
        var top: CGFloat
        var bottom: CGFloat

        var width: CGFloat { max(0, right - left) }
        var height: CGFloat { max(0, bottom - top) }

        func clamped(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, left), right), y: min(max(p.y, top), bottom))
        }

        func contains(_ p: CGPoint, tolerance: CGFloat = 0.001) -> Bool {
            p.x >= left - tolerance && p.x <= right + tolerance && p.y >= top - tolerance && p.y <= bottom + tolerance
        }
    }

    /// The centre bounds for a field.
    static func bounds(_ field: Field) -> Bounds {
        let top = margin
        var bottom = field.screen.height - margin
        if let keyboard = field.keyboard, keyboard.minY > 0 { bottom = min(bottom, keyboard.minY - margin) }
        if bottom < top { bottom = top }
        let right = max(margin, field.screen.width - margin)
        return Bounds(left: margin, right: right, top: top, bottom: bottom)
    }

    /// The target's rectangle around a centre.
    static func rect(at center: CGPoint) -> CGRect {
        CGRect(x: center.x - half, y: center.y - half, width: target, height: target)
    }

    /// Strict overlap: sharing an edge is clear of it (the mockup's `intersects`).
    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// Whether a centre keeps its 44 × 44 target inside `bounds` and clear of every keep-out.
    static func isSafe(_ center: CGPoint, in bounds: Bounds, avoiding keepOuts: [CGRect]) -> Bool {
        guard bounds.contains(center) else { return false }
        let r = rect(at: center)
        return !keepOuts.contains { overlaps(r, $0) }
    }

    /// The safe centre nearest `point`: `point` clamped when it is safe, else pushed clear of the keep-outs it
    /// overlaps — sideways, up or down, or diagonally — to the nearest one that is safe. The clamped point
    /// when nothing is safe.
    static func nearestSafe(_ point: CGPoint, in bounds: Bounds, avoiding keepOuts: [CGRect]) -> CGPoint {
        let p = bounds.clamped(point)
        if isSafe(p, in: bounds, avoiding: keepOuts) { return p }
        var candidates: [CGPoint] = [p]
        for z in keepOuts {
            candidates += [CGPoint(x: z.minX - half, y: p.y), CGPoint(x: z.maxX + half, y: p.y),
                           CGPoint(x: p.x, y: z.minY - half), CGPoint(x: p.x, y: z.maxY + half),
                           CGPoint(x: z.minX - half, y: z.minY - half), CGPoint(x: z.maxX + half, y: z.minY - half),
                           CGPoint(x: z.minX - half, y: z.maxY + half), CGPoint(x: z.maxX + half, y: z.maxY + half)]
        }
        candidates += [CGPoint(x: bounds.left, y: bounds.top), CGPoint(x: bounds.right, y: bounds.top),
                       CGPoint(x: bounds.left, y: bounds.bottom), CGPoint(x: bounds.right, y: bounds.bottom)]
        var best: CGPoint? = nil
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for raw in candidates {
            let c = bounds.clamped(raw)
            guard isSafe(c, in: bounds, avoiding: keepOuts) else { continue }
            let d = distance(c, p)
            if d < bestDistance { best = c; bestDistance = d }
        }
        return best ?? p
    }

    /// The centre a place names on its edge, before keeping clear of anything.
    static func center(for place: Place, in bounds: Bounds) -> CGPoint {
        let f = CGFloat(place.kept.fraction)
        switch place.edge {
        case .left: return CGPoint(x: bounds.left, y: bounds.top + bounds.height * f)
        case .right: return CGPoint(x: bounds.right, y: bounds.top + bounds.height * f)
        case .top: return CGPoint(x: bounds.left + bounds.width * f, y: bounds.top)
        case .bottom: return CGPoint(x: bounds.left + bounds.width * f, y: bounds.bottom)
        }
    }

    /// The safe centre nearest a place's on its own edge: when a keep-out stands on that edge at the place
    /// (the camera at the cover's top corner, the fold), it slides along the edge past it rather than leaving
    /// the edge; only when nothing on the edge is safe is the nearest safe place off it used.
    static func safeOnEdge(_ place: Place, in bounds: Bounds, avoiding keepOuts: [CGRect]) -> CGPoint {
        let kept = place.kept
        let wanted = center(for: kept, in: bounds)
        if isSafe(wanted, in: bounds, avoiding: keepOuts) { return wanted }
        let vertical = kept.edge.isVertical
        let fixed = vertical ? wanted.x : wanted.y
        let low = vertical ? bounds.top : bounds.left
        let high = vertical ? bounds.bottom : bounds.right
        let at = vertical ? wanted.y : wanted.x
        var candidates: [CGFloat] = [at, low, high]
        for z in keepOuts {
            if vertical {
                guard z.minX - half < fixed, z.maxX + half > fixed else { continue }
                candidates += [z.minY - half, z.maxY + half]
            } else {
                guard z.minY - half < fixed, z.maxY + half > fixed else { continue }
                candidates += [z.minX - half, z.maxX + half]
            }
        }
        var best: CGPoint? = nil
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for raw in candidates {
            let v = min(max(raw, low), high)
            let c = vertical ? CGPoint(x: fixed, y: v) : CGPoint(x: v, y: fixed)
            guard isSafe(c, in: bounds, avoiding: keepOuts) else { continue }
            let d = abs(v - at)
            if d < bestDistance { best = c; bestDistance = d }
        }
        return best ?? nearestSafe(wanted, in: bounds, avoiding: keepOuts)
    }

    /// The tab's place and centre for a field: the remembered place (or the default), moved clear of the
    /// keep-outs and the keyboard. Upright with no remembered place and a black bar under the picture at least
    /// `lowerBarGap` tall, it rests there, `lowerBarOffset` below the picture's bottom edge, beside the thumb.
    static func placement(stored: Place?, field: Field, portrait: Bool) -> (edge: Edge, center: CGPoint, place: Place) {
        // The place is worked out as if the keyboard were down (the whole screen), then only clamped above the
        // keyboard while it shows: the keyboard moves the tab just clear of itself, and hiding it returns the tab
        // to its own place.
        var plain = field
        plain.keyboard = nil
        let full = bounds(plain)
        let b = bounds(field)
        let edge = stored?.kept.edge ?? defaultPlace.edge
        if let stored {
            let place = stored.kept
            let wanted = center(for: place, in: full)
            let kept = CGPoint(x: wanted.x, y: min(max(wanted.y, b.top), b.bottom))
            let adjusted = Place(edge: place.edge, fraction: fraction(of: kept, on: place.edge, in: b)).kept
            return (place.edge, safeOnEdge(adjusted, in: b, avoiding: field.keepOuts), place)
        }
        let wanted = center(for: defaultPlace, in: full)
        var target = wanted
        if portrait, defaultPlace.edge.isVertical, field.picture.width > 0, field.picture.height > 0 {
            let roomBottom = field.screen.height - field.insets.bottom
            if roomBottom - field.picture.maxY >= lowerBarGap {
                target.y = field.picture.maxY + lowerBarOffset
            }
        }
        target.y = min(max(target.y, b.top), b.bottom)
        let place = Place(edge: edge, fraction: fraction(of: target, on: edge, in: b)).kept
        return (edge, safeOnEdge(place, in: b, avoiding: field.keepOuts), place)
    }

    /// How far along `edge` the point `p` sits in `bounds`: the inverse of `center(for:in:)`.
    private static func fraction(of p: CGPoint, on edge: Edge, in bounds: Bounds) -> Double {
        switch edge {
        case .left, .right: return Double((p.y - bounds.top) / max(1, bounds.height))
        case .top, .bottom: return Double((p.x - bounds.left) / max(1, bounds.width))
        }
    }

    /// Where a drag let go at `drop` (already in the screen's points) snaps: the nearest edge by its distance
    /// from the centre bounds, and how far along it the drop was, within the kept range. Ties keep the
    /// order left, right, top, bottom.
    static func snap(_ drop: CGPoint, in bounds: Bounds) -> Place {
        let p = bounds.clamped(drop)
        let distances: [(Edge, CGFloat)] = [(.left, p.x - bounds.left), (.right, bounds.right - p.x),
                                            (.top, p.y - bounds.top), (.bottom, bounds.bottom - p.y)]
        var edge = Edge.left
        var least = CGFloat.greatestFiniteMagnitude
        for (e, d) in distances where d < least {
            edge = e
            least = d
        }
        let f: Double
        switch edge {
        case .left, .right: f = Double((p.y - bounds.top) / max(1, bounds.height))
        case .top, .bottom: f = Double((p.x - bounds.left) / max(1, bounds.width))
        }
        return Place(edge: edge, fraction: min(max(f, minFraction), maxFraction))
    }

    // MARK: A touch on the tab: tap, or drag past 8 pt

    /// One finger on the tab, from its landing. Under `dragTravel` of travel at its lift it is a tap; from
    /// `dragTravel` on it is a drag: the tab follows the finger from where it started, kept safe, and at the
    /// lift its drop point (the finger's place, clamped) snaps to the nearest edge.
    struct Drag: Equatable {
        let start: CGPoint
        let startCenter: CGPoint
        private(set) var point: CGPoint
        private(set) var dragging = false
        /// The finger's place clamped to the bounds, the drop the snap is taken from.
        private(set) var drop: CGPoint

        init(start: CGPoint, startCenter: CGPoint, bounds: Bounds) {
            self.start = start
            self.startCenter = startCenter
            self.point = startCenter
            self.drop = bounds.clamped(start)
        }

        /// The finger moved to `to`. Returns the centre the tab is drawn at (its starting centre until the
        /// travel reaches `dragTravel`).
        mutating func move(to: CGPoint, bounds: Bounds, avoiding keepOuts: [CGRect]) -> CGPoint {
            if !dragging, hypot(to.x - start.x, to.y - start.y) >= dragTravel { dragging = true }
            guard dragging else { return startCenter }
            let raw = CGPoint(x: startCenter.x + to.x - start.x, y: startCenter.y + to.y - start.y)
            drop = bounds.clamped(raw)
            point = nearestSafe(raw, in: bounds, avoiding: keepOuts)
            return point
        }

        /// The place it snaps to at the lift, or nil when what ended is a tap.
        func snapped(in bounds: Bounds) -> Place? {
            dragging ? EdgeTab.snap(drop, in: bounds) : nil
        }
    }

    // MARK: Who owns a touch

    /// What a touch landing at a point belongs to. Decided at the landing and never again: a touch that began
    /// on the Mac's picture goes on to the Mac even when it passes over the tab.
    enum Hit: Equatable {
        /// The tab: a tap opens or closes its menu, a drag moves it.
        case tab
        /// The menu: one of its rows.
        case menu
        /// The Screens panel: a row or its close button.
        case panel
        /// The transparent shield over the picture while the menu or the panel is open: dismisses it, and
        /// never reaches the Mac.
        case shield
        /// The Mac's picture.
        case mac
    }

    /// What a touch landing at `point` belongs to. `tab`, `menu` and `panel` are the frames on screen now
    /// (`menu`/`panel` nil while not shown); `shield` is true while either is open. A point in none of them
    /// while a menu or panel is open is the shield's; with neither open, it is the Mac's.
    static func hit(_ point: CGPoint, tab: CGRect, menu: CGRect? = nil, panel: CGRect? = nil, shield: Bool = false) -> Hit {
        if let panel, panel.contains(point) { return .panel }
        if let menu, menu.contains(point) { return .menu }
        if tab.contains(point) { return .tab }
        return shield ? .shield : .mac
    }

    /// A touch that began on the Mac's picture (at `landing`) and has since moved to `current` still belongs to
    /// the Mac: ownership is fixed at the landing.
    static func hit(landedAt landing: CGPoint, movedTo current: CGPoint, tab: CGRect, menu: CGRect? = nil,
                    panel: CGRect? = nil, shield: Bool = false) -> Hit {
        _ = current
        return hit(landing, tab: tab, menu: menu, panel: panel, shield: shield)
    }

    /// The lands the swipe in from the left edge must let go at once: a touch whose landing is inside the tab,
    /// its menu or the Screens panel is theirs, so the swipe in fails at its landing and never waits for it.
    static func claims(_ point: CGPoint, tab: CGRect, menu: CGRect? = nil, panel: CGRect? = nil) -> Bool {
        if tab.contains(point) { return true }
        if let menu, menu.contains(point) { return true }
        if let panel, panel.contains(point) { return true }
        return false
    }

    /// Whether the fill has faded: no menu or panel open, no finger on the tab, and `restingFor` seconds since
    /// the last touch (or the screen appeared).
    static func idles(open: Bool, panelOpen: Bool, dragging: Bool, restingFor: Double) -> Bool {
        !open && !panelOpen && !dragging && restingFor >= idleDelay
    }

    // MARK: The menu and the panel beside the thumb

    /// The menu's arrangement: the four rows in one column, two columns, or four across as a tray.
    enum MenuVariant: String, Equatable {
        case list, compact, tray
    }

    /// The menu as placed: its variant and frame.
    struct MenuChoice: Equatable {
        var variant: MenuVariant
        var frame: CGRect
    }

    /// Where the menu and the panel may go: the screen inside its safe area and edge inset, and above the
    /// keyboard while it shows. With a `tabCenter`, the side of the fold it is on (the mockup keeps both the
    /// menu and the pane on the tab's side of the crease).
    static func area(_ field: Field, tabCenter: CGPoint? = nil) -> CGRect {
        let side = field.insets.left > 0 && field.insets.right > 0 ? max(field.insets.left, field.insets.right) : 0
        var top = field.insets.top + menuInset
        let floor = min(field.keyboard?.minY ?? field.screen.height, field.screen.height - field.insets.bottom)
        var bottom = max(top, floor - menuInset)
        var left = side + menuInset
        var right = max(left, field.screen.width - side - menuInset)
        if let tabCenter {
            for z in field.keepOuts {
                if z.minY <= 0, z.maxY >= field.screen.height {
                    if tabCenter.x > z.maxX { left = max(left, z.maxX + menuGap) }
                    if tabCenter.x < z.minX { right = min(right, z.minX - menuGap) }
                } else if z.minX <= 0, z.maxX >= field.screen.width {
                    if tabCenter.y > z.maxY { top = max(top, z.maxY + menuGap) }
                    if tabCenter.y < z.minY { bottom = min(bottom, z.minY - menuGap) }
                }
            }
        }
        return CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
    }

    private static func clampFrame(_ frame: CGRect, in area: CGRect) -> CGRect {
        let x = min(max(frame.minX, area.minX), max(area.minX, area.maxX - frame.width))
        let y = min(max(frame.minY, area.minY), max(area.minY, area.maxY - frame.height))
        return CGRect(x: x, y: y, width: frame.width, height: frame.height)
    }

    /// Where the menu goes: beside the tab on the side of its edge (right edge → its left, left → its right,
    /// top → below, bottom → above), then around its other sides and in the corners, always inside `area` and
    /// clear of the tab and every keep-out. The first variant that fits and is clear wins; the mockup's order
    /// tries the one-column list first, or the compact two-column one when the room is under `compactUnder` tall.
    /// `sizes`: each variant's measured size.
    static func menu(tabCenter: CGPoint, edge: Edge, field: Field, sizes: [MenuVariant: CGSize]) -> MenuChoice? {
        let a = area(field, tabCenter: tabCenter)
        guard a.width > 0, a.height > 0 else { return nil }
        let anchor = rect(at: tabCenter)
        let gap = menuGap
        let order: [MenuVariant] = a.height < compactUnder ? [.compact, .list, .tray] : [.list, .compact, .tray]
        var fallback: MenuChoice? = nil
        for variant in order {
            guard let given = sizes[variant], given.width > 0, given.height > 0 else { continue }
            let size = CGSize(width: variant == .tray ? min(given.width, min(trayWidest, a.width)) : given.width,
                              height: variant == .tray ? min(given.height, a.height) : given.height)
            guard size.width <= a.width, size.height <= a.height else { continue }
            let w = size.width, h = size.height
            let around: [Edge: CGPoint] = [
                .right: CGPoint(x: tabCenter.x - half - gap - w, y: tabCenter.y - h / 2),
                .left: CGPoint(x: tabCenter.x + half + gap, y: tabCenter.y - h / 2),
                .top: CGPoint(x: tabCenter.x - w / 2, y: tabCenter.y + half + gap),
                .bottom: CGPoint(x: tabCenter.x - w / 2, y: tabCenter.y - half - gap - h),
            ]
            var origins: [CGPoint] = [around[edge] ?? around[.right]!, around[.right]!, around[.left]!, around[.top]!, around[.bottom]!]
            origins += [CGPoint(x: a.midX - w / 2, y: a.minY), CGPoint(x: a.midX - w / 2, y: a.maxY - h),
                        CGPoint(x: a.minX, y: a.minY), CGPoint(x: a.maxX - w, y: a.minY),
                        CGPoint(x: a.minX, y: a.maxY - h), CGPoint(x: a.maxX - w, y: a.maxY - h)]
            for z in field.keepOuts {
                origins += [CGPoint(x: tabCenter.x - w / 2, y: z.maxY + 2), CGPoint(x: a.minX, y: z.maxY + 2),
                            CGPoint(x: a.maxX - w, y: z.maxY + 2)]
            }
            for origin in origins {
                let frame = clampFrame(CGRect(origin: origin, size: size), in: a)
                guard !overlaps(frame, anchor) else {
                    if fallback == nil { fallback = MenuChoice(variant: variant, frame: frame) }
                    continue
                }
                guard !field.keepOuts.contains(where: { overlaps(frame, $0) }) else { continue }
                return MenuChoice(variant: variant, frame: frame)
            }
        }
        return fallback
    }

    /// Where the Screens panel goes: centred in `area`, clear of the keep-outs; when the place it would take
    /// meets one (the island, a camera, the fold), just below it when there is room, else just above it.
    static func panel(field: Field, size: CGSize, tabCenter: CGPoint? = nil) -> CGRect {
        let a = area(field, tabCenter: tabCenter)
        guard a.width > 0, a.height > 0 else { return .zero }
        let w = min(panelWidth, a.width)
        let h = min(max(panelLeastHeight, size.height), a.height)
        let frame = clampFrame(CGRect(x: a.midX - w / 2, y: a.midY - h / 2, width: w, height: h), in: a)
        func clear(_ r: CGRect) -> Bool { !field.keepOuts.contains { overlaps(r, $0) } }
        if clear(frame) { return frame }
        for z in field.keepOuts {
            let below = CGRect(x: frame.minX, y: z.maxY + 5, width: w, height: h)
            if below.maxY <= a.maxY + 0.001, clear(below) { return below }
            let above = CGRect(x: frame.minX, y: z.minY - 5 - h, width: w, height: h)
            if above.minY >= a.minY - 0.001, clear(above) { return above }
        }
        return frame
    }

    // MARK: Screens

    /// One row of the Screens panel: the Desktop's stops, or the Mac's one display.
    struct ScreenRow: Equatable, Identifiable {
        /// The stop's number, 1…n; 0 for the one display when the Mac does not list stops.
        var id: Int
        var title: String
        var symbol: String
        var isVirtual: Bool
        var isCurrent: Bool
    }

    /// What the Screens panel shows: the rows to list, and whether the Mac has one display alone (so the panel
    /// says so plainly instead of a list of one that looks like a choice). With one display the single row offers
    /// the Desktop itself: ticked while it streams, and "Show" while a window streams, to come back to it.
    struct Screens: Equatable {
        var rows: [ScreenRow]
        var single: Bool

        /// The words above the one row, and what VoiceOver reads, when the Mac has one display; nil otherwise.
        var note: String? { single ? String(localized: "This Mac has one display.") : nil }
    }

    /// What the Screens panel lists, in the Mac's stop order: each display by its name (or "Desktop N"), the
    /// Virtual Desktop as itself, and the shown one marked. With one stop or none listed, the Mac has one display:
    /// `single` is true with the note saying so, and its one Desktop row is ticked only while the Desktop streams
    /// (`desktopStreams`); tapping it brings the Desktop back from a window.
    static func screens(displays: Int?, current: Int?, names: [String]?, virtual: Int?, desktopStreams: Bool) -> Screens {
        guard let displays, displays > 1, let current, (1...displays).contains(current) else {
            return Screens(rows: [ScreenRow(id: 0, title: String(localized: "Desktop"), symbol: "desktopcomputer",
                                            isVirtual: false, isCurrent: desktopStreams)],
                           single: true)
        }
        let named = names?.count == displays ? names : nil
        let rows = (1...displays).map { i -> ScreenRow in
            let isVirtual = i == virtual
            let given = named?[i - 1].trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title: String
            if isVirtual { title = String(localized: "Virtual Desktop") }
            else if !given.isEmpty { title = given }
            else { title = String(localized: "Desktop \(i)") }
            return ScreenRow(id: i, title: title, symbol: isVirtual ? "rectangle.dashed" : "desktopcomputer",
                             isVirtual: isVirtual, isCurrent: i == current)
        }
        return Screens(rows: rows, single: false)
    }

    /// The rows alone, with the Desktop counted as streaming (the older callers and the check).
    static func screenRows(displays: Int?, current: Int?, names: [String]?, virtual: Int?) -> [ScreenRow] {
        screens(displays: displays, current: current, names: names, virtual: virtual, desktopStreams: true).rows
    }

    /// The stop to head for after the Mac's list of stops changed under a switch (a display came or went): the same
    /// display by its name in the new list, its new number; nil when it is gone (or had no name to know it by),
    /// so the switch stops and the Mac's own fallback is the picture. `names` and `count` are the new list's.
    static func retarget(name: String?, names: [String]?, count: Int?) -> Int? {
        guard let name, !name.isEmpty, let names, let count, count >= 1, names.count == count else { return nil }
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = names.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == wanted }) else { return nil }
        return index + 1
    }

    /// One step of switching the Desktop to the stop tapped (kind 47): bring the Desktop itself up, step to the
    /// next stop, or ask for the Virtual Desktop by name (a Mac that takes it, `desktopByName`).
    enum DisplayStep: Equatable {
        case showDesktop
        case next
        case virtualDesktop
    }

    /// The steps that take the Desktop from the stop shown to `target`: none when it shows there already; the
    /// Virtual Desktop by name in one ask when the Mac takes a name; else the Desktop when a window streams and
    /// as many next steps as the stops between. Without a known current stop, just the Desktop.
    static func displaySteps(current: Int?, target: Int, count: Int, virtual: Int?, byName: Bool,
                             desktopStreams: Bool) -> [DisplayStep] {
        guard count >= 1, (1...count).contains(target) else { return [] }
        if let virtual, target == virtual, byName { return [.virtualDesktop] }
        var steps: [DisplayStep] = []
        if !desktopStreams { steps.append(.showDesktop) }
        if let current, (1...count).contains(current) {
            let n = (target - current + count) % count
            if n > 0 { steps += Array(repeating: .next, count: n) }
        }
        return steps
    }
}