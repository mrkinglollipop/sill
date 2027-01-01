"""One-place mutants of ScreenRecordingAccess.swift, CatalogLook.swift and CaptureRestart.swift: each changes one
file in one place, is compiled with the check (main.swift) and must make the check fail.
usage: mutants.py [PREFIX…]"""
import os, subprocess, sys
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))
OUT = os.path.join(ROOT, ".build", "checks", "screen-recording-access")
os.makedirs(OUT, exist_ok=True)
GATE = "Sources/SillHost/ScreenRecordingAccess.swift"
LOOK = "Sources/SillHost/CatalogLook.swift"
RESTART = "Sources/SillHost/CaptureRestart.swift"
BASE = [GATE, LOOK, "Sources/SillHost/AnswerWithin.swift", RESTART]
MUTANTS = [
    (GATE, "G1 no cache: asks every time", "            return now - lastAttemptAt >= ScreenRecordingAccess.minimumInterval\n",
     "            return true\n"),
    (GATE, "G2 a shorter interval", "    package static let minimumInterval: TimeInterval = 5\n",
     "    package static let minimumInterval: TimeInterval = 1\n"),
    (GATE, "G3 a false is believed at once", "            if confirmed == true {\n                guard let pending = pendingRefusalAt else {\n",
     "            if confirmed == true, false {\n                guard let pending = pendingRefusalAt else {\n"),
    (GATE, "G4 the confirmation second is skipped", "    package static let refusalConfirmation: TimeInterval = 1\n",
     "    package static let refusalConfirmation: TimeInterval = 0\n"),
    (GATE, "G5 a fresh check does not ask at once", "            if force { return true }\n",
     "            if false { return true }\n"),
    (GATE, "G6 a strict action ignores the confirmation second", "            if let pending = pendingRefusalAt { return now - pending >= ScreenRecordingAccess.refusalConfirmation }\n            if force { return true }\n",
     "            if force { return true }\n            if let pending = pendingRefusalAt { return now - pending >= ScreenRecordingAccess.refusalConfirmation }\n"),
    (GATE, "G7 a waiter asks again instead of sharing", "        if probing {\n            let generation = probeGeneration\n",
     "        if false && probing {\n            let generation = probeGeneration\n"),
    (GATE, "G8 a momentary no not said", "                    return .momentaryNo\n", "                    return nil\n"),
    (GATE, "G9 a confirmed no not said", "                return .confirmedNo\n", "                return nil\n"),
    (GATE, "G10 a stuck probe never expires", "        probing = false\n        probeGeneration &+= 1\n        policy.expire()\n",
     "        policy.expire()\n"),
    (LOOK, "T1 static thumbnails back to 6 s", "    static let thumbnailInterval: TimeInterval = 15\n",
     "    static let thumbnailInterval: TimeInterval = 6\n"),
    (LOOK, "T2 a new window waits", "        guard let age, !changed else { return true }\n",
     "        guard let age else { return false }\n        if changed { return true }\n"),
    (LOOK, "T3 a new window held back by the static cap", "        !unchangedStatic || used < limit\n",
     "        used < limit\n"),
    (LOOK, "T4 a cached picture's refresh taken at once", "        return hasStamp ? sameInfo : hasCachedPicture\n",
     "        return hasStamp ? sameInfo : false\n"),
    (LOOK, "T5 back windows before front windows", "            if ra != rb { return ra < rb }\n",
     "            if ra != rb { return ra > rb }\n"),
    (LOOK, "T6 longest waiting not first", "            if wa != wb { return wa > wb }\n",
     "            if false && wa != wb { return wa > wb }\n"),
    (LOOK, "T7 urgent windows not first", "            if ua != ub { return ua }\n",
     "            if false && ua != ub { return ua }\n"),
    (LOOK, "T8 a cached picture matched by window number only", "        cached == current\n",
     "        cached?.id == current.id\n"),
    (LOOK, "T9 the momentary line's start", "return \"Capture: macOS answered the Screen Recording check no for a moment while ",
     "return \"Capture: macOS answered the Screen Recording check no while "),
    (LOOK, "T10 the confirmed line's start", "return \"Capture: macOS now answers the Screen Recording check no while ",
     "return \"Capture: macOS now answers the Screen Recording check no for a moment while "),
    (RESTART, "R1 a permission refusal not retried though allowed", "        if cause == .permission, permissionAllowed { return true }\n",
     "        if cause == .permission, permissionAllowed, false { return true }\n"),
]
caught = 0
for path, name, old, new in MUTANTS:
    src = open(os.path.join(ROOT, path)).read()
    if src.count(old) != 1:
        print(f"NOT APPLIED {name}: pattern found {src.count(old)} times", flush=True)
        continue
    mutant = os.path.join(OUT, "mutant.swift")
    with open(mutant, "w") as f:
        f.write(src.replace(old, new))
    files = [mutant if f == path else os.path.join(ROOT, f) for f in BASE]
    cmd = ["swiftc", "-O", "-package-name", "sill"] + files + [os.path.join(SP, "main.swift"), "-o", os.path.join(OUT, "mutant")]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        print(f"NOT COMPILED {name}: {r.stderr.splitlines()[-1] if r.stderr else ''}", flush=True)
        continue
    r = subprocess.run([os.path.join(OUT, "mutant")], capture_output=True, text=True, timeout=120)
    if r.returncode != 0:
        caught += 1
        print(f"caught {name}", flush=True)
    else:
        print(f"MISSED {name}", flush=True)
print(f"mutants caught: {caught} of {len(MUTANTS)}")
sys.exit(0 if caught == len(MUTANTS) else 1)
