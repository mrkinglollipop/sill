# M1 Max Sill trial plan

Prepared 2027-01-01 for the proposed Jan 2, 7:00–9:30 PM ET window. Nothing
has been installed, launched or changed on the M1 Max. Read-only checks were
made over SSH; the trial build is for the finished joined `our-sill` tomorrow,
on the Studio, not for today's build.

## Bottom line

- The trial is a separate Mac app, `Sill Trial`, that shares neither TCC
  identity, defaults, support/log paths, keychain items, advertised name nor
  remote port with the two running Sills. Its source variant is prepared by
  `Scripts/m1max-trial.py`.
- **The headless display for a Mac with no screen does not come up on this M1
  Max by default.** Its closed-lid built-in display is online and `pmset`
  has `SleepDisabled 1`; `HeadlessDesktopPolicy.countsAsScreen` therefore
  returns true and `realDisplays` is 1. What the trial can show without
  forcing anything is window fit/stream sizing on the built-in display; with
  the trial's normal `virtualDesktop` setting on, it can also make and
  resize Sill's display in the Virtual Desktop role. To exercise the actual
  headless role, the trial build has a trial-only default
  `trialTreatBuiltInAsNoScreen` (default false). It makes Sill choose the
  headless path while leaving the built-in display online, untouched and not
  mirrored. See "Displays and resizing" below for the caveat that Sill's
  display may become main in that mode.
- Nothing in the trial may stop, replace or pause either installed Sill, and it
  must not depend on pausing Sill Studio: `com.olivewood.keep-sill-studio`
  stays loaded and reopens the exact path every 30 s. No logout, user switch,
  restart, login-item change, driver install, or change to the built-in display.
- The largest risk to the existing Sills is **displays**: all three apps use
  Sill's single Desktop display identity and macOS display numbering. A
  virtual display made by one Sill can collide with another's; on Dec 31 Sill
  Studio logged `Headless display: macOS removed Sill's display` while the
  other Sill failed with `CGVirtualDisplay init returned nil`. The trial
  therefore makes no picked-window stage displays by default, makes its
  Virtual Desktop only for a bounded test while no existing Sill has a display,
  and monitors the existing logs and WindowServer connections. Stop the trial
  and remove its display if an existing Sill logs a display error or the
  desktop behaves oddly.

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

## Why a new ID is not enough by itself

The keychain service in upstream source is hard-coded
`me.saffer.sill.remote` and host-key tag
`me.saffer.sill.remote.host-key`. A dev build has no keychain-access-group
entitlement, so it uses the login keychain. Simply changing the bundle ID would
make the trial read and overwrite the same login-keychain paired-device list and
recognition key as Sill Studio (whose Studio variant isolates it under
`com.mrkinglollipop.sill.studiotest.mac.remote`). The trial variant therefore
also changes the keychain service, tag, label, support paths, Terminal socket
and log path. Sill Studio's own Studio variant already does this.

## Trial variant

Built from the finished joined `our-sill` commit by
`Scripts/m1max-trial.py` (Mac only; no iOS device install, no profile or
certificate creation, no Apple upload). Changes applied to the staging copy:

- bundle ID `com.mrkinglollipop.sill.trial.mac`; display and bundle name
  `Sill Trial`; executable remains `Contents/MacOS/Sill`.
- own keychain: service `com.mrkinglollipop.sill.trial.mac.remote`, key tag
  `com.mrkinglollipop.sill.trial.mac.remote.host-key`, label `Sill Trial
  Remote Access` (login keychain, no access-group entitlement, as Studio's dev
  build).
- own folders: `~/Library/Application Support/Sill Trial` (including
  `Terminal`, crash/reopen/guard markers, Sync), logs in
  `~/Library/Logs/Sill Trial/Sill.log`; defaults domain is the new bundle ID.
- default advertised name adds ` (Trial)`; the saved `macName` default is
  set explicitly to `Sill Trial (M1 Max)` before launch.
- update checks default off and are set off; the trial must not offer or install
  the official release.
- trial-only default `trialTreatBuiltInAsNoScreen` (false by default); only
  when true, `HeadlessDesktopPolicy.countsAsScreen` treats a built-in screen
  as no screen, without switching it off or mirroring it.
