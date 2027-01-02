import Foundation
import ScreenCaptureKit
import CoreMedia
import StreamProtocol

/// Runs one ScreenCaptureKit stream (a window or a display) and hands out 420f pixel buffers.
/// The coordinator stops and restarts it whenever the client picks a different source.
///
/// The original start can wait for a busy Mac; once canceled or timed out it cannot be reused.
/// The capture owner retains such a stream until macOS confirms it did not run or has stopped.
final class WindowCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    /// The running stream, or the one being started, and whether its start holds. Under `streamLock`: its frames and its
    /// stop come on ScreenCaptureKit's threads, a start and a stop on the coordinator's.
    private var streams = CaptureStart<SCStream>()
    /// The running stream's frames on their way to the encoder, held to its rate evenly (CappedFrames, EvenCap). Set and
    /// taken with the stream under `streamLock`; it works on `queue` alone, and is ended there.
    private var frames: CappedFrames?
    /// One complete picture may be all a still screen sends. Keep it until this start commits,
    /// not in the network or in a new capture's encoder.
    private var pendingFrame: (CVPixelBuffer, CMTime)?
    private var publishing = false
    private var requiresStartAnswer = false
    private let streamLock = NSLock()
    private let owner = CaptureLeftoverOwner.shared
    private let queue = DispatchQueue(label: "sill.capture", qos: .userInteractive)
    var onFrame: ((CVPixelBuffer, CMTime) -> Void)?
    /// The stream ended on its own after it had started (the system stopped it, its window or display went, its
    /// connection to the capture service was lost, a person stopped it at the Mac). Called on an SCK thread.
    var onStopped: ((Error) -> Void)?
    /// The first frame of an HDR capture names another curve than the one asked for (HDRPolicy.wrongCurve), in words; that
    /// frame and the capture's others are not used. Called on the capture's queue.
    var onWrongCurve: ((SCStream, String) -> Void)?
    /// Why the last start failed (ScreenCaptureKit's error, or AnswerWithin.NoAnswer); nil after one that holds, or
    /// once forgotten (`forgetStartFailure`). Written by `start` and `commit`, read by the coordinator after them.
    private(set) var lastStartFailure: Error?
    /// One original wait, long enough for a busy Mac. An abandoned start is never used.
    static let startAnswer: TimeInterval = 10
    static let filterAnswer: TimeInterval = 3

    func forgetStartFailure() { lastStartFailure = nil }

    /// `showsCursor`: draw the Mac cursor into the frames. The host passes false: the client draws
    /// the pointer itself (with the Mac's current shape, sent separately), so the video never
    /// carries a round-trip-late cursor. Never change this on a running stream:
    /// `SCStream.updateConfiguration` wedged the stream on macOS 27 (frames stopped, the next
    /// `stopCapture` never returned, and the coordinator's switch flag stayed set for good).
    ///
    /// `sourceRect`: `--virtual-display` only. The part of a display filter to encode, in points in
    /// the display's own coordinate system (origin at its top-left, SCStream.h), i.e. exactly the
    /// staged window's rectangle, so the device gets the window and nothing else. Nil (the default,
    /// and the whole default path) leaves the configuration exactly as it was.
    ///
    /// `width` and `height` are the caller's: the content's points at the knob held to the display's
    /// own pixel scale (CaptureScale), since ScreenCaptureKit draws a window at its display's scale
    /// and never scales it up (`scalesToFit` is left false: a window is only ever scaled down). So a
    /// window asked a pixel larger than it is, an odd side rounded up to even, is drawn 1:1 at the
    /// buffer's top-left with one black column or row past it (`CaptureScale.windowPixels`).
    /// `scaleWords` end the line ("capturing at 1x, the display's own (2x asked)").
    ///
    /// `displayHz`: the refresh rate of the display the content is on (nil when not known). Frames are asked for sooner
    /// than one frame's time apart (`StreamRate.captureInterval`), or the capture gives fewer than `fps`: 107 of 120. On a
    /// display of Sill's own (`sillsDisplay`) faster than `fps`, of the refreshes it gives every second or fourth goes on
    /// (`CappedFrames`), evenly, in HDR as in SDR; a faster one of the Mac's own is asked for `fps` a second and no more.
    ///
    /// `hdr`: 10-bit frames in that curve, from a display made as an HDR one; off: today's 420f in sRGB
    /// (HDRPolicy.captureConfiguration).
    ///
    /// `of` and `again` (a restart of what streamed): what the log says is asked for (CaptureAsk).
    ///
    /// Returns once macOS has answered; the caller then calls `commit`, in the turn in which it takes the stream for running.
    @MainActor
    func start(filter: SCContentFilter, width: Int, height: Int, fps: Int, displayHz: Double? = nil, sillsDisplay: Bool = false, showsCursor: Bool,
               sourceRect: CGRect? = nil, scaleWords: String? = nil, hdr: HDRChoice = .off,
               of: CaptureAsk.Of, again: Bool, requiresStartAnswer: Bool = false, keeping: SCStream? = nil) async throws {
        func startedLineNow() -> String {
            let crop = sourceRect.map { String(format: " sourceRect (%.0f,%.0f,%.0f,%.0f)", $0.minX, $0.minY, $0.width, $0.height) } ?? ""
            return "Capture started: \(width)×\(height) @\(fps) fps, cursor \(showsCursor ? "in" : "out"), filter \(filter.contentRect.size) scale \(filter.pointPixelScale)"
                + crop + (hdr.isOn ? ", \(HDRPolicy.words(hdr))" : "") + (scaleWords.map { ", " + $0 } ?? "") + ", " + StreamRate.captureWords(rate: fps, displayHz: displayHz, sills: sillsDisplay)
        }
        let config = HDRPolicy.captureConfiguration(hdr)
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: Int64((StreamRate.captureInterval(rate: fps, displayHz: displayHz, sills: sillsDisplay) * 1_000_000).rounded()),
                                             timescale: 1_000_000)
        config.queueDepth = CappedFrames.buffers(rate: fps, displayHz: displayHz, sills: sillsDisplay)   // headroom: a wedged encoder may keep one buffer forever
        config.showsCursor = showsCursor
        if let sourceRect {
            config.sourceRect = sourceRect
            config.ignoreShadowsDisplay = true                 // the crop is the window's frame; its shadow would be clipped anyway
            config.backgroundColor = Self.black                  // deterministic black behind the rounded corners
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        let frames = makeFrames(for: stream, rate: fps, displayHz: displayHz, sills: sillsDisplay)
        streamLock.withLock {
            framesSeen = 0
            (asked, wrong) = (hdr, false)
            // Keep the original pending stream's samples, including its first complete frame.
            // The owner settles the wait; CaptureStart holds any delegate stop until commit.
            streams.began(stream) { [owner, weak stream] error in
                if let stream { owner.stopped(stream, error: error) }
            }
            self.frames = frames
            self.pendingFrame = nil
            self.publishing = false
            self.requiresStartAnswer = requiresStartAnswer
        }
        do {
            let start = try owner.start(stream, output: self, lane: .picture, of: of, again: again,
                                        seconds: Self.startAnswer, what: "a start", keeping: keeping, runningFailure: { [weak self, weak stream] error in
                if let stream { self?.startFailedAfterFrame(stream, error: error) }
            })
            try await start.wait()
        } catch {
            streamLock.withLock {
                if streams.current === stream {
                    self.frames = nil
                    self.pendingFrame = nil
                }
                streams.gaveUp(stream)
            }
            queue.async { frames.end() }
            lastStartFailure = error
            throw error
        }
        startedLine = startedLineNow()
    }

    private func makeFrames(for stream: SCStream, rate: Int, displayHz: Double?, sills: Bool) -> CappedFrames {
        let onFrame = self.onFrame
        return CappedFrames(rate: rate, displayHz: displayHz, sills: sills, queue: queue) { [weak self, weak stream] pixel, time in
            guard let self, let stream, self.streamLock.withLock({ self.streams.current === stream && self.publishing }) else { return }
            onFrame?(pixel, time)
        }
    }

    /// The stream `start` started runs, from here on: a stop after this is `onStopped`'s. Throws the stop that came since
    /// macOS answered, or in the moment before (that stream has ended: nothing to stop).
    func commit() throws {
        do {
            try streamLock.withLock { try streams.commit() }
        } catch {
            lastStartFailure = error
            throw error
        }
        lastStartFailure = nil
        print(startedLine)
    }
    /// Called in the coordinator's commit turn, after it publishes the new source. If macOS
    /// sent the only full picture before the start answer, it goes out here even on a still screen.
    func publishFrames() {
        let stream = streamLock.withLock {
            publishing = true
            return streams.current
        }
        if let stream { queue.async { [weak self] in self?.flushPendingFrame(for: stream) } }
    }

    /// Capture queue only; a live sample also drains the pending one before it, so an already
    /// queued sample cannot overtake the picture retained before commit.
    private func flushPendingFrame(for stream: SCStream) {
        let pending = streamLock.withLock { () -> (CappedFrames, CVPixelBuffer, CMTime)? in
            guard publishing, streams.current === stream, let frames, let pendingFrame else { return nil }
            self.pendingFrame = nil
            return (frames, pendingFrame.0, pendingFrame.1)
        }
        if let (frames, buffer, pts) = pending { frames.came(buffer, pts) }
    }

    /// What `commit` says of the start before it.
    private var startedLine = ""

    /// The stream a live filter update may be made for. The coordinator holds this exact stream
    /// across the look and the update, never a reference to a newer stream that took its place.
    var filterStream: SCStream? { streamLock.withLock { streams.current } }
    var isRunning: Bool { streamLock.withLock { streams.current != nil && !streams.isStarting } }
    var hasBufferedSDRFrame: Bool {
        streamLock.withLock {
            guard let (frame, _) = pendingFrame else { return false }
            let format = CVPixelBufferGetPixelFormatType(frame)
            return format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
    }

    /// In place, never `updateConfiguration`. A rejected or unanswered request leaves the caller
    /// free to restart this stream. A callback after the deadline cannot change that decision.
    func updateFilter(_ filter: SCContentFilter, on stream: SCStream) async -> Bool {
        guard filterStream === stream else { return false }
        do {
            try await AnswerWithin.wait(seconds: Self.filterAnswer, what: "a content filter update") { (answer: @escaping (Result<Void, Error>) -> Void) in
                stream.updateContentFilter(filter) { error in
                    if let error { answer(.failure(error)) } else { answer(.success(())) }
                }
            }
            return true
        } catch {
            print("Capture: the content filter update failed: \(error)")
            return false
        }
    }
    /// A 10-bit frame's colours as macOS tagged them, for the first frame's line; nothing for today's.
    private static func colours(_ pb: CVPixelBuffer) -> String {
        guard CVPixelBufferGetPixelFormatType(pb) == HDRPolicy.pixelFormat else { return "" }
        func tag(_ key: CFString) -> String { (CVBufferCopyAttachment(pb, key, nil) as? String) ?? "none" }
        return ", 10-bit, \(tag(kCVImageBufferColorPrimariesKey)), \(tag(kCVImageBufferTransferFunctionKey)), \(tag(kCVImageBufferYCbCrMatrixKey))"
    }

    private var framesSeen = 0
    /// The curve the capture was asked for, and whether its first frame named another (`onWrongCurve`).
    private var asked = HDRChoice.off, wrong = false
    /// Held by the type: `SCStreamConfiguration.backgroundColor` is unowned(unsafe) and would not keep
    /// a temporary alive.
    private static let black = CGColor(gray: 0, alpha: 1)

    /// A different pick, lock or last disconnect interrupts the original wait, even if
    /// macOS never answers. It does not stop a committed picture.
    @discardableResult
    func cancelPendingStart() -> Bool {
        let pending = streamLock.withLock { () -> (SCStream, CappedFrames?)? in
            guard streams.isStarting, let stream = streams.taken() else { return nil }
            defer { self.frames = nil; self.pendingFrame = nil; self.publishing = false }
            return (stream, self.frames)
        }
        guard let (stream, frames) = pending else { return false }
        owner.abandon(stream)
        if let frames { queue.async { frames.end() } }
        return true
    }

    func stop() async {
        let frames = handOver()
        // The encoder's old samples and any frame held for a cap slot must not reach the next one.
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in queue.async { frames?.end(); c.resume() } }
    }

    func handOverForQuit() { detach() }

    /// Retire this capture without awaiting its frame queue, once its publisher is closed.
    func detach() {
        if let frames = handOver() { queue.async { frames.end() } }
    }

    private func handOver() -> CappedFrames? {
        let (stream, frames) = streamLock.withLock {
            defer { self.frames = nil; self.pendingFrame = nil; self.publishing = false }
            return (streams.taken(), self.frames)
        }
        if let stream { owner.abandon(stream) }
        return frames
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, owner.sampled(stream) else { return }
        // Only the current stream's frames: one given up on (a start or a stop that did not answer) may still send some.
        guard let frames = streamLock.withLock({ streams.current === stream ? self.frames : nil }) else { Stats.shared.bump("cap.stale"); return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw)
        else { Stats.shared.bump("cap.noStatus"); return }
        // .idle frames (nothing changed) are skipped, which is what we want.
        guard status == .complete else { Stats.shared.bump(status == .idle ? "cap.idle" : "cap.status\(statusRaw)"); return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { Stats.shared.bump("cap.noPixels"); return }
        guard let picture = streamLock.withLock({ () -> (first: Bool, curve: HDRChoice, earlyStart: Bool)? in
            guard streams.current === stream, !wrong else { return nil }
            framesSeen += 1
            return (framesSeen == 1, asked, !requiresStartAnswer)
        }) else { return }
        if picture.first {
            // Where on the Mac's screens macOS says it took it: another display's place says this stream shows that one
            // (DisplayNumbers, issue #357).
            let from = (attachments.first?[.screenRect] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
                .map { String(format: " from (%.0f,%.0f %.0f×%.0f)", $0.minX, $0.minY, $0.width, $0.height) } ?? ""
            print("Capture: first frame \(CVPixelBufferGetWidth(pixelBuffer))×\(CVPixelBufferGetHeight(pixelBuffer))\(from)" + Self.colours(pixelBuffer))
            if let what = HDRPolicy.wrongCurve(picture.curve, said: CVBufferCopyAttachment(pixelBuffer, kCVImageBufferTransferFunctionKey, nil) as? String) {
                let current = streamLock.withLock {
                    guard streams.current === stream else { return false }
                    wrong = true
                    return true
                }
                if current { onWrongCurve?(stream, what) }
                return
            }
        }
        // Its presentation time is the refresh it was shown at: what the cap counts by.
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let ready = streamLock.withLock {
            guard streams.current === stream else { return false }
            if !publishing { pendingFrame = (pixelBuffer, pts) }
            return publishing
        }
        // The first valid complete picture can finish the start. Retain it before lifting
        // the owner's wait; a still screen may never deliver a second frame.
        if picture.first, picture.earlyStart { owner.completeFrame(stream) }
        if ready {
            flushPendingFrame(for: stream)
            frames.came(pixelBuffer, pts)
        }
    }

    private func startFailedAfterFrame(_ stream: SCStream, error: Error) {
        endStream(stream, error: error, confirmedStop: false)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        endStream(stream, error: error, confirmedStop: true)
    }

    private func endStream(_ stream: SCStream, error: Error, confirmedStop: Bool) {
        // Taken under the lock: the current stream's stop, the stop of the one being started (which fails its start, for
        // the switch that awaits it to decide), or one of a stream already replaced or stopped.
        let stop: CaptureStart<SCStream>.Stop = streamLock.withLock {
            let stop = streams.stopped(stream, error)
            if case .replaced = stop { return stop }
            if let frames = self.frames { queue.async { frames.end() } }     // a frame held for its slot is not the next stream's
            self.frames = nil
            self.pendingFrame = nil
            self.publishing = false
            return stop
        }
        let which: String
        switch stop {
        case .replaced: which = "replaced"
        case .starting: which = "starting"
        case .running: which = "current"
        }
        print("Capture stream stopped (\(which)): \(error) — \((error as NSError).userInfo)")
        switch stop {
        case .replaced:
            if confirmedStop { owner.stopped(stream, error: error) }
        case .starting(let fail):
            // A late failed start is already owned for cleanup; commit reads the error above.
            if confirmedStop { fail(error) }
        case .running:
            if confirmedStop { owner.stopped(stream, error: error) }
            onStopped?(error)
        }
    }
}

/// The one way the host asks macOS to start or stop a capture, picture or sound: each ask and its answer in the log
/// (CaptureAsks). `Tests/checks/log-lines` fails on one asked another way.
extension SCStream {
    func askStart(_ of: CaptureAsk.Of, again: Bool, _ answer: @escaping (Error?) -> Void) {
        let ask = CaptureAsks.shared.ask(CaptureAsk(what: again ? .restart : .start, of: of))
        startCapture { error in
            CaptureAsks.shared.answered(ask, error)
            answer(error)
        }
    }

    func askStop(_ of: CaptureAsk.Of, _ answer: @escaping (Error?) -> Void) {
        let ask = CaptureAsks.shared.ask(CaptureAsk(what: .stop, of: of))
        stopCapture { error in
            CaptureAsks.shared.answered(ask, error)
            answer(error)
        }
    }
}
