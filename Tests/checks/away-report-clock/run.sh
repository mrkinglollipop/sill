#!/bin/bash
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
python3 - "$root/Sources/SillHost/StreamServer.swift" <<'PY'
import pathlib
import re
import sys

server = pathlib.Path(sys.argv[1]).read_text()
sweep = server.split("private func sweep() {", 1)[1].split("let since = lastSweepAt", 1)[0]
read = re.search(r"let usual = client\.remoteUsualAge\.flatMap \{ (\w+) - \$0\.at < 1\.6", server)
write = re.search(r"client\.remoteUsualAge = AutoBitrate\.usual\(.*?\)\.map \{ \(\$0, (\w+)\) \}", server)
stats = server.split("if let stats = Wire.decode(ClientStats.self", 1)[-1].split("self.onClientStats?(c, stats)", 1)[0]

def monotonic(var, scope):
    return re.search(rf"let {var} = ProcessInfo\.processInfo\.systemUptime\b", scope)

if not (read and write and monotonic(read[1], sweep) and monotonic(write[1], stats)):
    sys.exit("FAIL the device's frame age is recorded and read on the same monotonic clock")
print("ok a fresh kind 12 frame age reaches the away link sweep on its monotonic clock")
PY
