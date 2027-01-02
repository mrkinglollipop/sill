"""Mutants of CaptureRestart.swift, AnswerWithin.swift and CaptureStart.swift (Sources/SillHost): each changes one file in one place, is
compiled with the check (main.swift) and must make it fail. A mutant that does not compile is not counted as caught; one
whose check runs past 120 s (a wait that never ends) is.
usage: mutants.py [PREFIX…]   (only the mutants whose names begin with one of these: S for CaptureStart's)"""
import os, subprocess, sys
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))   # the repository
OUT = os.path.join(ROOT, ".build", "checks", "capture-restart")
os.makedirs(OUT, exist_ok=True)
RULE = "Sources/SillHost/CaptureRestart.swift"
WAIT = "Sources/SillHost/AnswerWithin.swift"
START = "Sources/SillHost/CaptureStart.swift"
LEFT = "Sources/SillHost/CaptureLeftovers.swift"
OWNER = "Sources/SillHost/CaptureLeftoverOwner.swift"
COORD = "Sources/SillHost/StreamCoordinator.swift"   # read by the check, not compiled
RETRIED = "        case .person, .permission: return false\n        case .system, .interrupted, .gone, .noAnswer, .other: return true\n"
FIRST_TRY = "        return Decision(deselect: !Self.restartsInPlace(cause), tryIn: delay,\n"
INPLACE = "        case .interrupted, .noAnswer: return false\n        default: return true\n"
NEW_COUNT = "        if ran.map({ $0 >= Self.lasted }) ?? true {\n"
DUE = "        guard p == plan, phase == .trying, wanted != nil else { return (nil, Decision()) }\n"
REASON = "        case .noAnswer?, .interrupted?: return .noAnswer\n        default: return lastTryStarted ? .keepsStopping : .other\n"
LATE = "            guard let g = gaveUpAt, !lateSaid else { return .dropped }\n            lateSaid = true\n            return .late(max(0, t - g))\n"
MUTANTS = [
    # Which stops
    (RULE, "C1 −3821 not the system's", "        case -3821: return .system\n", "        case -3821: return .other(domain, code)\n"),
    (RULE, "C2 −3805 taken for the system's", "        case -3805, -3804: return .interrupted\n", "        case -3804: return .interrupted\n        case -3805: return .system\n"),
    (RULE, "C3 −3804 not the connection", "        case -3805, -3804: return .interrupted\n", "        case -3805: return .interrupted\n"),
    (RULE, "C4 −3815 not gone", "        case -3815, -3814, -3813: return .gone\n", "        case -3814, -3813: return .gone\n"),
    (RULE, "C5 a person's stop started again", RETRIED, "        case .permission: return false\n        case .person, .system, .interrupted, .gone, .noAnswer, .other: return true\n"),
    (RULE, "C6 a refused permission started again", RETRIED, "        case .person: return false\n        case .permission, .system, .interrupted, .gone, .noAnswer, .other: return true\n"),
    (RULE, "C7 an unknown code not started again", RETRIED, "        case .person, .permission, .other: return false\n        case .system, .interrupted, .gone, .noAnswer: return true\n"),
    (RULE, "C8 AnswerWithin's own domain not read", "        if domain == AnswerWithin.NoAnswer.domain { return .noAnswer }\n        guard domain", "        guard domain"),
    (RULE, "C9 any domain's −3821 taken for ScreenCaptureKit's", "        guard domain == streamErrorDomain else { return .other(domain, code) }\n", ""),
    # When, and how often
    (RULE, "C10 the first try at once", "    static let delays: [TimeInterval] = [0.25, 1, 2, 4, 8, 15]\n", "    static let delays: [TimeInterval] = [0, 1, 2, 4, 8, 15]\n"),
    (RULE, "C11 five tries", "    static let delays: [TimeInterval] = [0.25, 1, 2, 4, 8, 15]\n", "    static let delays: [TimeInterval] = [0.25, 1, 2, 4, 8]\n"),
    (RULE, "C12 seven tries", "    static let delays: [TimeInterval] = [0.25, 1, 2, 4, 8, 15]\n", "    static let delays: [TimeInterval] = [0.25, 1, 2, 4, 8, 15, 30]\n"),
    (RULE, "C13 every stop a new count (a capture that dies at once is hammered)", "    static let lasted: TimeInterval = 10\n", "    static let lasted: TimeInterval = 0\n"),
    (RULE, "C14 a minute to begin a new count", "    static let lasted: TimeInterval = 10\n", "    static let lasted: TimeInterval = 60\n"),
    (RULE, "C15 exactly 10 s keeps the count", NEW_COUNT, "        if ran.map({ $0 > Self.lasted }) ?? true {\n"),
    (RULE, "C16 no start seen keeps the count", NEW_COUNT, "        if ran.map({ $0 >= Self.lasted }) ?? false {\n"),
    (RULE, "C17 a try not counted", "        tries += 1\n        return (tries, Decision())\n", "        return (tries + 1, Decision())\n"),
    (RULE, "C18 the restart in place selects nothing first", FIRST_TRY, FIRST_TRY.replace("deselect: !Self.restartsInPlace(cause)", "deselect: true")),
    (RULE, "C18b an interrupted connection: the devices not told at once", FIRST_TRY, FIRST_TRY.replace("deselect: !Self.restartsInPlace(cause)", "deselect: false")),
    (RULE, "C18c no answer restarted in place", INPLACE, "        case .interrupted: return false\n        default: return true\n"),
    (RULE, "C19 the first try's number one too low", "(try \\(tries + 1) of \\(Self.maxTries)).\")\n    }\n\n    /// Whether the try after a stop",
     "(try \\(tries) of \\(Self.maxTries)).\")\n    }\n\n    /// Whether the try after a stop"),
    # Not while
    (RULE, "C20 the lock not read at a stop", "        guard !context.locked else { phase = .idle; return Decision(deselect: true, line: Self.lockedLine) }\n", ""),
    (RULE, "C21 no device not read at a stop", "        guard context.devices > 0 else { phase = .idle; return Decision(deselect: true) }\n", ""),
    (RULE, "C22 a try from an older plan made", DUE, "        guard phase == .trying, wanted != nil else { return (nil, Decision()) }\n"),
    (RULE, "C23 the lock not read at a try's time", "        if context.locked { end(); return (nil, Decision(line: Self.lockedLine)) }    // the lock's placeholder, if up, stays\n", ""),
    (RULE, "C23b the lock's placeholder stopped at a try's time", "        if context.locked { end(); return (nil, Decision(line: Self.lockedLine)) }", "        if context.locked { end(); return (nil, Decision(deselect: true, line: Self.lockedLine)) }"),
    (RULE, "C24 the lock not read just before the select", "        if context.locked { end(); return Decision(line: Self.lockedLine) }\n        return nil\n", "        return nil\n"),
    # Outcomes
    (RULE, "C25 a try that failed at the sixth plans a seventh", "            guard tries < Self.maxTries else { return giveUp(at: now, deselect: true) }\n            let delay = Self.delays[tries]\n            return Decision(tryIn: delay, line: \"Capture: \\(what) didn",
     "            guard tries <= Self.maxTries else { return giveUp(at: now, deselect: true) }\n            let delay = Self.delays[min(tries, Self.maxTries - 1)]\n            return Decision(tryIn: delay, line: \"Capture: \\(what) didn"),
    (RULE, "C26 a window gone stays wanted", "            let line = \"Capture: \\(what) is gone; nothing to start again.\"\n            end()\n",
     "            let line = \"Capture: \\(what) is gone; nothing to start again.\"\n            phase = .idle\n"),
    (RULE, "C27 no display: the stream left as it is", "            return Decision(deselect: true, line: \"Capture: no display is on;", "            return Decision(deselect: false, line: \"Capture: no display is on;"),
    (RULE, "C28 no display not waited for", "    var watchesDisplays: Bool { wanted != nil && (phase == .waitingForDisplay || phase == .gaveUp) }\n",
     "    var watchesDisplays: Bool { wanted != nil && phase == .gaveUp }\n"),
    (RULE, "C29 its stream back not said", "            lastTryStarted = true\n            let since", "            let since"),
    # Giving up, and its words
    (RULE, "C30 an interrupted connection not told to quit and reopen", REASON, "        case .noAnswer?: return .noAnswer\n        default: return lastTryStarted ? .keepsStopping : .other\n"),
    (RULE, "C31 every give-up told to quit and reopen", REASON, "        default: return .noAnswer\n"),
    (RULE, "C32 a capture that keeps stopping not said", REASON, "        case .noAnswer?, .interrupted?: return .noAnswer\n        default: return .other\n"),
    (RULE, "C33 a change of the displays gives no more try", "        tries = min(tries, Self.maxTries - 1)\n", ""),
    (RULE, "C34 a change of the displays tries whatever the rule waits for", "        guard watchesDisplays, context.devices > 0, !context.locked, !context.quitting else { return Decision() }\n",
     "        guard wanted != nil, context.devices > 0, !context.locked, !context.quitting else { return Decision() }\n"),
    (RULE, "C35 the devices gone keep the count", "        end()\n        tries = 0\n        countFrom = nil\n", "        end()\n        countFrom = nil\n"),
    # Picks
    (RULE, "C36 a pick of something else keeps the plan", "        case .trying, .waitingForDisplay, .gaveUp: if source != wanted { end() }\n", "        case .trying, .waitingForDisplay, .gaveUp: if source == nil { end() }\n"),
    (RULE, "C37 a pick keeps a person's stop's words", "        case .stoppedHere: end()\n", "        case .stoppedHere: return\n"),
    # Waking the display first
    (RULE, "C44 a display on woken too", "        wakeAllowed && (displayAsleep || noDisplay)\n", "        wakeAllowed\n"),
    (RULE, "C45 no display, not woken", "        wakeAllowed && (displayAsleep || noDisplay)\n", "        wakeAllowed && displayAsleep\n"),
    (RULE, "C46 woken whatever the lock", "        wakeAllowed && (displayAsleep || noDisplay)\n", "        displayAsleep || noDisplay\n"),
    # The menu's words
    (RULE, "C38 trying shows nothing in the menu", "            default: return String(localized: \"macOS stopped the capture. Starting it again…\")\n", "            default: return nil\n"),
    (RULE, "C39 quit and reopen not said in the menu", "            case .noAnswer: return String(localized: \"macOS’s screen capture isn’t answering. Quit and reopen Sill to stream again.\")\n",
     "            case .noAnswer: return \"The capture couldn’t start again. Pick a window on the device to try again.\"\n"),
    # TEST ONLY: the script
    (RULE, "C40 65 steps taken", "    static let maxSteps = 64\n", "    static let maxSteps = 65\n"),
    (RULE, "C41 any number of seconds taken", "s.isFinite, s >= 0, s <= 600, let code", "s.isFinite, s >= 0, let code"),
    (RULE, "C42 a repeat taken once", "                    count = n\n", ""),
    (RULE, "C43 a host that advertises takes it", "        guard testHost else { return (nil, \"\\(variable) ignored: only a --synthetic host takes it.\") }\n", ""),
    # AnswerWithin
    (WAIT, "A1 the wait never runs out", "                c.resume(throwing: NoAnswer(what: what, seconds: seconds))\n", "                _ = c\n"),
    (WAIT, "A2 the wait ignores its seconds", "            DispatchQueue.global().asyncAfter(deadline: .now() + max(0, seconds)) {\n", "            DispatchQueue.global().asyncAfter(deadline: .now()) {\n"),
    (WAIT, "A3 the first answer does not settle it", "            if !settled { settled = true; return .first }\n", "            if !settled { return .first }\n"),
    (WAIT, "A4 a late answer said every time", LATE, "            guard let g = gaveUpAt else { return .dropped }\n            return .late(max(0, t - g))\n"),
    (WAIT, "A5 a late answer never said", "                case .late(let behind): late?(result, behind)\n", "                case .late: break\n"),
    (WAIT, "A6 the lateness from the wrong moment", LATE, LATE.replace("return .late(max(0, t - g))", "return .late(t)")),
    (WAIT, "A7 the wait's end not kept", "            settled = true\n            gaveUpAt = t\n            return true\n", "            settled = true\n            return true\n"),
    (WAIT, "A8 another domain", "        static let domain = \"Sill.NoAnswer\"\n", "        static let domain = \"Sill.Timeout\"\n"),
    (WAIT, "A9 words to the tenth", "        return \"\\((s * 100).rounded() / 100) s\"\n", "        return \"\\((s * 10).rounded() / 10) s\"\n"),
    (WAIT, "A10 words below 0", "        let s = max(0, seconds)\n", "        let s = seconds\n"),
    # The lock (lockStops)
    (RULE, "K1 a lock screen's Desktop stopped by the lock", "        locked && !(wanted == .desktop && lockScreenStreams)\n", "        locked\n"),
    (RULE, "K2 a window started again under the lock", "        locked && !(wanted == .desktop && lockScreenStreams)\n", "        locked && !lockScreenStreams\n"),
    # A stop at every moment of a start (CaptureStart)
    (START, "S1 the stop after macOS's answer forgotten (#645)", "        pending?.stopped = error\n", "        pending = nil\n"),
    (START, "S2 the stop not kept, the start still to commit", "        pending?.stopped = error\n", ""),
    (START, "S3 commit does not throw the stop", "        if let error = start.stopped { throw error }\n", "        _ = start.stopped\n"),
    (START, "S4 a stream taken away commits", "        guard let start = pending else { throw CancellationError() }\n        pending = nil\n", "        guard let start = pending else { return }\n        pending = nil\n"),
    (START, "S5 commit leaves the start pending", "        guard let start = pending else { throw CancellationError() }\n        pending = nil\n", "        guard let start = pending else { throw CancellationError() }\n"),
    (START, "S6 a replaced stream's stop taken for the current one's", "        guard current === stream else { return .replaced }\n", ""),
    (START, "S7 a stopped stream still the current one", "        guard current === stream else { return .replaced }\n        current = nil\n", "        guard current === stream else { return .replaced }\n"),
    (START, "S8 a stop during the start said as the running stream's", "        return .starting(fail: start.fail)\n", "        return .running\n"),
    (START, "S9 giving up on one ends the next's start", "        if pending?.stream === stream { pending = nil }\n", "        pending = nil\n"),
    (START, "S10 giving up on one lets go of the next", "        if current === stream { current = nil }\n", "        current = nil\n"),
    (START, "S11 a stream given up on still the current one", "        if current === stream { current = nil }\n", ""),
    (START, "S12 a stream taken still the current one", "        defer { current = nil; pending = nil }\n", "        defer { pending = nil }\n"),
    (START, "S13 a stream taken still to commit", "        defer { current = nil; pending = nil }\n", "        defer { current = nil }\n"),
    (COORD, "S14 the coordinator does not commit the start", "            try incoming.commit()\n", ""),
    (COORD, "S15 something awaited between the commit and active", "            try incoming.commit()\n", "            try incoming.commit()\n            await catalog.refreshWindows()\n"),
    (COORD, "S16 the start counted before it holds", "            try incoming.commit()\n", "            captureRestartStarted()\n            try incoming.commit()\n"),
    # Every stream Sill gives up on (CaptureLeftovers)
    (LEFT, "L1 notRunning ignores the domain", "        return e.domain == Self.errorDomain && e.code == Self.notRunningCode\n", "        return e.code == Self.notRunningCode\n"),
    (LEFT, "L2 notRunning ignores the code", "        return e.domain == Self.errorDomain && e.code == Self.notRunningCode\n", "        return e.domain == Self.errorDomain\n"),
    (LEFT, "L3 a stop failure taken for stopped", "        if error == nil || (knownStarted && Self.notRunning(error!)) {\n", "        if true {\n"),
    (LEFT, "L4 −3808 does not confirm a proven stop", "        if error == nil || (knownStarted && Self.notRunning(error!)) {\n", "        if error == nil {\n"),
    (LEFT, "L5 −3808 accepted for a stop asked before the start answer", "        if error == nil || (knownStarted && Self.notRunning(error!)) {\n", "        if error == nil || (entry.answeredStart && Self.notRunning(error!)) {\n"),
    (LEFT, "L6 abandoned samples not stopped", '        return stop(i, because: "that abandoned stream sent a sample; stopping it")\n', "        return Update()\n"),
    (LEFT, "L7 samples before timeout not stopped", "            var update = entry.sampled\n", "            var update = false\n"),
    (LEFT, "L8 an abandoned late answer does not stop", '            return stop(i, because: "that abandoned start answered; stopping it")\n', "            return Update(result: .success(()))\n"),
    (LEFT, "L9 a successful original start not delivered", "            return Update(result: .success(()))\n", "            return Update()\n"),
    (LEFT, "L10 too many starts", "entries.count >= 2 ||", "entries.count >= 3 ||"),
    (LEFT, "L11 failed stops do not wait longer", "        delays[min(max(attempts - 1, 0), delays.count - 1)]\n", "        delays[0]\n"),
    (LEFT, "L12 a failed stop not retried", "        owned[i].stage = .stopping(attempts: attempts, next: now + delay)\n        return [\"\\(entry.tag): stopping the stream failed", "        owned[i].stage = .stopping(attempts: attempts, next: nil)\n        return [\"\\(entry.tag): stopping the stream failed"),
    (LEFT, "L13 an unanswered stop not retried", "        owned[i].stage = .stopping(attempts: attempts, next: now + delay)\n        return [\"\\(entry.tag): macOS did not answer", "        owned[i].stage = .stopping(attempts: attempts, next: nil)\n        return [\"\\(entry.tag): macOS did not answer"),
    (LEFT, "L14 a confirmed stop still held", "            if entry.lane == .picture { lastPictureProgress = now }\n            remove(at: i, now: now)\n", "            if entry.lane == .picture { lastPictureProgress = now }\n"),
    (LEFT, "L15 a stale failure retries", "        guard attempt == attempts, next == nil else { return [] }\n", ""),
    (LEFT, "L26 quit stops an unproven start", "            var update = entry.sampled\n", "            var update = quitting || entry.sampled\n"),
    (LEFT, "L16 a failed stop schedules another try while quitting", "        if quitting {\n            return [\"\\(entry.tag): stopping the stream failed while Sill is quitting", "        if false {\n            return [\"\\(entry.tag): stopping the stream failed while Sill is quitting"),
    (LEFT, "L17 a new stream conceals leftovers", '        return (nextID, open == 0 ? [] : ["\\(lane.rawValue): starting a new stream; \\(Self.openWords(open))."])\n', "        return (nextID, [])\n"),
    (LEFT, "L18 quitting forgets how many were open", "        let count = open\n", "        let count = 0\n"),
    (LEFT, "L19 no wait between starts", "            backoff.until = now + Self.delay(after: backoff.failures)\n", "            backoff.until = now\n"),
    (LEFT, "L20 audio occupies picture slots", "        let entries = owned.filter { $0.lane == lane }\n", "        let entries = owned\n"),
    (LEFT, "L21 starts admitted in quit", "guard !quitting, now >= (backoffs[lane]?.until ?? 0)", "guard now >= (backoffs[lane]?.until ?? 0)"),
    (LEFT, "L22 gives up on an abandoned stream's stop notice", "            return Update(lines: [\"\\(entry.tag): macOS reported the abandoned stream stopped", "            return Update(lines: [\"\\(entry.tag): ignored the abandoned stream stopped"),
    (LEFT, "L23 abandoned samples still deliver", "        case .abandoned, .stopping: return false\n", "        case .abandoned, .stopping: return true\n"),
    (LEFT, "L24 audio admits multiple unanswered starts", " || (lane == .audio && entries.contains { !$0.answeredStart })", ""),
    (LEFT, "L27 a user pick pays the timeout backoff", "            if !quitting, error is AnswerWithin.NoAnswer {\n", "            if !quitting {\n"),
    (START, "S17 loses a superseding pick after an early delegate stop", "        return current ?? pending?.stream\n", "        return current\n"),
    (LEFT, "L25 timeout doesn't resume the original waiter", "            update.result = .failure(error)\n            return update\n        }\n    }\n\n    mutating func stopped", "            return update\n        }\n    }\n\n    mutating func stopped"),

    (LEFT, "L28 permanent saturation", "guard let probe = probes[lane], now >= probe.next else { return false }",
     "guard let probe = probes[lane], now >= probe.next, probes.isEmpty else { return false }"),
    (LEFT, "L29 probes never slow to a minute", "tries == 0 ? 30 : 60", "tries == 0 ? 30 : 30"),
    (LEFT, "L30 warns about silence early", "max(demand, lastPictureProgress) >= 300", "max(demand, lastPictureProgress) >= 60"),


]
WIRING = [
    ("W1 times out a 7 s start", "WindowCapture", "startAnswer: TimeInterval = 10", "startAnswer: TimeInterval = 5"),
    ("W2 does not interrupt on a new pick", "StreamCoordinator", "|| newPicker { capture.cancelPendingStart() }", "{ capture.cancelPendingStart() }"),
    ("W3 does not interrupt on lock", "StreamCoordinator",
     "            capture.cancelPendingStart()\n            cancelPictureRecovery()", "            cancelPictureRecovery()"),
    ("W4 does not interrupt on last disconnect", "StreamCoordinator", "                    self.capture.cancelPendingStart()\n", ""),
    ("W5 never flushes a still frame", "WindowCapture", "self?.flushPendingFrame(for: stream)", "()"),
    ("W6 drops the abandoned audio output receiver", "CaptureLeftoverOwner", "Entry(of: of, stream: stream, output: output", "Entry(of: of, stream: stream, output: stream"),
    ("W7 lets the device alone prompt recovery", "StreamCoordinator", "await self.select(demand.source, why: encoderReadyAt == nil ? .captureBack : .encoderRetry)", "return"),
    ("W8 starts during the app's pre-quit wait", "StreamCoordinator", "        CaptureLeftoverOwner.shared.beginQuit()\n", ""),
    ("W9 ignores the first abandoned audio sample", "AudioCapture", "guard owner.sampled(stream),", "guard true,"),
    ("W10 accepts an old capture's HDR notice", "StreamCoordinator", "self.capture.filterStream === stream,", "true,"),
    ("W11 counts audio admission delay as an ordinary failure", "AudioCapture", "catch is CaptureLeftoverOwner.Book.Deferred", "catch is CancellationError"),
    ("W12 drops repeat picks while awaiting a slot", "StreamCoordinator", "pictureRecovery?.pick = (why, caller, device)", "return"),

    ("W13 tries another lock correction unconditionally", "StreamCoordinator", "if lockEnforcementOwed {", "if lockReading.locked {"),
    ("W14 automatic Desktop can interrupt a selected window", "StreamCoordinator", "if Self.ignoresAutomaticDesktop(request,",
     "if Self.acceptsAutomaticDesktop(request,"),
    ("W15 drops a pick while deselecting", "StreamCoordinator", "selecting?.target != source || oldTry", "oldTry"),

    ("W16 an owned sound timeout still disables retries", "AudioPipeline",
     "error is AnswerWithin.NoAnswer, s.ownsUnansweredStart", "error is AnswerWithin.NoAnswer, false"),

    ("W17 forgets whose picture was deferred", "StreamCoordinator", "device: selecting?.device, why: selecting?.why",
     "device: nil, why: selecting?.why"),
    ("W18 probes even when no device takes the picture", "StreamCoordinator", "if watching, !waitForEncoder, !self.switching", "if !waitForEncoder, !self.switching"),
    ("W19 blocks an owed rollback during the replacement start", "StreamCoordinator",
     "guard headlessFitCanRun || mismatch else", "guard headlessFitCanRun else"),
    ("W20 lets a new capture forget the last committed geometry", "StreamCoordinator",
     "if let working = headlessWorkingSize { headlessCommittedSize = working }",
     "if let working = headlessWorkingSize { _ = working }"),

    ("W21 an old encoder changes input geometry", "StreamCoordinator",
     "guard self.encoder === enc, active == .desktop, !placeholderStreams,", "guard active == .desktop, !placeholderStreams,"),
    ("W22 retries the departed connection's pick", "StreamCoordinator",
     "let demand = self.pictureDemand(wanted, device: pick?.device)", "let demand = (source: wanted, device: pick?.device)"),
    ("W23 a rollback dies when all viewers leave", "StreamCoordinator",
     "&& !lockReading.locked && !displayWatch.asleep\n    }\n\n    private var headlessFitCanRun",
     "&& !connections.isEmpty && !lockReading.locked && !displayWatch.asleep\n    }\n\n    private var headlessFitCanRun"),
    ("W24 both recovery owners retry", "StreamCoordinator",
     "guard pictureRecovery == nil else", "guard true else"),
    ("W25 choosing A again leaves B queued", "StreamCoordinator",
     "|| pickArrivedWhileSwitching != nil {\n                pickArrivedWhileSwitching = source",
     "{\n                pickArrivedWhileSwitching = source"),
    ("W26 permission retries forget the requester", "StreamCoordinator",
     "await select(source, why: .captureBack, device: requester)", "await select(source, why: .captureBack)"),
    ("W27 a reverted rate still restarts", "StreamCoordinator",
     "if elective, !self.needsViewerFormatChange(source) { break }", ""),

    ("W28 input geometry opens before the peer takes its keyframe", "StreamServer",
     "if error == nil { onTaken?() }", "if error != nil { onTaken?() }"),

    ("W29 a slot replay commits a stale rate", "StreamCoordinator",
     "} else if elective {\n                        await self.applyViewerFormat()",
     "} else if elective {\n                        await self.select(source, elective: true)"),
    ("W30 automatic quality skips permission", "StreamCoordinator",
     "if let recordingAccess, recordingAccess.settled != .yes {\n            if replay",
     "if let recordingAccess, false {\n            if replay"),
    ("W31 Home vetoes the weaker stream", "AwayPolicy", "devicesAway.contains(true)", "devicesAway.allSatisfy { $0 }"),
    ("W32 a watchdog retry must wait even when hardware returns", "StreamCoordinator",
     "self.useSoftwareEncoder && MainWork.uptime() < $0", "MainWork.uptime() < $0"),

    ("W33 excludes the joining client until its catalog", "StreamCoordinator",
     "!revoked.contains(id) && server.pictureWanted(id: id)", "!revoked.contains(id) && connections[id] != nil && server.pictureWanted(id: id)"),
    ("W34 loses a departed permission pick when the stopped source is still named", "StreamCoordinator",
     "pendingPermissionPick = hasWorkingPicture ? nil", "pendingPermissionPick = active != .none ? nil"),
    ("W35 quality replaces the encoder even though the gate is closed", "StreamCoordinator",
     "if replace, deferElectiveRestart(active, replay: false) { return }", ""),
    ("W36 the narrow Away-only panel set ignores the Home iPad", "StreamCoordinator",
     "viewers: watching, displayHz: streamDisplayHz", "viewers: watchingAway, displayHz: streamDisplayHz"),
    ("W37 a placeholder wrongly waits on the capture gate", "StreamCoordinator",
     "        if placeholderStreams, !lockAllowed.display { return false }\n", ""),
    ("W38 a watching SDR peer is sent back through the elective gate", "StreamCoordinator",
     """        if needsSDRPicture {
            Task { @MainActor in await self.recoverSDRPicture() }
            return
        }
""", ""),
    ("W39 a candidate SDR capture can replace HDR before macOS answers", "StreamCoordinator",
     "requiresStartAnswer: replacement != nil, keeping: keeping)", "requiresStartAnswer: false, keeping: keeping)"),
    ("W40 a candidate SDR capture can replace HDR before showing a frame", "StreamCoordinator",
     '                guard incoming.hasBufferedSDRFrame else { throw AnswerWithin.NoAnswer(what: "an SDR picture", seconds: 2) }\n', ""),
    ("W41 a hung SDR start takes the only retry slot beside the running capture", "CaptureLeftovers",
     "        if !atCapacity(lane, keeping: keeping) { return true }\n", "        if !atCapacity(lane) { return true }\n"),
    ("W42 a replaced encoder can change the live encoder mode on prompt errors", "StreamCoordinator",
     "if (!enc.failedByErrors || (live && !switching)),", "if (!enc.failedByErrors || !switching),"),
    ("W43 prompt errors can force fallback while a switch is still underway", "StreamCoordinator",
     "if (!enc.failedByErrors || (live && !switching)),", "if (!enc.failedByErrors || live),"),
    ("W44 the locked encoder can run the prompt error watchdog", "StreamCoordinator",
     "in picture != .placeholder && !gate.locked", "in picture != .placeholder"),

]
if sys.argv[1:]:
    MUTANTS = [m for m in MUTANTS if m[1].startswith(tuple(sys.argv[1:]))]
    WIRING = [m for m in WIRING if m[0].startswith(tuple(sys.argv[1:]))]
