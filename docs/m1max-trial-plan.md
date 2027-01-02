# M1 Max Sill trial plan

Prepared 2027-01-01, updated 2027-01-02 for the Jan 2, 7:00–9:30 PM ET window.
Nothing has been installed, launched or changed on the M1 Max. Read-only checks
were made over SSH. The finished join with the away picture is `our-sill` at
`dd722ca2` (120 fps away off by default). The trial copy was built from
`dd722ca2` after a first build at `1b0e8402`; builds go through `build-slot`,
one at a time, never `sill-turn.lock`.

## Bottom line

- The trial is a separate Mac app, `Sill Trial`, with its own bundle ID, TCC
  identity, defaults, support/log paths, keychain service/tag, advertised name,
  remote port and **macOS display identity** (vendor, product, serial, name).
  Its source variant is prepared by `Scripts/m1max-trial.py`.
- **Order on the evening:** first the normal trial, including the Virtual
  Desktop role. The pass that treats the built-in display as no screen comes
  **last, 15 minutes at most**; it is not optional unless something behaved
  oddly earlier. Save all window positions before that pass, compare after, and
  put back any window macOS moved (see "Displays and resizing").
- **The headless display does not come up by default.** The closed-lid built-in
  display is online and `pmset` has `SleepDisabled 1`; the joined code's
  `HeadlessDesktopPolicy.countsAsScreen` returns true and `realDisplays` is 1.
  Normally the trial shows built-in streaming/window fit and, with
  `virtualDesktop=true`, Sill's display in the Virtual Desktop role. The
  last-pass trial-only default `trialTreatBuiltInAsNoScreen` makes the trial
  take the headless role while the built-in display stays online, untouched and
  not mirrored.
- Nothing may stop, replace or pause either installed Sill, and nothing depends
  on pausing Sill Studio: `com.olivewood.keep-sill-studio` stays loaded and
  reopens the exact path every 30 s. No logout, user switch, restart,
  login-item change, driver install, or change to the built-in display.
- The trial now also has its own display identity, so macOS never takes its
  displays for the existing Sills' displays. The remaining shared display
  things are WindowServer's global arrangement/main display/unit numbers and
  macOS's persisted display preference entries; see below.

## What is running there now (read-only, Jan 1 17:31 ET)

| App | Path | ID | Version/build | Signing | Ports | Advertised name | TCC |
|---|---|---|---|---|---|---|---|
| Sill | `/Applications/Sill.app` | `me.saffer.sill.mac` | 0.6.2 (1612) | Developer ID, team `9B2KKVM937` | home ephemeral, remote 7455 | `Matthew’s MacBook Pro` | ScreenCapture 2, Accessibility 2 |
| Sill Studio | `~/Applications/Sill Studio.app` | `com.mrkinglollipop.sill.studiotest.mac` | 0.7.1 (2324) | Apple Development, team `XGLHMG3629` | home 61120, remote 7456 | `Matthew’s MacBook Pro (Studio Test)` | ScreenCapture 2, Accessibility 2 |
| Sill (trial, to add) | `~/Applications/Sill Trial.app` | `com.mrkinglollipop.sill.trial.mac` | finished join build | Apple Development `YS66F4G38M`, team `XGLHMG3629` | new ephemeral home, remote 7457 | `Sill Trial (M1 Max)` | new rows only |

Other facts that constrain the run:

- Both existing Sills have been running since Dec 31 06:50; both logs show
  `0 clients` at 17:31, no Sill Desktop display is online, and only the
  built-in Liquid Retina XDR display (3456 × 2234, Main, Online, Mirror Off)
  exists. Firewall is disabled (no firewall prompt); stealth mode off.
- `com.olivewood.keep-sill-studio` is a 30 s Aqua LaunchAgent running
  `pgrep -f "^$HOME/Applications/Sill Studio.app/Contents/MacOS/Sill" || open -g ...`.
  A separate `Sill Trial.app` path does not match it.
- Memory is 65% free, swap is 8192 MB total / 6955 MB used. Twelve GitHub
  runner agents are loaded; `com.olivewood.qwen-embedder` serves Live Olivewood
  and `com.olivewood.keep-sill-studio` stays loaded. Do not log out, switch user,
  restart, stop runners or qwen, or add more than one video stream or run heavy
  work on this Mac. Matthew's open apps (Logos, Claude, Chrome, Grok Bot,
  ChatGPT, Murmur, Paperclip, and the other visible windows) stay as they are.
- mac-servers reads WindowServer connections before and after (the Jan 1
  reading was about 55,600 of 305,000, leaking about 400 an hour). Record that
  reading at preflight and cleanup; an unexpected jump or odd desktop is a stop
  condition.
