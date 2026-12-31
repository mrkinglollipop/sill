# `auto-away-quality`

**Checks:** persistent congestion gives up bitrate, picture scale and then frame rate, in that order; silence and stillness do not count as recovery; a stable link can restore rate without adding spatial quality or bitrate in the same move; a failed trial rolls back and doubles the retry interval; a changed device rate preserves a running hold; the iPhone-only 80 fps rung does not go to an iPad; the live budget never overwrites the saved ceiling.

**Compiles:** `AutoAwayQuality.swift`, `AutoBitrate.swift` and `LinkJudge.swift`, with `HostSettings.swift` and `HDR.swift`.