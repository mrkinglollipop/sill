"""Check that home route policy is wired into the window and deadline transitions.

The pure Swift remote-rules suite exercises the route and refusal decisions. These
checks guard the iOS call sites where a window event or a deadline can bypass them.
"""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[3] / "iOSClient"
client = (root / "StreamClient.swift").read_text()
window = (root / "StreamClient+Window.swift").read_text()
remote = (root / "StreamClient+Remote.swift").read_text()
home = (root / "StreamClient+Home.swift").read_text()


def between(text, start, end):
    start = text.find(start)
    if start < 0:
        return ""
    return text[start:].split(end, 1)[0]


reset = between(client, "mutating func restartHomeAttempts()", "///")
seen = between(window, "private func windowSeen(", "private func windowGone(")
failed = between(remote, "func noteHomeDialFailure(", "private func homeAttemptUnresponsive(")
deadline = between(client, "func resolveHomeDialDeadline(", "///")
tap = between(client, "if reconnect == nil {\n            // Not the automatic reconnect", "ethernetDialing =")
redial = between(client, "else if reconnect != nil {\n            // The automatic reconnect", "\n        return true")
list_wait = between(home, "func awaitFirstList(", "func homeSessionEnded(")
goodbye = between(client, "case .goodbye:\n            // Why the Mac", "case .camera:")
pin = between(client, "let refused = WeakConnection()", "// One connection at a time.")
pin_handoff = between(client, "private func finishPendingPinRefusal(", "///")

checks = {
    "returning to the same iPad listing clears its entire failed-home state":
        "r.restartHomeAttempts()" in seen
        and all(line in reset for line in ("rowDials = 0", "lastRowDialAt = nil", "rowUnresponsive = false")),
    "a late dial from before the window returned cannot restore the failed-home state":
        "r.rowDials > 0" in failed,
    "every home connection deadline goes through the network queue before deciding":
        all("resolveHomeDialDeadline(c)" in body for body in (tap, redial, list_wait))
        and "queue.async" in deadline and "DispatchQueue.main.async" in deadline,
    "a goodbye and final errors go through the existing session-ended path before fallback":
        0 <= deadline.find("self.goodbye != nil") < deadline.find("expired(self)")
        and all(line in deadline for line in ("connectionLost(c)", "case .failed(let error)", "connectionLost(c, error: error)"))
        and "self.connection === c" in goodbye,
    "a goodbye decoded just before the deadline is visible even before main publishes it":
        0 <= goodbye.find("pendingGoodbyes[ObjectIdentifier(c)] = goodbye") < goodbye.find("DispatchQueue.main.async")
        and 0 <= deadline.find("takePendingGoodbye(from: c)") < deadline.find("self.goodbye != nil"),
    "a pin refusal recorded after the network turn but before the main deadline wins over fallback":
        0 <= pin.find("pendingPinRefusals[ObjectIdentifier(c)]") < pin.find("DispatchQueue.main.async")
        and 0 <= deadline.find("finishPendingPinRefusal(from: c)") < deadline.find("expired(self)")
        and all(s in pin_handoff for s in ("removeValue(forKey: ObjectIdentifier(c))", "connection === c")),
}
for name, ok in checks.items():
    print(f"{'ok' if ok else 'FAIL'} {name}")
if not all(checks.values()):
    raise SystemExit(1)

# Execute the real transition bodies with deterministic queue/connection stand-ins, without a
# simulator or a clock race. The checks above also ensure the native callers use these bodies.
if len(sys.argv) == 2:
    fixture = Path(__file__).with_suffix(".swift").read_text()
    Path(sys.argv[1]).write_text(
        fixture.replace("    // DEADLINE", "    " + deadline.rstrip())
        .replace("    // RESET", "    " + reset.rstrip())
    )
