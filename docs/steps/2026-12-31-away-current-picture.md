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
