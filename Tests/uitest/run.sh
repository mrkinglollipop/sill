#!/bin/bash
# Full screen's Edge tab real-touch UI tests and loopback checks. Builds the throwaway XCUITest project around
# SILL_APP (Debug simulator Sill.app) and SILLHOST (release SillHost) and runs it on UDID (or a simulator it
# creates and deletes). See Tests/uitest/README.md.
#   SILL_APP=/path/Sill.app SILLHOST=/path/SillHost Tests/uitest/run.sh OUT
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
exec python3 "$here/run.py" "$@"
