# `screen-recording-access`

**Checks:** the shared Screen Recording permission check (`ScreenRecordingAccess`): one `CGPreflightScreenCaptureAccess` answer is shared by every caller, callers within five seconds get the cached answer without asking macOS again, callers that arrive together share one in-flight check, a forced refresh asks at once, a false answer after a true one is not believed until a second check at least a second later also says false (a short refusal from macOS's permission service is survived), and a confirmed refusal is reported; the count of permission probes for a simulated minute of callers (12 instead of 120), and the catalog's thumbnail captures per simulated minute with 34 windows (about 136 at 15 s instead of about 340 at 6 s), with a new or changed window still taken at the very next pass.

**Compiles:** `Sources/SillHost/ScreenRecordingAccess.swift`, `Sources/SillHost/CatalogLook.swift` (`-package-name sill`)
