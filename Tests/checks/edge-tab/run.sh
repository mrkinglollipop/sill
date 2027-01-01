#!/bin/bash
# The Edge tab's rules (iOSClient/EdgeTabPolicy.swift): tap or drag at 8 pt, snapping to the nearest safe edge,
# remembered places, safe spots clear of the camera, fold, corners, home indicator and keyboard, the menu and
# Screens panel, touch ownership, the idle fade, and the Screens list and switching steps.
#   Tests/checks/edge-tab/run.sh             compile and run the check
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
"${SWIFTC:-swiftc}" -O iOSClient/EdgeTabPolicy.swift iOSClient/FullScreenPolicy.swift iOSClient/DuoPosture.swift iOSClient/PhonePortraitLayout.swift "$here/main.swift" -o "$out/check"
"$out/check"