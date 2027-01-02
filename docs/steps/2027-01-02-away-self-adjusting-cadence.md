# 120 away that looks after itself

Based on `our-sill` at `dd722ca2` (PR #6). The device's High Frame Rate Away setting and
its saved/default value are unchanged. When a supported Away viewer requests 120, the
shared quality rule starts that picture at 60. It trials 120 at the current size and bitrate
after steady, fresh receiver ages, passive ACK capacity above the current picture's demand,
and a hardware encoder with room. A watching Home viewer asking above 60 keeps its existing
rate policy; the pre-existing mixed-viewer congestion limit still applies.

A receiver gap, a short link, or encoder pressure under motion brings the trial back to 60.
A failed trial doubles its retry wait, up to the existing quality backoff limit. Do not keep
a delayed upward proposal; remeasure after admission. A deferred downward move remains due.
The receiver's optional monotonic gap field adds no message or capability dependency.
The capture configuration is fixed while it runs: a real rate change takes the existing
gated restart, not ScreenCaptureKit's unsafe live update.

Before the rule was added, the joined pure check failed nine new behavior assertions.
The original guarded shaped test recorded two receiver gaps despite continuing encoder output.
The matched joined hardware verdict and narrower gap diagnosis are separate from the rule checks.