# `screen-recording-access`

**Checks:** the shared, nonblocking Screen Recording preflight with a controlled system call and clock. Callers get the last confirmed answer, two false answers at least a second apart are needed to confirm denial, and ordinary reads are at least five seconds apart after an answer. Delays of 0.6, 3 and 30 seconds do not expire a probe; an unanswered probe never queues a replacement. A headless lock attempts a fresh check and can use its late answer. The two refusal log prefixes are pinned.

Also checks `CaptureRestart`'s permission retry and the catalog's 15-second static thumbnail cadence, per-pass cap, picture identity, and longest-waiting order. The initial connection's cached pictures reuse a successful current census; fresh screenshots still take turns.

Run `Tests/checks/screen-recording-access/run.sh` for the focused check, or `--mutants` for its one-place mutants. The real coordinator's synthetic loopback scenarios are in `Scripts/capture-check/permission.py` (requires a release host build; no real permissions or displays are touched).

**Compiles:** `ScreenRecordingAccess.swift`, `CatalogLook.swift`, `CaptureRestart.swift` and `AnswerWithin.swift` from `Sources/SillHost`.
