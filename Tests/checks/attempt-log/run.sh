#!/bin/bash
# Sources/StreamProtocol compiled as one module with the check: the attempt correlation UUID,
# its log lines and the Hello's additive optional `attempt` field (Sources/StreamProtocol/AttemptLog.swift).
#   Tests/checks/attempt-log/run.sh
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
python3 "$here/picture-draw.py"
swiftc -O -wmo Sources/StreamProtocol/*.swift "$here/main.swift" -o "$out/check"
"$out/check"
