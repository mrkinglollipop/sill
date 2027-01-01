**Keep the picture current away from home (2026-12-31, branch `away-current-picture`).**

This fork's priority is a current picture. Away the encoder gives up sharpness and picture size before lowering frame rate. Home keeps its existing pacing. Saved settings remain ceilings, not values that the link changes.

1. Replace the remote fixed-byte allowance with at most 200 ms of ordinary video queue after the current flight. `Backlog.RemoteQueue` reads positive ACK progress over busy samples and uses the least recent round trip; where TCP cannot report, the clock on Network.framework's own buffered frames is still a backstop. A single keyframe can take longer than the budget. It leads the queue, goes out with its parameter sets, and its followers still have a budget. A frame already sent on the ordered connection cannot be retracted.
   If every viewer is away, source pacing keeps only the newest unencoded capture while the queue drains. This is necessary: just dropping encoded deltas repeated the same expensive keyframe and froze a link that was nearly able to keep up. Home viewers never wait for an away viewer's queue. The most recent capture can still cross when the window stops changing during a wait.

2. Add the away-only Automatic Quality controller. The bitrate rule and VideoToolbox live-average change follow the upstream Automatic Quality draft (`origin/auto-quality-mac` at `0f355ca7`, including its `auto-quality-rule`); the frame rate steps and restart guards follow the Automatic Frame Rate drafts (`ad1eedf4`, `73cbe1b1`). Here, the active viewers on the shared away stream vote once per second, and the most constrained one governs. Bits move first without a capture restart. Only sustained pressure at their floor reduces the picture scale, then the frame rate. Recovery tries one structural step without increasing its bitrate, and a failed trial rolls back and waits longer. A home viewer, a recording, a connection test or an ongoing source change is not an opportunity to change the shared pipeline.

   A new away stream starts at up to Standard and 1.6 Mbps, without reducing its requested frame rate. The first keyframe has to cross before a capacity estimate is possible. The manual away settings remain its ceiling. A live bitrate refusal falls back to using the same temporary limit when creating the encoder.

## Validation before enabling 120 fps away by default

The queue test held the source at 60 fps and used fixed-size generated frames through the real server and a 120 ms loopback shaper. It did not use VideoToolbox or decode on a device. Frame age is p50/p90/p99/max, measured on receipt, in ms. These figures compare the foundation with step 1, not Automatic Quality.

| Link | fps, foundation → queue | Frame age, foundation → queue (ms) |
|---|---:|---|
| 2 Mbps | 14.9 → 12.2 | 9104/16331/17723/17858 → 401/480/1903/1989 |
| 3 Mbps | 22.5 → 20.1 | 7863/13591/14738/14857 → 429/475/1166/1266 |
| 8 Mbps | 59.1 → 57.3 | 422/627/750/764 → 110/233/427/454 |
| 20 Mbps | 59.4 → 59.4 | 67/68/142/161 → 67/69/145/161 |
| 20 → 2 → 20 Mbps | 59.7 → 45.2 | 69/7677/9534/9752 → 67/122/239/1179 |

No reconnects. An intentionally oversized 1.6 MB keyframe still took about 6.6 seconds at 2 Mbps. In the separate existing live rate-switch check, the foundation passed 12/12; the draft passed 11/12 on the later run. The draft applied the requested 120 fps but a software-encoder stall caused a second pipeline start. That run does not establish whether the difference is due to the new code or machine load. Keep the default unchanged until there is end-to-end evidence. No hardware encoder or live Studio app was used.

## Review fixes

- The kind 12 age report and the server sweep now share monotonic uptime. The real server fixture heard a 221 ms age report but emitted only nil ages before the change. It handed through 221 ms after it. A LAN address served by the remote door still uses the original byte pacing and supplies no sample to the away controller.
- When no previous video remains, a little audio or keep-alive traffic need not hold the newest capture back. Reserve no more than the queue's budget for an oversized delta; that delta waits for video already outstanding, but gets one chance beside small control traffic when video drains. A queued file or clipboard image still does not make this exception. Measure carried capacity only when bytes wait beyond ordinary flight; 24 KB in flight at 120 ms with a 1.6 Mbps opening is not evidence of a 1.6 Mbps bottleneck.
- The live rate-switch A/B ran eight interleaved attempts per build. The foundation passed four; the draft passed one of seven paired runs (one additional attempt did not pair). Both had VideoToolbox callbacks return late enough for the software watchdog, including restarts at the correct requested frame rate. These busy-Studio runs do not isolate whether the branch increases the risk.
- A first real test of startup used too small a synthetic send buffer: 32 KiB at 120 ms can carry only about 2.2 Mbps, even when the serializer is configured for 8 or 20 Mbps. Do not use its numbers to judge strong-link startup. Subsequent tests use 512 KiB.
- With that corrected buffer, the pre-review draft's 60 fps software stream on 8 Mbps reached the saved 8 Mbps encoder target after **44.1 s** and made one intermediate restart. At 20 Mbps it reached only **9.9 of the saved 15 Mbps by 48.2 s**, also with one restart. No second was empty in either 50-second run. These were 1218×800 Standard streams with continuous sound and 120 ms RTT; software caps scale at Standard. The numbers are encoder targets, not on-wire rates or verdicts about Retina sharpness.
- Rejected both experimental fast starts (software HEVC, 60 fps, 1218×800, sound on, 120 ms RTT). The first ramp got 15 Mbps on the 20 Mbps link at 7.2 s, but at 3 Mbps it fell from 57.1 to 40.0 fps and left two empty seconds: it started the second increase before the receiver report for the first arrived. At 2 Mbps its age p99 rose from 417.7 to 675.9 ms. Waiting for a full receiving window and reducing the first increase stopped that 3 Mbps freeze (59.6 fps, zero empty seconds), but the 2 Mbps comparison still fell to 43.9 fps from 55.2, with an empty second and age p99 757.0 ms. The revised 8/20 Mbps targets were 8.2/12.1 s, with no intermediate bitrate restarts, but the 8 Mbps first picture took 2.1 s. The fast-start and wider-ceiling experiments remain outside the draft. These are individual controlled fixtures, not hardware or device verdicts.

