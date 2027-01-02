"""Check the host wiring for the software-away policy without Swift or a Mac."""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[3]
host = (root / "Sources/SillHost/StreamCoordinator.swift").read_text()
policy = (root / "Sources/SillHost/AutoAwayQuality.swift").read_text()

cases = [
    ("the actual encoder choice reaches the away rule",
     re.search(r"AutoAwayQuality\.Limits\([^;\n]*scale: Double\(scale\), rates: rates,\s*softwareEncoder: useSoftwareEncoder", host)),
    ("opening size is selected by the software rule",
     re.search(r"if protectOpening\s*\{[^{}]*Self\.openingScale\([^)]*softwareEncoder: limits\.softwareEncoder", policy)),
    ("the watchdog resets software quality before it retries",
     re.search(r"if enc\.software\s*\{\s*softwareAwayAuto\?\.softwareEncoderStalled\(\)", host)),
    ("hardware keeps a separate running quality choice",
     re.search(r"get\s*\{\s*useSoftwareEncoder\s*\?\s*softwareAwayAuto\s*:\s*hardwareAwayAuto\s*\}", host)),
    ("hardware probes use the hardware choice, not the software opening",
     re.search(r"let hardwareKnob = awayRunning[^\n]*hardwareAwayAuto", host)
     and "CaptureScale.effective(knob: hardwareKnob" in host),
    ("the sample and refused-average paths cannot change another encoder mode",
     "hasLiveCapture, encoder.software == useSoftwareEncoder" in host
     and "guard encoder === enc, enc.software == useSoftwareEncoder" in host),
    ("a larger picture needs elective admission, but watchdog recovery does not",
     "if replace, deferElectiveRestart(active, replay: false)" in host
     and "deferElectiveRestart" not in host.split("private func encoderHung(", 1)[1]
                                                    .split("private func enterSoftwareFallback(", 1)[0]),
    ("returning to Home clears both Away choices",
     "if !away || next.awayBitrate" in host and "clearAwayQuality()" in host
     and "awayRunning ? awayAuto?.choice : nil" in host),

]
for name, passed in cases:
    print(f"{'ok  ' if passed else 'FAIL'} {name}")
sys.exit(0 if all(passed for _, passed in cases) else 1)