#!/bin/bash
# Compile the real bounded capture and Desktop/chooser decisions against stand-ins, not AppKit or ScreenCaptureKit.
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
python3 "$here/assemble.py" "$root" > "$out/under-test.swift"
swiftc -Onone -parse-as-library Sources/SillHost/AnswerWithin.swift "$out/under-test.swift" -o "$out/check"
"$out/check"