"""ScreenCaptureKit and coordinator glue that cannot run in the pure timing test."""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
overrides = dict(a.split("=", 1) for a in sys.argv[2:])

def read(name):
    path = "Sources/SillHost/" + name + ".swift"
    return pathlib.Path(overrides.get(path, root / path)).read_text()

window, audio, owner, coordinator = map(read, ("WindowCapture", "AudioCapture", "CaptureLeftoverOwner", "StreamCoordinator"))

def body(text, name):
    match = re.search(r"func " + name + r"\(.*?\n    }", text, re.S)
    return match[0] if match else ""

checks = [
    ("A 7 s answer is within the original picture wait", "static let startAnswer: TimeInterval = 10" in window),
    ("A replacement can never adopt a past capture or its filter", "owner.claim" not in window and "struct CaptureStartKey" not in owner),
    ("A different pick or connection cancels the current start before the queued pick runs",
     "if switching, selecting?.target != source || newPicker { capture.cancelPendingStart() }" in body(coordinator, "handlePick")
     and "let newPicker = device != nil && selecting?.device !== device" in body(coordinator, "handlePick")),
    ("A lock cancels the current start even during a switch", "capture.cancelPendingStart()" in body(coordinator, "lockChanged")),
    ("The last disconnect cancels a pending capture", "self.capture.cancelPendingStart()" in coordinator),
    ("Screen and sound samples reach the owner, even for an abandoned stream",
     all("owner.sampled(stream)" in body(text, "stream") for text in (window, audio))),
    ("A pending or abandoned capture is never used again after quit begins",
     all("beginQuit(" in body(coordinator, name) for name in ("shutdownForExit", "releaseKeysForExit"))),
    ("No caller of the owner waits on macOS's stop call", "stopQueue.async" in owner),
    ("A still screen's first picture waits for commit, and can go out without another sample",
     "pendingFrame = (pixelBuffer, pts)" in window and "queue.async { [weak self] in self?.flushPendingFrame" in window
     and 0 <= coordinator.find("active = source", coordinator.find("try capture.commit()"))
     < coordinator.find("capture.publishFrames()")),
    ("A discarded frame cannot force the replacement to change HDR",
     "onWrongCurve?(stream, what)" in window and "self.capture.filterStream === stream" in coordinator),
    ("The host can recover without needing the device to try again",
     "CaptureLeftoverOwner.shared.canStartPicture()" in body(coordinator, "retryPictureWhenReady")
     and "await self.select(source" in body(coordinator, "retryPictureWhenReady")),
    ("Sound waits for a free slot instead of entering the failure retry interval",
     "catch is CaptureLeftoverOwner.Book.Deferred" in audio and "Task.sleep(for: .milliseconds(250))" in audio),
    ("An owned sound timeout keeps the pipeline retry armed",
     "var ownsUnansweredStart: Bool { true }" in audio
     and "error is AnswerWithin.NoAnswer, s.ownsUnansweredStart" in read("AudioPipeline")
     and "failed(key, Self.describe(error), answered: !(error is AnswerWithin.NoAnswer))" in read("AudioPipeline")),
    ("A pick during recovery keeps the user's pick semantics",
     "pictureRecovery?.pick = (why, caller, device)" in coordinator
     and "await self.handlePick(source, why: pick.why, caller: pick.caller, device: pick.device)" in coordinator),
    ("Quit closes admission even when the app needs to leave full screen first",
     "beginQuit()" in body(coordinator, "quitBegins")),
    ("The owner retains its sample/delegate receiver across abandonment",
     all("owner.start(stream, output: self" in text for text in (window, audio))
     and "let output: AnyObject" in owner and "Entry(of: of, stream: stream, output: output" in owner),
    ("A minute of locked failures cannot create another lock correction",
     "lockEnforcementOwed = true" in body(coordinator, "enforceLock")
     and "if lockEnforcementOwed" in body(coordinator, "select")
     and "lockEnforcementOwed = false" in body(coordinator, "select")),
    ("A device's automatic Desktop request cannot replace a recovering window",
     "ignoresAutomaticDesktop" in body(coordinator, "handle")
     and "pictureRecovery?.source" in body(coordinator, "handle")),
    ("A reconnect's pick queues while the previous selection switches to nothing",
     "selecting?.target != source || oldTry" in body(coordinator, "handlePick") and "pickArrivedFrom = device" in body(coordinator, "handlePick")),
    ("A queued reconnect is checked against its live connection, not only a delayed count",
     "pickArrivedFrom.flatMap" in body(coordinator, "select") and "self.pickArrivedFrom.flatMap" in coordinator),
    ("A pick waiting for a start slot is never inherited by a different device",
     "guard self.canServePicturePick(source, device: pick?.device) else { break }" in body(coordinator, "retryPictureWhenReady")
     and "retryPictureWhenReady(source, device: selecting?.device" in body(coordinator, "settledPictureWait")
     and "canServePicturePick(source, device: selecting?.device)" in coordinator
     and "connections[id] === device" in body(coordinator, "canServePicturePick")
     and "!revoked.contains(id)" in body(coordinator, "canServePicturePick")),
    ("A person's different pick queues even before ScreenCaptureKit has a start to cancel",
     "selecting?.target != source || oldTry" in body(coordinator, "handlePick")
     and "let interrupted =" not in body(coordinator, "handlePick")),
    ("An open Desktop start or a Desktop waiting for a slot does not suspend the unlisted-mode rollback",
     "selecting.target == .desktop" in coordinator and "pictureRecovery?.source == .desktop" in coordinator
     and "guard headlessFitCanRun || mismatch" in body(coordinator, "headlessPump")
     and 0 <= body(coordinator, "runHeadlessFit").find("headlessUnlisted.deadline(")
     < body(coordinator, "runHeadlessFit").find("guard headlessFitCanRun else")),
    ("A pending capture cannot replace the last committed rollback size, and the switch tail follows late geometry",
     coordinator.count("headlessCommittedSize =") == 3
     and coordinator.find("try capture.commit()") < coordinator.find("headlessCommittedSize =")
     < coordinator.find("capture.publishFrames()")
     and "self.headlessPump()" in body(coordinator, "select")
     and "headlessModeListed(live.size)" in body(coordinator, "followDesktopDisplay")),
    ("No capture restart of the app; recovery checks whether any device wants the picture",
     "self.server.pictureWanted(by: pick?.device)" in body(coordinator, "retryPictureWhenReady")
     and "if watching, !self.switching" in body(coordinator, "retryPictureWhenReady")
     and "Reopener" not in body(coordinator, "retryPictureWhenReady")),
]
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("ok: " if ok else "FAIL: ") + name)
sys.exit(bool(failed))
