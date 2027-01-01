# Desktop curtain and Get Files

**Checks:** A content-filter callback that is never delivered, late success and failure after switching source, lock, display or stream, a curtain raised and lowered during an update, missing lookups with and without an earlier own-app reference, and a Get Files request during or after a Desktop restart. The stand-in records what was submitted to capture and what the device would be told; it never starts ScreenCaptureKit, AppKit or a network listener.

**Compiles:** `AnswerWithin.swift` and the production filter, catalog and chooser methods assembled with local stand-ins. Run `Tests/checks/desktop-curtain/run.sh` on macOS or Linux with Swift; the same harness compiles against the pre-fix revision for a red run.