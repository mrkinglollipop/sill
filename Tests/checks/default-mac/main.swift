// DefaultMacPolicy (iOSClient/DefaultMacPolicy.swift) on its own: the default Mac kept on this device,
// what a cold launch opens, the route order (home first, Remote Access next), quiet retries that stop,
// and the words; then the app's wiring of it as text.
//   swiftc -O iOSClient/DefaultMacPolicy.swift Tests/checks/default-mac/main.swift -o .build/checks/default-mac/check
import Foundation

typealias D = DefaultMacPolicy
var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool) { if ok { passed += 1 } else { failed += 1; print("FAIL", name) } }
func eq<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    if got == want { passed += 1 } else { failed += 1; print("FAIL", name, "got", got, "want", want) }
}

// MARK: - The stored choice

eq(D.key, "Sill.defaultMac", "the key the choice is kept under")
eq(D.stored(nil, savedIDs: ["A"]), nil, "nothing stored: no default")
eq(D.stored("", savedIDs: ["A"]), nil, "a blank stored ID: no default")
eq(D.stored("A", savedIDs: ["A"]), "A", "a saved Mac: the default")
eq(D.stored("A", savedIDs: []), nil, "a forgotten Mac: no default")
eq(D.stored("B", savedIDs: ["A"]), nil, "an ID this device no longer has: no default")

for revoked in [false, true] { for newKey in [false, true] { for pin in [false, true] {
    check("usable revoked \(revoked) newKey \(newKey) pin \(pin)", D.usable(revoked: revoked, newKey: newKey, hasPin: pin) == (!revoked && !newKey && pin))
} } }

eq(D.carried("A", from: "A", to: "B"), "B", "the default follows a replaced record")
eq(D.carried("A", from: "B", to: "C"), "A", "another Mac's replacement leaves it alone")
eq(D.carried(nil, from: "A", to: "B"), nil, "no default stays none")
eq(D.choosing("A", default: nil), "A", "choosing a Mac sets the default")
eq(D.choosing("A", default: "A"), nil, "choosing the same Mac again clears it")
eq(D.choosing("A", default: "B"), "A", "choosing another Mac moves it")
eq(D.choosing(nil, default: "A"), nil, "choosing none clears it")

// MARK: - Whether a launch opens

check("a stored, usable default with nothing else going opens", D.shouldBegin(stored: "A", usable: true, setup: false, override: false, connected: false))
check("no stored default: today's connect screen", !D.shouldBegin(stored: nil, usable: true, setup: false, override: false, connected: false))
check("no default chosen: today's behaviour", !D.shouldBegin(stored: "", usable: true, setup: false, override: false, connected: false))
check("an unusable default (removed, new key): today's connect screen", !D.shouldBegin(stored: "A", usable: false, setup: false, override: false, connected: false))
check("the first-time setup up: not yet", !D.shouldBegin(stored: "A", usable: true, setup: true, override: false, connected: false))
check("a widget, link or shortcut for another Mac wins", !D.shouldBegin(stored: "A", usable: true, setup: false, override: true, connected: false))
check("already connected: nothing to open", !D.shouldBegin(stored: "A", usable: true, setup: false, override: false, connected: true))

// MARK: - Which route: home first, Remote Access next

typealias Row = (macID: String?, remote: Bool, pinned: Bool)
let home: Row = ("A", false, true)
let unpinned: Row = ("A", false, false)
let other: Row = ("B", false, true)
let remote: Row = ("A", true, false)

eq(D.choice(rows: [home, other], macID: "A", lastRoute: nil, canRemote: true), .row(0), "at first: the home row")
eq(D.choice(rows: [other, home], macID: "A", lastRoute: nil, canRemote: true), .row(1), "the home row wherever it is listed")
eq(D.choice(rows: [remote, home], macID: "A", lastRoute: nil, canRemote: true), .row(1), "home before Remote Access when both are listed")
eq(D.choice(rows: [remote, other], macID: "A", lastRoute: nil, canRemote: true), .row(0), "away from home: the Remote row")
eq(D.choice(rows: [], macID: "A", lastRoute: nil, canRemote: true), .wait, "nothing listed yet: wait for the rows")
eq(D.choice(rows: [unpinned, other], macID: "A", lastRoute: nil, canRemote: false), .wait, "a row not pinned to the saved key waits")
eq(D.choice(rows: [home, remote], macID: "A", lastRoute: .home, canRemote: true), .row(1), "after home failed: the Remote row next")
eq(D.choice(rows: [home], macID: "A", lastRoute: .home, canRemote: true), .remoteSaved, "after home failed with its row still listed: the saved addresses next")
eq(D.choice(rows: [home], macID: "A", lastRoute: .home, canRemote: false), .row(0), "after home failed with no Remote Access: its home row")
eq(D.choice(rows: [remote, home], macID: "A", lastRoute: .remote, canRemote: true), .row(1), "after Remote failed: home again when listed")
eq(D.choice(rows: [remote], macID: "A", lastRoute: .remote, canRemote: true), .row(0), "after Remote failed, still away: the Remote row")
eq(D.choice(rows: [], macID: "A", lastRoute: .remote, canRemote: true), .remoteSaved, "after Remote failed with no row: the saved addresses")
eq(D.choice(rows: [other], macID: "A", lastRoute: nil, canRemote: true), .wait, "another Mac's row is not the default's")

// MARK: - Tries and quiet retries

