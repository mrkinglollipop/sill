**Prepared the Sill Studio release install kit (2027-01-01, `studio-install-kit` from `our-sill` `5851fd47`).**

Added `Scripts/studio-release.py` and `docs/sill-studio-release.md`. Nothing was
installed, the running Sill Studio was not stopped or changed, no permission or
keychain was changed, no certificate/profile was created and nothing was
uploaded to Apple.

- **Prepared build (not installed):**
  `/Volumes/Development/studio-cache/sill-release.CqQFQV/build-5851fd47-5am`
  from `5851fd470dfe4bc11212c58b9d5bebb6af70104e` (our fork, `our-sill`),
  version 0.8.0: Mac build 4721 (above installed 3221), iPhone/iPad build
  202701011040 (above installed 2325). Mac app `mac/Sill Studio.app`, iOS app
  `ios/Sill Studio.app` with `PlugIns/SillWidgets.appex`, and
  `build.json` with the read-back checks. A `KEEP` file protects the folder.
- **Signing/profile:** team `XGLHMG3629`, Apple Development certificate
  `YS66F4G38M`. The one relevant profile is the Xcode-managed wildcard
  `iOS Team Provisioning Profile: *` UUID
  `b35cb329-4386-4bb0-a982-ab73b2752149`, app id `XGLHMG3629.*`, valid until
  2027-12-17T18:28:38Z, `get-task-allow`, and provisioned for both the iPhone
  and iPad. It grants no App Group, so the signed app and widget carry exactly
  the current development entitlements (application-identifier, team-identifier,
  get-task-allow); widgets are embedded and signed but have no shared App Group
  shelf. Entitlements were not widened beyond the profile.
- **Permissions check:** built Mac designated requirement is identical to the
  running app's: `identifier "com.mrkinglollipop.sill.studiotest.mac" and anchor
  apple generic and certificate leaf[subject.CN] = "Apple Development: Created
  via API (YS66F4G38M)" and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */`.
  Entitlements match: `com.apple.security.get-task-allow = true`. The bundled
  Sill Microphone driver requirement matches
  `identifier "me.saffer.sill.microphone" ...` with the same leaf. The iOS app
  and widget signed with the same profile and entitlements as the installed
  0.7.1 app (the old embedded profile is also that wildcard profile).
- **Backup made before install:**
  `~/Library/Application Support/SillStudioRelease/backups/before-our-sill-20270101`
  (88 MB): Mac 0.7.1 (3221) app copy, exported defaults, Application Support
  copy, keychain item metadata (recognition key, paired devices, host-key tag;
  no secret exported), iPhone read as 0.7.1 (2325), iPad recorded as locked,
  and the previous signed iPhoneOS app 0.7.1 (2325) from the Dec 17 build.
