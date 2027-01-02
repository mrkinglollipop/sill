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
    "? paceRemote(client, message: message, data: data, uptime: uptime, onTaken: onTaken)",
    ": paceRemoteLAN(client, message: message, data: data, onTaken: onTaken)",
]
if not all(piece in video for piece in required):
    sys.exit("FAIL only a remote-door viewer classified away should get the time-based video queue")
if "return client.route.isAway" not in source:
    sys.exit("FAIL source pacing should share the route's away classification")
print("ok away gets time-based video pacing; a LAN viewer through the remote door keeps its prior pacing")
for name in ("paceRemote", "paceRemoteLAN"):
    method = source.split(f"private func {name}(", 1)[1].split("\n    }", 1)[0]
    if "send(data, to: client, isFrame: true, isKeyframe: message.isKeyframe, onTaken: onTaken)" not in method:
        sys.exit(f"FAIL {name} dropped the keyframe transport callback")
if "if error == nil { onTaken?() }" not in source:
    sys.exit("FAIL transport failure must not release Desktop positions")
print("ok both remote-door pacing paths notify Desktop input only after transport accepts a keyframe")

PY
