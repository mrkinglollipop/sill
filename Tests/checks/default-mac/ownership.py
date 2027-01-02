"""Default Computer must not override an explicit choice or take another Mac's reconnect."""
from pathlib import Path

client = Path("iOSClient/StreamClient.swift").read_text()
opening = Path("iOSClient/StreamClient+DefaultMac.swift").read_text()
remote = Path("iOSClient/StreamClient+Remote.swift").read_text()

def body(source, signature):
    return source.split(signature, 1)[1].split("\n    }", 1)[0]

rules = {
    "a manual row choice disables automatic opening before it dials":
        "if !quick { endQuickOpen(); overrideDefaultLaunch() }" in client,
    "an explicit Remote choice also disables automatic opening":
        "overrideDefaultLaunch()" in body(remote, "func connectRemotely("),
    "leaving on purpose is remembered even if no default opening is running":
        "overrideDefaultLaunch()" in body(client, "func disconnect()")
        and "defaultLaunchOverridden = true" in body(opening, "func overrideDefaultLaunch("),
    "an explicit choice clears a reconnect held over from a prior session":
        "reconnectAtReturn = nil" in body(opening, "func overrideDefaultLaunch("),
    "a later foreground return still respects the manual choice":
        "guard !defaultLaunchOverridden" in body(opening, "func defaultAppBecameActive("),
    "an in-flight dial or reconnect blocks a cold default open":
        "connection == nil, remoteDial == nil, reconnect == nil, reconnectAtReturn == nil"
        in body(opening, "func startDefaultLaunchIfNeeded("),
    "the default only changes retry state for its own saved Mac":
        opening.count("guard r.macID == a.macID") == 3
        and "next.restartHomeAttempts()" in body(opening, "private func reviveDefaultReconnect(")
        if "private func reviveDefaultReconnect(" in opening else False,
}
for name, ok in rules.items():
    print(("ok   " if ok else "FAIL ") + name)
raise SystemExit(0 if all(rules.values()) else 1)
