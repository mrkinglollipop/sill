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
Review caught an intermediate-refresh startup hold (including 80 Hz) and receiver gaps
spanning a still picture or a 30 fps repaint. Those regressions have separate checks.
Relays cannot prove end-to-end bandwidth through the Mac's own ACKs, so the automatic
mode deliberately stays at 60 there. The failure backoff is cumulative for the current
away quality session and uses the existing four-minute cap.