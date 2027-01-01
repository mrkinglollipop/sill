"""Wiring rules for HEVC recovery, which the compiled check cannot see: the display view and the
client. usage: rules.py [ROOT]"""
import os, re, sys
root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
def code(p):
    t = open(os.path.join(root, p), encoding="utf-8").read()
    return "\n".join(re.sub(r"(^|\s)//.*", "", l) for l in t.split("\n"))
rules = []
def rule(ok, name):
    rules.append(bool(ok)); print(("ok   " if ok else "FAIL ") + name)

client = code("iOSClient/StreamClient.swift")
active = client[client.index("var active: StreamSource = .none {"):]
active = active[:active.index("\n    }\n")]
rule("if active != .none { considerKeyframeAsk() }" in active,
     "a session whose source becomes active reconsiders an open recovery (first frame failed before active was known)")
view = code("iOSClient/HEVCDisplayView.swift")
enq = view[view.index("func enqueue("):]
enq = enq[:enq.index("\n    private static func makeSample")]
rule("PictureRecovery.Route(feedsSystem: feedsSystem, ownRenderer: ownRenderer != nil, hdr: hdr.isOn)" in enq,
     "the display view gives the pure stand-in its actual route, HDR and Picture in Picture included")
rule("var back = resuming" not in enq and re.search(r"case \.wait:\s*own = \.refused", enq) is not None,
     "a Picture Smoothing refusal is the renderer's outcome, never the hidden system layer's acceptance")
for needed in ["PictureRecovery.decide(", "decision.waited", "decision.keyframeReached", "decision.pictureBack", "decision.feedSystem"]:
    rule(needed in enq, f"the display view acts on the pure decision ({needed})")
rule("droppingKeyframe: resuming && visibleTook" in enq,
     "a keyframe the system layer's flush drops says the picture back only when the visible path took it")

print(f"rules: {sum(rules)} passed, {len(rules) - sum(rules)} failed")
sys.exit(0 if all(rules) else 1)