## Where validation paused for Studio capacity

At the coordinator's 6:46 PM ET stop, no new Studio build, test or simulator was authorized. The restarted pure suite on original draft `1c2d30e3` completed shard 1 (83 passed) and shard 2 (86 passed), then shard 3 was stopped at `pairing-address`; that snapshot is not the reviewed head. On the hub the repository rules, away report and route wiring checks, Python syntax of both test clients, and the branch's whitespace check passed. No simulator or hardware encoder was used.

The foundation software fixture with sound completed all the pre-stop controls (age p50/p90/p99/max in ms; all zero reconnects):

| Case | fps | Picture age |
|---|---:|---|
| VPN 2 Mbps, 120 ms RTT | 18.67 | 2573.3 / 3103.6 / 3223.3 / 3244.7 |
| VPN 3 Mbps, 120 ms RTT | 28.58 | 1630.4 / 2047.7 / 2137.6 / 2167.5 |
| Ordinary home | 59.93 | 0.2 / 0.2 / 0.3 / 11.9 |
| Shared stream, home viewer | 59.90 | 0.2 / 0.2 / 0.3 / 125.6 |
| Shared stream, 3 Mbps away viewer | 16.15 | 2604.4 / 3761.4 / 4192.8 / 4299.1 |
| Early-ACK relay, 20 → 2 → 20 Mbps | 48.75 | 65.9 / 7529.1 / 12362.1 / 12880.6 |
| VPN 8 Mbps, 10 minutes | 59.76 | 72.7 / 72.8 / 96.3 / 830.7 |

The shaper's 512 KiB TCP window is intentionally large enough for the 120 ms path. Home is unshaped loopback. None of those foundation runs had a zero-frame second. The relay and mixed runs are distinct: the first hides a large queue before the onward shaped hop; the second exercises whether the away viewer drags down the shared home stream. Do not compare either with a real Wi-Fi display clock.

Once the coordinator clears the Studio, build the exact reviewed revision and run the focused away-quality, away-rate, home-pacing, catalog-hold, encoder-mailbox and encoder stand-in checks, then all three pure shards with independent logs. Repeat the rate-switch A/B with balanced build order and separate timing for the rate property and encode calls. Run the reviewed revision against the same sound, link, mixed, relay and soak fixtures before reconsidering the default. Scratch reference driver and results are under `run.B7prbR/review-data`; its ordinary-output cases pair a throwaway client, never the running Sill Studio app. Still-picture work and the rejected fast ramp are saved separately, not in this draft.

## Review follow-up: real activity and separate encoder timing

At code revision `1710a977` the Studio release CLI build passed, and the away-quality rule check had no failures. The same checks against the `1c2d30e3` rules, exposing only the two optional sample fields to compile the fixture, failed in five intended places: 30 fps motion at a 120 fps request, stills with held frames, audio/catalog mistaken for picture load, and returning from a temporary 60 fps request after a frame-rate or bitrate hold. The production sweep takes real repaints, including when the source is held, and only acknowledged video payloads and parameter sets count toward picture load. It does not count a forced repeat keyframe as a new repaint.

The encoder sets the protected average before preparation with the same peak limit, falling back to that average as the ceiling if the two-rate setup is refused. A live average update now happens before frame hand-over; `enc.average` and `enc.ms` measure the property call and encode turnaround separately. A stuck preflight is still watched from mailbox admission. The stand-in regression and quiet real rate-switch comparison are still needed to verify behavior and assess the original stall; this is not a claim that the average property caused the live failure. Default 120 fps remains opt-in.
