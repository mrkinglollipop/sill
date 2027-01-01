import SwiftUI
import UIKit

/// What one row of the Edge tab's menu does: the four actions, in the mockup's order.
enum EdgeTabCommand: String, CaseIterable, Equatable {
    case keyboard, apps, screens, settings

    /// The row's words, the mockup's: Keyboard, Apps, Screens, Settings.
    var title: String {
        switch self {
        case .keyboard: return String(localized: "Keyboard")
        case .apps: return String(localized: "Apps")
        case .screens: return String(localized: "Screens")
        case .settings: return String(localized: "Settings")
        }
    }

    /// The SF Symbol that draws the mockup's line glyph.
    var symbol: String {
        switch self {
        case .keyboard: return "keyboard"
        case .apps: return "square.grid.2x2"
        case .screens: return "display"
        case .settings: return "gearshape"
        }
    }

    /// What VoiceOver, Voice Control and a hold say it does.
    var hint: String {
        switch self {
        case .keyboard: return String(localized: "Shows or hides the keyboard.")
        case .apps: return String(localized: "Opens the app list.")
        case .screens: return String(localized: "Lists the Mac’s displays and switches to the one tapped.")
        case .settings: return String(localized: "Opens Settings.")
        }
    }
}

/// Puts full screen's Edge menu and Screens panel away when the controls show (the swipe in, a shake, the
/// pointer, VoiceOver) or when the drawer or Settings opens over the picture. One modifier on the stream screen,
/// so its body stays quick to type-check.
struct EdgeTabReset: ViewModifier {
    @Binding var menuOpen: Bool
    @Binding var panelOpen: Bool
    let chrome: ChromeLevel
    let drawerOpen: Bool
    let settingsOpen: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: chrome) { _, level in if level == .shown { close() } }
            .onChange(of: drawerOpen) { _, open in if open { close() } }
            .onChange(of: settingsOpen) { _, open in if open { close() } }
    }

    private func close() {
        menuOpen = false
        panelOpen = false
    }
}

/// The tab's 44 pt touch target as a real UIView over the picture: UIKit's hit test gives it the touch at its
/// landing (never the stream's input view), so a touch on the tab belongs to the tab from its first moment. Its
/// taps, drags and pointer hover go straight to EdgeTabLayer; it is the accessible button too ("Sill controls",
/// its value the edge or "Menu open", activation toggles the menu, and actions to show all controls and move to
/// each edge for VoiceOver and Switch Control; Voice Control finds it by that name).
struct EdgeTabTouchArea: UIViewRepresentable {
    var origin: CGPoint
    var edge: EdgeTab.Edge
    var open: Bool
    var onBegan: (CGPoint) -> Void
    var onMoved: (CGPoint) -> Void
    var onEnded: () -> Void
    var onCancelled: () -> Void
    var onHover: (Bool) -> Void
    var onActivate: () -> Void
    var onShowControls: () -> Void
    var onMove: (EdgeTab.Edge) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isMultipleTouchEnabled = false
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.origin = origin
        view.onBegan = onBegan
        view.onMoved = onMoved
        view.onEnded = onEnded
        view.onCancelled = onCancelled
        view.onHover = onHover
        view.onActivate = onActivate
        view.onShowControls = onShowControls
        view.onMove = onMove
        view.accessibilityIdentifier = "SillEdgeTab"
        view.accessibilityLabel = String(localized: "Sill controls")
        view.accessibilityValue = open ? String(localized: "Menu open") : String(localized: "At the \(edge.rawValue) edge")
        view.accessibilityHint = String(localized: "Opens Keyboard, Apps, Screens and Settings.")
        view.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: String(localized: "Show All Controls")) { [weak view] _ in
                view?.onShowControls()
                return true
            },
            UIAccessibilityCustomAction(name: String(localized: "Move to Left Edge")) { [weak view] _ in
                view?.onMove(.left)
                return true
            },
            UIAccessibilityCustomAction(name: String(localized: "Move to Right Edge")) { [weak view] _ in
                view?.onMove(.right)
                return true
            },
            UIAccessibilityCustomAction(name: String(localized: "Move to Top Edge")) { [weak view] _ in
                view?.onMove(.top)
                return true
            },
            UIAccessibilityCustomAction(name: String(localized: "Move to Bottom Edge")) { [weak view] _ in
                view?.onMove(.bottom)
                return true
            },
        ]
    }

    final class TouchView: UIView {
        var origin = CGPoint.zero
        var onBegan: (CGPoint) -> Void = { _ in }
        var onMoved: (CGPoint) -> Void = { _ in }
        var onEnded: () -> Void = {}
        var onCancelled: () -> Void = {}
        var onHover: (Bool) -> Void = { _ in }
        var onActivate: () -> Void = {}
        var onShowControls: () -> Void = {}
        var onMove: (EdgeTab.Edge) -> Void = { _ in }

        private func local(_ touch: UITouch) -> CGPoint {
            let p = touch.location(in: nil)
            return CGPoint(x: p.x - origin.x, y: p.y - origin.y)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onBegan(local(touch))
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            onMoved(local(touch))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            onEnded()
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            onCancelled()
        }

        override func accessibilityActivate() -> Bool {
            onActivate()
            return true
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard gestureRecognizers?.contains(where: { $0 is UIHoverGestureRecognizer }) != true else { return }
            addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
        }

        @objc private func hovered(_ gesture: UIHoverGestureRecognizer) {
            switch gesture.state {
            case .began, .changed: onHover(true)
            case .ended, .cancelled, .failed: onHover(false)
            default: break
            }
        }
    }
}

