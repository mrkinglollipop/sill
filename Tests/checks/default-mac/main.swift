// DefaultMacPolicy (iOSClient/DefaultMacPolicy.swift) on its own: the default Mac kept on this device,
// cold launches and returns to the front, the route order and waits, background pauses, path changes,
// a reconnect's fallback taking the line, and the words; then the app's wiring of it as text.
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

// MARK: - Whether a cold launch opens

check("a stored, usable default with nothing else going opens", D.shouldBegin(stored: "A", usable: true, setup: false, override: false, connected: false))
check("no stored default: today's connect screen", !D.shouldBegin(stored: nil, usable: true, setup: false, override: false, connected: false))
check("no default chosen: today's behaviour", !D.shouldBegin(stored: "", usable: true, setup: false, override: false, connected: false))
check("an unusable default (removed, new key): today's connect screen", !D.shouldBegin(stored: "A", usable: false, setup: false, override: false, connected: false))
check("the first-time setup up: not yet", !D.shouldBegin(stored: "A", usable: true, setup: true, override: false, connected: false))
check("a widget, link or shortcut for another Mac wins", !D.shouldBegin(stored: "A", usable: true, setup: false, override: true, connected: false))
check("already connected: nothing to open", !D.shouldBegin(stored: "A", usable: true, setup: false, override: false, connected: true))

// MARK: - Returning to the front (point 1): orders of events

func openOnReturn(_ backgroundFor: Double, stored: String? = "A", usable: Bool = true, setup: Bool = false,
                  override: Bool = false, connected: Bool = false, session: Bool = false, connecting: Bool = false,
                  reconnecting: Bool = false, awaitingReconnect: Bool = false, windowShown: Bool = true) -> Bool {
    D.shouldOpenOnReturn(backgroundFor: backgroundFor, stored: stored, usable: usable, setup: setup, override: override,
                         connected: connected, session: session, connecting: connecting, reconnecting: reconnecting,
                         awaitingReconnect: awaitingReconnect, windowShown: windowShown)
}
check("back after a minute with the list showing opens to the default", openOnReturn(60))
check("back after more than a minute opens too", openOnReturn(3_600))
check("a quick switch to another app (a few seconds) does not open it", !openOnReturn(5) && !openOnReturn(59.9))
check("leaving a Mac on purpose while Sill stays in front does not open it", !openOnReturn(0))
check("no default stored: nothing opens on return", !openOnReturn(120, stored: nil) && !openOnReturn(120, stored: ""))
check("an unusable default: nothing opens on return", !openOnReturn(120, usable: false))
check("the first-time setup still wins on return", !openOnReturn(120, setup: true))
check("a widget, link, shortcut, pairing or Add a Mac still wins on return", !openOnReturn(120, override: true))
check("a session up: not an opening", !openOnReturn(120, connected: true) && !openOnReturn(120, session: true))
check("a dial in flight: not an opening", !openOnReturn(120, connecting: true))
check("a reconnect of its own under way: not an opening", !openOnReturn(120, reconnecting: true) && !openOnReturn(120, awaitingReconnect: true))
check("a window not showing the list: not an opening", !openOnReturn(120, windowShown: false))

// MARK: - Home then Remote Access at once, waiting only after both failed (point 3)

typealias Row = (macID: String?, remote: Bool, pinned: Bool)
let home: Row = ("A", false, true)
let unpinned: Row = ("A", false, false)
let other: Row = ("B", false, true)
let remoteRow: Row = ("A", true, false)

eq(D.step(rows: [home, other], macID: "A", canRemote: true, failedRoutes: []), .dial(.row(0), .home), "first: the home row")
eq(D.step(rows: [other, home], macID: "A", canRemote: true, failedRoutes: []), .dial(.row(1), .home), "the home row wherever listed")
eq(D.step(rows: [remoteRow, home], macID: "A", canRemote: true, failedRoutes: []), .dial(.row(1), .home), "home before Remote Access")
eq(D.step(rows: [remoteRow, other], macID: "A", canRemote: true, failedRoutes: []), .dial(.row(0), .remote), "away: the Remote row first")
eq(D.step(rows: [], macID: "A", canRemote: true, failedRoutes: []), .waitForRow, "nothing listed yet: wait for the rows")
eq(D.step(rows: [unpinned], macID: "A", canRemote: false, failedRoutes: []), .waitForRow, "a row not pinned to the saved key waits")
eq(D.step(rows: [other], macID: "A", canRemote: true, failedRoutes: []), .waitForRow, "another Mac's row is not the default's")

