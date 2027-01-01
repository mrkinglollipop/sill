**TITLE: A denser Desktop Size for an iPad: Standard, More Space, Most Space (2026-12-31, branch `ipad-more-space` from upstream main at 68619031).**

## What and why

Matthew (iPad Pro 13-inch, iPad16,6, 2752 × 2064 pixels): "Another thing I want is a more dense view for my iPad so it uses
the iPad resolution. Right now it's pretty enlarged." The Mac's logs show why: on 2026-12-23 the iPad streamed Sill's
Virtual Desktop at 1319 × 800 points at 2x (2638 × 1600 pixels: its panel's points, life-size on a 1376 × 1032-point screen);
on 2026-12-28 the Studio had its own 1920 × 1080-point (3840 × 2160-pixel) display and the Desktop streamed that, a 16:9
desktop in a 4:3 iPad, leaving bars. `VirtualDesktopSize.device(space:)` sized the Virtual Desktop to the device's points.

This branch adds a per-device choice, kept on the iPad itself (UserDefaults key `ipadDesktopSpace`): **Standard** (as before),
**More Space** (1.25x the points each way) and **Most Space** (1.5x), in the iPad's exact shape, following rotation as today.
An iPad starts on **More Space** where the person never chose; an iPhone keeps its pixel-for-pixel desktop.

Exact sizes on the 13-inch iPad Pro (iPad16,6), Full Screen, at 2x display or 1x capture:

| Choice | Upright (points) | Sideways (points) | Pixels at 2x, upright / sideways | Stream held to |
| --- | --- | --- | --- | --- |
| Standard | 1032 × 1376 | 1376 × 1032 | 2064 × 2752 / 2752 × 2064 | 2064 × 2752 / 2752 × 2064 (its own) |
| More Space | 1290 × 1720 | 1720 × 1290 | 2580 × 3440 / 3440 × 2580 | 2064 × 2752 / 2752 × 2064 (its own pixels) |
| Most Space | 1548 × 2064 | 2064 × 1548 | 3096 × 4128 / 4128 × 3096 | 2064 × 2752 / 2752 × 2064 (its own pixels) |

On an iPad mini (1133 × 744 points, Standard held to the 800-point floor 1218 × 800): More Space 1416 × 930 / 930 × 1416,
Most Space 1700 × 1116 / 1116 × 1700. In a layout where the picture does not fill the screen (controls showing), the same
multiplier applies to that pane's points, as Standard does today.

## How it works

- **Wire (additive, optional):** `DesktopDensity` in StreamProtocol/Viewport.swift (`standard`/`more`/`most`, factors 1,
  1.25, 1.5; `wire` nil for Standard) and `Viewport.desktopSpace` (kind 9, optional, omitted when nil; an unknown word is
  Standard and never refuses a viewport; `ViewportBounds.held` keeps a known word and clears an unknown one).
  `WindowList.desktopSpace` = 1 (`DesktopDensity.generation`) tells a device the Mac reads it; older hosts skip both keys,
  older devices send none. Documented in docs/COMPATIBILITY.md.
- **Host sizing:** `VirtualDesktopSize.device(space:screen:refused:factor:)` applies the factor to the space before the
  existing rounding, 800-point floor and 4096-point ceiling, for non-phone devices only; an iPhone ignores it. A size
  macOS did not keep at make is remade at Standard (the size that worked) with one line; a follow in place that macOS
  refuses stays at the size it had (existing `InPlace` fall back) and logs the calm line. `backingCap` is now 4128 px
  (was 4096), so a display made at Standard follows live to Most Space (4128 × 3096 px) and holds its turn.
- **Capture held to the iPad's pixels:** `VirtualDesktopBudget.densityCap` holds More/Most Space captures to the iPad's
  own screen pixels (2752 × 2064 for the 13-inch), shape kept, even sides; the stream is not heavier than the iPad can
  show. Applied in `virtualDesktopBudgetHold` for the Virtual Desktop and for Sill's own display on a screenless Mac.
- **Live changes:** changing the row in Settings re-sends the viewport at once (`StreamScreen` `onChange`); the host gets
  cause `.density` (settle 0) and follows the Virtual Desktop in place through the existing follow path. On a Mac with no
  screen (Sill's own display is the Mac's only screen) `followHeadlessDesktopSize` resizes it in place via the same
  `driveInPlace` machine, falls back to the size it had, and never removes the Mac's only display.
- **Device UI:** on iPad only, with a Mac whose list says `desktopSpace`, Settings › Picture and Display › This iPad gets
  a **Desktop Size** row (menu picker: Standard, More Space, Most Space, default More Space) and footnote; added to
  SettingsMenus, SettingsFavorites (raw value `desktopSize`), SettingsSearch, HostSettingsPanel and MockCatalog. Hidden on
  iPhones and on older Macs. Screenshots: `/tmp/opencode/sill-ipad-setting/desktop-size-upright.png` and
  `desktop-size-landscape.png`.

## The Studio's desktop question (report)

- The 2026-12-28 1920 × 1080-point desktop was **the Studio's own display**, not Sill's: the log has no "Headless display:
  created" that day and captures 3840 × 2160 from (0, 0 1920 × 1080) at 2x of a 120 Hz display. On 2026-12-31 the Studio
  reported "Headless display: no real screen", and Sill made its own Desktop display in the device's shape (1284 × 800 for
  the iPhone Duo). So the Studio sometimes has a physical display at "looks like 1920 × 1080" (2x) and sometimes none; a
  dummy/display and Sill's own display are told apart in the log by the Headless display / Displays: lines.