/// The places on the window that belong to the Edge tab, its menu or its Screens panel: the swipe in from the
/// left edge (RevealEdgePan) lets a touch landing inside one of them go at once, so a tab resting on the left
/// edge never holds a touch that is the tab's, and the left-edge swipe still works beside it. Main thread.
final class EdgeTabClaims {
    private var rects: [CGRect] = []

    func set(_ rects: [CGRect]) { self.rects = rects }

    func contains(_ point: CGPoint) -> Bool { rects.contains { $0.contains(point) } }

    /// The frames claimed now (the tab, and its menu or panel while one is open), in the window's space: for the
    /// touch rig and DEBUG.
    var frames: [CGRect] { rects }
}

/// Full screen's Edge tab on the picture (the approved "Edge" design): a small tab at the screen's edge, its
/// menu beside the thumb, the Screens panel, the 3.5 s idle fade, drag past 8 pt with a snap to the nearest safe
/// edge, and the place remembered per layout. The rules are EdgeTabPolicy.swift's; StreamScreen owns which
/// action each menu row runs.
struct EdgeTabLayer: View {
    static let space = "SillEdgeTab"

    let field: EdgeTab.Field
    let layoutKey: String
    let portrait: Bool
    @Binding var menuOpen: Bool
    @Binding var panelOpen: Bool
    let screens: EdgeTab.Screens
    let onCommand: (EdgeTabCommand) -> Void
    let onScreen: (Int) -> Void
    let onShowControls: () -> Void
    let claims: EdgeTabClaims

    @ObservedObject private var keyboard = KeyboardFrameMonitor.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var stored: EdgeTab.Place? = nil
    @State private var drag: EdgeTab.Drag? = nil
    @State private var dragCenter: CGPoint? = nil
    @State private var hovering = false
    @State private var idle = false
    @State private var idleTick = 0

    init(field: EdgeTab.Field, layoutKey: String, portrait: Bool, menuOpen: Binding<Bool>, panelOpen: Binding<Bool>,
         screens: EdgeTab.Screens, onCommand: @escaping (EdgeTabCommand) -> Void,
         onScreen: @escaping (Int) -> Void, onShowControls: @escaping () -> Void, claims: EdgeTabClaims) {
        self.field = field
        self.layoutKey = layoutKey
        self.portrait = portrait
        self._menuOpen = menuOpen
        self._panelOpen = panelOpen
        self.screens = screens
        self.onCommand = onCommand
        self.onScreen = onScreen
        self.onShowControls = onShowControls
        self.claims = claims
        var raw = UserDefaults.standard.string(forKey: EdgeTab.storeKey(layoutKey))
        #if DEBUG
        if let forced = UserDefaults.standard.string(forKey: "SillEdgePlace") { raw = forced }
        #endif
        _stored = State(initialValue: raw.flatMap(EdgeTab.Place.init(encoded:)))
    }

