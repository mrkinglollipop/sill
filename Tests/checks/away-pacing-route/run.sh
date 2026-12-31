#!/bin/bash
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
python3 - "$root/Sources/SillHost/StreamServer.swift" <<'PY'
import pathlib
import sys

source = pathlib.Path(sys.argv[1]).read_text()
video = source.split("if message.kind == .frame, evicts(", 1)[1].split("let mayAsk", 1)[0]
required = [
    "client.route.isAway",
    "? paceRemote(client, message: message, data: data, uptime: uptime)",
    ": paceRemoteLAN(client, message: message, data: data)",
]
if not all(piece in video for piece in required):
    sys.exit("FAIL only a remote-door viewer classified away should get the time-based video queue")
if "return client.route.isAway" not in source:
    sys.exit("FAIL source pacing should share the route's away classification")
print("ok away gets time-based video pacing; a LAN viewer through the remote door keeps its prior pacing")
PY