- same Apple Development certificate/team as the installed Studio app; new TCC
  rows keyed to the new bundle ID and requirement; no existing permission is
  changed.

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
for this trial, reducing added displays. `virtualDesktop=true` adds Sill's
Virtual Desktop as the last Desktop stop; it makes no display until a device
steps onto it. `remoteAccess=true` with port 7457 gives the trial its own
named port; the home listener still gets an OS-assigned port, so its chosen
ports are distinct from 61119/61120 and 7455/7456. If 7457 is busy at preflight,
choose the next free port and write that value. The trial leaves
`virtualDesktop=true` until cleanup so the display test can use it; turn it
off only if you choose the forced-headless pass.

### What concurrent Sills share, and how they are kept apart

| Shared thing | Existing Sills | Trial isolation / guard |
|---|---|---|
| Virtual display | Both use Sill's Desktop identity (vendor `0x5111`, product `0x0002`, serial 2) when headless/Virtual Desktop is made; picked-window stages use product `0x0001`. Existing Sills have no display online now and no clients. | Trial stage displays off; trial Virtual Desktop is made only while tested; before making it, verify no Sill display is online and no client connected to either existing Sill; after test, leave the Virtual Desktop stop/quit and confirm only Built-in is online. Never touch built-in. Optional forced-headless uses same identity: run only with no other Sill display and watch. |
| Announced service | Both advertise `_sill._tcp` on the same Mac; unique names avoid Bonjour renaming/mistaking rows. | Trial sets `macName` `Sill Trial (M1 Max)` and source default `(Trial)`; no Direct Wireless; own remote port 7457; no connection to existing Sills; pairing is new identity. |
| Audio | Both Send Audio are off; any Sill with Send Audio would capture the same Mac sound; Sill Microphone driver is system-wide if installed. | Trial `sendAudio=false`, `deviceMicrophone=false`; never install drivers/camera extension; leave audio hardware alone. |
| Login items / guard | `com.olivewood.keep-sill-studio` reopens Sill Studio at its exact path; Sill may be a login item; no logout/restart. | Trial is started by a temporary Aqua LaunchAgent or open and is not registered as a login item; Sill Studio path is never changed; remove temporary launcher immediately. |
| Keychain / pairings | Official uses data-protection group; Studio uses login service `com.mrkinglollipop.sill.studiotest.mac.remote`. | Trial uses its own login service/tag; first launch creates new key/empty pairings; no existing item is read or written. |
| Clipboard/files | All can read the Mac clipboard / Downloads›Sill if enabled. | Trial `shareClipboard=false`, `shareFiles=false`; no files written to Downloads. |
| TCC | Existing rows keyed to old IDs and auth_value=2. | New ID only; record old rows before/after; only click Sill Trial rows; never reset old IDs. |
| Video encoder/memory | Both idle now; one shared hardware HEVC encoder and 32 GB/limited swap. | Trial `maxFPS=60`, no audio, one device at a time; stop if free memory falls materially or swap grows. |

## Build on the Studio (tomorrow, from the finished join)

Run on the Studio after the join commit is final and the turn lock is free.
Studio slots are unavailable until 8:00 PM ET Jan 1 and during 11:45 PM–1:05 AM
ET Jan 1/2; do not start a build in those windows. This does not touch the
running Sill Studio, its settings or its permissions.

```sh
git -C /path/to/sill fetch origin
SHA=$(git -C /path/to/sill rev-parse <finished-join-ref>)
OUT="/Volumes/Development/studio-cache/sill-trial.$(date +%Y%m%d-%H%M%S)"
python3 Scripts/m1max-trial.py build --commit "$SHA" --out "$OUT" --dry-run
python3 Scripts/m1max-trial.py build --commit "$SHA" --out "$OUT"
python3 Scripts/m1max-trial.py check --app "$OUT/mac/Sill Trial.app"
```

