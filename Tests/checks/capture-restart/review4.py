#!/usr/bin/env python3
"""Review item 4 static check (portable on Linux without Swift).

Checks the capture start ownership wiring that cannot be compiled here:
- a complete screen frame before the start callback resolves that start as success;
- a frame after timeout never adopts an abandoned stream;
- further starts for the same outstanding picture wish wait 10, 20, 40, 60 s;
- pick/lock/disconnect cancellation, success and pictureDemand(false) reset the wait;
- sound keeps its own wait and existing logs/ownership remain.
Run: python3 Tests/checks/capture-restart/review4.py
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parents[3]

def read(name):
    return (root / "Sources/SillHost" / name).read_text()

window = read("WindowCapture.swift")
owner = read("CaptureLeftoverOwner.swift")
ledger = read("CaptureLeftovers.swift")
audio = read("AudioCapture.swift")
coordinator = read("StreamCoordinator.swift")

def method(text, header):
    start = text.find(header)
    if start < 0:
        return ""
    end = text.find("\n    }", start)
    return text[start:end if end >= 0 else len(text)]

dio = method(window, "func stream(_ stream: SCStream, didOutputSampleBuffer")
start_owner = method(owner, "func start(_ stream: SCStream")
complete_owner = method(owner, "func completeFrame(")
frame_ledger = method(ledger, "mutating func frameCompleted(")
start_wait = method(ledger, "func startWait(")
abandon = method(ledger, "mutating func abandon(")
answered = method(ledger, "mutating func startAnswered(")
demand = method(ledger, "mutating func pictureDemand(")

def ordered(text, parts):
    last = -1
    for part in parts:
        pos = text.find(part)
        if pos < 0 or pos <= last:
            return False
        last = pos
    return True

checks = [
    ("The first valid complete frame is retained before it can resolve startup",
     "owner.sampled(stream)" in dio
     and "owner.completeFrame(stream)" in dio
     and ordered(dio, ["guard type == .screen", "owner.sampled(stream)",
                       "guard let frames = streamLock", "guard status == .complete",
                       "guard let pixelBuffer =", "pendingFrame = (pixelBuffer, pts)",
                       "if picture.first { owner.completeFrame(stream) }"])),
    ("The owner checks the monotonic deadline before adopting a complete frame",
     complete_owner != ""
     and "book.frameCompleted" in complete_owner
     and "DispatchTime.now() >= entry.start.deadline" in complete_owner
     and "book.abandon" in complete_owner
     and complete_owner.find("book.abandon") < complete_owner.find("book.frameCompleted")),
    ("Only a stream still starting is adopted by a complete frame",
     frame_ledger != ""
     and "!owned[i].answeredStart" in frame_ledger
     and "case .starting = owned[i].stage" in frame_ledger
     and "owned[i].stage = .running" in frame_ledger
     and "Update(result: .success(()))" in frame_ledger
     and ".abandoned" not in frame_ledger),
    ("The owner starts a picture wait through the ledger's escalating wait",
     "book.startWait(for: lane, base: seconds)" in start_owner
     and "Start(seconds: book.startWait" in start_owner),
    ("Further picture starts wait 10, 20, 40 and cap at 60 s; sound is unchanged",
     "static var startWaitCap: TimeInterval { 60 }" in ledger
     and start_wait != ""
     and "guard lane == .picture else { return base }" in start_wait
     and "startTimeouts[lane]" in start_wait
     and "Self.startWaitCap" in start_wait
     and "wait = min(wait * 2, cap)" in start_wait),
    ("A timeout advances the wait; cancellation and picture end reset it",
     "if error is CancellationError" in abandon
     and "startTimeouts[entry.lane] = 0" in abandon
     and "startTimeouts[entry.lane, default: 0] += 1" in abandon
     and "startTimeouts[entry.lane] = 0" in answered
     and "startTimeouts[.picture] = 0" in demand),
    ("A different connection's wish does not inherit timed-out start waits",
     "CaptureLeftoverOwner.shared.pictureDemand(false)" in method(coordinator, "func dropPicturePick(")
     and "recovery.pick?.device !== device" in method(coordinator, "func handlePick(")),
    ("Still-frame ownership, ordering, abandoned cleanup and sound/logs are preserved",
     "pendingFrame = (pixelBuffer, pts)" in window
     and "flushPendingFrame(for: stream)" in window
     and "keeping a stream whose start Sill stopped waiting for" in ledger
     and "that abandoned stream sent a sample; stopping it" in ledger
     and "that abandoned start answered; stopping it" in ledger
     and "guard owner.sampled(stream)," in audio
     and "owner.sampled(stream)" in dio),
]

shortcut = method(coordinator, "func handlePick(").split("encoder.requestKeyframe()")[0].rsplit("if source == .desktop", 1)[-1]
checks += [
    ("A same-Desktop permission replay only reuses a capture that still runs",
     "capture.filterStream != nil" in shortcut and "syntheticCapture.isRunning" in shortcut and "!encoder.isDead" in shortcut),
    ("A full picture does not count as the start reply or hide a later running failure",
     "owned[i].answeredStart = true" not in frame_ledger
     and "runningFailure" in answered
     and "runningFailure" in owner and "startFailedAfterFrame" in window),
    ("A launched window is picked only for its original, still-watching connection",
     "launchAsBefore(b, device: connection)" in method(coordinator, "func bringAsBefore(")
     and "pendingLaunch = (bundleID, device)" in method(coordinator, "func launchAsBefore(")
     and "server.pictureWanted(by: pending.device)" in method(coordinator, "func windowsChanged(")
     and "why: .launched, device: pending.device" in method(coordinator, "func windowsChanged(")),
    ("A new picture wish clears the old pause only when it can use a normal slot",
     "if !atCapacity(.picture) { backoffs[.picture] = nil }" in demand
     and "if full && !atCapacity(lane) { backoffs[lane]?.until = now }" in ledger),
]
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("ok: " if ok else "FAIL: ") + name)
sys.exit(1 if failed else 0)