- SSH has Accessibility already (`/usr/libexec/sshd-keygen-wrapper` TCC
  grant; `AXIsProcessTrusted()` is 1 from SSH), but Screen Capture from SSH is
  not granted (`CGPreflightScreenCaptureAccess()` is 0 and `screencapture`
  returns nothing). Use Accessibility/AppleScript UI control, not SSH
  screenshots, to answer trial prompts.

## Isolation: keychain, paths and display identity

Upstream hard-codes the login-keychain service `me.saffer.sill.remote` and
host-key tag `me.saffer.sill.remote.host-key`. A dev build has no
keychain-access-group entitlement, so changing only the bundle ID would make
the trial read and overwrite the same login-keychain paired-device list and
recognition key as Sill Studio. The trial variant patches the keychain service,
tag and label, all support/log/Terminal paths, and the display identity.

### Trial variant (built from `our-sill`)

Built Mac-only by `Scripts/m1max-trial.py` (no iOS device install, no profile or
certificate creation, no Apple upload). Changes applied to the staging copy:

- bundle ID `com.mrkinglollipop.sill.trial.mac`; display and bundle name
  `Sill Trial`; executable remains `Contents/MacOS/Sill`.
- own keychain: service `com.mrkinglollipop.sill.trial.mac.remote`, key tag
  `com.mrkinglollipop.sill.trial.mac.remote.host-key`, label `Sill Trial
  Remote Access` (login keychain, no access-group entitlement).
- own folders: `~/Library/Application Support/Sill Trial` (including
  `Terminal`, crash/reopen/guard markers, Sync), logs in
  `~/Library/Logs/Sill Trial/Sill.log`; defaults domain is the new bundle ID.
- own display identity: in the trial's `DesktopDisplays.swift` and
  `SillDisplayRole.swift`:
  - vendor `0x5112` (existing Sills: `0x5111`)
  - stage product `0x0101`, stage serial `0x0101`, name `Sill Trial`
  - Desktop product `0x0102`, Desktop serial `0x0102`, name `Sill Trial Desktop`
  - `serial(beside:hdr:)` keeps the same +100/+10000 rules from these base
    serials, so the trial still recognises its own stage and Desktop displays.
- default advertised name adds ` (Trial)`; saved `macName` is set
  explicitly to `Sill Trial (M1 Max)` before launch.
- update checks default off and are set off; the trial must not offer or install
  the official release.
- trial-only default `trialTreatBuiltInAsNoScreen` (false by default); only
  when true, `HeadlessDesktopPolicy.countsAsScreen` treats a built-in screen
  as no screen, without switching it off or mirroring it.
- same Apple Development certificate/team as the installed Studio app; new TCC
  rows keyed to the new bundle ID and requirement; no existing permission is
  changed.

What other Sills see: the already-installed 0.6.2 and 0.7.1 binaries still use
vendor `0x5111`, products `0x0001`/`0x0002` and serials 1/2. With the trial's
new identity, `DesktopDisplays.role` in those older apps sees the trial's
displays as **another app's virtual displays** (role `.screen`), never as
their own `.sillDesktop` or `.stage`. They will not remove or reuse the
trial's display; they may list it as an extra Desktop stop while a device is
connected to them and count it as a real screen. Because the built-in display
is already online, their headless policy is unchanged, but do not connect a
device to the existing Sills during the trial.

What is still shared about displays:

- WindowServer's **global arrangement/main display/unit numbers** and the
  current Spaces, cursor and window/server state are shared. Adding Sill Trial
  displays still triggers macOS reconfiguration callbacks in the existing
  Sills and may allocate a display number; do not create displays in two Sills
  at once, verify no existing Sill display is online before each trial display
  pass, and remove the trial displays afterward.
- macOS stores a display's **arrangement and mode by vendor/product/serial** in
  WindowServer display preferences. The trial's unique identity gets its own
  entry and does not overwrite the existing Sills' stored arrangements/modes.
  A trial display entry may remain in those macOS display preferences after the
  trial is removed; do not hand-edit WindowServer preferences (leave it as a
  noted leftover).
- The two existing Sills still share the original identity with each other; the
  trial cannot prevent a collision between them if both make displays at once.
  Keep the trial from adding to that by one display-making pass at a time.
- No pixel/display mode is edited on the built-in display: never change its
  mode, arrangement, main flag, mirroring or sleep state.

### Defaults to write on the M1 Max before starting the trial

