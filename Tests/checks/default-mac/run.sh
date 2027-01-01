#!/bin/bash
# DefaultMacPolicy (iOSClient), the Mac a cold launch opens to: the choice kept on this device, the
# route order (home first, Remote Access next), quiet retries that stop, the words; and the app's
# wiring of it as text.
#   Tests/checks/default-mac/run.sh             compile and run the check
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
rm -f "$out/check"
swiftc -O iOSClient/DefaultMacPolicy.swift "$here/main.swift" -o "$out/check"
"$out/check" iOSClient/StreamClient+DefaultMac.swift iOSClient/StreamClient.swift iOSClient/ContentView.swift iOSClient/HostSettingsPanel.swift iOSClient/SettingsMenus.swift iOSClient/StreamClient+QuickOpen.swift iOSClient/StreamClient+Remote.swift
python3 "$here/ownership.py"
