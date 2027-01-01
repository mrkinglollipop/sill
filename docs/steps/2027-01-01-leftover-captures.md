# Keep capture ownership until macOS confirms it stopped

The Mac Studio’s 0.7.1 logs on December 31 showed unanswered starts, new starts before the old calls answered, and late starts that Sill said were stopped before getting a stop answer. On the headless Studio a normal start under load can take 6–7 seconds. The first draft (`b8a47f4f`) retained leftovers but allowed a retry to claim one; that lost its intervening first frame and stop notification, and its key could not identify the actual window/display filter or privacy-curtain exclusions.

## What changes from `b8a47f4f`

- `WindowCapture.swift:87–99, 146, 241, 271`: no handoff to a replacement. The original picture start gets 10 s. A new pick, lock transition, last disconnect, or quit ends that wait without waiting on macOS. The first complete picture of a still screen is retained in the original stream until it commits, then released even if no further samples arrive. A delegate stop before commit prevents that commit.
- `CaptureLeftoverOwner.swift:8–19`, `StreamCoordinator.swift:5072–5082, 5426, 5446–5449`: no matching by source or size and no cross-generation filter reuse. Each new selection builds its own current filter. Timeout or admission deferral is not interpreted as an HDR, full-screen or staged-window filter error.
- `CaptureLeftovers.swift:81–98, 125–130`, `iOSClient/StreamClient.swift:5716–5735`: the host admits at most two picture streams and two audio streams (only one unanswered audio start), including stops not yet confirmed. An abandoned start consumes its slot; device repeats cannot add more. Start pauses grow from 0.5 to 30 s; when macOS clears a full lane, a host-side recovery check can use the freed picture slot within 250 ms plus scheduling and filter preparation. The iOS retry is unchanged. The sound still has its own shorter, independent timeout and retry policy; it cannot claim picture slots.
- An abandoned stream is never published or reused. Either a late successful start or the first screen/audio sample is evidence to stop it. A late failed start without samples frees its slot. The owner retains the output/delegate as well as the stream, and keeps retrying unconfirmed stops with the existing 0.5, 1, 2, 4, 8, 15 and 30 s pauses. A stop reply or a system stop notification settles it; `SCStreamErrorDomain -3808` only settles it if that stop was **asked after** the start answer, even if an older reply arrives late.
- `CaptureLeftoverOwner.swift:270–286` and `CaptureLeftovers.swift:180–181, 228–230`: quit closes admission and cancels waits before teardown, even while AppKit is leaving full screen. It does not speculate on a start with neither an answer nor samples. One capture shutdown deadline includes waiting for stops and attempting to flush the final count: 1.5 s in the app/virtual display CLI, 0.5 s in the default CLI. A blocked invocation or disk flush cannot extend the wait. The actual process has its existing independent shutdown watchdog.
- `WindowCapture.swift:100–102`, `StreamCoordinator.swift:5521–5528`, `CaptureLeftovers.swift:139–151`: no claim means no late failure charged to a newer start, and no late timer can extend an expired start’s window. The monotonic deadline is checked when the answer or sample arrives.

## Verification

`Tests/checks/capture-restart` uses the real owner with fake macOS endpoints, virtual-time cases for 7 s, 30 s and 10 minutes of unanswered device requests, and glue checks for cancellation and publication. `Tests/checks/log-lines` checks the ask/answer path and that owner messages do not go to CLI stdout. Neither check starts a real recording.

Only a real Mac can verify ScreenCaptureKit callback/sample ordering, a real still-screen first picture, replayd’s cleanup, and recovery/timing under Studio load. On an authorized test Mac, look in `Sill.log` for:

- `Capture started:` and `Capture: first frame` for the original start, without another capture ask for a 6–7 s answer.
- `keeping a stream whose start Sill stopped waiting for`, then `that abandoned start answered; stopping it` or `that abandoned stream … sent … sample`.
- `macOS stopped the stream Sill had given up on`, `macOS says … wasn’t running` or `macOS reported the abandoned stream stopped`; check the count, not just that a stop was requested.
- `waiting to ask again for the picture` and `a start slot is ready; asking again for the picture with a fresh filter`.
- `Sill is quitting with … capture streams left to settle` and either `every capture stream stopped before Sill quit` or `Sill quit with … streams still open`.

If macOS never provides evidence about either of two picture recordings, the owner must hold both and cannot safely issue a third. If it finally confirms either, Sill can start again without being restarted. Forced process exit and old already-orphaned recordings are outside this code’s control.