```sh
D=com.mrkinglollipop.sill.trial.mac
defaults write "$D" macName -string "Sill Trial (M1 Max)"
defaults write "$D" updateCheck -bool false
defaults write "$D" maxFPS -int 60
defaults write "$D" sendAudio -bool false
defaults write "$D" directWireless -bool false
defaults write "$D" remoteAccess -bool true
defaults write "$D" remotePort -int 7457
defaults write "$D" internetAccess -bool false
defaults write "$D" virtualDisplay -bool false
defaults write "$D" virtualDesktop -bool true
defaults write "$D" virtualDesktopSize -string device
defaults write "$D" virtualDesktopApps -bool true
defaults write "$D" virtualDesktopWait -int 30
defaults write "$D" shareClipboard -bool false
defaults write "$D" shareFiles -bool false
defaults write "$D" sendAudioSettled -bool true
defaults write "$D" deviceMicrophone -bool false
defaults write "$D" deviceCamera -bool false
defaults write "$D" darkenScreen -bool false
defaults write "$D" lockAfterSession -bool false
defaults write "$D" showPairingWindowToScreenSharing -bool false
defaults write "$D" trialTreatBuiltInAsNoScreen -bool false
```

`virtualDisplay=false` disables the separate per-picked-window stage display
for this trial. `virtualDesktop=true` adds Sill's Virtual Desktop as the last
Desktop stop; it makes no display until a device steps onto it. `remoteAccess=true`
with port 7457 gives the trial its own named port; the home listener still gets
an OS-assigned port distinct from 61119/61120 and 7455/7456. If 7457 is busy at
preflight, choose the next free port and write it. Before the last headless pass
write `trialTreatBuiltInAsNoScreen -bool true` and restart the trial only; set
it back to false before cleanup if desired.

### What concurrent Sills share, and how they are kept apart

| Shared thing | Existing Sills | Trial isolation / guard |
|---|---|---|
| Virtual display | Existing Sills use vendor `0x5111`, Desktop product/serial `0x0002/2`, stage `0x0001/1`. Neither has a display online now. | Trial has vendor `0x5112`, stage `0x0101/0x0101` `Sill Trial`, Desktop `0x0102/0x0102` `Sill Trial Desktop`; other Sills see it as a screen, not their display. One trial display pass at a time; verify existing Sills have no display online and 0 clients first. Never touch built-in. |
| Announced service | Both advertise `_sill._tcp`; unique names avoid Bonjour renaming/mistaking rows. | Trial sets `macName` `Sill Trial (M1 Max)` and source default `(Trial)`; no Direct Wireless; own remote port 7457; new identity. |
| Audio | Both Send Audio are off; any Sill with Send Audio captures the same Mac sound; Sill Microphone driver is system-wide if installed. | Trial `sendAudio=false`, `deviceMicrophone=false`; never install drivers/camera extension; leave audio hardware alone. |
| Login items / guard | `com.olivewood.keep-sill-studio` reopens Sill Studio at its exact path; no logout/restart. | Trial started by a temporary Aqua LaunchAgent/open, never registered as a login item; Sill Studio path never changed; remove temporary launcher. |
| Keychain / pairings | Official uses data-protection group; Studio uses login service `com.mrkinglollipop.sill.studiotest.mac.remote`. | Trial uses its own login service/tag; new key/empty pairings; no existing item read or written. |
| Clipboard/files | All can read the Mac clipboard / Downloads›Sill if enabled. | Trial `shareClipboard=false`, `shareFiles=false`. |
| TCC | Existing rows keyed to old IDs and `auth_value=2`. | New ID only; record old rows before/after; only click Sill Trial rows; never reset old IDs. |
| Video encoder/memory | One hardware HEVC encoder and 32 GB/limited swap. | Trial `maxFPS=60`, no audio, one simulator at a time; stop if free memory/swap worsens. |

## Build early tomorrow (on the owner's word, not in the evening)

The target is the finished join with the away picture, `our-sill` at
`dd722ca2` (120 fps away off by default). Patches were dry-run staged against
`dd722ca2` and the trial copy was rebuilt from it after the `1b0e8402` build.
Builds go through `build-slot`, one build at a time, never `sill-turn.lock`;
do not touch the running Sill Studio, its settings or permissions.

```sh
git -C /path/to/sill fetch origin
SHA=dd722ca25cba6b640fe58a38cb276bc4b87decba
OUT="/Volumes/Development/studio-cache/sill-trial.$(date +%Y%m%d-%H%M%S)"
python3 Scripts/m1max-trial.py build --commit "$SHA" --out "$OUT" --dry-run
/Volumes/Development/Unbound-Handoffs/build-slot -- python3 Scripts/m1max-trial.py build --commit "$SHA" --out "$OUT"
python3 Scripts/m1max-trial.py check --app "$OUT/mac/Sill Trial.app"
```

The script applies the variant patches, builds only the Mac app under
`build-slot` (one build at a time; it does not use `sill-turn.lock`) with
`run-with-memory-limit`, signs inside Matthew's Aqua session through a
temporary LaunchAgent using the installed Studio app's Apple Development
identity, verifies the app, and copies it to `$OUT/mac/Sill Trial.app` with
`build.json` and `KEEP`. `check` verifies bundle ID, names, signature,
requirement, entitlements, keychain/display/log markers in the executable.
Then copy only `$OUT/mac/Sill Trial.app` to the M1 Max as
`~/Applications/Sill Trial.app` (ditto/rsync, no replacement of Sill Studio) and
verify its signature there.