- **"All my windows" vs "fits my iPad" is real when a real display (or dummy) is attached:** the Mac's own desktop at
  1920 × 1080 holds the windows but is 16:9, not the iPad's 4:3; Sill's Virtual Desktop is in the iPad's shape and density
  but has no windows unless they are brought over (Bring Windows to the Desktop is on by default, and moves/fills each
  window or app you pick; Start on the Virtual Desktop opens directly there). Recommendation: keep Start on the Virtual
  Desktop + Bring Windows/Fill the Desktop on for the iPad, with Desktop Size More Space by default; leave the Mac's own
  display untouched (changing a real display's mode would disturb the Mac and is not what the Virtual Desktop is for).
  On a screenless Studio there is only Sill's own display, made at the chosen Desktop Size, so all windows live on it.
- **iPad and iPhone together:** one Virtual Desktop is made for the matched device (the one that asked for the Desktop
  first, or last stepped onto it; otherwise the last viewport; when it leaves, the other). With the iPad matched it is
  iPad-shaped at the iPad's density, and the iPhone scales that one picture to fit; with the iPhone matched it is
  pixel-for-pixel as before (density ignored). When a device leaves, the existing rules hold: the other device becomes
  matched and the display follows its size in place; windows Sill moved to the Virtual Desktop go back where they were
  when it goes (DesktopWindowLedger), and in-place resizes leave windows where they are.
- **Reliability:** upstream's display-number trouble (#357) and make guard (#380) are unchanged. Most Space's 4128 px
  width exceeds the 4096-pixel encoder width, but the density cap streams it at the iPad's 2752 × 2064 px; the backing is
  4128 px square so follow and turn fit. A size macOS will not hold logs one calm line and returns to / stays at the size
  that worked.

## Verified

- Mac `swift build -c release` on the Studio: **Build complete** (with the final StreamCoordinator, VirtualDesktopSize,
  VirtualDesktopBudget and StreamProtocol changes).
- iOS `xcodebuild ... Debug -destination generic/platform=iOS Simulator`: **BUILD SUCCEEDED** on the final
  source and catalogs.
- `Tests/checks/virtual-desktop/run.sh`: 160124 checks, 0 failed (new size, rotation, refused-size fallback, backing
  holds Most Space turns, density cap; seed 533482695).
- `Tests/checks/viewport-bounds/run.sh`: 115 checks, 0 failed; `Tests/checks/compatibility/run.sh`: 597 checks, 0 failed.
- `Tests/checks/settings-menus/run.sh`: 691 passed, 0 failed; `Tests/checks/settings-favorites/run.sh`: 1013 passed, 0
  failed; `Tests/checks/repo-rules/run.sh`: 25 of 25 rules hold.
- `Tests/checks/localization/run.sh`: 23 of 23 rules hold (catalogs carry only the four new keys: Desktop Size, More
  Space, Most Space and the footnote).
- Encoder probe (`EncoderProbe.throughput`, 3 runs each, Studio load average about 190–330 at 8:28 PM ET, Sill Studio
  idle): 2752 × 2064 **182–185 fps** (holds 120); 3440 × 2580 **152–155 fps** (holds 120); 4128 × 3096 **115–117 fps**
  (does not hold 120). So the density cap to the iPad's own 2752 × 2064 pixels keeps More and Most Space at 120 fps with
  headroom; Most Space uncapped would fall just short.
- Screenshots on the iPad Pro 13-inch simulator (own disposable simulator, deleted afterwards): the row shows under This
  iPad with More Space and its footnote, upright and sideways.

## Still to run

- `Tests/checks/run-all.sh` in full (not run; the individual checks above were run).
- Real-display / real-iPad checks: never create or change displays on Matthew's Studio while he uses it. Need to try on a
  real iPad Pro 13-inch: each choice live on the Virtual Desktop (follow in place, fallback line if refused), rotation at
  Most Space, the stream staying sharp at the iPad's own pixels, and the live headless resize on a Mac with no screen
  (only the pure InPlace machine and build are verified; no loopback headless density case was run).

## Follow-up (2027-01-01): the screenless Mac's only display fits the device in use

### What the logs showed

- **Dec 23 (the iPad's 1319 × 800 desktop):** the capture lines at 18:00–18:15 read `Capture started: 2638×1600 ...
  filter (1319.0, 800.0) scale 2.0` — Sill's own display (Sill's Desktop, the Mac's only screen since no monitor). The log
  shows iPhone (`iPhone19,4`) connected and asking for the Desktop before the iPad, and the display was made for it (the
  same 1319 × 800 is logged created for iPhone on Dec 24 08:32, `Headless display: created 1319×800 pt @2× ... for iPhone
  (iPhone19,4), its screen`). On Dec 23 the iPad connected at 18:15 while the Desktop already streamed; it merely saw the
  iPhone-sized display. So yes: the display was the iPhone's, made once and never refitted for the iPad, and the previous
  Desktop Size code only changed it for the connection that made it (`headlessDevice == id`), which never matched again
  after a reconnect. The 1920 × 1080 desktop seen on Dec 28 was the Studio's own attached display, not Sill's.
- **Dec 31, 13:29–13:48 (non-Studio Sill log, `~/Library/Logs/Sill/Sill.log`):** every iPhone connection logged `Headless
  display: no real screen; looking again in 1.0 s before making one.` then `Headless display: could not create virtual
  display (CGVirtualDisplay init returned nil).` The device still got a picture: macOS's stand-in desktop streamed at
  3840 × 2160 (1920 × 1080 at 2x), 8 Mbps — enlarged and not in the device's shape. Failures stopped only when the device
  left at 13:53:49 (after the Mac locked at 13:51:52 and the client got 0 fps); no successful `Headless display: created`
  line appears in that log. In the separate Sill Studio log, `Headless display: macOS removed Sill's display` is logged at
  13:52:35, and Sill Studio made its display fine at 14:04:31; the logs do not prove that was the cause. The new base
  retries on the next make attempt (each `select(.desktop)`: a reconnect or stream restart; a thrown make clears the
  #380 marker, so it does not trip the guard), but does not retry by itself while the same device stays on the Desktop;
  a transient nil would leave macOS's stand-in until the next restart. Reported, not changed (no clearly right small fix
  without hammering a persistent failure).

### What changed

- `HeadlessFit` (Sources/SillHost/HeadlessFit.swift): pure owner/follow rule for Sill's display on a Mac with no screen.
  Owner is a device's lasting identity (paired key fingerprint, else its model description from hello/stats), not the
  connection. A merely connected device does not take over; the owner keeps its size for a 30 s grace after leaving (and
  stays as it is with nobody connected); another device takes over by asking for the Desktop; after the grace a remaining
  connected device takes over (latest viewport); turns, folds, Desktop Size and reconnects follow by Virtual DesktopSize's
  same `cause`/`Follow` settle and spacing; refused sizes stay at the size it had and are not asked again this run.
- StreamCoordinator uses HeadlessFit for the screenless display: hooks on viewport, lasting identity known (hello/stats),
  desktopAsker (takeover), connection left, and select(.desktop); makes the display with `VirtualDesktopSize.backing`
  (4128 px square) so in-place follow can reach More/Most Space; resizes only in place (`driveInPlace`), never removes
  it, and falls back to the old size if macOS refuses. A display that becomes the Virtual Desktop or is removed resets it.
- Windows: `DesktopWindowLedger.refit` extends the ledger for an in-place resize: after the new size lands, windows
  still where Sill last put them move to the same share of the new area (size kept; an oversized window keeps its title
  bar at the new top-left), remembering their original place/area; returning to that area puts them back exactly. A
  window the person moved or resized is left alone and forgotten; full-screen windows are left; failures are counted and
  logged. Without Accessibility nothing moves (macOS's own behaviour). The existing book/back logic is reused.
- Live loopback check `fit`/`fit-refused` in Scripts/headless-check/live.py: stand-in display, synthetic host with no
  screen: iPhone first, iPad takeover at More Space, iPad turn, reconnect and merely connected iPhone changing nothing,
  Duo takeover and fold; one display, never removed. `fit-refused` uses SILL_TEST_VD_STEPS=late: stays at the iPhone's
  size, calm line once, still streaming.

- **Both apps on Dec 31:** yes, Sill and Sill Studio were running at the same time (Sill Studio logged streaming to the
  iPhone 13:25–13:52, Sill logged connections 13:29–13:53), and Sill Studio already had a Sill display while Sill failed
  to create its own (Sill Studio logged `Headless display: macOS removed Sill's display` at 13:52:35; its previous log
  rotation holds no create line, so that display predated 13:29).

### Make retry (2027-01-01 addition)

- A failed make of Sill's display on a Mac with no screen now retries while the stream stays on macOS's stand-in:
  `HeadlessMakeRetry` pauses of 2, 5, 15 and 30 s (a test host may shorten them with SILL_TEST_HEADLESS_RETRY), then
  stops until the next connection (`sendCatalog` resets the tries). Only one make runs at a time (`headlessMaking`), only
  when no Sill display exists (`!hasHeadlessDisplay`), a test-simulated failure clears the #380 marker without a stop
  (`SillDisplays.makeFailed`), and the stream moves over (`select(.desktop)`) only once the new display exists, is online
  and listed; the picture never goes away meanwhile. `SILL_TEST_VD_STEPS=make-fails-N` makes a said display fail N times;
  `make-refused` always.
- Loopback `fitretry` check: fails twice then works (one display, picture on the stand-in before and after, created
  between), and always fails (one try + four retries then stop, no create/remove, picture stays; a new connection tries
  again).

- Sideways screenshot rotated the right way up (`/tmp/opencode/sill-ipad-setting/desktop-size-landscape.png`).
- Localizable.xcstrings diff from 68619031: only the four new keys (Desktop Size, More Space, Most Space, footnote) in
  each catalog; nothing else changed.

### Verification status (Studio run 5:20–6:25 AM ET, 2027-01-01)

- `swift build -c release`: **Build complete** (SillHostCore/SillMenuBar/PenProbe), twice (final source).
- `Tests/checks/virtual-desktop/run.sh` with HeadlessFit, HeadlessMakeRetry and DesktopWindowLedger.refit tests:
  **160345 checks, 0 failed** (seed 346787595); 2 of its own new test expectations were fixed after the first run.
- Loopback `Scripts/headless-check/live.py … fit fitretry` on the built SillHost: **20 of 20 verdicts passed**.
  - fit: one display created (589×1189 pt pixel-for-pixel for the iPhone), never removed; iPad takeover at 1720×1290 pt
    More Space followed in place (342 ms); iPad turn 1290×1720 pt upright after settle; reconnect and a merely connected
    iPhone changed nothing; Duo takeover 1137×800 pt and fold 800×1137 pt; picture kept streaming.
  - fit-refused (SILL_TEST_VD_STEPS=late): refused More Space back at 589×1189 pt, calm line once, never landed at the
    refused size, picture kept streaming, one display never removed.
  - fitretry: make-fails-2 (pauses shortened by SILL_TEST_HEADLESS_RETRY) failed twice then created once at 4.8 s,
    picture streamed on the stand-in at 2.3 s and again at 4.8 s only after the display existed; make-refused failed five
    times (one try + four retries; pauses shortened in test from 2/5/15/30 s), no display made or removed, picture stayed
    on the stand-in, and a new connection tried again (failures 5 → 8).
- Same new loopback `fit` against the parent commit 60b703d7 (built from its archived tree): **8 of 13 verdicts passed**;
  it fails where expected — no follow on iPad takeover, turn, Duo takeover/fold, or refusal fallback (the parent never
  resizes Sill's headless display for another device or connection).
- repo-rules 25/25 locally; `Tests/checks/localization/run.sh`: **23 of 23 rules hold**; Localizable.xcstrings diff from
  68619031 is only the four new keys in each catalog.
- Not verified on real hardware: live display resize/fallback on the actual iPad, sharpness at Most Space, real
  Accessibility window moves (DesktopWindowLedger.refit is tested over the stand-in only), and the real screenless Mac's
  display creation/removal (only stand-in/loopback and the pure checks).

### Independent review fixes (2027-01-01, second round)

Merged `origin/foundation-upstream-fixes` first (`5b0aede2`). Fixes, all in Sources/SillHost:

1. **Capture waits for the listed display and size** (StreamCoordinator): a headless resize or make now requests a
   capture move (`headlessRequestCaptureMove`, `HeadlessCaptureTarget`); the old capture keeps streaming until
   ScreenCaptureKit's catalog lists Sill's display ID at the new point size, then `select(.desktop)` runs. A resize
   that lands on the same size as the stream restarts nothing (refusal keeps the old capture).
2. **Old usable area read before the resize** (StreamCoordinator, DesktopWindowLedger): the windows snapshot and
   `oldArea` are read before `driveInPlace`, and `DesktopWindowLedger.refit` receives that pre-resize area.
3. **Under way cleared on lock/source change** (HeadlessFit, VirtualDesktopSize.Follow.interrupted, StreamCoordinator):
   `interrupted` clears under way and leaves the wanted size pending after the spacing; lock and select hooks pump the
   fit, and a resize finishing after a lock/source switch is interrupted rather than confirmed/refused.
4. **Late landing noticed** (HeadlessFit.reconcile, StreamCoordinator): macOS's display-change message (and the fit's
   look) compares the display's reading with the last confirmed size: a late landing at the wanted size is accepted and
   confirmed; a wrong size or 1x is restored in place to the last confirmed size, never removing the display; a failed
   restore records the size really present and leaves the target pending after the spacing (no restore loop, no
   refusing the confirmed size).
5. **One capture pixel limit from the real desktop** (HeadlessFit.captureLimit, StreamCoordinator): the cap source is
   the device whose size was confirmed on Sill's display (not a new owner whose resize failed); `sillDesktopBudgetHold`
   is applied in both the first capture path and `startDesktopAgain`.
6. **Make retries kept and slowed** (HeadlessMakeRetry, StreamCoordinator): a second connection no longer resets/cancels
   retries; pauses are 2, 5, 15, 30 s then 60 s repeatedly while the stand-in is in use, one make at a time
   (`SILL_TEST_HEADLESS_RETRY` takes four fast pauses plus a fifth slow one). The picture stays on macOS's stand-in.
7. **Window identity and closed windows** (DesktopWindowLedger, WindowSizer): ledger entries carry window number +
   process (`WindowIdentity`), `WindowSizer.liveOwner` reads the window server's current owner so a reused window number
   from another process does not inherit the closed window's place; closed windows are dropped from the book.

Pure order-of-events checks in `Tests/checks/virtual-desktop/main.swift`: lock in the middle (`interrupted` clears
under way and re-asks after spacing), late landing (`reconcile` confirms), refusal (stays, target not re-asked),
phone takeover with failed resize keeps the iPad's capture limit, both devices in turn, retry sequence 2/5/15/30 then
60 s without reset, and reused window numbers/by-process identity + closed-window drop. Loopback checks updated:
`fit-refused` asserts no capture restart after the refusal line; `fitretry` has a second device connecting during a
pending retry and checks the retries continue fast then slow.

### Verification (Studio turns 2027-01-01, release build cached after first turn)

- `swift build -c release --jobs 3`: **Build complete** (new source); old parent `5b0aede2` built from archived tree.
- `Tests/checks/virtual-desktop/run.sh`: **160186 checks, 0 failed** (seed 560706631).
- Loopback `Scripts/headless-check/live.py … fit fitretry` on the built host: **21 of 21 verdicts passed** (fit 9/9,
  fit-refused 5/5, fitretry 7/7; fitrefused fallback 7.298 s had no later stream; fitretry had failures at
  2.206/3.506/4.839/6.259/7.794/11.321 s with a second device connecting in the middle; the test ended at 13.8 s, product retries go on slowly).
  One first-run failure was the harness counting the client's own disconnect at 13.0 s inside its "picture stayed"
  window; the check was narrowed to before 12.9 s and rerun green.
- Same new loopback checks against the parent `5b0aede2` build: fails exactly where expected — refused resize restarted
  the capture (fallback 7.287 s, next stream 7.288 s), a second connection cancelled the pending retry (4 failures, not
  6), and the fast/slow retry check failed for the same reason (18 of 21 after correcting the disconnect window; the
  parent run itself showed 17 of 21 with that harness window bug).
- Not tried on the Studio's live session: real ScreenCaptureKit listing of a resized display, real late mode changes,
  and real Accessibility window moves need changing a display on the live desktop (Matthew's remote display), so they
  remain for a test on a separate screenless Mac or a quiet Studio session before install.

### Screenless ordering follow-up (2027-01-01)

The preceding HeadlessFit, separate capture-move task and resize window ledger are superseded for the
screenless role. One MainActor task reads the Desktop asker's current viewport, serializes mode changes
(on the same display), and rereads the intent after waits. A device that only connects stays a viewer; a
disconnect alone does not take the desktop away from the last device that used it. A repeated viewport
or a display notification alone does not reassert a completed or refused request; a manually set mode stays until a different device takes over.
The previous device's cap is kept until a different requested 2× mode is actually read.

A Desktop ask while it is already playing requests a keyframe rather than tearing it down. The ordinary
Desktop display follower (normal catalog poll and display reconfiguration) compares the active capture with
the catalog and actual mode, and then uses the ordinary start/recovery path. Window picks, locks and
departures are rechecked after a catalog await. If the working capture is still the previous mode and the
new mode never appears in the catalog, one bounded 15 s wait ends in an in-place rollback attempt, not a
capture restart. Positional input is not delivered into a mismatched rect; the unlocked Desktop still takes ordinary keyboard input. If WindowServer refuses both the
target and the fallback, the display and the picture are not intentionally taken down; only a real Mac can
show whether the running ScreenCaptureKit stream survives it. The system's private mode-changing calls themselves
remain on the main actor as in upstream (P2c measured around 0.3 s each; a heavily loaded system can take longer).

No Accessibility moves or window-number ledger are now used for resizing Sill's only display. WindowServer
decides where its windows go. P2c (`2026-11-18-virtual-desktop-2b.md`) observed macOS keeping
and later restoring the probe's wide window without Sill moving it; it did not test third-party apps or an only display.
The upstream window-move ledger still handles its distinct job when a separate Virtual Desktop goes away, using
its retained Accessibility window handles. Reachability, full-screen Spaces and placement when changing back must be checked
on a different screenless Mac before deployment; the live Studio was not touched.

**Checked on 2027-01-01.** The Mac release `SillHost` built at `7f4c2111`; synthetic `fit fitretry fitorder` ran on
loopback with software encoding and no ScreenCaptureKit reads: **61 of 61 verdicts passed**. The last picture stayed live
through the listing withheld for over 10 seconds; when the catalog never listed the mode, the display was back at
589×1189 @2× after the one timeout without restarting that capture. Quick takeover discarded an older listed shape;
picking nothing or disconnecting did not let a late listing start a capture. The lock/unlock cases covered both a late
listing and one that was still unlisted on return. Going off console during an outstanding mode operation and coming
back allowed a fresh operation on the replacement display.

The focused pure checks passed: virtual-desktop **160,019** (seed `446601315`), viewport-bounds **115**,
compatibility **597**, settings-menus **691**, settings-favorites **1,013**. Repo rules **25/25**. The whole pure
suite was not run. All host checks were synthetic; no display, permission, or setting of the live Studio was changed.

**Baseline `66615b18`, same Studio test setup.** The two added pure reproductions both failed there
(160,361 checks, seed `305169689`): an interruption queued the older phone target over a newer iPad
choice, and an externally selected 2× mode was restored over. The baseline host built and passed
**22 of 40** `fitorder` verdicts, versus **40 of 40** at `7f4c2111`. It started a capture before the
resize finished on a fresh Desktop ask, restarted six times over three quick device switches, did not
attempt another resize after replacing the off-console display, and did not have the bounded rollback.
The baseline does not implement the synthetic listing hook: the comparisons report its bypass and
observed early restarts, not a claim that real ScreenCaptureKit was stalled on that build.

### Lockout follow-up

- The normal keyboard path still goes through `LockPolicy` and the display-wake rule. On the locked
  screen, accepted input from the paired session doesn't need a picture rectangle or wait for an
  old window to activate. Unpaired and off-console input is not newly allowed. Absolute pointer,
  pen and touch coordinates still wait for agreement: the WindowServer can move windows and the
  running capture may crop or pad the new Desktop, so a width/height ratio cannot safely identify
  the shown control.
- The bounded catalog wait belongs to the geometry of the working capture. It survives its requester's
  departure and starts anew if a mode arrives late after a settled attempt. If the old size cannot
  be restored, another in-place attempt is spaced a minute out; the display isn't removed. A lock
  suspends mode moves, not keyboard input, and the outstanding check runs on unlock.
- Rate, quality and HDR refreshes keep the working capture while that display's geometry or listing
  is in doubt. Recovery of an encoder or capture that actually stopped still takes the existing
  recovery path without waiting. The capture recovery rule's idle phase, not its previous source,
  tells the fit loop when a recovery is over.
- A paired device moving to a different route can keep its turn by its existing fingerprint. A
  different device that only connects does not inherit the turn. An already-issued mode landing
  after interruption is not treated as a manual choice.

The first follow-up release host built on the Studio. With Python 3.15 selected for localization
(the system's Python 3.9 lacks `glob(root_dir:)`), the next snapshot's checks passed:
virtual-desktop **160,107** (seed `996515378`), localization **23/23**, lock-policy **2,916/2,916**,
screenless-lock **57**, and capture-restart **297**. The stand-in's keyboard geometry readback
used in the red comparison is test-only and identical on the two builds.

The final release build passed **61/61** existing `fit fitretry fitorder` verdicts. Baseline
`3554fb89` passed **15/24** of the new `lockkeys fitleave rateunlisted` verdicts: it accepted the
paired keyboard's agreed-size control but lost all seven fictitious password key pairs when locked
with the sizes apart; it did not roll back after the iPad left; and it restarted the capture at
16.429 s on departure, before the catalog listing returned. One failed `fitleave` assertion is a
consequence of the missing rollback: its fallback measurement window includes the phone leaving.

The corrected lock-screen gate reads what the injector actually logs (text can become a native
event per character). Baseline `lockkeys` returned **5/8**, the follow-up **8/8**: the probe,
Return and all seven key-down/up pairs reached the injector while the geometry disagreed and the
Mac read locked. The other two gates passed **16/16** on the follow-up. The mode was still unlisted
when the iPad left at 9.915 s; rollback ran at 17.804 s and landed at 18.125 s, with no capture restart
or loss of phone frames. The 120-to-60 fps handoff restarted exactly once, after the listing returned.
The new gates therefore passed **24/24** across the focused runs. These tests did not send a real
password or post a native event. Real login-window input, ScreenCaptureKit continuity, reconnecting
over another route, and actual touch alignment and window reachability on an only-display Mac still
need a separate hardware trial with a recovery route.
