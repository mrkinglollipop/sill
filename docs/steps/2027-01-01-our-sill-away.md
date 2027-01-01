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