The script applies the variant patches, builds only the Mac app under
`lockf -k /Volumes/Development/studio-cache/sill-turn.lock` with
`run-with-memory-limit`, signs inside Matthew's Aqua session through a
temporary LaunchAgent using the installed Studio app's Apple Development
identity, verifies the app, and copies it to `$OUT/mac/Sill Trial.app` with
`build.json` and `KEEP`. `check` verifies bundle ID, names, signature,
requirement, entitlements and the patched markers in the executable.
Then copy only `$OUT/mac/Sill Trial.app` to the M1 Max as
`~/Applications/Sill Trial.app` (ditto/rsync, no replacement of Sill Studio) and
verify its signature there.

Also build a **simulator** iOS app from the same finished commit on the Studio
for the test devices (no signing, separate private folder under
`/Volumes/Development/studio-cache`):

```sh
xcodebuild -project iOSClient/Sill.xcodeproj -scheme Sill \
  -destination 'generic/platform=iOS Simulator' -configuration Debug \
  -derivedDataPath "$SIMBUILD/DerivedData" -jobs 4 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 build
```

Use the product at
`$SIMBUILD/DerivedData/Build/Products/Debug-iphonesimulator/Sill.app`.
Install it only into the Studio's test simulators; do not touch the physical
iPhone/iPad apps and do not delete or modify other agents' simulators. Follow
the Studio's simulator rules: one simulator booted at a time, `sim-boot` lock
where other agents use it, shut down after each test.

## Permissions on the M1 Max without a monitor

The built-in display is on (lid closed, kept awake) but dark to a person. SSH
has Accessibility, so the coordinator can drive System Events/Accessibility UI
actions for the trial only. There is no Screen Capture grant for SSH, so do not
rely on `screencapture`.

1. **Preflight:** record the two existing Sills' TCC rows (both
   `auth_value=2`), verify both PIDs/ports, `lsof` 7457 free, only Built-in
   display online, both existing logs show `0 clients`, and no
   `Headless display: created`/`Headless display:` display online. Record
   the existing keychain metadata presences (without exporting secrets).
2. **Start the trial** from the desktop session using a temporary Aqua
   LaunchAgent (or `open -na` inside Aqua), never by replacing Sill Studio.
   Confirm in the trial log:
   `Sill <version> (<build>) running from .../Sill Trial.app; log file ...`,
   `Remote access: the identity is in the login keychain ...`,
   `Home door: TLS, pairing required (0 paired).`,
   `Advertised as “Sill Trial (M1 Max)”.`, and `lsof` shows the trial's
   own ephemeral home port and 7457.
3. **Screen Recording:** on the trial's Settings › Permissions (opens on
   missing permission), press Allow… for Screen Recording. macOS shows its
   alert; open System Settings › Privacy & Security › Screen Recording and turn
   on **Sill Trial** only. Quit and relaunch the trial (grant takes effect in a
   new process). Verify:
   - TCC row `kTCCServiceScreenCapture|com.mrkinglollipop.sill.trial.mac|2`;
   - no `Status: Screen Recording Is Off` and no
     `Capture: macOS now answers the Screen Recording check no ...` in the log;
   - capture starts when a device asks (see first picture below).
4. **Accessibility:** press Allow… for Accessibility on the trial's
   Permissions pane; if System Settings opens, turn on **Sill Trial** only.
   Accessibility applies immediately; verify TCC row
   `kTCCServiceAccessibility|...trial.mac|2`, no
   `Accessibility is still off` when input arrives, and a click reaches a
   test window.
5. **Local Network:** on first discovery/advertising, allow **Sill Trial** in
   the system Local Network prompt (or Privacy & Security › Local Network).
   Verify `Advertised as “Sill Trial (M1 Max)”.` and that a device can see and
   connect to the trial. Firewall is disabled, so no firewall prompt is
   expected.
6. **Prompts we raise harmlessly:** Screen Recording, Accessibility and Local
   Network are required. Optionally raise **System Audio Recording** by turning
   on the trial's "Silence this Mac's speakers too" switch (no driver install,
   just a TCC row for Sill Trial) and answer Allow; skip it if time is tight.
   Deliberately leave out microphone/camera/system-extension installs (they
   install system components or ask for an administrator password), Downloads/
   Files-folder prompts (set own folder or `shareFiles=false`), and any
   firewall prompt (firewall disabled). If a keychain access prompt for an
   existing Sill item appears, stop and report: it would mean the trial keychain
   service collided. Never click a prompt or System Settings row for the
   existing Sills.