Also build a **simulator** iOS app from the same finished commit for the Studio
test simulators (no signing, private folder under `/Volumes/Development/studio-cache`):

```sh
xcodebuild -project iOSClient/Sill.xcodeproj -scheme Sill \
  -destination 'generic/platform=iOS Simulator' -configuration Debug \
  -derivedDataPath "$SIMBUILD/DerivedData" -jobs 4 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 build
```

Use `$SIMBUILD/DerivedData/Build/Products/Debug-iphonesimulator/Sill.app`.
Install it only into the Studio's test simulators; do not touch physical
devices or delete/modify other agents' simulators. One simulator booted at a
time, `sim-boot` lock where other agents use it, shut down after each test.

## Permissions on the M1 Max without a monitor

The built-in display is on (lid closed, kept awake) but dark to a person. SSH
has Accessibility, so the coordinator can drive System Events/Accessibility UI
actions for the trial only. SSH has no Screen Capture grant, so do not rely on
`screencapture`.

1. **Preflight:** record the two existing Sills' TCC rows (both `auth_value=2`),
   verify both PIDs/ports, `lsof` 7457 free, only Built-in online, both existing
   logs show `0 clients`, and no `Headless display: created`/existing Sill
   display online. Record existing keychain metadata presences without secrets.
2. **Start the trial** from the desktop session using a temporary Aqua
   LaunchAgent (or `open -na` inside Aqua), never by replacing Sill Studio.
   Confirm in the trial log:
   `Sill <version> (<build>) running from .../Sill Trial.app; log file ...`,
   `Remote access: the identity is in the login keychain ...`,
   `Home door: TLS, pairing required (0 paired).`,
   `Advertised as “Sill Trial (M1 Max)”.`, and `lsof` shows the trial's own
   ephemeral home port and 7457.
3. **Screen Recording:** on the trial's Settings › Permissions (opens on missing
   permission), press Allow… for Screen Recording. macOS shows its alert; open
   System Settings › Privacy & Security › Screen Recording and turn on
   **Sill Trial** only. Quit and relaunch the trial (grant takes effect in a new
   process). Verify TCC row
   `kTCCServiceScreenCapture|com.mrkinglollipop.sill.trial.mac|2`; no
   `Status: Screen Recording Is Off` and no
   `Capture: macOS now answers the Screen Recording check no ...` in the log;
   capture starts when a device asks.
4. **Accessibility:** press Allow… for Accessibility on the trial's Permissions
   pane; if System Settings opens, turn on **Sill Trial** only. Verify TCC row
   `kTCCServiceAccessibility|...trial.mac|2`, no
   `Accessibility is still off` when input arrives, and a click reaches a test
   window.
5. **Local Network:** allow **Sill Trial** in the system Local Network prompt
   (or Privacy & Security › Local Network). Verify `Advertised as “Sill Trial
   (M1 Max)”.` and that a simulator can see and connect to the trial. Firewall
   is disabled, so no firewall prompt is expected.
6. **Prompts we raise harmlessly:** Screen Recording, Accessibility and Local
   Network are required. Optionally raise **System Audio Recording** by turning
   on the trial's "Silence this Mac's speakers too" switch and answer Allow;
   skip it if time is tight. Deliberately leave out microphone/camera/system
   extension installs (admin/system components), Downloads/Files-folder
   prompts, and firewall (disabled). If a keychain access prompt for an existing
   Sill item appears, stop and report: it would mean a keychain collision. Never
   click a prompt or System Settings row for the existing Sills.

Prompt/status proof: TCC query shows old rows still present and trial rows 2;
log has no missing-permission lines; device discovery and first picture work.

## Displays and resizing (normal first, headless last)

In the joined code:

- `HeadlessDesktopPolicy.countsAsScreen(builtIn:lidClosed:sleepDisabled:)`
  returns `!(builtIn && lidClosed) || sleepDisabled`. The lid is closed and
  `pmset` reports `SleepDisabled 1`; the only online display is the built-in
  one, so `realDisplays` is 1 and the headless display is never made normally.
- **Normal trial — Virtual Desktop role (first):** with `virtualDesktop=true`
  and a device on the Virtual Desktop stop, Sill makes its own
  `Sill Trial Desktop` display beside the built-in one, in the device's
  shape/density, and follows Standard / More Space / Most Space, rotations and
  device takeovers in place. This tests `VirtualDisplay` creation, in-place mode
  changes, capture cap, window ledger and removal in the **Virtual Desktop
  role**. With the default `stays` rule it remains while a device that showed
  it is connected; remove it by disconnecting that device, turning
  `virtualDesktop` off in the trial, or quitting the trial, and verify only
  Built-in is online.