    private var animation: Animation? { reduceMotion ? nil : .easeOut(duration: EdgeTab.menuSeconds) }
    private var menuOpenNow: Bool { menuOpen && !panelOpen }
    private var overlayOpen: Bool { menuOpen || panelOpen }

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let f = fieldWithKeyboard(field, origin: origin)
            let bounds = EdgeTab.bounds(f)
            let placed = EdgeTab.placement(stored: stored, field: f, portrait: portrait)
            let center = dragCenter ?? placed.center
            let edge = placed.edge
            let tabRect = EdgeTab.rect(at: center)
            let menu = menuOpenNow ? EdgeTab.menu(tabCenter: center, edge: edge, field: f, sizes: menuSizes) : nil
            let panel = panelOpen ? EdgeTab.panel(field: f, size: CGSize(width: EdgeTab.panelWidth, height: panelHeight), tabCenter: center) : nil
            let visible = [tabRect, menu?.frame, panel].compactMap { $0 }
            let globalClaims = visible.map { $0.offsetBy(dx: origin.x, dy: origin.y) }
            ZStack(alignment: .topLeading) {
                if overlayOpen {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { dismiss() }
                        .accessibilityHidden(true)
                }
                trigger(center: center, edge: edge, bounds: bounds, keepOuts: f.keepOuts, origin: origin)
                if let menu {
                    EdgeTabMenu(variant: menu.variant, reduceTransparency: reduceTransparency, onPick: pick)
                        .frame(width: menu.frame.width, height: menu.frame.height)
                        .position(x: menu.frame.midX, y: menu.frame.midY)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
                if let panel {
                    EdgeTabScreensPanel(screens: screens, reduceTransparency: reduceTransparency,
                                        onPick: { id in screenTapped(id) }, onClose: { dismiss() })
                        .frame(width: panel.width, height: panel.height)
                        .position(x: panel.midX, y: panel.midY)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .onChange(of: globalClaims, initial: true) { _, rects in claims.set(rects) }
            .onDisappear { claims.set([]) }
            .task(id: IdleKey(tick: idleTick, open: menuOpen, panelOpen: panelOpen, touching: drag != nil)) {
                await idleTask()
            }
            .onChange(of: menuOpen) { _, open in if open { wake() } }
            .onChange(of: panelOpen) { _, open in if open { wake() } }
        }
        .coordinateSpace(name: Self.space)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { if overlayOpen { dismiss() } }
    }

    // MARK: The idle fill

    private struct IdleKey: Equatable {
        var tick: Int
        var open: Bool
        var panelOpen: Bool
        /// A finger is on the tab (at rest or dragging): the fill stays at full strength.
        var touching: Bool
    }

    /// Wake the tab: the fill back at its full strength and the 3.5 s rest started again.
    private func wake() {
        idle = false
        idleTick &+= 1
    }

    private func idleTask() async {
        if menuOpen || panelOpen || drag != nil {
            if idle { idle = false }
            return
        }
        if idle { idle = false }
        do {
            try await Task.sleep(nanoseconds: UInt64(EdgeTab.idleDelay * 1_000_000_000))
        } catch {
            return
        }
        guard !Task.isCancelled, !menuOpen, !panelOpen, drag == nil else { return }
        idle = true
    }

    // MARK: The tab and its gesture

    /// The tab's 44 pt target: its cap drawn in SwiftUI, and over it a real UIKit view (EdgeTabTouchArea) that owns
    /// the touch from its landing, so a touch on the tab never reaches the stream's input view, and its tap, drag
    /// and hover follow EdgeTab.Drag's rules.
    private func trigger(center: CGPoint, edge: EdgeTab.Edge, bounds: EdgeTab.Bounds, keepOuts: [CGRect], origin: CGPoint) -> some View {
        let pressing = drag != nil && !(drag?.dragging ?? false)
        let alignment: Alignment = switch edge {
        case .left: .leading
        case .right: .trailing
        case .top: .top
        case .bottom: .bottom
        }
        return ZStack {
            ZStack(alignment: alignment) {
                EdgeTabCap(edge: edge, open: overlayOpen, idle: idle, hovering: hovering,
                           reduceTransparency: reduceTransparency, reduceMotion: reduceMotion)
                    .scaleEffect(pressing ? 0.94 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: EdgeTab.pressSeconds), value: pressing)
            }
            .frame(width: EdgeTab.target, height: EdgeTab.target)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            EdgeTabTouchArea(origin: origin, edge: edge, open: overlayOpen,
                             onBegan: { p in beginTouch(at: p, center: center, bounds: bounds) },
                             onMoved: { p in moveTouch(to: p, center: center, bounds: bounds, keepOuts: keepOuts) },
                             onEnded: { endTouch(bounds: bounds) },
                             onCancelled: { cancelTouch() },
                             onHover: { hovering = $0 },
                             onActivate: { toggleMenu() },
                             onShowControls: { onShowControls() },
                             onMove: { move(to: $0) })
                .frame(width: EdgeTab.target, height: EdgeTab.target)
        }
        .frame(width: EdgeTab.target, height: EdgeTab.target)
        .position(x: center.x, y: center.y)
    }