Prompt/status proof: TCC query above shows old rows still present and trial rows
2; log has no missing-permission lines; device discovery and first picture work.
`Tail -F` the trial log and save only evidence excerpts outside the repo; do
not include device names/UDIDs in shared notes.

## Displays and the no-monitor question

In the joined code:

- `HeadlessDesktopPolicy.countsAsScreen(builtIn:lidClosed:sleepDisabled:)`
  returns `!(builtIn && lidClosed) || sleepDisabled`. On this M1 Max the lid is
  closed and `pmset` reports `SleepDisabled 1`; the only online display is
  the built-in one, so `realDisplays` is 1. `HeadlessDesktopPolicy.stillNeeded`
  is false and the headless display is never made. This is why the Dec 31
  older 0.6.2/0.7.1 logs may show attempts while the new code correctly makes
  none.
- What the trial can show **without any override**:
  - **Built-in display / Desktop 1:** streaming the real built-in desktop,
    viewport and window fitting (e.g. ordinary windows and their resize/fit
    lines), touch coordinate mapping. It does not resize the built-in display;
    never change the built-in display mode, arrangement, main flag, mirroring
    or sleep state.
  - **Virtual Desktop (normal trial setting `virtualDesktop=true`):** a device
    stepping onto the Virtual Desktop makes Sill's own Desktop display beside
    the built-in one, in the device's shape/density, and follows Standard / More
    Space / Most Space and phone/device takeovers in place. This tests the same
    `VirtualDisplay` creation, in-place mode changes, capture cap, window
    ledger and removal machinery, but in the **Virtual Desktop role**, not the
    headless role. With the default `stays` rule the display remains while a
    device that showed it is connected, even after the device steps back to
    Desktop 1; remove it by disconnecting that device, turning
    `virtualDesktop` off in the trial, or quitting the trial, and verify only
    Built-in is online.
- **Actual headless role / headless resizing:** the trial build's
  `trialTreatBuiltInAsNoScreen` default makes `countsAsScreen` return false
  for the built-in screen when true. That makes the trial take the headless
  path (`Headless display: created ...`, `HeadlessFit` resizing/follow lines)
  while the built-in display stays online and untouched. Caveat: Sill believes
  it is the only display, so it does not hand the main place back; if macOS
  makes Sill's display main, the menu bar/main display moves there until the
  trial display is removed/quit. Existing apps' windows should stay on the
  built-in display, but new windows may open on the new main display. Run this
  only if desired after the main pass, with no existing Sill display; verify
  built-in remains online and unmirrored, and remove the trial display/quit at
  the end. If anything on the desktop looks wrong, quit the trial immediately.

**If the headless-role resize is the main thing and this risk is not
accepted**, say plainly that it cannot be shown on this M1 Max without the
trial-only override; do not silently claim the headless display came up.

## Devices and what they can and cannot show

**Primary connection: Studio iOS simulators** running the Debug Sill app built
from the finished join. They can be controlled over SSH/Studio Accessibility
(tap/click the Simulator window, launch arguments, `simctl` terminate/relaunch,
orientation, screenshots) and cover all sizes/shapes without changing Matthew's
physical devices. Use one simulator at a time (one booted at a time per Studio
rule). Start with an iPad Pro 13-inch shape for the three Desktop Size choices
and an iPhone shape for the phone's desktop; optionally iPad mini/11-inch for
the other model sizes. Pairing is done via the trial's pairing window code/URL
(shown in the trial's own window, read through Accessibility; or launch the
simulator with `-SillPairCode ... -SillPairAddress m1max:<home-port>` /
`-SillPairURL ...`, then `-SillConnect <m1max>:<home-port>`). Debug launch
arguments: `-SillSettingsScroll desktopsize` opens/scolls the Desktop Size
row; `-SillDesktopTapAt <s>` taps the Desktop button; use the Simulator's
Settings row for Standard/More Space/Most Space live (or set the simulator
app preference `ipadDesktopSpace` to `standard`/`more`/`most` and
relaunch for a non-live fallback).