// The order of one round: home fails -> Remote at once (no wait) -> Remote fails -> only now the wait.
var round = D.begin(macID: "A", name: "Studio", now: 0)
var step = D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: round.failedRoutes)
eq(step, .dial(.row(0), .home), "order: home first")
round = D.dialling(round, route: .home, now: 0)
eq(round.attempts, 1, "order: one dial started")
round = D.failed(round, now: 12, why: "home did not answer")
eq(round.failed, false, "order: one way failed is not unreachable yet")
eq(round.nextTryAt, nil, "order: home failure schedules no wait before the other way")
step = D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: round.failedRoutes)
eq(step, .dial(.row(1), .remote), "order: Remote Access next at once")
round = D.dialling(round, route: .remote, now: 12)
round = D.failed(round, now: 14, why: "remote did not answer")
step = D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: round.failedRoutes)
eq(step, .bothFailed, "order: both ways failed ends the round")
eq(round.nextTryAt, nil, "order: the wait is scheduled only by exhausted")
round = D.exhausted(round, now: 14)
eq(round.failed, true, "order: now unreachable")
eq(round.nextTryAt, 19, "order: first wait is 5 s after both failed")
eq(round.cycles, 1, "order: one round counted")
check("order: not due before the wait", !D.due(round, now: 18.9))
check("order: due at the wait", D.due(round, now: 19))

// After the wait, home first again, then Remote at once; the waits grow and never stop.
round = D.begin(macID: "A", name: "Studio", now: 0)
var waits: [Double] = []
var cycles = 0
for _ in 1...20 {
    round = D.ready(round)
    eq(D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: round.failedRoutes), .dial(.row(0), .home), "each round starts with home")
    let now = round.nextTryAt ?? 0
    round = D.dialling(round, route: .home, now: now)
    round = D.failed(round, now: now + 1, why: "no")
    eq(D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: round.failedRoutes), .dial(.row(1), .remote), "each round tries Remote at once")
    round = D.dialling(round, route: .remote, now: now + 1)
    round = D.failed(round, now: now + 2, why: "no")
    eq(D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: round.failedRoutes), .bothFailed, "each round ends only after both")
    round = D.exhausted(round, now: now + 2)
    waits.append(round.nextTryAt! - (now + 2))
    cycles += 1
    eq(round.cycles, cycles, "round \(cycles) counted once")
}
eq(waits, [5, 10, 20, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
   "waits 5, 10, 20, then every 30 s forever (no 12-try stop)")
check("after more than 12 tries it is still trying", round.failed && round.nextTryAt != nil && round.cycles == 20)

// One way only still waits only after it failed.
var onlyHome = D.begin(macID: "A", name: "Studio", now: 0)
onlyHome = D.dialling(onlyHome, route: .home, now: 0)
onlyHome = D.failed(onlyHome, now: 1, why: "no")
eq(D.step(rows: [home], macID: "A", canRemote: false, failedRoutes: onlyHome.failedRoutes), .bothFailed, "home alone: no other way, the round ends")
var onlyRemote = D.begin(macID: "A", name: "Studio", now: 0)
eq(D.step(rows: [], macID: "A", canRemote: true, failedRoutes: []), .waitForRow, "away with no row yet waits")
eq(D.step(rows: [], macID: "A", canRemote: true, failedRoutes: [.home]), .dial(.remoteSaved, .remote), "away without a row still dials its saved addresses")
onlyRemote = D.dialling(onlyRemote, route: .remote, now: 0)
onlyRemote = D.failed(onlyRemote, now: 1, why: "no")
eq(D.step(rows: [], macID: "A", canRemote: true, failedRoutes: onlyRemote.failedRoutes), .bothFailed, "remote alone: the round ends")
// A home row that stays listed after failing still lets Remote Access dial the saved addresses.
var stubborn = D.dialling(D.begin(macID: "A", name: "Studio", now: 0), route: .home, now: 0)
stubborn = D.failed(stubborn, now: 1, why: "no")
eq(D.step(rows: [home], macID: "A", canRemote: true, failedRoutes: stubborn.failedRoutes), .dial(.remoteSaved, .remote),
   "home row still listed after failing: Remote Access addresses at once")

// MARK: - Return to front and path change try at once, never two dials (points 1 and 2)

var waiting = D.begin(macID: "A", name: "Studio", now: 0)
waiting = D.dialling(waiting, route: .home, now: 0)
waiting = D.failed(waiting, now: 1, why: "no")
waiting = D.dialling(waiting, route: .remote, now: 1)
waiting = D.failed(waiting, now: 2, why: "no")
waiting = D.exhausted(waiting, now: 2)
check("waiting: the next try is in 5 s", !D.due(waiting, now: 6))
var nudged = D.nudged(waiting, now: 6)
check("return to the front or a path change tries at once, not after the wait", D.due(nudged, now: 6))
eq(D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: nudged.failedRoutes), .dial(.row(0), .home),
   "the immediate try starts a fresh round at home")
