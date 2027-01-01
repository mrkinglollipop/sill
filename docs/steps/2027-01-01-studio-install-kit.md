**Prepared the Sill Studio release install kit (2027-01-01, `studio-install-kit` from `our-sill` `5851fd47`).**

Added `Scripts/studio-release.py` and `docs/sill-studio-release.md`. Nothing was
installed, the running Sill Studio was not stopped or changed, no permission or
keychain was changed, no certificate/profile was created and nothing was
uploaded to Apple.

- **Prepared build (not installed):**
  `/Volumes/Development/studio-cache/sill-release.CqQFQV/build-5851fd47`
  from `5851fd470dfe4bc11212c58b9d5bebb6af70104e` (our fork, `our-sill`),
  version 0.8.0: Mac build 4721 (above installed 3221), iPhone/iPad build
  202701010500 (above installed 2325). Mac app `mac/Sill Studio.app`, iOS app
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
  session (signing fails over plain SSH). The first build produced all three
  signed apps; its final check failed because the verifier looked only at
  `Contents/Info.plist` for the iOS bundle. Fixed `read_info` for iOS and
  rechecked the retained signed apps with `check`, which passed. A second full
  build was queued for a clean end-to-end rerun but did not get the Studio's
  `sill-turn.lock` turn (its holder ran for over 50 minutes) and was cancelled
  before the 3 AM reservation; the signed outputs were verified directly.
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
