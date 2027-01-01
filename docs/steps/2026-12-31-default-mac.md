# Default Computer

2026-12-31, finished 2027-01-01. Branch `default-mac` from Saffsanity/sill main (68619031). Requested by
Matthew: one Mac marked as the one Sill opens to; opening Sill connects to it by itself, at home first and
Remote Access after, showing which Mac it is trying with Stop and the list; an unreachable Mac says so and
shows the list while it keeps trying; leaving a Mac on purpose does not bounce back; a widget, link or
shortcut for another Mac wins; no default chosen is today's behaviour.

## What it does

- `DefaultMacPolicy` (pure, `Tests/checks/default-mac`) keeps the choice under `Sill.defaultMac` (a saved
  Mac's ID, this device's own). A cold launch, and a return to the front with the list showing, no session,
  no dial or reconnect of its own and at least 60 s in the background, open to it. Leaving a Mac on purpose
  while Sill is in front, or a quick switch to another app, does not; widget/link/setup/another tap wins.
- Routes: home row first, Remote Access next; when one fails the other is tried at once, and the wait
  (5, 10, 20, then every 30 s) starts only after every available route failed, continuing while Sill is in
  front and the banner shows (no 12-try limit). Background pauses the retries; return to the front or a
  network path change tries at once, and a dial in flight is followed by an immediate retry rather than
  raced. Stop or another tap ends it.
- `StreamClient+DefaultMac` uses the existing connect path (`connect(to:quick:true)` / `dialSaved`), one
  dial at a time. When a reconnect/automatic fallback (fix/studio-connection-reliability, PR 3) takes the
  line for the same Mac, this opening watches it, counts each route once, starts no second dial, and
  clears that reconnect on Stop or another tap.
- Connect screen: `DefaultOpeningBanner` shows the Mac, unreachable/still trying, and Stop; the list stays.
  Settings › Connection and Security › This device has Default Computer (None or a saved Mac); the saved
  Mac's touch-and-hold menu sets or clears it. A forgotten Mac clears it; a replaced record carries it.
- No wire change; `FullScreenPolicy.swift` and the host's `desktopCapture` untouched. The String Catalog
  change is only the new Default Computer keys; the unrelated `extractionState`/`en` edits from Xcode's
  sync were restored.

## Checks and runs

`Tests/checks/default-mac` (192) includes the event orders: return thresholds and blockers, home -> Remote
at once -> wait only after both, 20 rounds of waits, return/path-change at-once rules, fallback taking the
line without double counting. Other checks: settings-menus, settings-favorites, settings-look,
settings-pane, settings-window, quick-open, connection-list, picture-in-picture, localization (23/23),
repo-rules (25/25). Simulator run against the loopback test host: cold launch connects; leaving on purpose,
more than a minute in the background and returning opens it again; a few seconds away and returning stays
on the list; host gone for more than 12 tries (still trying) and back connects on a later try.