eq(D.afterRetryNow(nudged).1, false, "not dialling: nothing to follow")
check("the old 5 s answer is superseded", nudged.nextTryAt == 6)

var inFlight = D.dialling(D.begin(macID: "A", name: "Studio", now: 0), route: .remote, now: 10)
let nudgedFlight = D.nudged(inFlight, now: 11)
eq(nudgedFlight.phase, .dialling, "a dial in flight is not raced by the path change")
eq(nudgedFlight.retryNow, true, "it is followed by an immediate retry")
var ended = D.failed(nudgedFlight, now: 12, why: "no")
let (afterFlight, retryAtOnce) = D.afterRetryNow(ended)
eq(retryAtOnce, true, "the retry after a path change does not wait")
eq(afterFlight.failedRoutes, [], "the retry starts a fresh round")
eq(D.step(rows: [home, remoteRow], macID: "A", canRemote: true, failedRoutes: afterFlight.failedRoutes), .dial(.row(0), .home),
   "the immediate retry goes back to home first")
var ordinary = D.dialling(D.begin(macID: "A", name: "Studio", now: 0), route: .home, now: 0)
ordinary = D.failed(ordinary, now: 1, why: "no")
eq(D.afterRetryNow(ordinary).1, false, "an ordinary failure does not skip the other route")

// A reconnect/fallback that took the line: each way counted once, no dial by this opening while it runs.
var takeover = D.dialling(D.begin(macID: "A", name: "Studio", now: 0), route: .home, now: 0)
eq(takeover.attempts, 1, "our home dial counted once")
let delegated = D.delegatedFallback(takeover, now: 5, why: nil, inFlight: true)
eq(delegated.delegated, true, "the fallback owns the line")
eq(delegated.failedRoutes, [.home], "home failed, Remote is running, not counted twice")
eq(delegated.attempts, 1, "the fallback's dial is not counted as ours")
var fallbackEnded = D.delegatedFallback(delegated, now: 9, why: "remote did not answer", inFlight: false)
eq(fallbackEnded.failedRoutes, [.home, .remote], "both ways failed once each")
eq(fallbackEnded.failed, true, "unreachable after both failed")
eq(fallbackEnded.cycles, 1, "one round counted, not two")
eq(fallbackEnded.attempts, 1, "still our one dial; the reconnect keeps its own count")
let retaken = D.retakingAfterDelegate(fallbackEnded, now: 20)
eq(retaken.delegated, false, "the reconnect ended: we retry")
eq(retaken.nextTryAt, 20, "at once")
check("taken back: due now", D.due(retaken, now: 20))

// MARK: - Words (no limit left to mention)

check("the title is Default Computer", D.Copy.title == "Default Computer")
check("the context menu names the action and the selected state",
      D.Copy.setMenu == "Set as Default Computer" && D.Copy.selectedMenu == "Default Computer")
check("the banner names the Mac it is opening", D.Copy.opening(name: "Studio").contains("Studio"))
check("the failure says the Mac and that it keeps trying quietly",
      D.Copy.unreachable(name: "Studio").contains("Studio")
      && D.Copy.unreachable(name: "Studio").lowercased().contains("still trying quietly"))