FILES = (RULE, WAIT, START, LEFT, COORD)
orig = {p: open(os.path.join(ROOT, p)).read() for p in FILES}
caught = 0
for path, name, old, new in MUTANTS:
    text = orig[path]
    if text.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {text.count(old)} times)"); continue
    files = dict(orig)
    files[path] = text.replace(old, new, 1)
    owner = os.path.join(OUT, "OwnerUnderTest.swift")
    with open(os.path.join(ROOT, OWNER)) as f:
        source = f.read().replace("import ScreenCaptureKit\n", "")
    with open(owner, "w") as f: f.write(source)
    srcs = [owner, os.path.join(SP, "owner-fixtures.swift")]
    for p, t in files.items():
        dst = os.path.join(OUT, os.path.basename(p))
        open(dst, "w").write(t)
        if p != COORD: srcs.append(dst)
    exe = os.path.join(OUT, "mutant")
    if os.path.exists(exe): os.remove(exe)
    c = subprocess.run(["swiftc", "-O", *srcs, os.path.join(SP, "main.swift"), "-o", exe], capture_output=True, text=True)
    if c.returncode != 0:
        err = [l for l in c.stderr.splitlines() if "error" in l]
        print(f"{name}: did not compile: {(err[0] if err else c.stderr.strip()[:200])[:200]}"); continue
    try:
        r = subprocess.run([exe], capture_output=True, text=True, timeout=120,
                           env=dict(os.environ, SILL_CHECK_COORDINATOR=os.path.join(OUT, os.path.basename(COORD))))
    except subprocess.TimeoutExpired:
        caught += 1
        print(f"{name}: caught (the check ran past 120 s)"); continue
    failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
    if r.returncode != 0:
        caught += 1
        print(f"{name}: caught ({failed[0][:110] if failed else f'exit {r.returncode}'})")
    else:
        print(f"{name}: NOT CAUGHT")
for name, file, old, new in WIRING:
    path = f"Sources/SillHost/{file}.swift"
    with open(os.path.join(ROOT, path)) as f:
        source = f.read()
    if source.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {source.count(old)} times)")
        continue
    dst = os.path.join(OUT, "wiring-mutant.swift")
    with open(dst, "w") as f:
        f.write(source.replace(old, new, 1))
    r = subprocess.run([sys.executable, os.path.join(SP, "wiring.py"), ROOT, f"{path}={dst}"], capture_output=True, text=True)
    failed = [line for line in r.stdout.splitlines() if line.startswith("FAIL:")]
    if r.returncode == 1 and failed:
        caught += 1
        print(f"{name}: caught ({failed[0]})")
    else:
        print(f"{name}: NOT CAUGHT")
for p in FILES:
    f = os.path.join(OUT, os.path.basename(p))
    if os.path.exists(f): os.remove(f)
print(f"{caught} of {len(MUTANTS) + len(WIRING)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) + len(WIRING) else 1)
