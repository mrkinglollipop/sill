# Default Computer

2026-12-31. Branch `default-mac` from Saffsanity/sill main (68619031). Requested by Matthew: one of a
person's Macs can be marked as the one Sill opens to; a cold launch connects to it by itself, home first
and Remote Access next, showing which Mac it is trying with a quick Stop and the list; an unreachable Mac
says so and shows the list while quiet tries go on; leaving a Mac on purpose shows the list and does not
bounce back; a widget, link or shortcut for another Mac wins; no default chosen is today's behaviour.

## What it does

- `DefaultMacPolicy` (pure, `Tests/checks/default-mac`) keeps the choice under `Sill.defaultMac` (a saved
  Mac's ID, this device's own), decides whether a launch opens to it, chooses the row (pinned home row
  before the Remote row, Remote Access after a home try failed) and runs the quiet tries (5, 10, 20, then
  30 s; 12 tries at most).
- `StreamClient+DefaultMac` carries it out through the existing connect path (`connect(to:quick:true)`
  and `dialSaved(_:why:.tap)`), on the connect screen's own appearance. Any tap on another Mac, Stop, Add a
  Mac, a pairing link, a widget link or the Control Center button ends it; the first connection ends it as
  done. Leaving a Mac is `disconnect()`, which never restarts it in the same launch.
- The connect screen shows `DefaultOpeningBanner`: the Mac's name, whether it is still trying quietly, and
  Stop. Settings › Connection and Security › This device has Default Computer (None or a saved Mac), and
  the saved Mac's touch-and-hold menu sets or clears it. A forgotten Mac is cleared as the default; a
  replaced record carries it.
- No wire change.

## Not done here

The route fallback and retries branch (home listener, faster Remote Access fallback) is another worker's:
this branch only chooses which existing dial to use. The Picture in Picture default-on and footnote are a
separate branch and pull request.
