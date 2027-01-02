# `auto-away-quality`

**Checks:** persistent congestion gives up bitrate, picture scale and then frame rate, in that order; silence and stillness do not count as recovery; a 30 fps repaint on a 120 fps stream still counts as motion and audio/catalog bytes do not prove picture load, while a still picture is left out; a requested rate change (for example Low Power Mode on and off) preserves the congestion frame-rate and bitrate ceilings and the saved settings; a stable link can restore rate without adding spatial quality or bitrate in the same move; a failed trial rolls back and doubles the retry interval; a changed device rate preserves a running hold; the iPhone-only 80 fps rung does not go to an iPad; the live budget never overwrites the saved ceiling.

**Compiles:** `AutoAwayQuality.swift`, `AutoBitrate.swift` and `LinkJudge.swift`, with `HostSettings.swift` and `HDR.swift`.

The software-only opening check covers the small picture at 1.6 Mbps, the 30 healthy
seconds before increasing its size, slower growth after a watchdog trip, and the
unchanged hardware opening. Run `python3 Tests/checks/auto-away-quality/software-wiring.py`
to check the coordinator wiring without Swift or a Mac.