- **Build mechanics:** `git archive` of the commit, Studio variant patch
  (display name, bundle ID, existing support/log/keychain paths, existing
  Ethernet-only key, Studio Test name; iOS team and bundle IDs including
  `.widgets`), Mac built by `make-app.sh` with explicit commit/build, iOS
  unsigned Release build then manual signing in the Aqua session. Runs under
  `lockf -k .../sill-turn.lock` with `run-with-memory-limit` around the
  builds; signing/swap run through a temporary LaunchAgent in Matthew's Aqua
  session (signing fails over plain SSH). Before 3 AM the first build produced
  all three signed apps, but its final check failed because the verifier looked
  only at `Contents/Info.plist` for the iOS bundle; fixed `read_info` for iOS,
  and `check` passed on the retained apps. The full command was then run
  cleanly after 5:05 AM ET (2027-01-01, no Studio work 3:00-5:05) from
  `our-sill` `5851fd47` (unchanged at that time) into
  `build-5851fd47-5am`, and passed end-to-end: Mac 0.8.0 (4721), iPhone/iPad
  0.8.0 (202701011040) with widget, `check` passed (Mac requirement equals
  running app's; profile valid to 2027-12-17, both devices included).
- **Swap test with a harmless stand-in app** (bundle
  `com.mrkinglollipop.sill.swaptest`, version 0.9.0 builds 9001/9002/9003,
  own log and state, loopback port 45991, no real Sill touched; source and
  evidence under `/Volumes/Development/studio-cache/sill-release.CqQFQV`):
  - healthy swap 9001 -> 9002: new app listening, unreachable **148 ms**;
  - bad new app 9003 (stays alive, never listens) with default 20 s timeout:
    automatic rollback to 9002, old app listening, unreachable **20,626 ms**;
  - manual `rollback-mac` over plain SSH: 9002 -> 9001, unreachable **452 ms**;
  - staged swap, health markers, log check and last-install record exercised.
    The guard pause marker was not exercised in the stand-in runs, to leave the
    live guard state untouched; the swap uses it only around the real install.
    A first bad-swap attempt failed before swapping when
    process lookup (`ps`) timed out under the Studio's then load average of
    about 840; process lookup was changed to `pgrep` and the final runs passed.
- **Permission and probation safeguards (added after review):** after the
  startup health check, the install reads the new app's own log for
  `Status: Screen Recording Is Off` / `Accessibility is still off` and reads
  system TCC grants for `com.mrkinglollipop.sill.studiotest.mac` read-only from
  `/Library/Application Support/com.apple.TCC/TCC.db` (both services were
  `auth_value=2` for the running app). If a permission the old app had is
  missing, the old app is restored automatically; no API is called that could
  prompt. On success a separate LaunchAgent watches the log for 30 minutes
  (`--probation-seconds`, default 1800): a `Client connected:` with no
  `[1s]` line containing positive `net.sent` within 20 s (`--picture-grace`),
  three further startup lines (three crashes/restarts, `--restart-limit 3`),
  or a new missing-permission status line during probation restores the old
  app. No connection at all passes after 30 minutes. The old app stays in the
  install job folder until probation ends.
- **Official Sill preflight:** the install and status read-only check that no
  Mac Sill host except Sill Studio is running and that
  `/Applications/Sill.app` (`me.saffer.sill.mac`, observed 0.7.0 (2302)) is
  not running and has no login item (`sudo -n sfltool dumpbtm`). Observed on
  2027-01-01: official Sill not running, no login-item entry; only Sill Studio
  ran. If the check fails, install stops and reports; official Sill is never
  changed.
- **Healthy-Sill protection against false rollbacks (2027-01-01 follow-up):**
  probation now rolls back on a no-picture failure only for a connection that
  stayed up and actually asked for a picture (`Source: … asked for it` /
  `picked it`), cancels it on `Client left: <endpoint>`, and exempts a
  locked/asleep connection (`Locked:`/`Unlocked:`, `Woke the display for`,
  `display read asleep`, `Could not wake the display`, `screens are asleep`).
  Screen Recording rolls back only on a confirmed no — the
  `screen-recording-asks` line `Capture: macOS now answers the Screen Recording
  check no while …` (current branch `e75347fa`; wording pending final branch) —
  or a TCC drop; the momentary line and bare `Status: Screen Recording Is Off`
  are ignored. `official_sill_preflight` now uses `pgrep` instead of a full
  `ps` scan after a `ps` timeout under load.
  Stand-in before/after (evidence `cases-before.log`,
  `case-before-locked.log`, `cases-after.log`; no full build): before the fix,
  leaves, list-only, locked, screen-off and transient-no cases all rolled back
  healthy apps (transient-no failed permission check with old app restored;
  one `ps` timeout hit the preflight and was rerun). After the fix:
  - device connects and leaves at 1.5 s within 2 s grace: probation **passed**,
    installed 9020 kept;
  - stays on the list without a picture request: **passed**, 9021 kept;
  - Mac locked line and locked source: **passed**, 9022 kept;
  - display asleep/woke-at-connect line: **passed**, 9023 kept;
  - momentary Screen Recording no plus transient Status line: **passed**
    permission check and probation, 9024 kept;
  - confirmed Screen Recording no: still rolled back to 9024 (unreachable
    1,788 ms), as intended.
  Gap reported: while the display stays asleep, `DisplayActivity` prints its
  asleep line at most once a minute, so a second connection in that minute can
  be missed; the needed single line is
  `Picture asked: <device> asked for <source> while the display reads asleep.`
- **Stand-in tests for the added safeguards** (same stand-in bundle/state,
  short probation durations for the tests; test folder and processes were
  removed before 3 AM):
  - good app, no device visit: swap unreachable **388 ms**; probation passed
    after 6 s (0 connections, 0 pictures, 0 restarts), new app stayed;
  - listens without Screen Recording permission: before probation the new
    log's `Status: Screen Recording Is Off` was seen and the old app was
    restored automatically, unreachable **2,932 ms**;
  - listens but a `Client connected:` never gets a picture (`net.sent`): swap
    unreachable **406 ms**, probation rolled back after the 3 s test grace,
    old restored (probation rollback unreachable **85 ms**);
  - crashes three times (default `--restart-limit 3`, initial start plus three
    relaunches): probation saw restarts 1, 2 and 3 and rolled back to the old
    app (probation rollback unreachable **136 ms**);
  - a connection that does send a picture (`net.sent 1`) passed probation
    (1 connection, 1 picture, 0 restarts).
- **Restart look-only check:** FileVault is Off, automatic login is configured
  for the user (`/Library/Preferences/com.apple.loginwindow autoLoginUser` and
  `/etc/kcpassword` present), and `com.kinglollipop.keep-sill-studio` (Aqua
  LaunchAgent, `RunAtLoad`, every 30 s) opens Sill Studio if not running. The
  install helper pauses that guard with `state/pause-sill` during the swap.
- **Compatibility/order:** `SillProtocol.current` remains 1; this fork's wire
  delta is the optional `Hello.attempt` field, and 0.8.0's fields are additive
  and gated by `docs/COMPATIBILITY.md`. Mixed 0.7.1/0.8.0 pairs are supported
  in both directions by that floor (not live-streamed for this task). Install
  iPhone and iPad first while the known-good Mac still runs (verify each
  connects), then Mac last with automatic rollback.
- **Not done / risks:** no install was run on the real app or devices; iPad was
  locked so its installed version was not read; device rollback with a lower
  build number is unproven (old signed 0.7.1 (2325) app is in the backup, but
  reinstall at a higher build number is the safe fallback); widget App Group
  sharing is off until a matching profile exists; no macOS permission dialog
  was seen or granted. The live Studio load was high at test time (load average
  about 600-880), so install-day timing should be remeasured if load is similar.

## M1 Max trial plan (added 2027-01-01)

- Wrote `docs/m1max-trial-plan.md` for the proposed Jan 2, 7:00–9:30 PM ET trial
  on the M1 Max; nothing was installed or changed there. Read-only checks were
  repeated at 17:31 ET: both existing Sills running with 0 clients, only Built-in
  display online (Main, Mirror Off), 7455/7456 and 61119/61120 in use, 7457
  free, firewall disabled, memory 65% free/swap 6955 MB used, TCC rows for both
  existing IDs still `auth_value=2`, no trial defaults/keychain/TCC rows.
- Added `Scripts/m1max-trial.py` to stage/build/check a Mac-only trial variant
  from any finished joined commit tomorrow (no build run now; stage patch and
  dry-run tested against local `our-sill` `17b59099`). It gives the trial its
  own bundle ID `com.mrkinglollipop.sill.trial.mac`, name `Sill Trial`, log
  and Application Support folders, default `(Trial)` name, and its own login
  keychain service `com.mrkinglollipop.sill.trial.mac.remote` / tag / label
  (upstream hard-codes `me.saffer.sill.remote`, which would otherwise share
  Sill Studio's login-keychain pairings/recognition key). It also adds the
  trial-only default `trialTreatBuiltInAsNoScreen` (false by default) for the
  headless path and disables update checks by default.
- Key finding for the plan: by the joined code the headless display does **not**
  come up on the M1 Max by default: lid closed + `SleepDisabled 1` makes
  `HeadlessDesktopPolicy.countsAsScreen` true, so the online built-in display
  counts as a real screen. The trial can show built-in display streaming/window
  fit and, with `virtualDesktop=true` in its own defaults, Virtual Desktop
  creation/resize for the three iPad Desktop Size choices and the phone; the
  trial-only `trialTreatBuiltInAsNoScreen` switch exercises the actual headless
  role without changing/switching off/mirroring the built-in display, with the
  caveat that Sill's display may become main.
- Risks to the existing Sills are documented in the plan: shared Sill Desktop
  display identity/macOS display numbers (Dec 31's removed/init-nil logs), TCC
  rows, keychain, Bonjour name/port, audio/login items, memory/swap and desktop
  window handling; lock/password/unlock moved to the Studio part. No real trial
  build or live test was run in this preparation.
