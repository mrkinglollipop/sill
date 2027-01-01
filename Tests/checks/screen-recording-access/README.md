# `screen-recording-access`

**Checks:** the one three-state Screen Recording rule (`ScreenRecordingAccess`: `yes`, `checking`, `no`) that every place asks:
- one `CGPreflightScreenCaptureAccess` answer is shared, asked no sooner than every five seconds, and callers arriving together share one in-flight check;
- a strict action (`freshPermission`) asks now for a fresh yes, and while a first no is being confirmed it waits as `checking` without another probe;
- a first caller and every waiter are limited (half a second) while the probe runs off the calling thread, and a stuck check expires so its late answer is ignored and a later check runs;
- a false answer after a yes is `checking` for a second and only a second false at least a second later makes it `no`; captures pause on `checking`/`no` and the running stream stays; the light check resumes captures by itself when it says yes again;
- refusal events carry the caller's activity, and the two log-line starts the install's automatic way back reads are held word for word;
- a permission refusal at the start goes through `CaptureRestart`'s limited retry (0.25, 1, 2, 4, 8, 15 s), and only a still-allowed permission refusal is retried.

Also checks the catalog's thumbnail rule (`CatalogLook`): 15 s static cadence, a new or changed window urgent and taken at the very next pass, cached pictures only sent when their `PictureIdentity` still matches the window (a changed title, shape or app drops the old picture and takes it first), urgent first then longest-waiting then front-to-back ordering (every one of 65 windows gets its turn, where front-only starves the back ones), and the first 15 seconds of a connection (cached pictures sent at once, 34 fresh screenshots spread 8/8/8/8/2 over passes, 8 looks).

**Compiles:** `Sources/SillHost/ScreenRecordingAccess.swift`, `Sources/SillHost/CatalogLook.swift`, `Sources/SillHost/CaptureRestart.swift`, `Sources/SillHost/AnswerWithin.swift` (`-package-name sill`)
