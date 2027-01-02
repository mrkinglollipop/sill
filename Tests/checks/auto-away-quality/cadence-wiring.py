#!/usr/bin/env python3
"""Ensure optional cadence acts on reported receive and encoder pressure, through the joined gate."""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
host = (root / "Sources/SillHost/StreamCoordinator.swift").read_text()
server = (root / "Sources/SillHost/StreamServer.swift").read_text()
ios = (root / "iOSClient/DiagnosticsHUD.swift").read_text()
wire = (root / "Sources/StreamProtocol/Viewport.swift").read_text()
sweep = host.split("private func qualitySecond(", 1)[1].split("private func retryRefusedAverage", 1)[0]
checks = {
    "every watching away receiver must report headroom": re.search(
        r"let cadenceHasRoom = viewers\.count == watchingAway\.count && viewers\.allSatisfy", sweep),
    "the quality sweep uses the actual encoder sample": "cadenceLoad:" in sweep and "ObjectIdentifier(encoder)" in sweep,
    "the joined elective gate still precedes controller commit": re.search(
        r"if replace, deferElectiveRestart\(active, replay: false\).*?awayAuto = next", sweep, re.S),
    "the startup hold does not cap displays between 60 and 120 Hz":
        "streamRate(for: active, wanted: nominalFPS) == 120" in host.split("private var awayHeldFPS:", 1)[1].split("private var cadenceReading", 1)[0],
    "home viewers retain their existing high cadence request": re.search(
        r"routes\[\$0\]\?\.isAway == false && \(clientFPS\[\$0\] \?\? 0\) > 60", host),
    "a receive gap is optional on the wire and actually reported": "public var frameGapMs: Int?" in wire
        and "stats.frameGapMs = s.frameGapMs" in ios and "stats.frameGapMs" in server,
}
for what, passed in checks.items():
    print(("ok " if passed else "FAIL ") + what)
sys.exit(0 if all(checks.values()) else 1)