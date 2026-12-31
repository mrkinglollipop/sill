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
rule(re.search(r"case \.wait:\s*\n\s*if !feedsSystem \{[^}]*back = false", enq) is not None,
     "Picture Smoothing's rejected recovery keyframe does not count as the picture back when it is the only renderer")
rule(re.search(r"guard feedsSystem else \{\s*\n\s*if back, resuming \{ decoder\.keyframeEnqueued\(\) \}", enq) is not None,
     "the decoder waits again when the only renderer refuses the keyframe")

print(f"rules: {sum(rules)} passed, {len(rules) - sum(rules)} failed")
sys.exit(0 if all(rules) else 1)