They **cannot** show: real glass touch/Pencil feel, real iPad pixel sharpness/
panel brightness/ProMotion 120 Hz, physical Wi-Fi/AWDL conditions, real
camera/microphone, Live Activities/Picture in Picture, real device battery or
lock screen. Simulator pixels are rendered/decoded on the Studio, not on the
M1 Max.

**Optional real iPhone/iPad:** currently running Sill Studio dev build 0.7.1
(2325). They can show real touch in the four picture corners, real sharpness
and real-device reconnects, and old-device/new-Mac compatibility. They cannot
show the new iPad Desktop Size row (0.7.1 predates `desktopSpace`; it sizes as
Standard), only one physical iPad size, and 50 automated reconnects without
hands. Pairing them adds the trial Mac to their saved-Mac list; forget it on the
device afterwards. Do not update/delete their apps. If they are used, keep one
device connected at a time.

## Test list (M1 Max; lock/password/unlock moved to Studio)

`Ledger` is the trial log; take a line-number/byte baseline before each test
and record only new lines. Exact phrases below are from the local
`our-sill` source; confirm the final join's wording at build time. Where a
line starts with a quoted phrase, match that substring, not invented values.

| # | What is done | What must be seen | Log / check proof | Est. |
|---|---|---|---|---|
| 0 | Preflight read-only checks: processes/ports/lsof 7457, TCC rows, defaults, only Built-in online, both existing logs, memory/swap, WindowServer baseline, keychain metadata | Existing Sills still running, 2 paired, 0 clients, no Sill display, 7457 free, built-in untouched | `lsof` only 7455/7456 + trial; existing logs `[30s] idle · 0 clients`; TCC old rows 2; display `Main Display: Yes`, `Mirror: Off`, `Online: Yes` | 5 m |
| 1 | Install trial copy, write defaults, start via temporary Aqua LaunchAgent, grant 3 permissions, relaunch once | Menus/name Sill Trial; no existing app changed; TCC trial=2; new identity log | `Sill <v> (<b>) running from .../Sill Trial.app`, `Remote access: the identity is in the login keychain`, `Home door: TLS, pairing required (0 paired).`, `Advertised as “Sill Trial (M1 Max)”.`; TCC query 2/2 | 15 m |
| 2 | Pair iPad simulator (pairing window/code), connect and choose Desktop 1 (built-in); first picture | Live Mac desktop picture on device (not black/frozen); trial log shows capture; device UI shows streaming | `Client connected: ...`; `Capture ask N: start the picture of the Desktop, display <id>.`; `Capture ask N: answered after ...`; `Capture started: <w>×<h> @<fps> fps, ...`; `Capture: first frame <w>×<h> ...`; `[1s] ... net.sent <n> ... · 1 client` with n>0; `Status: Streaming to ...` | 3 m |
| 3 | macOS prompts: Screen Recording, Accessibility, Local Network (only Sill Trial); optionally recheck prompt absence | Prompts answered for Sill Trial only; no keychain prompt; old TCC rows unchanged | TCC rows for trial 2; no `Status: Screen Recording Is Off`; no `Accessibility is still off`; `Advertised as ...`; device can connect; old rows still 2 | 5 m |
| 4 | Sill's own windows: open trial Settings, Log, pairing window; stream Desktop; look at device picture and click each | Three trial windows appear in Desktop picture (privacy curtain not shown); clicks reach them; window strip still omits Sill's own windows | `Capture: first frame ...` for Desktop; visual evidence + interactive response; pairing window line `Pairing window open ...` (no per-window inclusion line exists); no curtain log (darken off) | 5 m |
| 5 | **Three iPad sizes** (Standard, More Space, Most Space) live in iPad Settings, and **phone's** shape, in turn; open one new Finder window, one new Safari window and one new TextEdit document with unique titles (never existing windows), before the sequence, and confirm the same three trial windows after each size. Stream the Desktop for the display resize, and also pick each of those three trial windows once before and after a size change to check window streaming/fit. Use Virtual Desktop stop (or optional headless override). If the three iPad sizes mean iPad mini/11-inch/13-inch models, repeat with those simulators. | For each change: Sill's display follows to the new shape/density (or calm refusal line and stays at last working size); the three trial-created windows remain visible/reachable/clickable in the Desktop and when picked; no black/frozen stream; existing Matthew windows untouched; phone takeover follows pixel-for-pixel | Virtual Desktop: `Virtual Desktop <w>×<h> pt @<s>× at <hz> Hz id <id>: made in <ms> ms for <device> ...`; follow: `Virtual Desktop: <device> chose another Desktop Size; followed in place in <ms> ms: <w>×<h> pt @<s>×` (or `not followed in place: ... back at ...`); window picks: `Capture ask N: start the picture of a window on ...`, `Resized <App> to ...` for window fit, `Capture: first frame ...`; `Desktop: the display is <w>×<h> pt now (was ...); restarting at its size.` if observed; optional headless uses `Headless display: created ...` / `Headless display: <device> chose another Desktop Size; followed in place ...`; touch click proof `Click at (...) in (...) → the streamed window` | 20 m |
| 6 | Touch positions in the four picture corners of a trial-created test window (and one Desktop pointer check); leave over 1 s between corner clicks because `Click at` is limited to one line a second | Each corner touch lands at that corner of the streamed window/picture, not mirrored/offset; clicks act on the trial's own window only | For a streamed window: `Click at (<x>,<y>) in (<minX>,<minY>,<w>×<h>) → the streamed window` for all four corners; `[1s] ... in.pointer <n>` increments; visual pointer/click result. No `Click at ... not the streamed ...` | 5 m |
| 7 | 50 quick reconnects: terminate/relaunch (or background/foreground) the paired simulator app 50 times with ~1–2 s gap, keep trial running | 50 clean connections; picture returns after each; all connections end (allow keepalive if kill closes without FIN); no stuck/black client; no accumulating leftover capture streams; trial remains healthy | Each cycle has `Client connected: ...` and each connection ends with `Client left: ...` by the end; repeated `Capture ask N: ...` / `Capture started: ...` / `Capture: first frame ...`; any abandoned starts end with `Capture: keeping a stream whose start Sill stopped waiting for ...`, `Capture: that abandoned start answered; stopping it` or `... sent a sample; stopping it`, and `Capture: macOS stopped the stream Sill had given up on (... no streams still open).` or `macOS reported the abandoned stream stopped (... no streams still open).`; no lasting `1 stream still open`; final `[1s] ... net.sent N ...` | 8 m |
| 8 | Leftover recordings/captures: rapid source switches Desktop↔trial windows, device size changes and a few abrupt simulator terminations under load; then graceful quit | Abandoned starts are owned and stopped; no black/frozen picture; after quit no capture stream left; macOS's recorder has no queue for trial without a reader; next launch captures promptly | Same abandonment/stop lines as #7; graceful quit: `Capture: Sill is quitting with <n> capture streams left to settle.` then `Capture: every capture stream stopped before Sill quit.` (failure only if `Sill quit with <n> stream(s) still open.`); `replayd` remains running (never kill it); check `log show --last ... --predicate 'process == "replayd"'` has no active trial stream after quit and next `Capture ask` answers normally | 8 m |
| 9 | One hour connected: one simulator streams Desktop (or a test window) continuously for 60 min; log watcher + memory/swap/WindowServer checks every 5–10 min; no other device | Connection stays up 60 min, steady picture/fps, no crash/restart, no new Sill display left, existing Sills stay 0 clients and old logs clean, memory free stays acceptable (baseline 65%; stop if clearly worse), WindowServer connections per mac-servers reading not unexpected, desktop not odd | One `Client connected: ...` at start, no `Client left:` until end; continuous `[1s] ... net.sent ... · 1 client`; no `Capture: macOS has not answered a picture start for five minutes` or repeated restarts; final `Client left: ...`; `[30s] idle · 0 clients`; existing logs unchanged/idle | 60 m |
| 10 | Cleanup and verification (see below) | Only Built-in display online; no trial process/listener/window/keychain/TCC/defaults/support/log/temporary LaunchAgent; existing Sills still running with same ports/TCC/pairings; built-in untouched | `lsof` only existing Sills; `system_profiler` only Built-in; trial log `Sill is quitting...`/`every capture stream stopped...`; TCC query old 2s/no trial; keychain metadata; `sfltool dumpbtm` no trial login item; mac-servers WindowServer count recorded | 10 m |

