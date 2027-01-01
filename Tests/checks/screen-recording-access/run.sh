#!/bin/bash
# ScreenRecordingAccess (Sources/SillHost) and the catalog's thumbnail cadence (CatalogLook) with CaptureRestart: one
# three-state Screen Recording rule (yes, checking, no) shared by every caller, a fresh yes for strict actions while a
# no is being confirmed, the lowest interval, a first caller limited and a stuck check expiring, refusal events with
# their activity, the log line starts the automatic way back reads, thumbnail cadence, cached pictures matched to what
# they were taken of, longest-waiting ordering with 65 windows, the first 15 s of a connection, and a permission refusal
# at the start through the same limited retry. Pure: a fake probe and clock.
#   Tests/checks/screen-recording-access/run.sh             compile and run the check
#   Tests/checks/screen-recording-access/run.sh --mutants   one-place mutants; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
rm -f "$out/check"
swiftc -O -package-name sill Sources/SillHost/ScreenRecordingAccess.swift Sources/SillHost/CatalogLook.swift Sources/SillHost/CaptureRestart.swift Sources/SillHost/AnswerWithin.swift "$here/main.swift" -o "$out/check"
"$out/check"
