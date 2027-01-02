#!/usr/bin/env python3
"""Send a kind 12 report to the real StreamServer and inspect the sample it hands to Automatic Quality.

Build with Scripts/pacing/build.sh --new-only; then:
    Scripts/pacing/away-report.py .build/pacing/new/.build/release/Harness

Only the harness's plain 127.0.0.1 socket is contacted. The test also checks that a
LAN viewer on the remote door sends no samples to the away controller.
"""
import json
from pathlib import Path
import queue
import re
import socket
import struct
import subprocess
import sys
import threading
import time


def report(host, lan):
    args = [host, "--plain", "--report-away-seconds", "--seconds", "5", "--icons", "0", "--thumbs", "0"]
    if lan:
        args += ["--remote-lan"]
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    ready = queue.Queue()
    lines = []

    def collect():
        for line in p.stdout:
            lines.append(line.rstrip())
            m = re.search(r" listening on port (\d+) ", line)
            if m:
                ready.put(int(m[1]))

    thread = threading.Thread(target=collect, daemon=True)
    thread.start()
    try:
        port = ready.get(timeout=10)
        with socket.create_connection(("127.0.0.1", port), timeout=5) as sock:
            payload = json.dumps({"fps": 60, "frameAgeMs": 221, "rttMs": 283, "device": "report fixture"}).encode()
            until = time.monotonic() + 3
            while time.monotonic() < until:
                sock.sendall(struct.pack(">BdBI", 12, time.time(), 0, len(payload)) + payload)
                sock.settimeout(0.4)
                received_until = time.monotonic() + 0.4
                while time.monotonic() < received_until:
                    try:
                        if not sock.recv(65536):
                            break
                    except TimeoutError:
                        break
        p.wait(timeout=8)
        thread.join(timeout=1)
    finally:
        if p.poll() is None:
            p.kill()
            p.wait(timeout=5)
    heard = any("client report fixture: 60 fps, frame age 221 ms, rtt 283 ms" in line for line in lines)
    samples = [line for line in lines if line.startswith("Away second:")]
    expected = len(samples) == 0 if lan else "Away second: age 221 ms" in samples
    print(f"{'ok' if heard and expected else 'FAIL'} {'LAN' if lan else 'away'}: heard={heard}, samples={samples}")
    if not (heard and expected):
        print("\n".join(lines))
    return heard and expected


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    harness = str(Path(sys.argv[1]).resolve(strict=True))
    results = [report(harness, lan=False), report(harness, lan=True)]
    sys.exit(0 if all(results) else 1)