    // The tab's touch, from the UIKit view: the same EdgeTab.Drag as a SwiftUI gesture would feed (tap under 8 pt,
    // drag past it, snap to the nearest safe edge at the lift).

    private func beginTouch(at point: CGPoint, center: CGPoint, bounds: EdgeTab.Bounds) {
        guard drag == nil else { return }
        drag = EdgeTab.Drag(start: point, startCenter: center, bounds: bounds)
        wake()
    }

    private func moveTouch(to point: CGPoint, center: CGPoint, bounds: EdgeTab.Bounds, keepOuts: [CGRect]) {
        if drag == nil { beginTouch(at: point, center: center, bounds: bounds) }
        guard var d = drag else { return }
        let moved = d.move(to: point, bounds: bounds, avoiding: keepOuts)
        if d.dragging {
            dragCenter = moved
            if overlayOpen { withAnimation(animation) { menuOpen = false; panelOpen = false } }
        }
        drag = d
    }

    private func endTouch(bounds: EdgeTab.Bounds) {
        let finished = drag
        drag = nil
        dragCenter = nil
        wake()
        if let finished, finished.dragging {
            if let place = finished.snapped(in: bounds) { save(place) }
        } else {
            toggleMenu()
        }
    }

    private func cancelTouch() {
        drag = nil
        dragCenter = nil
        wake()
    }

    private func toggleMenu() {
        wake()
        withAnimation(animation) {
            if overlayOpen {
                menuOpen = false
                panelOpen = false
            } else {
                menuOpen = true
            }
        }
    }

    private func dismiss() {
        wake()
        withAnimation(animation) {
            menuOpen = false
            panelOpen = false
        }
    }

    private func pick(_ command: EdgeTabCommand) {
        wake()
        if command == .screens {
            withAnimation(animation) {
                menuOpen = false
                panelOpen = true
            }
            return
        }
        withAnimation(animation) {
            menuOpen = false
            panelOpen = false
        }
        onCommand(command)
    }

    private func screenTapped(_ id: Int) {
        wake()
        withAnimation(animation) { panelOpen = false }
        onScreen(id)
    }

    private func save(_ place: EdgeTab.Place) {
        let kept = place.kept
        stored = kept
        UserDefaults.standard.set(kept.encoded, forKey: EdgeTab.storeKey(layoutKey))
        #if DEBUG
        print("edge tab: moved to \(kept.encoded)")
        #endif
    }

