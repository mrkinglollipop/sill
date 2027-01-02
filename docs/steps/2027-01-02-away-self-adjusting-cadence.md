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
## Guarded matched run (January 2, 05:27–06:42 ET)

Keep this draft; no default or integration change. The hardware gate stayed armed,
and no scoped fixture processes remained. The review-fixed `90daa64d` diagnostic
host and joined `dd722ca2` ran 70 valid cases (23 complete triads); the last two
iPhone 2 Mbps cases timed out waiting for the timing lock and never started.
All valid cases were on busy GPU, with case medians of 98–99.5%; paired CPU load varied.

The adaptive build and joined 60 control each had two gaps over 250 ms (joined 120:
one). The adaptive iPad at 8 Mbps had a 365.734 ms gap at 0.57 s, **before** the
first promotion at 10 s, with none in its controls. The other adaptive gap,
253.164 ms on the iPhone at 8 Mbps, also occurred at 60; its 60 control had a 1.790 s
gap. None occurred adjacent to an adaptive cadence change. The eight same-size
promotions had a maximum nearby arrival interval of 38.12 ms; the four same-size
fallbacks had a maximum of 48.95 ms. The earlier 344/351 ms gaps occurred while
the host kept sending and were followed by bursts of normally stamped frames.
That points to the receiver or last delivery hop rather than the encoder, but
the runs did not timestamp socket arrivals independently.

All 23 adaptive cases opened at 60; eight promoted. No 2 or 3 Mbps case promoted.
At 8 Mbps the iPad's median 120 share was 86.6%; at 20 Mbps it was 40%. The iPad
at 20 Mbps fell back one second after growth to 3440×2580 and held ~60 where
joined fixed 120 delivered ~91. The iPhone promoted in one of three cases at
each of 8 and 20 Mbps, while fixed 120 delivered ~120 throughout. Thus we did
not meet the paired-gap or 120-duty target. No encoder watchdog fired. Physical
devices and quiet-GPU conditions remain unverified.

[Per-case evidence](https://drive.google.com/file/d/1tUxd8fb2cXSuwgj7gmWVeUV6lhxf7gdl/view) ·
[Per-format evidence](https://drive.google.com/file/d/1V-3r1d-LnIr982bekYkK9TlnSeWhDAzX/view)
One guarded intermediate-display smoke case requested 120 on a virtual Desktop
limited to 80 Hz. It opened at 60 while the viewport settled, moved to 80 at
1.10 s, and did not restart again (78.28 delivered fps; 49 ms maximum gap).
The joined comparator timed out on the timing lock and did not run. The initial
matrix at `4c14b3ef` was stopped after 38 valid cases on purpose; it is not
included in the `90daa64d` results.

The macOS diagnostic release host, generic iOS Simulator Release build (no boot),
five focused suites and all 25 repository rules passed.

## Bounded follow-up: promotion inputs

The four earlier iPhone misses had median encoder turnaround of **7.7 ms** in
the first 12 seconds at 60. In those openings 41 of 44 one-second samples
exceeded the **7.5 ms** promotion ceiling; none of the four could supply four
consecutive qualifying encoder samples then. Fixed 120 at the same geometry
delivered about 119.5 fps: a 60 fps turnaround is not a measurement of 120 fps
throughput. The two hardware modes use different mailbox admission, and the
codec's timing can depend on its cadence (`EncoderSecondPlace.swift`).

A diagnostic overlay on the same `90daa64d` policy logged inputs and elective
admission without changing decisions. All 12 guarded hardware cases promoted:
four each at iPhone 8, iPhone 20 and iPad 20 Mbps. No elective gate blocked a
promotion. Seven phones held 120; one 20 Mbps case dropped back from encoder
pressure. All four iPad cases fell back from encoder pressure after going
to 3440×2580: at full size their 60 fps median encode turnaround was about
11 ms, the retry cooldown and structural trial applied, and fresh passive
capacity often expired. No >250 ms frame gap occurred in this diagnostic run.
It closed **07:10:30 ET**, with no owned fixtures left. The earlier missed
phone openings did not reproduce, so the limit was not changed to fit the
results and there is no evidence of a stale-sample or restart-admission bug.

[Per-second promotion inputs](https://drive.google.com/file/d/1q-a9S2r6c5SHFpr4ZSTZp0csuTEMijku/view)

## Bounded follow-up: fixed rate and receive timestamps

Prefer the existing fixed 120 fps switch for the first version; leave adaptive
in draft and keep the default unchanged pending real-device evidence.

Using the same joined host (`dd722ca2`), the fixed 120 and 60 arms alternated
eight times per cell. Of 48 scheduled hardware cases, 47 were valid; one
iPad 8 Mbps 60 case timed out in the fixture. At iPhone 3 Mbps there was one
gap over 250 ms on each arm (332 ms at 120, 263 ms at 60); neither was cleanly
attributed. The other two cells, iPhone 8 and iPad 8 Mbps, had none. Median
delivery at 120 was 119.53, 119.53 and 94.53 fps respectively, versus about
59.8 fps at 60. At iPhone 3 Mbps, median per-case p99 picture age was 308 vs
284 ms (120 vs 60); at 8 Mbps it differed by at most 3 ms in either size.

The independent native process sampled the actual viewer socket, after the
shaper, without draining it or adding a network hop. Paused-viewer and
delayed-wire controls demonstrated the two distinguishable cases. It
confirmed a 157 ms viewer-side pause at 60; the larger gaps contained mixed
byte progress and cannot be assigned to either origin. Kernel byte counts
are not proof that a whole video frame was ready to present. Verify real
network receive, decoder delivery and display presentation on both physical
devices before changing the default; this loopback does not exercise those.

The fixed-rate runner ended **09:07:50 ET**. The guard did not abort, the fixture
registry was empty, and the private Studio run directory was removed. There was
no app or trial-build change.

[Matched receive-timing report](https://drive.google.com/file/d/1s-GiSBTrDq285ohozA3AUIn2EjUO0c9m/view) ·
[Per-case results](https://drive.google.com/file/d/1xuQ9ISCNX_aX0f-SB4nEwwjVLOdbF-v4/view) ·
[Prior opening timings](https://drive.google.com/file/d/1XxpcbpAr4IRzfyMQpJ3PReZ8MprErgvC/view)
