#!/usr/bin/env python3
"""Synthetic coordinator preflight checks. Builds no display and never asks macOS for Screen Recording.

    Scripts/capture-check/permission.py OUT [0.6|3|30|hang|reconnect ...]

Needs .build/release/SillHost, as live.py does. Each delay is used for *every* preflight that host
makes. A scripted stop and a real protocol pick/viewport run through StreamCoordinator.
"""
import os
from pathlib import Path
import re
import sys
import time

from live import Client, Host, START, STOPPED, verdict, verdicts


def put(path, text):
    scratch = path.with_suffix(".next")
    scratch.write_text(text + "\n")
    scratch.replace(path)


def wait_for(host, pattern, after=0, timeout=15):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        at = host.first(pattern, after)
        if at is not None:
            return at
        time.sleep(0.05)
    return None


PROBE = r"TEST ONLY: Screen Recording probe started"
YES = r"TEST ONLY: Screen Recording probe answered yes"
CONFIRMED = r"Capture: macOS now answers the Screen Recording check no while "
MADE = r"Headless display:.*created|Headless display:.*virtual Desktop display.*for this Mac"
BACK = r"Capture: the whole desktop streams again"
SHORT = 18


def delayed(out, length):
    script = Path(out, f"probe-{length}.txt")
    put(script, f"{length} yes")
    display = Path(out, f"display-{length}.txt")
    put(display, "standin")
    # For short delays, let the normal five-second interval run out before forcing a capture
    # restart, so recovery itself asks macOS a slow question. For long delays the original
    # unanswered probe is the one recovery shares.
    stop_after = 4 if length in ("30", "hang") else 9
    env = {"SILL_TEST_SCREEN_RECORDING": str(script), "SILL_TEST_HEADLESS": str(display),
           "SILL_TEST_CAPTURE_STOP": f"{stop_after}:-3801"}
    h = Host(out, length, env)
    try:
        probe = wait_for(h, PROBE, timeout=5)
        verdict(probe is not None, f"{length}: the screenless host starts a preflight at launch")
        at = time.time() - h.start
        client = Client(h, out, length, at, 38 if length == "30" else SHORT)
        client.join()
        stop = h.first(STOPPED)
        back = h.first(BACK, after=stop or 0)
        verdict(bool(h.all(MADE)), f"{length}: the device's Desktop pick makes the headless display")
        verdict(client.frames_between(at, stop or at) > 0, f"{length}: first connection receives frames")
        verdict(stop is not None and back is not None and back - stop < 3,
                f"{length}: a refused capture restarts without waiting on preflight ({stop}, {back})")
        verdict(back is not None and client.frames_between(back + 1, back + 5) > 0,
                f"{length}: the receiver gets frames after the restart")
        if length in ("0.6", "3"):
            verdict(stop is not None and len(h.all(PROBE)) >= 2,
                    f"{length}: a second slow preflight is exercised during the session")
        if length in ("30", "hang"):
            first_answer = h.first(YES)
            verdict(back is not None and (first_answer is None or back < first_answer),
                    f"{length}: launch, first connection and recovery progress before the probe returns")
            if length == "30":
                verdict(first_answer is not None and probe is not None and first_answer - probe >= 29.0,
                        "30: worker really was still waiting on the original probe")
            else:
                verdict(first_answer is None and len(h.all(PROBE)) == 1, "hang: no replacement preflights pile up")
    finally:
        h.stop()


def rate(out, *, reverted=False):
    label = "rate-reverted" if reverted else "rate"
    path = Path(out, f"{label}-probe.txt")
    put(path, "8 yes")
    h = Host(out, label, {"SILL_TEST_SCREEN_RECORDING": str(path)})
    try:
        at = time.time() - h.start
        rates = ("--fps-after=40@2", "--fps-after=60@4") if reverted else ("--fps=30", "--fps-after=40@3")
        c = Client(h, out, label, at, 16, rates)
        c.join()
        answer = h.first(YES)
        starts = h.all(START)
        verdict(answer is not None and bool(starts) and starts[0][0] < answer, "rate: starts at the first rate while checking")
        verdict(answer is not None and not [t for t, _ in starts[1:] if t < answer],
                "rate: the viewport's new rate doesn't cut the old stream while checking")
        verdict(c.frames_between(at + 4, answer or at + 7) > 0, "rate: frames still arrive at the old rate")
        if reverted:
            verdict(answer is not None and len(starts) == 1,
                    "rate reverted: permission settling doesn't restart the unchanged picture")
        else:
            verdict(answer is not None and any(t >= answer and re.search(r"@40 fps", line) for t, line in starts),
                    "rate: the new rate is applied when the answer arrives")
    finally:
        h.stop()


def reconnect(out):
    path = Path(out, "reconnect-probe.txt")
    put(path, "0 yes")
    h = Host(out, "reconnect", {"SILL_TEST_SCREEN_RECORDING": str(path),
                              "SILL_TEST_CAPTURE_STOP": "7:-3801,start:-3801*2"})
    first = second = None
    try:
        verdict(wait_for(h, YES) is not None, "reconnect: first probe allowed capture")
        at = time.time() - h.start
        first = Client(h, out, "before-refusal", at, 13)
        put(path, "0 no")
        no = wait_for(h, CONFIRMED, timeout=14)
        verdict(no is not None, "reconnect: repeated no is confirmed while a recovery is pending")
        first.join()
        at = time.time() - h.start
        second = Client(h, out, "after-refusal", at, 15)
        # The real check still says no for this connection's initial pick. Restore it without sending another pick.
        time.sleep(2)
        put(path, "0 yes")
        second.join()
        verdict(not h.all(START, after=at, before=at + 2), "reconnect: no real attempt while permission is confirmed denied")
        verdict(second.frames_between(at + 3, at + 15) > 0,
                "reconnect: the new connection resumes automatically when permission returns")
    finally:
        if first: first.join()
        if second: second.join()
        h.stop()


if __name__ == "__main__":
    out = os.path.abspath(sys.argv[1])
    os.makedirs(out, exist_ok=True)
    for which in sys.argv[2:] or ["0.6", "3", "30", "hang", "rate", "rate-reverted", "reconnect"]:
        print(f"== {which}", flush=True)
        if which == "reconnect": reconnect(out)
        elif which in ("rate", "rate-reverted"): rate(out, reverted=which == "rate-reverted")
        elif which in ("0.6", "3", "30", "hang"): delayed(out, which)
        else: raise SystemExit(f"unknown case: {which}")
    bad = sum(not ok for ok, _ in verdicts)
    print(f"{len(verdicts) - bad} of {len(verdicts)} verdicts ok")
    sys.exit(bool(bad))