    private func move(to edge: EdgeTab.Edge) {
        let fraction = stored?.fraction ?? EdgeTab.defaultPlace.fraction
        save(EdgeTab.Place(edge: edge, fraction: fraction))
        wake()
    }

    // MARK: Measurements and the keyboard

    /// The field with the software keyboard, in this screen's points, added while it shows.
    private func fieldWithKeyboard(_ field: EdgeTab.Field, origin: CGPoint) -> EdgeTab.Field {
        var f = field
        f.keyboard = keyboardRect(origin: origin)
        return f
    }

    /// The software keyboard in this screen's points, nil when down or elsewhere (the harness's fake screen).
    private func keyboardRect(origin: CGPoint) -> CGRect? {
        guard let frame = keyboard.frame, frame.width > 0, frame.height > 0 else { return nil }
        let local = frame.offsetBy(dx: -origin.x, dy: -origin.y)
        let screen = CGRect(origin: .zero, size: field.screen)
        guard local.maxY > screen.midY, local.minY < screen.maxY else { return nil }
        return local
    }

    /// The Screens panel's height for its rows: the header (44), the note when the Mac has one display alone, each
    /// row (44) and its separator, with the mockup's padding. EdgeTab.panel caps it to the room above the keyboard.
    private var panelHeight: CGFloat {
        let rows = max(1, screens.rows.count)
        let note: CGFloat = screens.note == nil ? 0 : 36
        return 4 + 44 + note + CGFloat(rows) * 44 + CGFloat(max(0, rows - 1)) + 8
    }

    /// Each menu variant's measured size, from the labels' own width at their fonts (localised text included).
    private var menuSizes: [EdgeTab.MenuVariant: CGSize] {
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width
        }
        let pad = EdgeTab.menuPadding * 2
        let listRow = EdgeTabCommand.allCases.map { max(EdgeTab.rowHeight, 20 + EdgeTab.rowGap + width($0.title, 13) + EdgeTab.rowPadding * 2) }.max() ?? 100
        let list = CGSize(width: ceil(listRow) + pad, height: CGFloat(EdgeTabCommand.allCases.count) * EdgeTab.rowHeight + pad)
        let cell = EdgeTabCommand.allCases.map { max(EdgeTab.rowHeight, width($0.title, 11) + 8) }.max() ?? 60
        let compact = CGSize(width: ceil(cell) * 2 + pad, height: 2 * EdgeTab.rowHeight + pad)
        let trayCell = EdgeTabCommand.allCases.map { max(EdgeTab.rowHeight, max(24, width($0.title, 11) + 4)) }.max() ?? 60
        let tray = CGSize(width: min(EdgeTab.trayWidest, ceil(trayCell) * CGFloat(EdgeTabCommand.allCases.count) + pad), height: EdgeTab.trayHeight)
        return [.list: list, .compact: compact, .tray: tray]
    }
}

// MARK: - The cap: the see-through tab itself

/// The tab's cap: a short pill on a top or bottom edge, a tall one on a side, aligned to the screen's edge inside
/// the 44 pt target. The mockup's glass: rgba(17,25,41,.88) over a blur, the top and left edges catching light,
/// a soft shadow; idle, the fill fades to rgba(15,24,40,.61) over 200 ms while the glyph stays. Reduce
/// Transparency gives the solid #172237 (#263550 idle); Reduce Motion removes every animation.
struct EdgeTabCap: View {
    let edge: EdgeTab.Edge
    let open: Bool
    let idle: Bool
    let hovering: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool

    private var fill: Color {
        if hovering { return Color(hex: 0x1B324F).opacity(reduceTransparency ? 1 : 0.9) }
        // The mockup's fills: rgba(17,25,41,.88) at rest, rgba(15,24,40,.61) idle. A plain fill over the picture
        // (no material under it) so the idle state really fades towards the picture's own colour, as the mockup's
        // backdrop blur over the black bar does.
        return idle ? Color(hex: 0x0F1828).opacity(reduceTransparency ? 1 : 0.61)
                    : Color(hex: 0x111929).opacity(reduceTransparency ? 1 : 0.88)
    }
    private var solidFill: Color {
        if hovering { return Color(hex: 0x1B324F) }
        return idle ? Color(hex: 0x263550) : Color(hex: 0x172237)
    }
    private var border: Color {
        if hovering { return Color(hex: 0xECF3FF).opacity(0.52) }
        return idle ? Color(hex: 0xECF3FF).opacity(0.44) : Color(hex: 0xF4F7FF).opacity(0.35)
    }

    var body: some View {
        let size = edge.isVertical ? EdgeTab.sideCap : EdgeTab.cap
        let shape = EdgeTabCapShape(edge: edge)
        ZStack {
            shape.fill(reduceTransparency ? solidFill : fill)
            shape.stroke(border, lineWidth: 0.8)
            EdgeTabGlyph(open: open)
        }
        .frame(width: size.width, height: size.height)
        .compositingGroup()
        .shadow(color: Color(hex: 0x050915).opacity(0.44), radius: 14, x: 0, y: 3)
        .animation(reduceMotion ? nil : .easeOut(duration: EdgeTab.fadeSeconds), value: idle)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
    }
}

/// The cap's corner radii: square-ish against the screen's edge on a side (8 inside, 12 inside the other way),
/// the same 10 all round on a top or bottom edge.
struct EdgeTabCapShape: Shape {
    let edge: EdgeTab.Edge

    func path(in rect: CGRect) -> Path {
        switch edge {
        case .left:
            return UnevenRoundedRectangle(topLeadingRadius: EdgeTab.sideCapCorner, bottomLeadingRadius: EdgeTab.sideCapCorner,
                                          bottomTrailingRadius: EdgeTab.sideCapInnerCorner, topTrailingRadius: EdgeTab.sideCapInnerCorner,
                                          style: .continuous).path(in: rect)
        case .right:
            return UnevenRoundedRectangle(topLeadingRadius: EdgeTab.sideCapInnerCorner, bottomLeadingRadius: EdgeTab.sideCapInnerCorner,
                                          bottomTrailingRadius: EdgeTab.sideCapCorner, topTrailingRadius: EdgeTab.sideCapCorner,
                                          style: .continuous).path(in: rect)
        case .top, .bottom:
            return RoundedRectangle(cornerRadius: EdgeTab.capCorner, style: .continuous).path(in: rect)
        }
    }
}

/// The glyph in the tab: three dots at rest, the close cross while the menu or the Screens panel is open, drawn
/// from the mockup's own paths in a 24-unit box inside a 19 pt frame, with its small dark drop shadow. It stays
/// visible when the fill has faded.
struct EdgeTabGlyph: View {
    let open: Bool

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 24
            context.scaleBy(x: scale, y: scale)
            let ink = Color(hex: 0xF7F9FF)
            if open {
                var path = Path()
                path.move(to: CGPoint(x: 7, y: 7))
                path.addLine(to: CGPoint(x: 17, y: 17))
                path.move(to: CGPoint(x: 17, y: 7))
                path.addLine(to: CGPoint(x: 7, y: 17))
                context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            } else {
                for x in [5.0, 12.0, 19.0] {
                    let r = 1.55
                    context.fill(Path(ellipseIn: CGRect(x: x - r, y: 12 - r, width: r * 2, height: r * 2)), with: .color(ink))
                }
            }
        }
        .frame(width: EdgeTab.glyph, height: EdgeTab.glyph)
        .shadow(color: Color.black.opacity(0.55), radius: 1, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}

// MARK: - The glass of the menu and the panel