**Lock, password typed and unlock** are done in the Studio part with Matthew
present, not here. If they are ever run on M1 Max, exact log lines are
`Locked: this Mac's screen is locked; devices see none of it until it is
unlocked, and only a paired device types at it.`, `Unlock from <device>:
typed its password at this Mac's lock screen.`, and `Unlocked: this Mac's
screen is unlocked; devices see its windows again.` Unlocking would need the
Mac password, so leave it out as agreed.

## Cleanup and what stays behind

At the end, or on any stop condition:

1. Close only the Finder, Safari and TextEdit windows the trial opened (record
   their window IDs/titles before; do not close any existing window), close the
   trial's own windows, and remove any Virtual Desktop/headless display. Note
   that a Virtual Desktop stays while a device that showed it is connected
   (default `stays` rule), so disconnect that device, turn `virtualDesktop` off
   in the trial, or quit the trial gracefully. Verify `system_profiler` shows
   only Built-in, Main, Online, Mirror Off. If a trial display remains, stop
   and report rather than forcibly changing the built-in display.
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
   simulators; leave the shared simulators as found). Forget the trial Mac on
   any physical device used.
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

   Use Security/Keychain queries targeted to those names; verify Studio's
   `com.mrkinglollipop.sill.studiotest.mac.remote` and official's
   data-protection items are unchanged.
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
simulator app; the only unavoidable residue is macOS/WindowServer's normal
connection leak during the run (measure with mac-servers) and any macOS Unified
Log / crash-report records, which we do not delete. Existing Sill apps, their
settings, permissions, pairings, binaries, logs and login items stay as they
were (do not delete or modify them).

