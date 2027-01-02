#!/usr/bin/env python3
"""Loopback regression: the first Away peer selects its quality before the catalog;
joining an already-streaming Home peer changes the actual shared encoder. With
the Away peer gone the Home viewer gets its original quality back.

Usage: Scripts/away-rate-check/join.py OUT
Requires a release SillHost. Uses the software encoder and a throwaway pairing.
"""
from pathlib import Path
import re
import sys

from live import Host, client, privacy, verdict


PAIR = r"^Remote access for this run on port (\d+) .*Pair with .* or (sill://pair\S+)$"
STREAM = r"^Streaming .* (\d+) fps, (\d+) Mbps"
AWAY = r"^Away from home: a device away from home is watching;"
HOME = r"^Home quality again:"


def started(h, after=0.0, before=1e9):
    return [(at, int(m[1]), int(m[2])) for at, line in h.all(STREAM, after, before)
            if (m := re.search(STREAM, line))]


def read_client(out, label):
    log = out / (label + ".client.log")
    return log.read_text() if log.exists() else ""


def run(out, *, mixed):
    out.mkdir(parents=True, exist_ok=False)
    vault = out / "remote"
    vault.mkdir(mode=0o700)
    ident = out / "identity"
    ident.mkdir(mode=0o700)
    h = Host(str(out), "join", {"SILL_TEST_REMOTE_ORIGIN": "vpn", "SILL_TEST_REMOTE_DIR": str(vault)},
             args=("--remote",), want_ports=2)
    try:
        h.wait_for(PAIR)
        pairs = h.all(PAIR)
        match = re.search(PAIR, pairs[0][1]) if pairs else None
        if not match or match[1] not in h.ports:
            verdict(False, "the synthetic host announced a separate loopback VPN door")
            return
        away_port, url = match.groups()
        home_port, = set(h.ports) - {away_port}
        # Pair only; a zero-duration client exits before it opens a viewing session.
        client(h, str(out), "pair", h.now(), 0,
               args=("none", f"--identity={ident}", f"--pair-url={url}"), port=away_port).join()
        if "PAIR ok" not in read_client(out, "pair"):
            verdict(False, "the VPN fixture paired through the ephemeral link")
            return

        home = None
        if mixed:
            home = client(h, str(out), "home", h.now(), 16,
                          args=("desktop", "--fps=60", "--device=Home iPad"), port=home_port)
            initial = h.wait_for(r"^Streaming .* 60 fps, 15 Mbps")
            verdict(initial is not None, "the Home iPad started at the Home encoder setting")

        t = h.now()
        before_join = len(h.all(r"^Catalog →"))
        # No Desktop pick in the mixed case: the join itself must move the already-running stream.
        source = ("none", "--no-select") if mixed else ("desktop",)
        away = client(h, str(out), "away", t, 6, port=away_port, args=(
            *source, "--tls", f"--identity={ident}", "--fps=60", "--device=Away iPhone"))
        away.join()
        leave = h.now()
        away_log = read_client(out, "away")
        verdict("EXIT 0" in away_log and bool(re.search(r"\bframes=\s*[1-9]\d*", away_log)),
                "the Away client actually received the shared picture")
        first_catalog = h.all(r"^Catalog →")[before_join:]
        flip = h.first(AWAY, after=t)
        verdict(flip is not None and bool(first_catalog) and flip < first_catalog[0][0],
                "the Away selection precedes the new peer's catalog")
        back = h.first(HOME, after=flip or t)
        saw = started(h, t, min(leave, back) if back is not None else leave)
        verdict(bool(saw) and all(fps == 60 and 1 <= mbps <= 4 for _, fps, mbps in saw),
                f"the live encoder opened at Away quality, without a Home-quality detour: {[(f, b) for _, f, b in saw]}")
        settings = re.findall(r"this=(\d),run=(\d)", away_log)
        verdict(bool(settings) and settings[0] == ("1", "1"), "the Away peer's first settings agree with the selected quality")
        if home:
            home.join()
            home_log = read_client(out, "home")
            verdict("EXIT 0" in home_log and "this=0,run=1" in home_log, "the Home peer shared the Away picture without becoming Away")
            back = h.first(HOME, after=flip or t)
            verdict(back is not None and any(fps == 60 and mbps == 15 for _, fps, mbps in started(h, back)),
                    "the still-connected Home peer got the Home encoder again when the Away viewer left")
    finally:
        h.stop()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    base = Path(sys.argv[1]).resolve()
    run(base / "away-alone", mixed=False)
    run(base / "away-joins-home", mixed=True)
    n = sum(bool(ok) for ok, _ in privacy.verdicts)
    print(f"{n} of {len(privacy.verdicts)} joined-route verdicts held")
    sys.exit(n != len(privacy.verdicts))