/// The mockup's glass for the menu and the Screens panel: a dark translucent fill over a blur, a hairline of
/// light, a soft shadow and a 16 pt continuous corner. Reduce Transparency gives the solid #172237.
struct EdgeTabGlass: View {
    let corner: CGFloat
    let solid: Bool
    var radius: CGFloat = 14

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            if solid {
                shape.fill(Color(hex: 0x172237))
            } else {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color(hex: 0x111929).opacity(0.88))
            }
            shape.strokeBorder(Color(hex: 0xF4F7FF).opacity(0.35), lineWidth: 0.8)
        }
        .compositingGroup()
        .shadow(color: Color(hex: 0x050915).opacity(0.44), radius: radius, x: 0, y: 3)
    }
}

// MARK: - The menu: Keyboard, Apps, Screens, Settings

/// The menu beside the tab: the four rows in the order the mockup gives, one column (list), two (compact) or
/// four across as a tray. Each row is a 44 pt button with its 18 pt symbol and its label, a highlight under a
/// pointer, and the glass around all of it. Its arrival is a 140 ms ease-out fade and 0.98 scale, none under
/// Reduce Motion.
struct EdgeTabMenu: View {
    let variant: EdgeTab.MenuVariant
    let reduceTransparency: Bool
    let onPick: (EdgeTabCommand) -> Void

    var body: some View {
        Group {
            switch variant {
            case .list:
                VStack(spacing: 0) {
                    ForEach(EdgeTabCommand.allCases, id: \.self) { command in
                        EdgeTabMenuRow(command: command, variant: .list, onPick: onPick)
                    }
                }
            case .compact:
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        EdgeTabMenuRow(command: .keyboard, variant: .compact, onPick: onPick)
                        EdgeTabMenuRow(command: .apps, variant: .compact, onPick: onPick)
                    }
                    HStack(spacing: 0) {
                        EdgeTabMenuRow(command: .screens, variant: .compact, onPick: onPick)
                        EdgeTabMenuRow(command: .settings, variant: .compact, onPick: onPick)
                    }
                }
            case .tray:
                HStack(spacing: 0) {
                    ForEach(EdgeTabCommand.allCases, id: \.self) { command in
                        EdgeTabMenuRow(command: command, variant: .tray, onPick: onPick)
                    }
                }
            }
        }
        .padding(EdgeTab.menuPadding)
        .background(EdgeTabGlass(corner: EdgeTab.menuCorner, solid: reduceTransparency))
        // A touch anywhere on the menu is the menu's: its padding and gutters swallow it rather than letting it
        // fall through to the Mac or the dismiss shield behind it.
        .contentShape(RoundedRectangle(cornerRadius: EdgeTab.menuCorner, style: .continuous))
        .onTapGesture { }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Sill controls"))
    }
}

/// One row of the menu. Its size: a 44 pt tall row in the list and compact variants (55 in the tray), 44 pt
/// wide at least, its icon and label as the mockup draws them.
struct EdgeTabMenuRow: View {
    let command: EdgeTabCommand
    let variant: EdgeTab.MenuVariant
    let onPick: (EdgeTabCommand) -> Void
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var iconSize: CGFloat {
        switch variant {
        case .list: return 16.5
        case .compact: return 14
        case .tray: return 18.5
        }
    }
    private var textSize: CGFloat {
        switch variant {
        case .list: return 13
        case .compact, .tray: return 11
        }
    }
    private var height: CGFloat {
        switch variant {
        case .tray: return 55
        case .list, .compact: return EdgeTab.rowHeight
        }
    }

