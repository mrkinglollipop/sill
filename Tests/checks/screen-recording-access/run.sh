#!/bin/bash
# The shared nonblocking preflight with a fake service and clock, plus the catalog's thumbnail
# cadence and CaptureRestart's permission retry. See README.md for coordinator loopback coverage.
#   Tests/checks/screen-recording-access/run.sh             compile and run the check
#   Tests/checks/screen-recording-access/run.sh --mutants   one-place mutants; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
rm -f "$out/check"
swiftc -O -package-name sill Sources/SillHost/ScreenRecordingAccess.swift Sources/SillHost/CatalogLook.swift Sources/SillHost/CaptureRestart.swift Sources/SillHost/AnswerWithin.swift "$here/main.swift" -o "$out/check"
"$out/check"
