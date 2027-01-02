# Join refreshed Away onto our-sill

The January 2 trial branch is local. It joins `900d135e` (including `655c3982` and `6a44799a`)
on top of the frozen integration and carries its final recheck fixes. The overnight measurement
must pass and the quiet window end before this branch gets a Studio build.

- Backgrounding and disconnecting use the current watching routes to choose the shared format.
  A Home viewer does not veto the Away format; the worst eligible Away sample drives the one
  shared picture. A missing watching Away sample cannot authorize the opening bitrate step.
- Geometry defers elective format changes before permission can defer FPS-only restarts.
  Geometry, permission, and a free capture slot all lead back to a fresh format decision.
  Adaptive rate proposals are not kept as pending values; the next link sweep computes them
  from current watchers. Capture, display and encoder recovery do not enter these waits.
- The terminal software watchdog stop leaves its source with the existing picture-demand task.
  Its 30-second cooldown is waived when hardware comes back; picks, lock and departures retain
  their priority. There is no separate encoder retry task. A retry starts with a fresh capture.
- Both remote-door video pacing paths preserve the per-peer transport completion callback, and
  retain video payload accounting and attempt logs. Transport completion is not rendering.

## Final integration review

- Route selection now uses the server's admitted picture viewers by ID before the first
  catalog, not the coordinator's later list of published connections. The Away-only samples
  judge congestion, but every watching screen constrains the shared format. The new software-only
  loopback (`Scripts/away-rate-check/join.py`) checks an Away viewer alone and a VPN viewer
  joining an already-streaming Home viewer, including the Home format returning on departure.
- Distinguish the selected source (retained for capture recovery) from a committed, live
  capture. A departed permission requester cannot lose the remaining viewer's Desktop behind
  a stale source label. The automatic Desktop, same-source keyframe, queued pick, permission
  fallback, completed capture retry, and Bring to Desktop paths now use capture liveness.
- All elective bitrate, rate and scale replacements and refused-live-average restarts share
  geometry, permission and capture-slot admission. Live bitrate updates need no new slot.
  Recovery bypasses elective admission. At switch completion, route and requested rate are
  reconsidered for the current viewers even if no new viewport or route flip is pending.

The off-console black placeholder is not a screen capture. A format change there keeps
showing the placeholder and can take Home quality without waiting for an unlock or a
Screen Recording answer. The gate still protects a working capture (including the actual
lock screen where allowed); a stopped capture still belongs to the recovery path.
`Scripts/away-rate-check/locked.py` checks an Away peer leaving before a Home viewer unlocks.
