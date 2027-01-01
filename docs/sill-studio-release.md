# Sill Studio release helper

One script builds the three signed pieces of our Sill Studio test install on the
Mac Studio from one commit of `mrkinglollipop/sill`, backs them up, installs
them without risking the Mac's only remote view, and rolls the Mac back with
one command. It creates no certificate, profile or App ID, uploads nothing to
Apple, and changes no permission and no keychain item.

It lives at `Scripts/studio-release.py` and runs on the Mac Studio as
Matthew's user.

## What is installed today (checked 2027-01-01)

- Mac: `~/Applications/Sill Studio.app`, bundle ID
  `com.mrkinglollipop.sill.studiotest.mac`, version 0.7.1 (3221), Apple
  Development certificate `Apple Development: Created via API (YS66F4G38M)`,
  team `XGLHMG3629`.
- iPhone: bundle ID `com.mrkinglollipop.sill.studiotest`, version 0.7.1
  (2325). The iPad was locked when checked; it is expected to be the same.
- Provisioning profiles for team `XGLHMG3629`: one covers Sill's two iOS
  identifiers (the app and `com.mrkinglollipop.sill.studiotest.widgets`), the
  Xcode-managed wildcard profile `iOS Team Provisioning Profile: *`
  (`XGLHMG3629.*`). It is valid until 2027-12-17 18:28:38 UTC, has
  `get-task-allow`, and lists both the iPhone and the iPad. It grants no App
  Group. Check it again with `studio-release.py profiles`.
- The new iOS build embeds `PlugIns/SillWidgets.appex`. The source gives the
  app and widget `group.me.saffer.sill`, but the only profile does not grant
  that group, so the signed test build carries exactly the current development
  entitlements (app identifier, team identifier, `get-task-allow`) and the
  widget ships without the App Group shelf. Without the shared App Group:
  - the four Home/Lock Screen widgets ("Mac" in its square and Lock Screen
    families, "A Mac and Its Apps", "Places First", "Several Macs") cannot read
    the saved-Mac shelf (`QuickOpen.file` is nil). They show "Pair a Mac" or
    open Sill's first screen instead of jumping to a paired Mac, Desktop or app.
  - the Control Center button "Open a Mac" (and its Action/Lock Screen
    versions) has no paired Macs to offer or open and stays a generic Sill
    button.
  - widget/Control Center quick-open links (`sill://open`) are ignored
    ("no group").
  - Sill's microphone Live Activity does not use the App Group and still works.
  The installed 0.7.1 (2325) predates the widgets and Control Center extension
  entirely: it has no `SillWidgets.appex` and no App Group entitlement. These
  are limits of the new widgets/button, not a regression of anything 0.7.1 had.
  A profile that grants the App Group would be needed to enable sharing;
  creating one is outside this job.

## Commands

Run them on the Studio; over plain SSH is fine. Mutating commands accept
`--dry-run` and change nothing then.

```sh
P=/path/to/the/build/folder
S="python3 /path/to/sill/Scripts/studio-release.py"

$S profiles
$S build --commit FULL_SHA --out DIR [--ios-build N] [--dry-run]
$S check --build "$P"
$S backup [--old-ios-app PATH]
$S install-all --build "$P" [--dry-run]
$S install-device iphone --build "$P" [--dry-run]
$S install-device ipad   --build "$P" [--dry-run]
$S install-mac --build "$P" [--dry-run]
$S rollback-mac [--backup LABEL] [--dry-run]
$S status
```

### 1. Build three signed from one commit

`build` takes a full commit that is in a clone of our fork (`--repo`, or the
clone containing the script), reads it with `git archive` so uncommitted files
never enter, and stages it under the user's home (launchd's Aqua session cannot
read the external drive). It applies only the Studio test variant to the staging
copy: the `Sill Studio` display name, the `com.mrkinglollipop.sill.studiotest`
macOS ID, the existing support/log/keychain names under `Sill Studio`, the
Studio Ethernet-only default key, the `Mac (Studio Test)` screen name, and the
iOS team and bundle IDs (including `.widgets`). The staging copy of
`make-app.sh` gets two hooks so the exact commit and the build number are
passed in rather than read from a staging checkout.

- Mac build number is the commit count on the fork (4721 for `5851fd47`,
  above the installed 3221). The signing identity is the installed app's own
  leaf certificate; team stays `XGLHMG3629`.
- iOS build number defaults to UTC `YYYYMMDDHHMM` (for example
  `202701010500`, above 2325); pass `--ios-build N` to pin one. App and
  `SillWidgets.appex` get the same version and build. The physical-device app
  is signed manually in the Aqua session with the existing wildcard profile and
  the exact entitlements the profile grants.
