"""Home and remote pairing stop owning the next connection when their watchdog ends."""
from pathlib import Path

app = Path(__file__).resolve().parents[3] / "iOSClient"
home, remote, client = [(app / f"StreamClient{part}.swift").read_text() for part in ("+Home", "+Remote", "")]


def ends_watch(source):
    watchdog = source.split("let watch = DispatchWorkItem { [weak self] in", 1)[-1]
    watchdog = watchdog.split("afterPairingWatch = watch", 1)[0]
    cleared = watchdog.find("self.afterPairingWatch = nil")
    guarded = watchdog.find("guard !self.connected")
    return 0 <= cleared < guarded


checks = {
    "expired home pairing no longer suppresses a later tap's fallback": ends_watch(home),
    "expired remote pairing no longer suppresses a later tap's fallback": ends_watch(remote),
    "a new connection chosen before expiry is not still owned by the pairing watchdog":
        "endAfterPairingWatch()" in client.split("func connect(to mac: FoundMac", 1)[1].split("func dial(", 1)[0]
        and "endAfterPairingWatch()" in remote.split("func connectRemotely", 1)[1].split("// MARK:", 1)[0],
}
for name, ok in checks.items():
    print(f"{'ok' if ok else 'FAIL'} {name}")
raise SystemExit(0 if all(checks.values()) else 1)
