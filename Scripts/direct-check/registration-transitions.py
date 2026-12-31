"""Check the host wiring for a replacement that binds but never hears from Bonjour."""
from pathlib import Path

source = (Path(__file__).resolve().parents[2] / "Sources/SillHost/StreamServer.swift").read_text()


def body(name):
    start = source.find("private func " + name + "(")
    return source[start:].split("\n    }", 1)[0] if start >= 0 else ""


deadline = body("watchReplacementRegistration")
checks = {
    "an advertised replacement starts its own registration deadline":
        "watchReplacementRegistration(on: l)" in body("settled"),
    "a silent current replacement goes through listener failure and ordinary backoff":
        all(s in deadline for s in ("queue.asyncAfter", "l === listener", "announcingReplacement",
                                    "listenerFailed("))
        and "scheduleRetry()" in body("didFailListener"),
    "silent Bonjour leaves the bound home socket serving until the next swap":
        "l.cancel()" not in deadline and "l.stateUpdateHandler = nil" not in deadline
        and "beginSwap(retry: true)" in body("scheduleRetry")
        and "old.cancel()" in body("beginSwap") and "bindReplacement(on: oldPort" in body("beginSwap"),
    "confirmation, failure and a new swap retire the old deadline":
        "cancelRegistrationDeadline()" in body("confirmedRegistration")
        and "cancelRegistrationDeadline()" in body("invalidateRegistration")
        and "invalidateRegistration()" in body("beginSwap")
        and "registrationGone()" in body("didFailListener"),
}
for name, ok in checks.items():
    print(f"{'ok' if ok else 'FAIL'} {name}")
raise SystemExit(0 if all(checks.values()) else 1)