- Every build runs through
  `/usr/bin/lockf -k /Volumes/Development/studio-cache/sill-turn.lock` with
  `run-with-memory-limit` around the actual `make-app.sh` and
  `xcodebuild`; signing runs in Matthew's logged-in desktop session through a
  temporary LaunchAgent. A failed build leaves its work folder and logs.
- `check` repeats the read-only checks against the installed Mac app, the
  chosen profile and both devices: signatures, IDs, versions and builds above
  installed, widgets embedded, entitlements equal to the profile, and the Mac
  designated requirement equal to the running app's.

### 2. Backup, before installing anything

`backup` writes an immutable folder under
`~/Library/Application Support/SillStudioRelease/backups/<label>/`:

- the installed Mac app (`ditto` copy, signature verified);
- `defaults export` of `com.mrkinglollipop.sill.studiotest.mac`;
- a copy of `~/Library/Application Support/Sill Studio` (regular files, not
  its live sockets);
- keychain item metadata (recognition key, paired devices, host-key tag),
  without exporting any secret: those items stay in the login keychain and are
  kept by the unchanged designated requirement, bundle ID and keychain service;
- the iPhone/iPad installed version and build as far as `devicectl` can read
  them (a locked device is recorded as unread), and the previous signed device
  app when `--old-ios-app PATH` is given or an earlier matching backup exists.
  An app cannot be pulled off a device with `devicectl`.

`install-mac` and `install-device` reuse a matching backup or make their own
before changing anything.

### 3. Install on the agreed day

Unlock the iPhone and iPad and keep them near the Studio. The recommended order
is **iPhone, iPad, then Mac**: the Mac stays on the known-good build while the
new device apps are installed, and the new devices are compatible with the old
Mac by the compatibility floor. If you want to prove each device against the
old Mac before touching the Mac, run the two `install-device` commands and
test each in Sill, then run `install-mac`. `install-all` does the same three
steps in that order in one command, without pausing for a manual test.

```sh
$S install-all --build "$P"
# or, with a test after each step:
$S install-device iphone --build "$P"
$S install-device ipad --build "$P"
$S install-mac --build "$P"
``` `install-all` checks that both devices are readable first, so
a locked iPad stops it before anything is installed. Each device install keeps
its app data and pairing; never delete Sill to roll back.

Before touching anything, the install also runs a read-only preflight:
only Sill Studio is running as a Mac Sill host (no `/Applications/Sill.app` and
no other `Contents/MacOS/Sill`), and the official Sill (`/Applications/Sill.app`,
0.7.0, `me.saffer.sill.mac`) is not running and is not a login item
(`sudo -n /usr/bin/sfltool dumpbtm`, no prompt). If that is not true the install
stops and reports it; it never quits, disables or edits official Sill. On
2027-01-01 official Sill was not running and had no login-item entry. `status`
prints the same check line.

The Mac swap runs as a temporary LaunchAgent in the Aqua session, so it keeps
going if the Sill picture or the SSH connection disappears:

1. pause the existing `keep-sill` guard with
   `~/Library/Application Support/studio-guard/state/pause-sill` (removed in
   every exit path);
2. terminate the old app, rename it aside, rename the staged new app into
   `~/Applications/Sill Studio.app`, and open it with `open -g`;
3. require a process at the installed executable, at least one TCP listener
   owned by it, and these new log lines: `Home door:`,
   `Sill <version> (<build>) running from <installed path>`, and (when Remote
   Access is on) `Remote access: listening`. Defaults: wait 20 s, then stay
   healthy for 2 s;
4. check the new app's own permission report against what the old app had:
   Screen Recording counts only as a **confirmed** no — the
   `screen-recording-asks` branch line
   `Capture: macOS now answers the Screen Recording check no while …`.
   A momentary `Capture: macOS answered the Screen Recording check no for a
   moment while …` and a transient `Status: Screen Recording Is Off` alone do
   not count. `Accessibility is still off` still counts for Accessibility. The
   system TCC grants for `kTCCServiceScreenCapture` and
   `kTCCServiceAccessibility` read read-only from
   `/Library/Application Support/com.apple.TCC/TCC.db` must not drop from what
   the old app had. Nothing asks macOS for permission. If a permission the old
   app had is missing, roll back. (Wording matches `screen-recording-asks` at
   commit `e75347fa`; update when that branch settles.)
