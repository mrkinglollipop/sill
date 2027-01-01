"""One-place mutants of ScreenRecordingAccess.swift and CatalogLook.swift: each changes one file in one place, is
compiled with the check (main.swift) and must make the check fail.
usage: mutants.py [PREFIX…]"""
import os, subprocess, sys
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))
OUT = os.path.join(ROOT, ".build", "checks", "screen-recording-access")
os.makedirs(OUT, exist_ok=True)
GATE = "Sources/SillHost/ScreenRecordingAccess.swift"
LOOK = "Sources/SillHost/CatalogLook.swift"
MUTANTS = [
    (GATE, "G1 no cache: asks every time", "            return now - lastProbe >= ScreenRecordingAccess.minimumInterval\n",
     "            return true\n"),
    (GATE, "G2 a shorter interval", "    package static let minimumInterval: TimeInterval = 5\n",
     "    package static let minimumInterval: TimeInterval = 1\n"),
    (GATE, "G3 a false is believed at once", "            if answer == true {\n                guard let pending = pendingRefusalAt else {\n",
     "            if answer == true, false {\n                guard let pending = pendingRefusalAt else {\n"),
    (GATE, "G4 the confirmation second is skipped", "    package static let refusalConfirmation: TimeInterval = 1\n",
     "    package static let refusalConfirmation: TimeInterval = 0\n"),
    (GATE, "G5 refresh does not ask at once", "            if force || answer == nil { return true }\n",
     "            if answer == nil { return true }\n"),
    (GATE, "G6 a waiter asks again instead of sharing", "        if probing {\n            let deadline",
     "        if false && probing {\n            let deadline"),
    (GATE, "G7 the first false is not kept for a second", "                guard let pending = pendingRefusalAt else {\n                    pendingRefusalAt = now          // first false after a true: keep saying true for now\n                    return (true, .momentaryNo)\n                }\n",
     "                guard let pending = pendingRefusalAt else {\n                    answer = false\n                    return (false, .confirmedNo)\n                }\n"),
    (GATE, "G8 a momentary no not said", "                    return (true, .momentaryNo)\n", "                    return (true, nil)\n"),
    (GATE, "G9 a confirmed no not said", "                return (false, .confirmedNo)\n", "                return (false, nil)\n"),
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
]
caught = 0
for path, name, old, new in MUTANTS:
    src = open(os.path.join(ROOT, path)).read()
    if src.count(old) != 1:
        print(f"NOT APPLIED {name}: pattern found {src.count(old)} times", flush=True)
        continue
    with open(os.path.join(OUT, "mutant.swift"), "w") as f:
        f.write(src.replace(old, new))
    r = subprocess.run(["swiftc", "-O", "-package-name", "sill", os.path.join(OUT, "mutant.swift"),
                        os.path.join(ROOT, LOOK if path == GATE else GATE), os.path.join(SP, "main.swift"),
                        "-o", os.path.join(OUT, "mutant")], capture_output=True, text=True)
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