- **Last pass — actual headless role (15 min max, after everything else):**
  set `trialTreatBuiltInAsNoScreen -bool true` and restart the trial only.
  `countsAsScreen` then returns false for the built-in screen, so the trial
  takes the headless path (`Headless display: created ...`,
  `HeadlessFit` resizing/follow lines) while the built-in display stays online
  and untouched. Caveat: Sill believes it is the only display, so it does not
  hand the main place back; if macOS makes `Sill Trial Desktop` main, the menu
  bar/main display moves there until the trial display is removed/quit. Run
  this only after normal tests and the soak (unless something behaved oddly
  before, in which case stop and report rather than running it), with no
  existing Sill display online. It is not optional.

**Before the headless pass — save and compare all window positions:**

1. Quit the normal trial and close any trial-opened windows first; make sure no
   trial display is left. Capture all on-screen normal application windows
   (layer 0, excluding desktop/menu/dock/system items) with
   `CGWindowListCopyWindowInfo`: window number, owning PID/app bundle ID/name,
   title, frame (x, y, width, height), minimized/full-screen state, to
   `/tmp/opencode/m1max-windows-before.json`. Include every app window
   (Matthew's open apps and any others), not just our test windows.
2. Run the headless pass; verify `Headless display: created ...` with
   `Sill Trial Desktop`, `Headless display: <device> chose another Desktop
   Size; followed in place ...` (or the calm refusal line), no crash, built-in
   still Online/not mirrored. Remove the trial display/quit the trial at the
   end of the pass.
3. Capture the same window manifest afterward and compare by window number +
   owning process/bundle ID + title. Report moved/resized/missing/new windows.
4. **Putting them back if macOS doesn't:** restore only existing windows whose
   frame changed, using Accessibility (`AXUIElementSetAttributeValue` for
   `kAXPositionAttribute` and `kAXSizeAttribute` on the owning app's AX
   window matching the saved window/title; fall back to System Events by app
   and title if AX cannot match). Skip windows that are minimized or
   full-screen, newly opened trial test windows, and system/desktop windows;
   do not touch windows that did not move. If an app cannot be moved or its AX
   window cannot be identified, leave it and report it; never move existing
   windows during the tests themselves. Verify frames against the before file
   and re-check desktop behavior. If anything looks wrong, stop and report.

## Devices: Studio simulators only

Matthew's real iPhone and iPad stay out of this evening; their turn is the
Studio test with the new app. Use **Studio iOS simulators** running the Debug
Sill app built from the finished join. They can be controlled over SSH/Studio
Accessibility (tap/click the Simulator window, launch arguments, `simctl`
terminate/relaunch, orientation, screenshots) and cover all sizes/shapes without
touching physical devices. One simulator booted at a time.

Start with an iPad Pro 13-inch shape for the three Desktop Size choices and an
iPhone shape for the phone's desktop; optionally iPad mini/11-inch if the three
iPad sizes mean those models. Pairing is done via the trial's pairing window
code/URL (read through Accessibility; or launch the simulator with
`-SillPairCode ... -SillPairAddress <m1max>:<port>` / `-SillPairURL ...`, then
`-SillConnect <m1max>:<home-port>`). Debug launch arguments:
`-SillSettingsScroll desktopsize` opens the Desktop Size row;
`-SillDesktopTapAt <s>` taps the Desktop button; use the Simulator's Settings
row for Standard/More Space/Most Space live (or set the simulator app
preference `ipadDesktopSpace` to `standard`/`more`/`most` and relaunch for
a non-live fallback). Rotate the iPad simulator and switch between iPad/phone
simulators in turn for the device-turn/takeover tests.

Simulators **cannot** show real glass touch/Pencil feel, real panel sharpness/
brightness/ProMotion 120 Hz, physical Wi-Fi/AWDL conditions, real camera/
microphone, Live Activities/Picture in Picture, real device battery or lock
screen; their pixels are rendered/decoded on the Studio, not the M1 Max.

## Test list (M1 Max; lock/password/unlock moved to Studio)

Take a trial log line baseline before each test; record only new lines. Exact
phrases below were checked against the joined source at `dd722ca2`; confirm final joined
wording at build time. Where a line starts with a quoted phrase, match that
substring, not invented values.

| # | What is done | What must be seen | Log / check proof | Est. |
|---|---|---|---|---|
| 0 | Preflight: processes/ports/lsof 7457, TCC rows, defaults, only Built-in online, existing logs, memory/swap, WindowServer baseline, keychain metadata, existing Sill display checks | Existing Sills still running, 2 paired, 0 clients, no Sill display, 7457 free, built-in untouched | `lsof` only 7455/7456 + trial; existing logs `[30s] idle · 0 clients`; TCC old rows 2; display `Main Display: Yes`, `Mirror: Off`, `Online: Yes` | 5 m |
| 1 | Install trial copy, write defaults, start via temporary Aqua LaunchAgent, grant 3 permissions, relaunch once | Menus/name Sill Trial; no existing app changed; TCC trial=2; new identity log | `Sill <v> (<b>) running from .../Sill Trial.app`, `Remote access: the identity is in the login keychain`, `Home door: TLS, pairing required (0 paired).`, `Advertised as “Sill Trial (M1 Max)”.`; TCC query 2/2 | 12 m |
| 2 | Pair iPad simulator (pairing window/code), connect and choose Desktop 1 (built-in); first picture | Live Mac desktop picture on device (not black/frozen); trial log shows capture; device UI shows streaming | `Client connected: ...`; `Capture ask N: start the picture of the Desktop, display <id>.`; `Capture ask N: answered after ...`; `Capture started: <w>×<h> @<fps> fps, ...`; `Capture: first frame <w>×<h> ...`; `[1s] ... net.sent <n> ... · 1 client` with n>0; `Status: Streaming to ...` | 3 m |
| 3 | macOS prompts: Screen Recording, Accessibility, Local Network (only Sill Trial); optionally recheck prompt absence | Prompts answered for Sill Trial only; no keychain prompt; old TCC rows unchanged | TCC rows for trial 2; no `Status: Screen Recording Is Off`; no `Accessibility is still off`; `Advertised as ...`; device can connect; old rows still 2 | 5 m |
| 4 | Sill's own windows: open trial Settings, Log, pairing window; stream Desktop; look at device picture and click each | Three trial windows appear in Desktop picture (privacy curtain not shown); clicks reach them; window strip still omits Sill's own windows | `Capture: first frame ...` for Desktop; visual evidence + interactive response; pairing window line `Pairing window open ...`; no curtain log (darken off) | 5 m |
| 5 | **Three iPad sizes** (Standard, More Space, Most Space) live in iPad Settings, **turns between devices** (rotate iPad upright/sideways; switch iPad↔phone in both directions), and **phone's** shape, in turn; open one new Finder window, one new Safari window and one new TextEdit document with unique titles (never existing windows), before the sequence, and confirm the same three trial windows after each size/turn/takeover. Stream Desktop for the display resize and pick each trial window once before/after a size change. Use the **Virtual Desktop** role first. If the three iPad sizes mean iPad mini/11-inch/13-inch models, repeat with those simulators. | For each change: `Sill Trial Desktop` follows to the new shape/density (or calm refusal line and stays at last working size); the three trial-created windows remain visible/reachable/clickable in Desktop and when picked; no black/frozen stream; existing Matthew windows untouched; rotations and device takeovers follow; phone is pixel-for-pixel | Virtual Desktop: `Virtual Desktop <w>×<h> pt @<s>× at <hz> Hz id <id>: made in <ms> ms for <device> ...`; follow: `Virtual Desktop: <device> chose another Desktop Size; followed in place in <ms> ms: <w>×<h> pt @<s>×` or `Virtual Desktop: <device> turned; followed in place ...` or `<device> shows it now; followed in place ...` (or `not followed in place: ... back at ...`); window picks: `Capture ask N: start the picture of a window on ...`, `Resized <App> to ...`, `Capture: first frame ...`; `Desktop: the display is <w>×<h> pt now (was ...); restarting at its size.` if observed; touch click proof `Click at (...) in (...) → the streamed window` | 20 m |
| 6 | Touch positions in the four picture corners of a trial-created test window (and one Desktop pointer check); leave over 1 s between corner clicks because `Click at` is limited to one line a second | Each corner touch lands at that corner of the streamed window/picture, not mirrored/offset; clicks act on the trial's own window only | For a streamed window: `Click at (<x>,<y>) in (<minX>,<minY>,<w>×<h>) → the streamed window` for all four corners; `[1s] ... in.pointer <n>` increments; visual pointer/click result. No `Click at ... not the streamed ...` | 5 m |
| 7 | 50 quick reconnects: terminate/relaunch (or background/foreground) the paired simulator app 50 times with ~1–2 s gap, keep trial running | 50 clean connections; picture returns after each; all connections end (allow keepalive if kill closes without FIN); no stuck/black client; no accumulating leftover capture streams; trial healthy | Each cycle has `Client connected: ...` and each connection ends with `Client left: ...` by the end; repeated `Capture ask N: ...` / `Capture started: ...` / `Capture: first frame ...`; abandoned starts end with `Capture: keeping a stream whose start Sill stopped waiting for ...`, `Capture: that abandoned start answered; stopping it` or `... sent a sample; stopping it`, and `Capture: macOS stopped the stream Sill had given up on (... no streams still open).` or `macOS reported the abandoned stream stopped (... no streams still open).`; no lasting `1 stream still open`; final `[1s] ... net.sent N ...` | 8 m |
| 8 | Leftover recordings/captures: rapid source switches Desktop↔trial windows, device size changes and a few abrupt simulator terminations under load; then graceful quit | Abandoned starts are owned and stopped; no black/frozen picture; after quit no capture stream left; macOS's recorder has no queue for trial without a reader; next launch captures promptly | Same abandonment/stop lines as #7; graceful quit: `Capture: Sill is quitting with <n> capture streams left to settle.` then `Capture: every capture stream stopped before Sill quit.` (failure only if `Sill quit with <n> stream(s) still open.`); `replayd` remains running (never kill it); check `log show --last ... --predicate 'process == "replayd"'` has no active trial stream after quit and next `Capture ask` answers normally | 8 m |
| 9 | Connected run: one simulator streams Desktop (or a test window) continuously for **60 min** (**30 min in the short version**); log watcher + memory/swap/WindowServer checks every 5–10 min; no other device | Connection stays up for the full run, steady picture/fps, no crash/restart, no new Sill display left, existing Sills stay 0 clients and old logs clean, memory free acceptable (baseline 65%; stop if clearly worse), WindowServer connections not unexpected, desktop not odd | One `Client connected: ...` at start, no `Client left:` until end; continuous `[1s] ... net.sent ... · 1 client`; no `Capture: macOS has not answered a picture start for five minutes` or repeated restarts; final `Client left: ...`; `[30s] idle · 0 clients`; existing logs unchanged/idle | 60 m (30 cut) |
| 10 | **Last pass — forced headless role (15 min max):** after normal tests/soak, save window manifest, close trial windows, stop normal trial; write `trialTreatBuiltInAsNoScreen -bool true`; restart trial, connect simulator (phone or iPad), verify headless display and a quick size change/resize, then quit trial and remove display; compare window manifest afterward and restore moved windows via Accessibility if needed. Not optional unless something behaved oddly before. | `Sill Trial Desktop` appears in headless role; follows device size/density (or calm refusal); built-in stays Online, Main-independent/not mirrored/untouched; no existing Sill display; all non-trial windows match the manifest afterward (restored if needed); desktop behaves normally | `Headless display: created <w>×<h> pt @<s>× at <hz> Hz (id <id>) for <device>, its screen.` (the display name `Sill Trial Desktop` is checked in display names/system_profiler, not that log line); `Headless display: <device> chose another Desktop Size; followed in place ...` (or `not followed in place ... kept the display.`); `Capture: first frame ...`; trial quit `Capture: every capture stream stopped before Sill quit.`; post-pass `system_profiler` only Built-in; window manifest diff empty or every move restored | 15 m |
| 11 | Cleanup and verification (see below) | Only Built-in display online; no trial process/listener/window/keychain/TCC/defaults/support/log/temporary LaunchAgent; existing Sills still running with same ports/TCC/pairings; built-in untouched | `lsof` only existing Sills; `system_profiler` only Built-in; trial log `Sill is quitting...`/`every capture stream stopped...`; TCC query old 2s/no trial; keychain metadata; `sfltool dumpbtm` no trial login item; mac-servers WindowServer count recorded | 8 m |

**Lock, password typed and unlock** are done in the Studio part with Matthew
present, not here. If ever run on M1 Max, exact lines: `Locked: this Mac's
screen is locked; devices see none of it until it is unlocked, and only a
paired device types at it.`, `Unlock from <device>: typed its password at
this Mac's lock screen.`, `Unlocked: this Mac's screen is unlocked; devices
see its windows again.`

## Cleanup and what stays behind

At the end, or on any stop condition:

1. Close only the Finder, Safari and TextEdit windows the trial opened (record
   their window IDs/titles before; do not close any existing window), close the
   trial's own windows, and remove any Virtual Desktop/headless display. A
   Virtual Desktop stays while a device that showed it is connected; disconnect
   that device, turn `virtualDesktop` off in the trial, or quit the trial
   gracefully. Verify `system_profiler` shows only Built-in, Main, Online,
   Mirror Off. If a trial display remains, stop and report rather than changing
   the built-in display.
2. Quit Sill Trial gracefully (SIGTERM to its exact PID/executable path, or
   Quit) and wait for `Capture: every capture stream stopped before Sill quit.`;
   confirm no trial PID and no ports 7457/ephemeral. Never use
   `killall Sill`/`pkill Sill` (it would hit the two existing apps); never
   kill WindowServer, loginwindow or replayd. Stop if desktop/window server
   behaves oddly.
3. Remove the trial app `~/Applications/Sill Trial.app`; remove temporary
   LaunchAgent/plist; remove trial defaults
   (`defaults delete com.mrkinglollipop.sill.trial.mac`), support folder
   `~/Library/Application Support/Sill Trial`, logs
   `~/Library/Logs/Sill Trial`, saved state
   `~/Library/Saved Application State/com.mrkinglollipop.sill.trial.mac.savedState`,
   and any simulator trial app / paired-Mac entry created on Studio (shut down
   simulators; leave shared simulators as found). No physical device is used.
4. Delete only the trial's keychain items (service
   `com.mrkinglollipop.sill.trial.mac.remote`: accounts `recognition-key`,
   `paired-devices`, `require-pairing`, `quantum-key`, `quantum-note`,
   `cable-pairing`; private key with tag
   `com.mrkinglollipop.sill.trial.mac.remote.host-key`).

   ```sh
   S=com.mrkinglollipop.sill.trial.mac.remote
   for a in recognition-key paired-devices require-pairing quantum-key quantum-note cable-pairing; do
     security delete-generic-password -s "$S" -a "$a" >/dev/null 2>&1 || true
   done
   swift -e 'import Security; let q: [String: Any] = [kSecClass as String: kSecClassKey, kSecAttrApplicationTag as String: Data("com.mrkinglollipop.sill.trial.mac.remote.host-key".utf8)]; SecItemDelete(q as CFDictionary)'
   ```

   Verify Studio's `com.mrkinglollipop.sill.studiotest.mac.remote` and
   official's data-protection items are unchanged.