5. start a probation LaunchAgent for 30 minutes (`--probation-seconds 1800`);
   the old app stays ready in the install job folder. It scans only the new
   app's log from its startup:
   - only a device that stays connected and asks for a picture without getting
     one rolls back. `Client connected: <endpoint>` (or
     `Remote client connected: … (<endpoint>)`) registers an endpoint; a
     picture request is a `Source: …` line saying `asked for it` or
     `picked it`. If no `[1s]` stats line with positive `net.sent` follows
     within `--picture-grace` seconds (default 20 s), roll back. A matching
     `Client left: <endpoint>` cancels it, and a device that never asks is not
     a failure;
   - a connection is exempt while `Locked:`/`Unlocked:` says the Mac is locked
     (or the source line says `the Mac is locked`) and when the display was
     asleep/off (`Woke the display for`, `display read asleep`,
     `Could not wake the display`, `screens are asleep`). The remaining gap:
     `DisplayActivity` writes its asleep line at most once a minute while the
     display stays asleep, so a second connection inside that minute may have
     no signal. The single line our version would need to add is, at a picture
     request when the screen reads asleep,
     `Picture asked: <device> asked for <source> while the display reads asleep.`
   - `--restart-limit` (default 3) further
     `Sill <version> (<build>) running from <installed path>` startup lines
     (four starts including the install, i.e. three crashes/restarts) roll back;
   - a new confirmed Screen Recording no (`Capture: macOS now answers the
     Screen Recording check no …`) or `Accessibility is still off` line rolls
     back if the old app had that permission;
   - it exits quietly after 30 minutes, or when a later install/rollback
     replaces the app;
   on rollback it pauses the guard, stops the new app, puts the old one back,
   opens it, checks it listens, and records why;
6. on success, record `state/last-install.json` (including the probation job
   folder) and leave the new app running;
7. on failure at the initial checks, stop the new app, put the old one back,
   open it, and check it listens too. The failed app and logs stay under
   `~/Library/Application Support/SillStudioRelease/jobs/`.

`status` shows the probation job's state and counts (restarts, connections,
pictures) and last-install record.

After the Mac swap, reconnect both devices to the new Mac. If anything is
wrong, roll back.

### 4. Going back

Mac, one command, works over plain SSH because it also runs through a
temporary Aqua LaunchAgent and needs no signing:

```sh
$S rollback-mac
```

It uses the backup in `last-install.json`, or `--backup LABEL` /
`--old-app PATH`, stops the current app, restores the old app, opens it and
checks that it listens. `--dry-run` shows which backup would be used.

For a device, install the previous signed app from the backup folder. We have
not installed a lower build number over a higher one; if `devicectl` refuses,
rebuild the old commit with a new higher number or ask before removing the app.
Never erase the app: that deletes its settings and pairing.

### 5. Mixed versions

`Sources/StreamProtocol/Compatibility.swift` keeps `SillProtocol.current` at
1, and the compatibility floor in `docs/COMPATIBILITY.md` requires every later
host to serve older devices and every later device to work with older hosts.
The fork's own wire change in `our-sill` is the optional `Hello.attempt`
UUID; it is skipped by an older host/device, and 0.8.0's newer fields are
optional and gated as the floor lists. So old Mac + new device and new Mac +
old device are both supported in principle; the live Studio pair was not used
for this check (the running app was left untouched). All three new pieces are
0.8.0, so once all are installed they match.

### 6. After a restart of the Studio

At the time of writing: FileVault is off, automatic login is configured for
Matthew's account (`/etc/kcpassword` is present), and the user LaunchAgent
`com.kinglollipop.keep-sill-studio` has `RunAtLoad` and runs every 30 s; its
`keep-sill.sh` opens `~/Applications/Sill Studio.app` when it is not running
and restarts it if its log is silent. So after a restart the user signs in
automatically and Sill Studio starts without anyone opening it. This helper
changes none of that. Its pause marker is ignored by the guard after an hour.

### 7. Permissions

macOS grants Screen Recording and Accessibility to the bundle ID plus the
code's designated requirement. `check` and `build` compare the built app's
`codesign -d -r-` designated requirement with the running app's before any
install; they must be identical, and the build also compares entitlements,
team and leaf certificate. The same checks cover the bundled Sill Microphone
driver. Nothing in this helper resets TCC or touches the keychain.

## What Matthew has to do

The coordinator runs every command over SSH; Matthew runs no commands.

- Unlock the iPhone and iPad when asked and keep them nearby.
- Look at the Sill picture after the swap and say whether it shows the Mac's
  screen; no permission dialog is expected.
- If a macOS permission window appears, leave it alone and report it; this
  helper does not click through or grant anything.
- Do not delete Sill from a device to go back.