    var body: some View {
        Button {
            onPick(command)
        } label: {
            Group {
                switch variant {
                case .list:
                    HStack(spacing: EdgeTab.rowGap) {
                        icon
                        Text(command.title)
                            .font(.system(size: textSize, weight: .semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, EdgeTab.rowPadding)
                    .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                case .compact:
                    VStack(spacing: 2) {
                        icon
                        Text(command.title)
                            .font(.system(size: textSize, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .padding(.horizontal, 3)
                    .frame(maxWidth: .infinity, minHeight: height)
                case .tray:
                    VStack(spacing: 3) {
                        icon
                        Text(command.title)
                            .font(.system(size: textSize, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .padding(.horizontal, 2)
                    .frame(minWidth: EdgeTab.target, maxWidth: .infinity, minHeight: height)
                }
            }
            .foregroundStyle(Color(hex: 0xF7F9FF))
            .background(RoundedRectangle(cornerRadius: EdgeTab.rowCorner, style: .continuous)
                .fill(hover ? Color(hex: 0xDCE8FF).opacity(0.14) : Color.clear))
            .contentShape(RoundedRectangle(cornerRadius: EdgeTab.rowCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover)
        .accessibilityLabel(Text(command.title))
        .accessibilityHint(Text(command.hint))
    }

    private var icon: some View {
        Image(systemName: command.symbol)
            .font(.system(size: iconSize, weight: .medium))
            .frame(width: 20, height: 20)
    }
}

// MARK: - The Screens panel

/// The Screens panel the menu's Screens row opens: the Mac's displays and its Virtual Desktop, the one shown
/// ticked, and the tapped one switched to; a close button and a tap outside put it away, back to full screen. With
/// one display it says "This Mac has one display." above a single Desktop row, which offers to bring the Desktop
/// back from a window ("Show") instead of pretending to be a list to choose from. The mockup's pane: 16 pt
/// corners, a header with a 44 pt close button, 44 pt rows with hairline separators, the same glass.
struct EdgeTabScreensPanel: View {
    let screens: EdgeTab.Screens
    let reduceTransparency: Bool
    let onPick: (Int) -> Void
    let onClose: () -> Void
    @State private var hover: Int? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Screens")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: 0xF7F9FF))
                Spacer(minLength: 0)
                Button(action: onClose) {
                    EdgeTabCloseGlyph()
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close Screens"))
            }
            .padding(.leading, 10)
            ScrollView {
                VStack(spacing: 0) {
                    if let note = screens.note {
                        Text(note)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(hex: 0xC4C9D1))
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .padding(.horizontal, 10)
                    }
                    ForEach(Array(screens.rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.white.opacity(0.12))
                                .frame(height: 1)
                                .padding(.horizontal, 3)
                        }
                        Button {
                            onPick(row.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: row.symbol)
                                    .font(.system(size: 15, weight: .medium))
                                    .frame(width: 20, height: 20)
                                Text(row.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Spacer(minLength: 4)
                                if row.isCurrent {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .bold))
                                } else if screens.single {
                                    Text("Show")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color(hex: 0x9BB7FF))
                                }
                            }
                            .foregroundStyle(Color(hex: 0xF7F9FF))
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: EdgeTab.rowCorner, style: .continuous)
                                .fill(hover == row.id ? Color(hex: 0xDCE8FF).opacity(0.14) : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hover = $0 ? row.id : (hover == row.id ? nil : hover) }
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover)
                        .accessibilityLabel(Text(row.title))
                        .accessibilityValue(Text(row.isCurrent ? String(localized: "Shown") : ""))
                        .accessibilityHint(Text(row.isCurrent ? String(localized: "This display is showing.")
                            : screens.single ? String(localized: "Shows the Mac’s desktop.") : String(localized: "Shows this display.")))
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 7)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(EdgeTabGlass(corner: EdgeTab.panelCorner, solid: reduceTransparency))
        // The panel's own surface swallows touches (its header and padding), never the Mac's or the dismiss shield's.
        .contentShape(RoundedRectangle(cornerRadius: EdgeTab.panelCorner, style: .continuous))
        .onTapGesture { }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Screens"))
    }
}

/// The close cross in the Screens panel's header: a 17 pt stroke in the mockup's line style.
struct EdgeTabCloseGlyph: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 24
            context.scaleBy(x: s, y: s)
            var path = Path()
            path.move(to: CGPoint(x: 7, y: 7))
            path.addLine(to: CGPoint(x: 17, y: 17))
            path.move(to: CGPoint(x: 17, y: 7))
            path.addLine(to: CGPoint(x: 7, y: 17))
            context.stroke(path, with: .color(Color(hex: 0xF7F9FF)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 17, height: 17)
        .accessibilityHidden(true)
    }
}