5. Reset only the trial's TCC rows with
   `tccutil reset ScreenCapture com.mrkinglollipop.sill.trial.mac` and
   `tccutil reset Accessibility com.mrkinglollipop.sill.trial.mac` (and
   `LocalNetwork` for the trial ID if present). Confirm the two existing Sill
   rows are still `auth_value=2`, both existing Sills still run with the same
   PIDs/ports, `keep-sill-studio` still loaded, runners and qwen untouched.
6. Copy useful trial evidence (log excerpts, test results) outside the M1 Max
   as ordinary files; keep private device names/IDs out of the repo. Have
   mac-servers read WindowServer connections before/after.

**What stays behind if cleanup is complete:** none of the trial's app, support,
logs, defaults, keychain items, TCC rows, launchd jobs, windows, displays, or
simulator app. The unavoidable residue is macOS/WindowServer's normal
connection leak during the run, macOS Unified Log/crash records, and the
trial display identity's stored entry in macOS's display arrangement/mode
preferences (which must not be hand-edited). Existing Sill apps, their
settings, permissions, pairings, binaries, logs and login items stay as they
were.

## Timing and the 2.5-hour cut

Build and simulator-app preparation happen early tomorrow, before the evening.
Inside 7:00–9:30 PM ET (150 min):

| Part | Full | Short version / cut if behind |
|---|---|---|
| Preflight + start + permissions + pairing | 15 m | 12 m (pre-write defaults, one relaunch) |
| First picture, prompts, own windows | 10 m | 8 m (skip optional System Audio prompt; own-windows check kept briefly) |
| Three sizes + **turns between devices** + phone + ordinary windows | 20 m | **20 m (must stay)** |
| Touch corners + **50 quick reconnects** + leftover captures | 18 m | **18 m (must stay)** |
| Connected run | 60 m | **30 m (cut only this)** |
| Last forced-headless pass + window compare/restore | 15 m | **15 m (required unless something behaved oddly before)** |
| Cleanup + evidence + existing-Sill verification | 10 m | 8 m |
| **Total** | **148 m** | **111 m** |