check("no words about giving up after a limit remain", !D.Copy.unreachable(name: "Studio").contains("Stopped")
      && D.Copy.note(failed: true) == "Tap another Mac or Stop." && D.Copy.note(failed: false) == "At home first, then remotely.")
check("the footnote says what the default does and what wins over it",
      D.Copy.footnote(device: "iPhone").contains("When you open Sill, it connects to this Mac by itself")
      && D.Copy.footnote(device: "iPhone").contains("keeps trying quietly")
      && D.Copy.footnote(device: "iPhone").contains("widget, link or shortcut for another Mac"))
check("no straight apostrophe in the words", !D.Copy.unreachable(name: "Studio").contains("'"))

// MARK: - The app's wiring (source as text)

let args = CommandLine.arguments
func text(_ i: Int, _ fallback: String) -> String { (try? String(contentsOfFile: args.count > i ? args[i] : fallback, encoding: .utf8)) ?? "" }
let client = text(1, "iOSClient/StreamClient+DefaultMac.swift")
let stream = text(2, "iOSClient/StreamClient.swift")
let content = text(3, "iOSClient/ContentView.swift")
let panel = text(4, "iOSClient/HostSettingsPanel.swift")
let menus = text(5, "iOSClient/SettingsMenus.swift")
let remote = text(7, "iOSClient/StreamClient+Remote.swift")
check("the cold launch starts on the connect screen appearing", content.contains("client.startDefaultLaunchIfNeeded(setupShows: setup.shows)"))
check("only one cold launch claims it", client.contains("guard !Self.defaultLaunchClaimed, !setupShows else { return }"))
check("coming back to the front checks the background length and the list", stream.contains("self?.defaultAppBecameActive(setupShows: SetupMemory.shared.shows)")
      && client.contains("DefaultMacPolicy.shouldOpenOnReturn(backgroundFor: stayed"))
check("going to the background records when and pauses", stream.contains("self?.defaultAppBackgrounded()")
      && client.contains("if defaultBackgroundAt == nil { defaultBackgroundAt = now }")
      && client.contains("defaultLaunchCheck?.cancel()"))
check("a path change nudges the default opening", remote.contains("self.defaultLaunchPathChanged()")
      && client.contains("DefaultMacPolicy.nudged(a, now: now)"))
check("the launch dials through the existing connect path, home row or Remote addresses",
      client.contains("connect(to: macs[i], quick: true)") && client.contains("dialSaved(a.macID, why: .tap)"))
check("one dial at a time: never starts beside a connection, a remote dial or a reconnect",
      client.contains("guard connection == nil, remoteDial == nil else")
      && client.contains("if let r = reconnect {")
      && client.contains("DefaultMacPolicy.delegatedFallback"))
check("Stop or another tap clears the reconnect a fallback started", client.contains("reconnect = nil")
      && client.contains("reconnectCheck?.cancel()"))
check("a tap on another Mac ends the default opening", stream.contains("if !quick { endQuickOpen(); overrideDefaultLaunch() }"))
check("a widget's link wins over the default", text(6, "iOSClient/StreamClient+QuickOpen.swift").contains("endDefaultLaunch(cancelDial: !connected)"))
check("a pairing link wins over the default", remote.contains("endDefaultLaunch(cancelDial: !connected)"))
check("the connect screen shows the banner with Stop", content.contains("DefaultOpeningBanner(opening: opening, stop: { client.stopDefaultLaunch() })"))
check("the Mac's touch-and-hold menu sets or clears the default", content.contains("Label(isDefault ? DefaultMacPolicy.Copy.selectedMenu : DefaultMacPolicy.Copy.setMenu"))
check("Settings has the default computer row and menu", menus.contains("case name, defaultComputer") && panel.contains("defaultComputerControl") && panel.contains("client.setDefaultMac"))
check("the default is kept on the device only", client.contains("SavedLists.defaultMac.store(next, from: self)"))
check("a forgotten Mac is no longer the default", remote.contains("defaultMacForgotten(macID)"))
check("no 12-try limit is left in the policy", !client.contains("maxAttempts") && !text(1, "iOSClient/StreamClient+DefaultMac.swift").contains("no more tries"))

if failed > 0 { print("\(failed) failed, \(passed) passed"); exit(1) }
print("default-mac: \(passed) checks pass")