var a = D.begin(macID: "A", name: "Studio", now: 100)
eq(a.phase, .waiting, "a launch starts waiting for the row")
eq(D.stillTrying(a), true, "tries are left")
check("waiting does not retry yet", !D.canRetry(a, now: 1_000))
a = D.dialling(a, route: .home, now: 100)
eq(a.phase, .dialling, "a dial is in flight")
eq(a.attempts, 1, "the first try")
eq(a.lastRoute, .home, "its route is remembered")
eq(a.quiet, false, "the first try is not quiet")
var f = D.failed(a, now: 120, why: "Studio didn’t answer.")
eq(f.phase, .unreachable, "a failed try says so")
eq(f.failureText, "Studio didn’t answer.", "the failure's words are kept")
eq(f.nextTryAt, 125, "the next quiet try waits 5 s")
eq(D.stillTrying(f), true, "more tries remain")
check("not due before its wait", !D.canRetry(f, now: 124.9))
check("due at its wait", D.canRetry(f, now: 125))
var q = D.dialling(f, route: .remote, now: 125)
eq(q.quiet, true, "a retry after a failure is quiet")
eq(q.attempts, 2, "it is the second try")
eq(q.phase, .dialling, "the retry is in flight")
check("no retry while a dial is in flight", !D.canRetry(q, now: 500))
var waits: [Double] = []
for n in 1...D.maxAttempts {
    var x = D.begin(macID: "A", name: "Studio", now: 0)
    x.attempts = n
    x.phase = .unreachable
    x.nextTryAt = 0
    let next = D.failed(x, now: 100, why: "x")
    if let at = next.nextTryAt { waits.append(at - 100) }
}
eq(waits, [5, 10, 20, 30, 30, 30, 30, 30, 30, 30, 30], "waits grow 5, 10, 20, then 30 s, and stop after 12 tries")
var last = D.begin(macID: "A", name: "Studio", now: 0)
last.attempts = D.maxAttempts
last.phase = .dialling
let done = D.failed(last, now: 100, why: "x")
eq(done.nextTryAt, nil, "after the last try no more are scheduled")
eq(D.stillTrying(done), false, "the banner says no more tries")
check("the end of the tries is no retry", !D.canRetry(done, now: 10_000))
eq(D.wait(after: 0), 5, "a zero count waits like one")
eq(D.wait(after: 99), 30, "a large count is capped at 30 s")

// MARK: - Words

check("the title is Default Computer", D.Copy.title == "Default Computer")
check("the context menu names the action and the selected state",
      D.Copy.setMenu == "Set as Default Computer" && D.Copy.selectedMenu == "Default Computer")
check("the banner names the Mac it is opening", D.Copy.opening(name: "Studio").contains("Studio"))
check("the failure says the Mac and that it is still trying quietly",
      D.Copy.unreachable(name: "Studio", stillTrying: true).contains("Studio")
      && D.Copy.unreachable(name: "Studio", stillTrying: true).lowercased().contains("still trying")
      && !D.Copy.unreachable(name: "Studio", stillTrying: false).contains("Still trying"))
check("the footnote says what the default does and what wins over it",
      D.Copy.footnote(device: "iPhone").contains("When you open Sill, it connects to this Mac by itself")
      && D.Copy.footnote(device: "iPhone").contains("widget, link or shortcut for another Mac"))
check("no straight apostrophe in the words", !D.Copy.unreachable(name: "Studio", stillTrying: true).contains("'"))

// MARK: - The app's wiring (source as text)

let args = CommandLine.arguments
func text(_ i: Int, _ fallback: String) -> String { (try? String(contentsOfFile: args.count > i ? args[i] : fallback, encoding: .utf8)) ?? "" }
let client = text(1, "iOSClient/StreamClient+DefaultMac.swift")
let stream = text(2, "iOSClient/StreamClient.swift")
let content = text(3, "iOSClient/ContentView.swift")
let panel = text(4, "iOSClient/HostSettingsPanel.swift")
let menus = text(5, "iOSClient/SettingsMenus.swift")
check("the launch starts on the connect screen appearing", content.contains("client.startDefaultLaunchIfNeeded(setupShows: setup.shows)"))
check("only one cold launch claims it", client.contains("guard !Self.defaultLaunchClaimed, !setupShows else { return }"))
check("the launch dials through the existing connect path, home row or Remote addresses",
      client.contains("connect(to: row, quick: true)") && client.contains("dialSaved(a.macID, why: .tap)"))
check("a tap on another Mac ends the default opening", stream.contains("if !quick { endQuickOpen(); endDefaultLaunch() }"))
check("a widget's link wins over the default", text(6, "iOSClient/StreamClient+QuickOpen.swift").contains("endDefaultLaunch(cancelDial: !connected)"))
check("a pairing link wins over the default", text(7, "iOSClient/StreamClient+Remote.swift").contains("endDefaultLaunch(cancelDial: !connected)"))
check("the connect screen shows the banner with Stop", content.contains("DefaultOpeningBanner(opening: opening, stop: { client.stopDefaultLaunch() })"))
check("the Mac's touch-and-hold menu sets or clears the default", content.contains("Label(isDefault ? DefaultMacPolicy.Copy.selectedMenu : DefaultMacPolicy.Copy.setMenu"))
check("Settings has the default computer row and menu", menus.contains("case name, defaultComputer") && panel.contains("defaultComputerControl") && panel.contains("client.setDefaultMac"))
check("the default is kept on the device only", client.contains("SavedLists.defaultMac.store(next, from: self)"))
check("a forgotten Mac is no longer the default", text(7, "iOSClient/StreamClient+Remote.swift").contains("defaultMacForgotten(macID)"))

if failed > 0 { print("\(failed) failed, \(passed) passed"); exit(1) }
print("default-mac: \(passed) checks pass")