The sizes, turns between devices and 50 quick reconnects are always in the
short version; the connected run is charted at 60 minutes and cut to 30 minutes
if time runs out. The headless pass stays last and 15 minutes at most; it is
not optional unless something behaved oddly before. If memory free falls
clearly or swap grows during tests, stop new tests, keep only the connected run
with one device at 60 fps (or 30 fps if necessary), and report.

## Stop conditions (protect the existing Sills and desktop)

Stop the trial (quit it, remove trial displays, close only trial windows, verify
only Built-in online) and report if any of these happens:

- an existing Sill logs a display error/removal, loses its listener, or its
  clients change unexpectedly;
- the Mac has an existing Sill display online before a trial display pass, or
  display arrangement/main changes unexpectedly beyond the expected trial
  display;
- TCC rows for the existing Sills change from 2, or a keychain prompt for an
  existing item appears;
- free memory drops materially below baseline or swap grows with runners
  pausing; qwen embedder stops; runners stop unexpectedly;
- desktop behaves oddly (Finder/Dock/menu bar hung, windows missing, WindowServer
  or loginwindow not healthy), or WindowServer connection count jumps beyond
  mac-servers' expectation; never end WindowServer, loginwindow or replayd;
- any prompt or dialog appears that is not for **Sill Trial**; leave it alone
  and report it.
