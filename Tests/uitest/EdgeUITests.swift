import XCTest

/// Real-touch UI tests for full screen's Edge tab (docs/steps/2026-12-31-fullscreen-edge-tab.md). Built as a
/// throwaway XCUITest project outside Sill's own project (Tests/uitest/make_project.py), driving the real
/// Sill.app on a simulator: each menu row and a Screens row by finger, the shield beside the menu, rapid
/// open/close, rotating with the menu open, losing the connection with the menu open, and — against a
/// synthetic loopback host — switching to a display that disappears halfway. A DEBUG probe element
/// (`-SillEdgeProbe 1`, StreamScreen's `edgeProbe`) reports the screen's state and how many touches reached the
/// picture (the stream's input view), so "no touch reaches the Mac underneath" is checked at every tap.
final class EdgeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    // MARK: - The probe

    private func probeElement(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "SillEdgeProbe").firstMatch
    }

    private func probe(_ app: XCUIApplication) -> [String: String] {
        let element = probeElement(app)
        guard element.exists else { return [:] }
        let label = element.label
        let value = (element.value as? String) ?? ""
        let raw = label.contains("menu=") ? label : value
        var out: [String: String] = [:]
        for pair in raw.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { out[parts[0]] = parts[1] }
        }
        return out
    }

    private func waitProbe(_ app: XCUIApplication, _ key: String, _ want: String, timeout: TimeInterval = 10,
                           _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        var seen = ""
        while Date() < deadline {
            seen = probe(app)[key] ?? ""
            if seen == want { return }
            Thread.sleep(forTimeInterval: 0.15)
        }
        XCTFail("probe \(key) was '\(seen)', wanted '\(want)' \(message); all=\(probe(app))", file: file, line: line)
    }

    private func waitFPS(_ app: XCUIApplication, timeout: TimeInterval = 25, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        var fps = 0
        while Date() < deadline {
            fps = Int(probe(app)["fps"] ?? "0") ?? 0
            if fps > 0 { return }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTFail("no picture frames after \(timeout) s (fps \(fps)); all=\(probe(app))", file: file, line: line)
    }

    // MARK: - Elements

    private func element(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The tab's 44 pt touch target: the compact (not full-screen) element carrying its identifier or label.
    private func tabIfAny(_ app: XCUIApplication) -> XCUIElement? {
        let queries = [
            app.descendants(matching: .any).matching(identifier: "SillEdgeTab"),
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Sill controls")),
        ]
        for q in queries {
            let n = min(q.count, 8)
            for i in 0..<n {
                let e = q.element(boundBy: i)
                guard e.exists else { continue }
                let f = e.frame
                if f.width > 0, f.width <= 80, f.height > 0, f.height <= 80 { return e }
            }
        }
        return nil
    }

    private func tab(_ app: XCUIApplication) -> XCUIElement {
        if let found = tabIfAny(app) { return found }
        return app.buttons.matching(identifier: "SillEdgeTab").firstMatch
    }

    private func waitForTab(_ app: XCUIApplication, timeout: TimeInterval = 12, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && tabIfAny(app) == nil { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertNotNil(tabIfAny(app), "the Edge tab did not appear", file: file, line: line)
    }

    private func assertTabGone(_ app: XCUIApplication, timeout: TimeInterval = 3, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && tabIfAny(app) != nil { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertNil(tabIfAny(app), "the Edge tab is still on the screen when it should be gone", file: file, line: line)
    }

    /// The application root's coordinates synthesize events on display 0 on the Duo, even when
    /// the active screen's controls are on another display. Anchor to the live probe on that screen.
    private func tapScreen(_ app: XCUIApplication, x: CGFloat, y: CGFloat) {
        let screen = app.frame
        let anchor = probeElement(app)
        let origin = anchor.frame.origin
        anchor.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.minX + screen.width * x - origin.x,
                                 dy: screen.minY + screen.height * y - origin.y))
            .tap()
    }

    private func assertPictureUnchanged(_ app: XCUIApplication, _ before: String, _ what: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let now = probe(app)["picture"] ?? ""
        XCTAssertEqual(now, before, "a touch reached the picture underneath: \(what)", file: file, line: line)
    }

    private func mockApp() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "me.saffer.sill")
        app.launchArguments = [
            "-SillLayout", "device",
            "-SillHardwareKeyboard", "0",
            "-SillFullScreen", "1",
            "-SillPictureFill", "1",
            "-SillEdgeProbe", "1",
            "-SillDesktopDisplays", "3,2",
            "-SillDesktopDisplayNames", "Built-in Retina Display|DELL U2723QE|LG HDR 4K",
        ]
        return app
    }

    private func startMock(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        app.launch()
        XCTAssertTrue(probeElement(app).waitForExistence(timeout: 25), "the probe element did not appear (app not running?)", file: file, line: line)
        waitForTab(app)
        waitProbe(app, "chrome", "hidden", timeout: 10, "the mock did not start in full screen", file: file, line: line)
        waitProbe(app, "menu", "0", timeout: 5, file: file, line: line)
    }

    // MARK: - 1. Every menu row, a Screens row, the shield beside the menu

    func testMenuRowsScreensAndShield() {
        let app = mockApp()
        startMock(app)
        let p0 = probe(app)["picture"] ?? ""
        XCTAssertEqual(p0, "0", "the picture already had touches before anything was tapped")

        // The tab opens the menu; the four rows are there in the mockup's order; nothing reached the picture.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        assertPictureUnchanged(app, p0, "tapping the tab")
        for name in ["Keyboard", "Apps", "Screens", "Settings"] {
            XCTAssertTrue(element(app, name).waitForExistence(timeout: 5), "the menu row \(name) is missing")
        }

        // Keyboard: brings the keyboard up, the tab stays clear above it; Keyboard again hides it and the tab returns.
        let homeFrame = tab(app).frame
        element(app, "Keyboard").tap()
        waitProbe(app, "menu", "0")
        waitProbe(app, "keyboard", "1")
        assertPictureUnchanged(app, p0, "tapping Keyboard")
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 8) {
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline && tab(app).frame.maxY > keyboard.frame.minY + 2 { Thread.sleep(forTimeInterval: 0.1) }
            XCTAssertLessThanOrEqual(tab(app).frame.maxY, keyboard.frame.minY + 2, "the tab is not clear of the keyboard")
            XCTAssertGreaterThanOrEqual(tab(app).frame.minY, 0, "the tab went off the top above the keyboard")
        } else {
            XCTFail("the software keyboard did not come up for the Keyboard row")
        }
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Keyboard").tap()
        waitProbe(app, "keyboard", "0")
        waitProbe(app, "menu", "0")
        assertPictureUnchanged(app, p0, "tapping Keyboard again")
        let back = Date().addingTimeInterval(5)
        while Date() < back && abs(tab(app).frame.midY - homeFrame.midY) > 2 { Thread.sleep(forTimeInterval: 0.1) }
        let afterFrame = tab(app).frame
        XCTAssertLessThanOrEqual(abs(afterFrame.midY - homeFrame.midY), 2,
                                 "the tab did not return to its place after the keyboard (home \(homeFrame), now \(afterFrame))")

        // Apps: the drawer opens over the hidden picture, full height, and the dim closes it back to the tab.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Apps").tap()
        waitProbe(app, "menu", "0")
        waitProbe(app, "drawer", "1")
        assertTabGone(app)
        assertPictureUnchanged(app, p0, "tapping Apps")
        // The drawer starts 22 pt from the leading edge. Use that narrow strip rather than
        // the cover display's trailing camera column, which iOS can keep out of touch routing.
        tapScreen(app, x: 0.01, y: 0.5)
        waitProbe(app, "drawer", "0")
        waitForTab(app)
        assertPictureUnchanged(app, p0, "tapping the drawer's dim")
        waitProbe(app, "chrome", "hidden", timeout: 5, "closing Apps left full screen")

        // Settings: opens over the hidden picture; Done closes back to it with the tab.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Settings").tap()
        let done = element(app, "Done")
        XCTAssertTrue(done.waitForExistence(timeout: 10), "Settings did not open (no Done)")
        assertTabGone(app)
        done.tap()
        waitProbe(app, "settings", "0")
        waitProbe(app, "menu", "0", timeout: 5, "Settings did not put the menu away")
        waitForTab(app)
        waitProbe(app, "chrome", "hidden", timeout: 5, "closing Settings left full screen")
        assertPictureUnchanged(app, p0, "Settings and its Done")

        // Screens: the Mac's displays, the shown one ticked; tapping one switches and closes; Close closes too.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Screens").tap()
        waitProbe(app, "menu", "0")
        waitProbe(app, "panel", "1")
        for name in ["Built-in Retina Display", "DELL U2723QE", "LG HDR 4K", "Close Screens"] {
            XCTAssertTrue(element(app, name).waitForExistence(timeout: 5), "the Screens panel is missing \(name)")
        }
        XCTAssertEqual(element(app, "DELL U2723QE").value as? String, "Shown", "the shown display is not ticked")
        element(app, "LG HDR 4K").tap()
        waitProbe(app, "panel", "0")
        waitProbe(app, "stop", "3")
        waitForTab(app)
        assertPictureUnchanged(app, p0, "tapping a Screens row")
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Screens").tap()
        waitProbe(app, "panel", "1")
        element(app, "Close Screens").tap()
        waitProbe(app, "panel", "0")
        waitForTab(app)
        assertPictureUnchanged(app, p0, "tapping Close Screens")

        // The area beside the menu: the shield puts the menu away and nothing reaches the picture.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        tapScreen(app, x: 0.15, y: 0.15)
        waitProbe(app, "menu", "0")
        waitForTab(app)
        assertPictureUnchanged(app, p0, "tapping beside the menu")

        // Control: the picture still gets touches of its own (the probe counts them).
        tapScreen(app, x: 0.5, y: 0.35)
        let next = (Int(p0) ?? 0) + 1
        waitProbe(app, "picture", String(next), timeout: 5, "the picture did not get its own touch")
    }

    // MARK: - 2. Open and close quickly, and rotate with the menu open

    func testOpenCloseQuicklyAndRotateWithMenuOpen() {
        let app = mockApp()
        startMock(app)
        let p0 = probe(app)["picture"] ?? ""
        let home = tab(app).frame

        // A quick double tap opens and closes the menu; nothing reaches the picture and the tab does not move.
        tab(app).doubleTap()
        Thread.sleep(forTimeInterval: 0.8)
        waitProbe(app, "menu", "0", timeout: 5, "after a rapid double tap")
        waitProbe(app, "panel", "0", timeout: 3)
        assertPictureUnchanged(app, p0, "a rapid double tap on the tab")
        XCTAssertLessThanOrEqual(abs(tab(app).frame.midX - home.midX), 2, "the double tap moved the tab")

        // It still opens and closes on two single taps.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        tab(app).tap()
        waitProbe(app, "menu", "0", timeout: 5, "after closing at once")
        assertPictureUnchanged(app, p0, "opening and closing the menu at once")

        // Rotate with the menu open: it stays open and usable where the new layout puts the tab.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(element(app, "Keyboard").waitForExistence(timeout: 10), "the menu did not survive a rotation")
        waitProbe(app, "menu", "1", timeout: 5, "after rotating with the menu open")
        XCTAssertTrue(element(app, "Apps").isHittable, "the menu's rows are not reachable after rotating")
        assertPictureUnchanged(app, p0, "rotating with the menu open")
        // And the row still works after the rotation.
        element(app, "Apps").tap()
        waitProbe(app, "menu", "0")
        waitProbe(app, "drawer", "1")
        assertPictureUnchanged(app, p0, "tapping Apps after rotating")
        tapScreen(app, x: 0.01, y: 0.5)
        waitProbe(app, "drawer", "0")
        waitForTab(app)
        assertPictureUnchanged(app, p0, "closing the drawer after rotating")

        // Rotate back with the menu open again: it stays open, then closes with a tap on the tab.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(element(app, "Settings").waitForExistence(timeout: 10), "the menu did not survive turning back")
        waitProbe(app, "menu", "1", timeout: 5, "after rotating back with the menu open")
        XCTAssertTrue(element(app, "Screens").isHittable, "the menu's rows are not reachable after turning back")
        assertPictureUnchanged(app, p0, "rotating back with the menu open")
        tab(app).tap()
        waitProbe(app, "menu", "0")
    }

    // MARK: - 2b. A Mac with one display: Screens says so plainly and still brings the Desktop back

    func testSingleDisplayScreensSaysSoAndShowsDesktop() {
        let app = XCUIApplication(bundleIdentifier: "me.saffer.sill")
        app.launchArguments = [
            "-SillLayout", "device",
            "-SillHardwareKeyboard", "0",
            "-SillFullScreen", "1",
            "-SillPictureFill", "1",
            "-SillEdgeProbe", "1",
        ]
        app.launch()
        XCTAssertTrue(probeElement(app).waitForExistence(timeout: 25), "the probe element did not appear")
        waitForTab(app)
        waitProbe(app, "chrome", "hidden", timeout: 10)
        waitProbe(app, "single", "1", timeout: 5, "the mock Mac should list one display")
        XCTAssertEqual(probe(app)["rows"], "1")
        XCTAssertEqual(probe(app)["active"], "window", "the mock starts on a window, so the Desktop can be shown")
        let p0 = probe(app)["picture"] ?? ""

        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Screens").tap()
        waitProbe(app, "panel", "1")
        // Plainly clear: the note says the Mac has one display, and the one row offers to show the Desktop.
        XCTAssertTrue(element(app, "This Mac has one display.").waitForExistence(timeout: 5), "the one-display note is missing")
        XCTAssertTrue(element(app, "Desktop").waitForExistence(timeout: 5), "the one Desktop row is missing")
        XCTAssertFalse(element(app, "Built-in Retina Display").exists, "a one-display Mac lists another display")
        XCTAssertTrue(element(app, "Show").waitForExistence(timeout: 3), "the single Desktop row does not offer Show while a window streams")
        assertPictureUnchanged(app, p0, "opening the one-display Screens panel")
        element(app, "Desktop").tap()
        waitProbe(app, "panel", "0")
        waitProbe(app, "active", "desktop", timeout: 5, "tapping the single Desktop row did not show the Desktop")
        assertPictureUnchanged(app, p0, "tapping the single Desktop row")
        waitForTab(app)
        // Now the Desktop streams: the one row is ticked instead.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Screens").tap()
        waitProbe(app, "panel", "1")
        XCTAssertTrue(element(app, "This Mac has one display.").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "Desktop").value as? String, "Shown", "the single Desktop row is not ticked while the Desktop streams")
        assertPictureUnchanged(app, p0, "opening the one-display panel while the Desktop streams")
        element(app, "Close Screens").tap()
        waitProbe(app, "panel", "0")
        waitForTab(app)
    }

    // MARK: - 3. Loopback: switching through a display that disappears halfway

    func testLoopbackSwitchDisplayEndsOnAWorkingPicture() {
        let app = XCUIApplication(bundleIdentifier: "me.saffer.sill")
        app.launchArguments = [
            "-SillConnect", "127.0.0.1:\(EdgeTestConfig.switchPort)",
            "-Sill.setup", "1",
            "-SillFullScreen", "1",
            "-SillEdgeProbe", "1",
        ]
        app.launch()
        XCTAssertTrue(probeElement(app).waitForExistence(timeout: 30), "the probe element did not appear")
        waitForTab(app, timeout: 30)
        waitProbe(app, "connected", "1", timeout: 25)
        waitProbe(app, "active", "desktop", timeout: 25)
        waitProbe(app, "stops", "3", timeout: 15, "the test host's three displays are not listed")
        waitProbe(app, "stop", "1", timeout: 10)
        waitFPS(app)
        let p0 = probe(app)["picture"] ?? ""

        // The Screens panel lists all three; tap the third (LG HDR 4K). The runner has the host remove the middle
        // display, DELL U2723QE, as soon as the Desktop streams on it, halfway through the switch.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Screens").tap()
        waitProbe(app, "menu", "0")
        waitProbe(app, "panel", "1")
        for name in ["Built-in Retina Display", EdgeTestConfig.goneName, "LG HDR 4K"] {
            XCTAssertTrue(element(app, name).waitForExistence(timeout: 6), "the Screens panel is missing \(name)")
        }
        element(app, "LG HDR 4K").tap()
        waitProbe(app, "panel", "0")

        // It must end on a working picture: connected, the Desktop streaming with frames, two stops listed, on one
        // of the displays that is still there, and not on the one that went.
        let deadline = Date().addingTimeInterval(25)
        var final: [String: String] = [:]
        while Date() < deadline {
            final = probe(app)
            let stop = final["stop"] ?? ""
            let fps = Int(final["fps"] ?? "0") ?? 0
            if final["stops"] == "2", final["active"] == "desktop", final["connected"] == "1", fps > 0,
               stop == "1" || stop == "2" { break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertEqual(final["stops"], "2", "the disappeared display is still listed, or the list is wrong: \(final)")
        XCTAssertEqual(final["connected"], "1", "the connection went during the switch: \(final)")
        XCTAssertEqual(final["active"], "desktop", "the Desktop is not streaming after the switch: \(final)")
        XCTAssertGreaterThan(Int(final["fps"] ?? "0") ?? 0, 0, "no picture frames after the switch: \(final)")
        XCTAssertTrue(["1", "2"].contains(final["stop"] ?? "?"), "ended on an unknown stop: \(final)")
        waitForTab(app)
        assertPictureUnchanged(app, p0, "switching displays in Screens")

        // The Screens panel now lists the two remaining displays, with the one that went gone.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        element(app, "Screens").tap()
        waitProbe(app, "panel", "1")
        XCTAssertTrue(element(app, "Built-in Retina Display").waitForExistence(timeout: 6))
        XCTAssertTrue(element(app, "LG HDR 4K").exists, "LG HDR 4K is not listed after the switch")
        XCTAssertFalse(element(app, EdgeTestConfig.goneName).exists, "the display that went is still listed")
        element(app, "Close Screens").tap()
        waitProbe(app, "panel", "0")
        waitForTab(app)
    }

    // MARK: - 4. Losing the connection with the menu open

    func testConnectionLostWithMenuOpen() {
        let app = XCUIApplication(bundleIdentifier: "me.saffer.sill")
        app.launchArguments = [
            "-SillConnect", "127.0.0.1:\(EdgeTestConfig.cutPort)",
            "-Sill.setup", "1",
            "-SillFullScreen", "1",
            "-SillEdgeProbe", "1",
        ]
        app.launch()
        XCTAssertTrue(probeElement(app).waitForExistence(timeout: 30), "the probe element did not appear")
        waitForTab(app, timeout: 30)
        waitProbe(app, "connected", "1", timeout: 25)
        waitProbe(app, "active", "desktop", timeout: 25)
        // Open the menu and keep it open; the runner ends the host while it is open.
        tab(app).tap()
        waitProbe(app, "menu", "1")
        XCTAssertTrue(element(app, "Keyboard").waitForExistence(timeout: 5), "the menu did not open before the connection went")
        // The StreamScreen goes when the connection goes: the tab, the menu and the probe leave with it, and the
        // connect screen comes in their place; the app stays running.
        let deadline = Date().addingTimeInterval(35)
        while Date() < deadline && tab(app).exists { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertFalse(tab(app).exists, "the tab is still there after the connection went")
        XCTAssertFalse(element(app, "Keyboard").exists, "the open menu is still there after the connection went")
        XCTAssertTrue(element(app, "Connect to a Mac").waitForExistence(timeout: 12), "the connect screen did not come after the connection went")
        XCTAssertEqual(app.state, .runningForeground, "the app is not running in the foreground after the connection went")
    }
}