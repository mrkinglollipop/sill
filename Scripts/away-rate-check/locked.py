#!/usr/bin/env python3
"""A shared Away picture returns to Home quality even while only a lock placeholder may stream.

Usage: Scripts/away-rate-check/locked.py OUT
Runs only the software encoder on an isolated synthetic loopback host.
"""
import re
import sys
from pathlib import Path

from join import AWAY, HOME, PAIR, Host, client, privacy, read_client, verdict


def run(out):
    out.mkdir(parents=True)
    vault = out / "remote"
    vault.mkdir(mode=0o700)
    identity = out / "identity"
    identity.mkdir(mode=0o700)
    reading = out / "lock"

    def set_lock(raw):
        scratch = reading.with_suffix(".next")
        scratch.write_text(raw)
        scratch.replace(reading)

    set_lock("0")
    h = Host(str(out), "locked", {
        "SILL_TEST_REMOTE_ORIGIN": "vpn", "SILL_TEST_REMOTE_DIR": str(vault),
        "SILL_TEST_LOCKED_FILE": str(reading),
    }, args=("--remote",), want_ports=2)
    try:
        h.wait_for(PAIR)
        pair = h.all(PAIR)
        match = re.search(PAIR, pair[0][1]) if pair else None
        if not match or match[1] not in h.ports:
            verdict(False, "the synthetic host announced its isolated Away door")
            return
        away_port, url = match.groups()
        home_port, = set(h.ports) - {away_port}
        client(h, str(out), "pair", h.now(), 0,
               args=("none", f"--identity={identity}", f"--pair-url={url}"), port=away_port).join()
        if "PAIR ok" not in read_client(out, "pair"):
            verdict(False, "the test Away viewer paired")
            return

        home = client(h, str(out), "home", h.now(), 36,
                      args=("desktop", "--fps=60", "--device=Home iPad"), port=home_port)
        home_picture = r"^Streaming a synthetic .* 60 fps, 15 Mbps"
        verdict(h.wait_for(home_picture) is not None, "Home has its original picture")
        joined = h.now()
        away = client(h, str(out), "away", joined, 14, port=away_port,
                      args=("none", "--no-select", "--tls", f"--identity={identity}", "--fps=60"))
        verdict(h.wait_for(AWAY, after=joined) is not None, "the Away viewer joined the shared picture")
        verdict(h.wait_for(r"^Streaming a synthetic .* 60 fps, [1-4] Mbps", after=joined) is not None,
                "the shared encoder took the Away quality before locking")

        # A screen lock may still stream its login display, so use the off-console reading,
        # which must show only the synthetic black placeholder.
        off_console = h.now()
        set_lock("2")
        away_placeholder = h.wait_for(r"^Streaming a placeholder .* 60 fps, [1-4] Mbps", after=off_console)
        verdict(away_placeholder is not None, "the off-console picture is the Away black placeholder")
        away.join()
        restored = h.wait_for(HOME, after=off_console)
        verdict(restored is not None, "the connected Home viewer remained after the Away viewer left")
        home_placeholder = restored is not None and h.wait_for(
            r"^Streaming a placeholder .* 60 fps, 15 Mbps", after=restored, timeout=6) is not None
        verdict(home_placeholder, "Home quality returns while still off console without waiting for unlock")
        unlock = h.now()
        set_lock("0")
        verdict(h.wait_for(home_picture, after=unlock, timeout=8) is not None,
                "unlock restores the Home Desktop normally")
        home.join()
        verdict("EXIT 0" in read_client(out, "home"), "the Home viewer stayed connected")
    finally:
        h.stop()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    run(Path(sys.argv[1]).resolve())
    passed = sum(bool(ok) for ok, _ in privacy.verdicts)
    print(f"{passed} of {len(privacy.verdicts)} locked format verdicts held")
    sys.exit(passed != len(privacy.verdicts))
