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
    ("A watching SDR peer's first picture goes to recovery before optional HDR changes",
     "if needsSDRPicture" in body(coordinator, "lookAtHDR")
     and "await self.recoverSDRPicture()" in body(coordinator, "lookAtHDR")
     and body(coordinator, "lookAtHDR").find("if needsSDRPicture")
         < body(coordinator, "lookAtHDR").find("deferElectiveRestart")),
    ("An SDR replacement is tried and committed before the old capture is retired",
     "requiresStartAnswer: replacement != nil" in body(coordinator, "startCaptureForPipeline")
     and "guard incoming.hasBufferedSDRFrame" in body(coordinator, "startCaptureForPipeline")
     and "if picture.first, picture.earlyStart { owner.completeFrame(stream) }" in window
     and 0 <= body(coordinator, "startCaptureForPipeline").find("try incoming.commit()")
         < body(coordinator, "startCaptureForPipeline").find("capture = incoming")),
    ("A hung compatibility start cannot consume every retry slot beside the current picture",
     "atCapacity(lane, keeping: keeping)" in body(read("CaptureLeftovers"), "canStart")
     and "atCapacity(lane, keeping: keeping)" in body(read("CaptureLeftovers"), "admit")
     and "owner.start(" in body(window, "start")
     and "keeping: keeping" in body(window, "start")
     and "canStartPicture(keeping: keeping)" in body(coordinator, "recoverSDRPicture")),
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
     and "try incoming.commit()" in body(coordinator, "startCaptureForPipeline")
     and 0 <= coordinator.rfind("try await startCaptureForPipeline", 0, coordinator.find("capture.publishFrames()"))
     < coordinator.rfind("active = source", 0, coordinator.find("capture.publishFrames()"))),
    ("A discarded frame cannot force the replacement to change HDR",
     "onWrongCurve?(stream, what)" in window and "self.capture.filterStream === stream" in coordinator),
    ("The host can recover without needing the device to try again",
     "CaptureLeftoverOwner.shared.canStartPicture()" in body(coordinator, "retryPictureWhenReady")
     and "await self.select(demand.source" in body(coordinator, "retryPictureWhenReady")),
    ("Sound waits for a free slot instead of entering the failure retry interval",
     "catch is CaptureLeftoverOwner.Book.Deferred" in audio and "Task.sleep(for: .milliseconds(250))" in audio),
    ("An owned sound timeout keeps the pipeline retry armed",
     "var ownsUnansweredStart: Bool { true }" in audio
     and "error is AnswerWithin.NoAnswer, s.ownsUnansweredStart" in read("AudioPipeline")
     and "failed(key, Self.describe(error), answered: !(error is AnswerWithin.NoAnswer))" in read("AudioPipeline")),
    ("A pick during recovery keeps the user's pick semantics",
     "pictureRecovery?.pick = (why, caller, device)" in coordinator
     and "await self.handlePick(demand.source, why: pick.why, caller: pick.caller, device: device)" in coordinator),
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
     "canServePicturePick(source, device: device)" in body(coordinator, "pictureDemand")
     and "retryPictureWhenReady(source, device: selecting?.device" in body(coordinator, "settledPictureWait")
     and "canServePicturePick(source, device: selecting?.device)" in coordinator
     and "connections[id] === device" in body(coordinator, "canServePicturePick")
     and "!revoked.contains(id)" in body(coordinator, "canServePicturePick")),
    ("A person's different pick queues even before ScreenCaptureKit has a start to cancel",
     "selecting?.target != source || oldTry" in body(coordinator, "handlePick")
     and "let interrupted =" not in body(coordinator, "handlePick")),
    ("An open Desktop start or a Desktop waiting for a slot does not suspend the unlisted-mode rollback",
     "headlessCommittedSize.flatMap" in body(coordinator, "runHeadlessFit")
     and "guard headlessFitCanRun || mismatch" in body(coordinator, "headlessPump")
     and 0 <= body(coordinator, "runHeadlessFit").find("headlessUnlisted.deadline(")
     < body(coordinator, "runHeadlessFit").find("guard headlessFitCanRun else")),
    ("A pending capture cannot replace the last committed rollback size, and the switch tail follows late geometry",
     coordinator.count("headlessCommittedSize =") == 3
     and "headlessCommittedSize = working" in body(coordinator, "picturePublished")
     and "guard self.encoder === enc" in body(coordinator, "picturePublished")
     and "self.headlessPump()" in body(coordinator, "select")
     and "headlessModeListed(live.size)" in body(coordinator, "followDesktopDisplay")),
    ("Desktop input reads the last published geometry; only the current encoder can publish it",
     "desktopInputGeometry" in coordinator[coordinator.index("private var desktopFrame"):coordinator.index("private static func liveBounds")]
     and "self.encoder === enc" in body(coordinator, "picturePublished")),
    ("Only a peer whose new keyframe entered its transport can send Desktop positions",
     "onKeyframeTaken:" in coordinator
     and "shown.viewers.contains(device)" in body(coordinator, "currentSourceRect")
     and "if error == nil { onTaken?() }" in read("StreamServer")),
    ("An abandoned Desktop pick is not inherited; another viewer gets a fresh Desktop",
     "case .desktop" in body(coordinator, "pictureDemand")
     and "server.pictureWanted(by: nil)" in body(coordinator, "pictureDemand")
     and "self.pictureDemand(wanted" in body(coordinator, "retryPictureWhenReady")
     and "cancelPictureRecovery()" not in body(coordinator, "dropPicturePick")),
    ("Display disagreement alone keeps the rollback owed, including with no selecting or connected device",
     "headlessRollbackWanted" not in coordinator
     and "headlessCommittedSize.flatMap" in body(coordinator, "runHeadlessFit")
     and "!connections.isEmpty" not in coordinator[coordinator.index("private var headlessCanSettle"):coordinator.index("private var headlessFitCanRun")]),
    ("An owned timeout does not also arm the ordinary capture-stop retry",
     "guard pictureRecovery == nil else" in body(coordinator, "makeCaptureTry")),
    ("A newer pick of what is starting replaces rather than revives the queued pick",
     "pickArrivedWhileSwitching != nil" in body(coordinator, "handlePick")
     and "if switching, selecting?.target != source || newPicker" in body(coordinator, "handlePick")),
    ("Permission and Bring Desktop retries retain the connection rather than the device name",
     "device: selecting?.device" in body(coordinator, "beginPermissionRetry")
     and "device: requester" in body(coordinator, "makeCaptureTry")
     and "device: connection" in body(coordinator, "bringToDesktop")),
    ("Elective format replays ask about display geometry and fresh viewer demand",
     "deferHeadlessRestart()" in body(coordinator, "deferElectiveRestart")
     and "self.needsViewerFormatChange(source)" in body(coordinator, "retryPictureWhenReady")),
    ("Route and viewport changes replay from fresh demand, even after a slow switch",
     "await self.applyViewerFormat()" in body(coordinator, "watchPermission")
     and "await self.applyViewerFormat()" in body(coordinator, "retryPictureWhenReady")
     and "await self.applyViewerFormat()" in body(coordinator, "headlessPump")
     and "Task { @MainActor in await self.applyViewerFormat() }" in body(coordinator, "select")),
    ("Automatic Away quality asks the common gate before committing a replacement proposal",
     "if replace, deferElectiveRestart(active, replay: false)" in body(coordinator, "qualitySecond")
     and body(coordinator, "qualitySecond").index("if replace, deferElectiveRestart")
         < body(coordinator, "qualitySecond").index("awayAuto = next")
     and "after.bits > encoder.averageCeiling" in body(coordinator, "qualitySecond")
     and "self.retryRefusedAverage(on: enc, error: error)" in coordinator),
    ("A live weak Away viewer can soften the one picture shared with a Home viewer",
     "server.pictureWanted(id: id)" in body(coordinator, "routesChanged")
     and "devicesAway.contains(true)" in body(read("AwayPolicy"), "wanted")
     and "guard watchingAway.contains(id)" in body(coordinator, "qualitySecond")
     and "viewers.max(by: { lessPressure" in body(coordinator, "qualitySecond")
     and "viewers.count == watchingAway.count" in body(coordinator, "qualitySecond")),
    ("All watching screens constrain the one shared picture, including Home screens",
     "let watching = watchingScreens" in body(coordinator, "qualitySecond")
     and "viewers: watching, displayHz: streamDisplayHz" in body(coordinator, "qualitySecond")
     and "viewers: watchingScreens, displayHz: windowHz" in body(coordinator, "select")),
    ("A software watchdog stop leaves one demand-based retry, interruptible by picks or hardware return",
     "retryPictureWhenReady(stopped, why: .encoderRetry, encoderReadyAt: MainWork.uptime() + 30)" in body(coordinator, "select")
     and "await select(.none, why: .encoderStopped)" in body(coordinator, "encoderHung")
     and "recovery.encoderReadyAt == nil" in body(coordinator, "handlePick")
     and "self.useSoftwareEncoder && MainWork.uptime() < $0" in body(coordinator, "retryPictureWhenReady")
     and "tryEncoderPictureAgain" not in coordinator
     and "why: encoderReadyAt == nil ? .captureBack : .encoderRetry" in body(coordinator, "retryPictureWhenReady")),
    ("Only the live encoder after any switch may enter software fallback for prompt errors",
     "let live = enc === encoder && active != .none" in body(coordinator, "encoderHung")
     and "if (!enc.failedByErrors || (live && !switching))," in body(coordinator, "encoderHung")
     and "await encoderHung(enc, attempt: attempt + 1)" in body(coordinator, "encoderHung")
     and "if enc.software {" in body(coordinator, "encoderHung")
     and "softwareRestarts += 1" in body(coordinator, "encoderHung")),
    ("A placeholder or a locked Mac cannot report sustained encoder errors",
     "canRecoverFromErrors: { [gate = lockGate] in picture != .placeholder && !gate.locked }" in coordinator),
    ("No capture restart of the app; recovery checks whether any device wants the picture",
     "server.pictureWanted(by: device)" in body(coordinator, "pictureDemand")
     and "if watching, !waitForEncoder, !self.switching" in body(coordinator, "retryPictureWhenReady")
     and "Reopener" not in body(coordinator, "retryPictureWhenReady")),
    ("A newly admitted Away viewer counts before its catalog adds the connection",
     "server.pictureWanted(id: id)" in body(coordinator, "routesChanged")
     and "connections[id]" not in body(coordinator, "routesChanged")
     and coordinator.index("self.routesChanged(joined: id") < coordinator.index("self.sendCatalog(to: connection)")
     and "pictureViewers.contains(id)" in read("StreamServer")),
    ("If a permission-held pick departs, a stale Desktop source does not suppress recovery",
     "pendingPermissionPick = hasWorkingPicture ? nil : (.desktop, nil, nil)" in body(coordinator, "dropPicturePick")
     and "hasWorkingPicture" in coordinator and "capture.isRunning" in coordinator),
    ("Every elective encoder replacement checks permission and slot before giving up the working picture",
     "deferElectiveRestart(" in body(coordinator, "select")
     and "deferElectiveRestart(" in body(coordinator, "qualitySecond")
     and "deferElectiveRestart(" in body(coordinator, "retryRefusedAverage")
     and "recordingAccess.settled != .yes" in body(coordinator, "deferElectiveRestart")
     and "CaptureLeftoverOwner.shared.canStartPicture()" in body(coordinator, "deferElectiveRestart")
     and "deferElectiveRestart(" not in body(coordinator, "encoderHung")),
    ("An off-console placeholder can change format without waiting on Screen Recording",
     0 <= body(coordinator, "deferElectiveRestart").find(
         "if placeholderStreams, !lockAllowed.display { return false }")
     < body(coordinator, "deferElectiveRestart").find("guard hasLiveCapture")),

]
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("ok: " if ok else "FAIL: ") + name)
sys.exit(bool(failed))
