#!/usr/bin/env python3
"""A mixed HDR/SDR loopback while the Screen Recording check hangs or refuses.

    Scripts/desktop-check/hdr-compatibility.py OUT [hung|refused|permission-refused]

Uses the software encoder and a synthetic host on loopback. Read actual frame
arrivals and preceding HEVC parameter sets from each client's --dump.
"""
from pathlib import Path
import re
import sys
import time

from hdr import ENV, IPAD, Host, client, live, verdict


PROBE = r"TEST ONLY: Screen Recording probe started"
ANSWER = r"TEST ONLY: Screen Recording probe answered"
NO = r"Capture: macOS now answers the Screen Recording check no while "
KEPT = re.escape("HDR: could not start the compatible SDR picture; keeping the current stream (")


def frames(path):
    """(client clock origin, (arrival epoch, keyframe, HEVC profile) for each frame)."""
    log = path / "messages.tsv"
    if not log.exists():
        return None, []
    lines = log.read_text().splitlines()
    if not lines or not lines[0].startswith("# t0 "):
        return None, []
    origin = float(lines[0].split()[2])
    picture = []
    profile = None
    for row in lines[1:]:
        fields = row.split("\t")
        if len(fields) < 4:
            continue
        at, kind, key, _, *extra = fields
        if kind == "0" and extra:
            payload = (path / extra[0]).read_bytes()
            sps = payload.find(b"\x42\x01")
            profile = payload[sps + 3] & 31 if sps >= 0 and sps + 3 < len(payload) else None
        elif kind == "1":
            picture.append((origin + float(at), key == "1", profile))
    return origin, picture


def until(ready, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if ready():
            return True
        time.sleep(0.05)
    return False


def run(out, case):
    out.mkdir(parents=True)
    probe = out / "recording"
    probe.write_text({"hung": "hang yes\n", "refused": "0 yes\n", "permission-refused": "2 no\n"}[case])
    env = {**ENV, "SILL_TEST_HDR": "1", "SILL_TEST_SCREEN_RECORDING": str(probe)}
    if case == "refused":
        env["SILL_TEST_CAPTURE_STOP"] = "ok,start:-3801,wait:2"

    host = Host(str(out), case, env, args=["--virtual-desktop", "--hdr=hdr"])
    hdr_dump, sdr_dump = out / "hdr-dump", out / "sdr-dump"
    try:
        a, hdr = client(host, str(out), "hdr-viewer", 28,
                        [*IPAD, "--device=iPhone Duo", "--hdr", f"--dump={hdr_dump}"], 1)
        ready = until(lambda: bool(frames(hdr_dump)[1]), 8)
        verdict(ready, f"{case}: the HDR viewer received a picture before the SDR viewer joined")
        if case == "permission-refused":
            verdict(until(lambda: bool(host.all(NO)), 9), "the preflight confirmed no while the first viewer watched")
        join_at = time.time() - host.start
        b, sdr = client(host, str(out), "sdr-viewer", 9,
                        ["desktop", "--no-select", "--fps=30", "--hello=0.7.1", "--device=iPad mini",
                         "--expect=profile=main", f"--dump={sdr_dump}"], join_at)
        b.join()
        a.join()
    finally:
        host.stop()

    _, first = frames(hdr_dump)
    joining, second = frames(sdr_dump)
    verdict(hdr.get("exit") == 0 and bool(first) and first[0][1:] == (True, 2),
            f"{case}: first viewer started on a Main10 keyframe and stayed connected")
    verdict(sdr.get("exit") == 0 and len(second) >= 3 and second[0][1:] == (True, 1)
            and all(profile == 1 for _, _, profile in second),
            f"{case}: joining viewer received a Main keyframe and continuing SDR, never Main10 ({len(second)} frames)")
    if case == "hung":
        verdict(bool(host.all(PROBE)) and not host.all(ANSWER),
                "the SDR viewer did not need an answer from the hung preflight")
        if second and joining is not None:
            after_leave = [p for t, _, p in first if t >= joining + 9.5]
            verdict(bool(after_leave) and set(after_leave) == {1},
                    "returning to HDR is elective and still waits for permission")
    if case == "refused":
        refusals = host.all(KEPT)
        verdict(len(refusals) == 1, "macOS refused one SDR start without taking down the old HDR picture")
        if refusals and second:
            refused_at = host.start + refusals[0][0]
            before_sdr = [t for t, _, profile in first if refused_at <= t < second[0][0] and profile == 2]
            verdict(len(before_sdr) >= 5, f"the original viewer received {len(before_sdr)} Main10 frames after refusal")
    if joining is not None:
        window = [t for t, _, _ in first if joining - 0.5 <= t < joining + 9]
        longest = max((b - a for a, b in zip(window, window[1:])), default=float("inf"))
        verdict(len(window) > 5 and window[-1] >= joining + 8 and longest <= 1.5,
                f"{case}: first viewer's longest frame gap was {longest:.2f}s and it stayed through the join")


def main():
    cases = ("hung", "refused", "permission-refused")
    if len(sys.argv) < 2 or any(case not in cases for case in sys.argv[2:]):
        raise SystemExit(__doc__)
    out = Path(sys.argv[1]).resolve()
    for case in sys.argv[2:] or cases:
        run(out / case, case)
    passed = sum(bool(ok) for ok, _ in live.verdicts)
    print(f"{passed} of {len(live.verdicts)} SDR compatibility verdicts held")
    return passed != len(live.verdicts)


if __name__ == "__main__":
    sys.exit(main())
