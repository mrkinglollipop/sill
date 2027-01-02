#!/bin/bash
# Automatic Away Quality orders sharpness, size and frame rate on a changing link.
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
python3 "$here/software-wiring.py" "$root"
python3 "$here/cadence-wiring.py" "$root"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed '/^import StreamProtocol$/d' Sources/SillHost/LinkJudge.swift > "$tmp/LinkJudge.swift"
swiftc -O -package-name sill "$tmp/LinkJudge.swift" Sources/StreamProtocol/{HostSettings,HDR}.swift \
    Sources/SillHost/{AutoBitrate,AutoAwayQuality}.swift "$here/main.swift" -o "$out/check"
"$out/check"