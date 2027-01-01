#!/bin/bash
# ScreenRecordingAccess (Sources/SillHost) and the catalog's thumbnail cadence (CatalogLook): the shared Screen
# Recording permission check asks macOS's preflight at most once per interval, shares one answer between callers
# (including at the same moment), asks at once when something changed, and survives a short false answer; and the
# count of permission probes and thumbnail captures per simulated minute before and after. Pure: a fake probe and clock.
#   Tests/checks/screen-recording-access/run.sh             compile and run the check
#   Tests/checks/screen-recording-access/run.sh --mutants   one-place mutants; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
rm -f "$out/check"
swiftc -O -package-name sill Sources/SillHost/ScreenRecordingAccess.swift Sources/SillHost/CatalogLook.swift "$here/main.swift" -o "$out/check"
"$out/check"
