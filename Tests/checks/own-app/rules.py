"""That the host has no way round OwnApp, which no compiled check sees. usage: rules.py [ROOT]"""
import glob, os, re, sys
root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
def code(t): return "\n".join(re.sub(r"(^|\s)//.*", "", l) for l in t.split("\n"))
def read(p): return code(open(os.path.join(root, p), encoding="utf-8").read())
host = {os.path.basename(p): code(open(p, encoding="utf-8").read()) for p in glob.glob(os.path.join(root, "Sources/SillHost/*.swift"))}
rules = []
def rule(ok, name): rules.append(bool(ok)); print(("ok   " if ok else "FAIL ") + name)
def part(text, head, end): i = text.index(head); return text[i:text.index(end, i)]

makers = sorted(f for f, t in host.items() if "AXUIElementCreateApplication" in t)
rule(makers == ["AppElement.swift"] and host["AppElement.swift"].count("AXUIElementCreateApplication") == 1
     and "OwnApp.element(pid, AXUIElementCreateApplication)" in host["AppElement.swift"], f"an app's element is made by AppElement.of alone, which asks OwnApp first: {makers}")
wide = sorted(f for f, t in host.items() if "AXUIElementCreateSystemWide" in t)
rule(wide == ["EmptyMenuBar.swift", "TextFocusReader.swift"], f"the system-wide element is TextFocusReader's and EmptyMenuBar's alone: {wide}")
bar = host["EmptyMenuBar.swift"]
rule("where !(OwnApp.asksWhatLies(at: probe, windows: windows) && isBar(probe))" in bar and bar.count("isBar(probe)") == 1 and "guard let app = AppElement.of(pid, timeout: timeout) else { return [] }" in bar,
     "EmptyMenuBar's, never with Sill in front or where a window of its own is")
focus = host["TextFocusReader.swift"]
look = part(focus, "func look(_ ask: Ask)", "\n    }\n")
rule(look.index("guard OwnApp.asksFocus(front: ask.app, ownKey: ask.ownKey)") < look.index("element(app,") < look.index("element(system,"), "nobody is asked for the focus before OwnApp")
rule("focused = AppElement.isOwn(e) ? nil : e" in look, "and an answer that names Sill is asked nothing more")
under = part(focus, "private func under(", "\n    }\n")
rule("in OwnApp.asksWhatLies(at: point, windows: Self.onScreen()) ? [system, app] : [app] {" in under and "if AppElement.isOwn(e) { continue }" in under, "nor for what lies under a click")
rule("ownKey: NSApp?.keyWindow != nil" in host["TextFocusWatcher.swift"], "a key window of Sill's is said")

switch = host["StreamCoordinator.swift"]
launch = part(switch, "guard let req = Wire.decode(LaunchApp.self", "\n        case ")
bring = part(switch, "guard let req = Wire.decode(BringToDesktop.self", "\n        case ")
rule(launch.index("if await refusesItself(req.bundleID, brings: false, asker: ObjectIdentifier(connection)) { return }") < launch.index("launchOnVirtualDesktop(")
     < launch.index("launchAsBefore("), "an app to open is asked about at the door")
rule(bring.index("if let app = req.app, await refusesItself(app, brings: true, asker: ObjectIdentifier(connection)) { return }") < bring.index("await bringToDesktop(req"), "and one to bring to the Desktop")
rule(switch.count("launchOnVirtualDesktop(") == 2 and switch.count("await bringToDesktop(") == 1, "each has that one door")
refuses = part(switch, "private func refusesItself(", "\n    }\n")
rule("guard OwnApp.refuses(bundleID, own: Bundle.main.bundleIdentifier) else { return false }" in refuses and refuses.count("handlePick(") == 1
     and "handlePick(.desktop," in refuses and not re.search(r"openApplication|AppReach|WindowSizer", refuses), "the refusal opens and moves nothing; the Desktop at most")
last = part(switch, "private func macKeySwitchApp(", "\n    }\n")
rule("!$0.isTerminated && $0.processIdentifier != getpid()" in last and last.count("runningApplications") == 1, "Switch App never brings Sill itself forward")
catalog = part(host["WindowCatalog.swift"], "private func installedAppsFound(", "\n    }\n")
rule(catalog.index("let found = all.filter { !SillItself.isIt($0.bundleID) }") < catalog.index("let apps = found.map"), "the Apps list a device gets leaves Sill out")

# The event orders and capture results are exercised with stand-ins by desktop-curtain.
capture = part(switch, "private func desktopFilterNow(", "\n    }\n")
rule("OwnApp.desktopFilter(curtain: curtain, found: found)" in capture
     and "SCContentFilter(display: display, excludingApplications: [own], exceptingWindows: panel)" in capture,
     "the Desktop keeps the Get Files panel in the whole-app fallback")
rule("darken.onCurtainWindowsChanged = {" in switch and "curtainWindowsChanged()" in switch,
     "the coordinator hears when the curtain's window numbers change")
rule("curtainWindowsChanged()" in part(switch, "func select(_ source:", "testPicture.stop(givesBack: false)"),
     "a curtain change during a start is applied once the start settles")
privacy = host["PrivacyScreen.swift"]
rule("var onCurtainWindowsChanged: (@MainActor () -> Void)?" in privacy and "onCurtainWindowsChanged?()" in privacy
     and privacy.count("noteCurtainWindows()") >= 3,
     "PrivacyScreen calls back when the curtain windows' numbers change")
rule("var curtainWindowNumbers: Set<CGWindowID> { curtain.windowNumbers }" in privacy
     and "var windowNumbers: Set<CGWindowID>" in host["PrivacyCurtain.swift"], "the privacy curtain reports its black windows' numbers")
devices = read("Sources/SillMenuBar/DevicesPane.swift")
rule("Devices streaming this Mac show the window too." in devices and "never show the window" not in devices,
     "Settings no longer promises that streaming devices never show the pairing window")
strings = open(os.path.join(root, "Packaging/Localizable.xcstrings"), encoding="utf-8").read()
rule("Devices streaming this Mac show the window too." in strings and "Devices streaming this Mac never show the window." not in strings,
     "the pairing window footer's translations match")

panels = part(read("Sources/SillMenuBar/FilePanels.swift"), "private static func activateSill()", "\n    }\n")
rule("AXUIElementCreateApplication(getpid())" in panels and not re.search(r"async|Dispatch|Task|detach", panels), "Sill.app's one call to itself stays on the main thread")
print(f"rules: {sum(rules)} passed, {len(rules) - sum(rules)} failed")
sys.exit(0 if all(rules) else 1)