## Timing and the 2.5-hour cut

Build and simulator-app preparation happen before 7:00 PM ET, not in the
window. Inside 7:00–9:30 PM ET (150 min):

| Part | Full | Cut if behind |
|---|---|---|
| Preflight + start + permissions + pairing | 20 m | 15 m (pre-write defaults, one relaunch) |
| First picture, prompts, own windows | 13 m | 10 m (skip optional prompt checks) |
| Three sizes + phone + ordinary windows | 20 m | 15 m (Standard + Most Space + phone only, keep More Space if possible; still report which skipped) |
| Touch corners + 50 quick reconnects + leftover captures | 21 m | 18 m (combine corner check with window test; use 1 s reconnect gap) |
| One hour connected | 60 m | keep 60 m (required; do only passive checks during it) |
| Cleanup + evidence + existing-Sill verification | 10 m | 8 m |
| **Total** | **144 m** | **126 m** |

Optional forced-headless pass (the trial-only `trialTreatBuiltInAsNoScreen=true`
test) is **outside** the full 144 m; run it only if everything above finishes
early and no existing Sill display appears. If at 7:45 PM ET the three-size or
reconnect tests are not under way, drop the optional headless pass and use the
cut column; keep the 60-minute connected run intact. If memory free falls
clearly or swap grows during tests, stop new tests, keep only the soak with one
device at 60 fps (or shorten to 30 fps if necessary) and report.

## Stop conditions (protect the existing Sills and desktop)

Stop the trial (quit it, leave the Virtual Desktop/remove its display, close
only trial windows, verify only Built-in online) and report if any of these
happens:

- an existing Sill logs a display error/removal, loses its listener, or its
  clients change unexpectedly;
- the Mac has a Sill Desktop display online before the trial makes one, or
  display arrangement/main changes unexpectedly;
- TCC rows for the existing Sills change from 2, or a keychain prompt for an
  existing item appears;
- free memory drops materially below baseline or swap grows with runners
  pausing; qwen embedder stops; runners stop unexpectedly;
- desktop behaves oddly (Finder/Dock/menu bar hung, windows missing, WindowServer
  or loginwindow not healthy), or WindowServer connection count jumps beyond
  mac-servers' expectation; never end WindowServer, loginwindow or replayd;
- any prompt or dialog appears that is not for **Sill Trial**; leave it alone
  and report it.
