#!/usr/bin/env python3
"""TEST ONLY (issues #61 and #298; Noah's test of 2026-11-12): when Sill's own Desktop display is made and when it
goes, on a test host. Each run starts one synthetic CLI host on loopback (the software encoder, no router, no screen:
never this Mac's screen, encoder or clipboard) whose displays are a file the run writes (SILL_TEST_HEADLESS: the
host's rules and looks run for real, and Sill's display is only said to be made and removed, never made), drives its
lock through the TEST ONLY lock hooks (SILL_TEST_LOCKED_FILE; SILL_TEST_LOCK_IGNORE_MAC), runs a test client that picks
the Desktop, and prints one verdict per rule:
- switch: tonight's account switch, through the placeholder: off console with two monitors, the stand-in alone, back
  on the console and locked, the monitors back a second later: nothing made.
- view: #340's off-console view: the Desktop asked for off console with the stand-in alone: nothing made.
- screenless: the stand-in alone and steady, the Mac locked (#298): made a second after the Desktop asked; a second
  connection makes no second one; a monitor back with the lid closed and a device connected: gone two seconds after.
- flicker: Sill's display made, a monitor flickering every half second for six seconds: kept; gone two seconds after
  it stays on.
- waiting: a monitor flickering while the Desktop waits for the display: decided once, by three seconds.
- sleep: Noah's test at 03:56 (2026-11-12): the lid closed, two monitors, locked, a device on the Desktop; the screens
  go to sleep (macOS's display sleep: both monitors online and asleep, `screens asleep`), the Desktop is asked for again
  as after the capture's stop, later they wake: nothing made, one "asleep, not gone" line, nothing declared after the
  connect (the device is idle).
- goneasleep: the only monitor unplugged while the screens sleep: nothing made while they sleep (one line), made two
  seconds after they wake.
- dropoff: a Mac mini whose monitor drops off as the screens sleep and is back 1.2 s after they wake: nothing made.
- after: a device connects to a closed-lid Mac whose monitors sleep: nothing made (a Mac's connect wakes them).
- nodevice: no device; the screens sleep, a monitor goes, they wake: no Headless display line at all.
- lidclose: the lid closed with nothing attached (#61), macOS having said the screens slept while its stand-in draws: a
  display working is awake, so Sill's display is made as before.
- tapwake: the only monitor gone while the screens sleep, unlocked; a tap on the device is a person's activity, which
  wakes them on a Mac: made two seconds after it, though the file still says asleep.
- ownlid: #517 (0.7.0): a MacBook on power, the lid closed, nothing attached; its own screen online and dark, macOS
  having said the screens slept: the closed lid's screen is gone, not asleep, so Sill's display is made by two seconds
  after the connect's wake, and no "asleep, not gone" line.
- ownlidawake: the same with sleep disabled (`pmset disablesleep 1`, Noah's case D of 2026-11-12): its screen works and
  counts; no Headless display line at all.
Phase 2a (virtual-desktop-2a, 2026-11-18; Noah: "should default to resolution and refresh of client device"):
- size: a screenless Mac, locked (#298); an iPad mini's viewport (1133×744 at 30 Hz, a rate the software encoder can
  show held) asks for the Desktop: made at 1218×800 for it, at 120 Hz as for every device that does not say its screen's rate (2026-12-23); the Desktop at the
  iPad's 30, and at 60 while an iPhone at 60 is there, the display left alone.
- screen60: the same Mac, an iPad mini that says its 60 Hz screen (Noah, 2026-12-23): made at 60 Hz; an iPhone in Low Power Mode with
  a 120 Hz screen, asking 60, joins and leaves: it stays at 60 (nothing wants more; it is raised in place when a stream does).
- nosize: a client that sends no viewport: #200's 1920×1080, at 120 Hz, and the line says no device's screen is known.
- software120: a late 120 fps viewport leaves the software stream and its headless display alone.
- raise (#561, on #568's machine): a display macOS brought up at 30 Hz (SILL_TEST_VD_STEPS=made-30) goes up to 60 in place when an iPhone at 60 joins,
  the Desktop started again once at 60; the iPhone gone, the stream is the iPad's 30 again and the display stays at 60.
- raiseno: a said display that will not change its rate (SILL_TEST_VD_STEPS=made-30,rate-refused): it stays at 30, asked once
  however many viewports come, and once more when a device connects after the last one left.
- guard: the guard for #380 (SILL_TEST_MAKE_GUARD, a folder of the test's own): the last run left a marker with one
  stop kept: two in a row, it holds; the Desktop with no real screen makes nothing, one line; the marker taken.
- guardok: one stop kept and no marker: made as before, the marker gone, the count back to 0.
- guardkill: #380's own pattern: two runs killed a second after their display came up, each a stop; the third makes none. Then a
  run that lives five seconds with its display before it is killed: no stop, and the count back to 0. (0.7.0 fails it: there the
  marker and the count went as soon as a display was up, so the guard never held.)
- hang: #380's other cause: the main queue held for seven seconds soon after the display came up. The log says so within six, not
  after the watch's minute, and that it answers again.
- offconsole: Sill's display made on a screenless Mac, then another user on the screen: removed at once (it would be
  their displays); back on the console with no screen: made again after the return's two seconds.
- kept: Sill's display made, then the device leaves: kept with no device connected (Watch.release keeps it while no real
  screen works, which Settings' words say); a monitor back with nobody connected: gone two seconds after.
- switchoff: its switch off (--no-headless-display; Sill.app's Settings › Virtual Display): a screenless, locked Mac's
  Desktop, asked twice, makes nothing, waits for nothing and says why once; the Desktop streams as before.
- lidlock: Noah's decision of 2026-12-15 ("Closing the Mac lid should lock the mac even if Sill is connected"): the lid
  closes with nothing but Sill's display: locked once (the dry run's line) a second after; locked and unlocked from the
  device with the lid still closed: not again; opened and closed once more: locked again.
- lidmonitor: the same closing with a monitor working: nothing locked (macOS's own behaviour stands).
- lidfreeze: Noah's third try of 2026-12-15 (23:01:47, "failed completely frozen"): the plain Desktop shown, the lid
  closes, macOS says the screens slept and locks 0.2 s later: Sill's display is made at once (said, on a test host),
  well inside macOS's two seconds before its Clamshell Sleep, with no wait and no "none made until they wake".
- lidalone: the same closing with no device connected: nothing made, nothing held.
- hdr (Noah, 2026-12-25: "Why can't a Mac with no screen attached get HDR on the display"): Color on HDR, a device whose screen shows HDR: the
  display is said to be an HDR one and the Desktop is sent in 10 bits from its first stream; Color to SDR: today's picture, the display an ordinary one in place.
- hdrlate: Color on SDR as the display is made, HDR chosen after: it becomes an HDR display in place, and the picture is 10-bit.
- fitretry: a failed make of Sill's display on a Mac with no screen tries again after growing pauses while the picture stays on macOS's stand-in: fails twice then works (moves over only once the display exists), and always fails (one try, four fast retries then slowly about once a minute; a second device connecting does not cancel or reset them; one at a time; picture stays).
- fit: Sill's only display on a Mac with no screen fits the device in use by lasting identity (iPhone, then iPad taking over More Space, an iPad turn, a reconnect and a merely connected iPhone changing nothing, Duo taking over and folding; one display, never removed). fit-refused: macOS will not take the new size: back at the size it had, calm, once, still streaming.
- fitorder: the Desktop's capture move waits for ScreenCaptureKit's listing (SILL_TEST_HEADLESS_LISTING: 1 lists the current mode, WxH reports an older size, 0 withholds it): a fresh Desktop ask during a live capture does not restart before the resized display is listed; quick iPad/phone switches keep only the final size; a source pick and a disconnect during a withheld listing do not hijack the source; a lock during the wait resumes on unlock; a listing withheld 10 s arrives before the 15 s timeout, and one never listed returns to the working size after 15 s without restarting or removing the display.
- lockkeys: a paired session's keyboard on a locked screen reaches the Mac even when Sill's headless display's live mode differs from the streamed capture (text, a key and a password sent only as HID key down/up events); the agreed-size control goes too. (Needs the synthetic headless geometry fixture.)
- fitleave: a resize lands unlisted, the requesting iPad leaves while the phone stays: the 15 s rollback stays owed to the working capture, the display is kept and the capture keeps streaming.
- rateunlisted: a 120 fps device leaves a 60 fps one behind while the headless display is unlisted: the rate change does not tear the working capture, then applies once when the listing returns.
Each host lives under 40 s and is killed at the end.

    Scripts/headless-check/live.py OUT [switch|view|screenless|flicker|waiting|sleep|goneasleep|dropoff|after|nodevice|
                                        lidclose|tapwake|ownlid|ownlidawake|size|fit|fitretry|fitorder|lockkeys|fitleave|rateunlisted|fitreturn|fitinput|fitownerleave|fitownerbg|screen60|nosize|software120|raise|raiseno|guard|guardok|guardkill|hang|offconsole|kept|
                                        switchoff|lidlock|lidmonitor|lidfreeze|lidalone|hdr|hdrlate|all]

Needs .build/release/SillHost (swift build -c release), or another build's in HEADLESS_CHECK_HOST. Exits 1 when a verdict
fails."""
import json, os, re, signal, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
HOST = os.environ.get("HEADLESS_CHECK_HOST") or os.path.join(ROOT, ".build/release/SillHost")   # another build's CLI to compare
CLIENT = os.path.join(ROOT, "Scripts/sillclient.py")
BASE_ENV = {"SILL_TEST_LOOPBACK": "1", "SILL_TEST_SOFTWARE_ENCODER": "1", "SILL_TEST_NO_ROUTER": "1", "SILL_TEST_NO_SCREEN": "1",
            "SILL_TEST_LOCK_IGNORE_MAC": "1"}
TWO = "real\nreal\nlid closed\n"
STANDIN = "standin\nlid closed\n"
ONE = "real\nlid closed\n"
TWO_ASLEEP = "real asleep\nreal asleep\nlid closed\nscreens asleep\n"   # macOS's display sleep: online, asleep

verdicts = []


def verdict(ok, what):
    verdicts.append((ok, what))
    print(("ok   " if ok else "FAIL ") + what, flush=True)


def write(path, text):
    with open(path + ".new", "w") as f: f.write(text)
    os.replace(path + ".new", path)          # whole, never half a list


class Host:
    """One synthetic host: its stdout's lines with the time each was read, its port."""
    def __init__(self, out, label, env, args=()):
        self.lines = []
        self.out = out; self.label = label
        e = dict(os.environ); e.update(BASE_ENV); e.update(env)
        self.start = time.time()
        self.p = subprocess.Popen(["nice", "-n", "10", HOST, "--synthetic", *args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  env=e, start_new_session=True, text=True, bufsize=1)
        self.reader = threading.Thread(target=self._read, daemon=True); self.reader.start()
        self.port = None
        for _ in range(100):
            time.sleep(0.1)
            r = subprocess.run(["lsof", "-nP", "-a", "-p", str(self.p.pid), "-iTCP", "-sTCP:LISTEN"], capture_output=True, text=True)
            if re.findall(r"(\*|\[::\]|0\.0\.0\.0):(\d+) \(LISTEN\)", r.stdout): self.stop(); raise SystemExit(f"{label}: a listener not on loopback")
            ports = re.findall(r"127\.0\.0\.1:(\d+) \(LISTEN\)", r.stdout)
            if ports: self.port = ports[0]; break
        if self.port is None: self.stop(); raise SystemExit(f"{label}: no listening port")

    def _read(self):
        for line in self.p.stdout:
            self.lines.append((time.time(), line.rstrip("\n")))

    def at(self, t):
        d = self.start + t - time.time()
        if d > 0: time.sleep(d)

    def now(self): return time.time() - self.start

    def wait_for(self, pattern, after, limit):
        """Until a line matching `pattern` read `after` s or more after the start, at most until `limit`: its time."""
        while self.now() < limit:
            t, _ = self.first(pattern, after)
            if t is not None: return t
            time.sleep(0.02)
        return None

    def stop(self):
        if self.p.poll() is None:
            os.killpg(self.p.pid, signal.SIGTERM)
            try: self.p.wait(3)
            except subprocess.TimeoutExpired: os.killpg(self.p.pid, signal.SIGKILL); self.p.wait()
        self.reader.join(2)
        with open(os.path.join(self.out, self.label + ".host.log"), "w") as f:
            for t, l in self.lines: f.write(f"{t - self.start:8.3f} {l}\n")

    def first(self, pattern, after=0.0):
        rx = re.compile(pattern)
        for t, l in list(self.lines):
            if t - self.start >= after and rx.search(l): return t - self.start, l
        return None, None

    def all(self, pattern, after=0.0, before=1e9):
        rx = re.compile(pattern)
        return [round(t - self.start, 3) for t, l in list(self.lines) if after <= t - self.start < before and rx.search(l)]


def client(host, out, label, seconds, args, start):
    """A sillclient run `start` seconds after the host's start, in a thread; its output saved."""
    def run():
        host.at(start)
        r = subprocess.run([sys.executable, "-I", CLIENT, host.port, str(seconds), *args], capture_output=True, text=True,
                           timeout=seconds + 20, env={**os.environ, **BASE_ENV})
        open(os.path.join(out, label + ".client.log"), "w").write(r.stdout + r.stderr + f"\nEXIT {r.returncode}\n")
    th = threading.Thread(target=run); th.start()
    return th


CREATED, REMOVED = r"^Headless display: created ", r"^Headless display: a display is online again; removed"
LOOKING, NONE = r"^Headless display: no real screen; looking again", r"^Headless display: a real screen works again; none made"
ASLEEP_NOT_GONE = r"^Headless display: the (\d+ screens are|screen is) asleep, not gone; none made"
WAITS_FOR_WAKE = r"^Headless display: no real screen, and the screens are asleep; none made until they wake\.$"
STREAMING = r"^Streaming a synthetic test pattern"


def files(out, label, displays, lock):
    d, l = os.path.join(out, f"{label}.displays"), os.path.join(out, f"{label}.lock")
    write(d, displays); write(l, lock)
    return d, l


def run_switch(out):
    print("== switch: off console with two monitors, the stand-in alone, back and locked, the monitors back 1 s later", flush=True)
    d, l = files(out, "switch", TWO, "0")
    h = Host(out, "switch", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "switch-c1", 24, ["desktop"], start=1.0)
    h.at(4.0); write(l, "2")                     # another user on the screen: the placeholder
    h.at(8.0); write(d, STANDIN)                 # back from the switch: macOS's stand-in alone
    h.at(9.0); write(l, "1")                     # this session back on the console, locked
    back = h.wait_for(r"^Locked: this Mac's screen is locked", 8.9, 14.0)
    if back is not None:
        h.at(back + 1.0); write(d, TWO)          # the monitors back a second after the return
    c.join(); h.at(26.0); h.stop()
    verdict(h.first(r"^Locked: another user", 3.9)[0] is not None, "off console at 4 s: the placeholder's line")
    verdict(back is not None, f"back on the console, locked: at {back} s")
    looked = h.first(LOOKING, (back or 99) - 0.05)[0]
    verdict(looked is not None and looked - back < 0.5, f"the Desktop asked at the return and waited: 'looking again' at {looked} s")
    none = h.first(NONE, (back or 99))[0]
    verdict(none is not None, f"the monitors came back before the second look: 'none made' at {none} s")
    verdict(not h.all(CREATED), f"nothing made: {h.all(CREATED)}")


def run_view(out):
    print("== view: #340's off-console view, the Desktop asked for off console with the stand-in alone", flush=True)
    d, l = files(out, "view", TWO, "0")
    h = Host(out, "view", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l}, args=["--off-console-view"])
    c = client(h, out, "view-c1", 16, ["desktop", "--hello=0.6.1", "--off-console-view", "--pick=none@5.5", "--pick=desktop@6"], start=1.0)
    h.at(4.0); write(l, "2")
    h.at(5.0); write(d, STANDIN)
    c.join(); h.at(19.0); h.stop()
    viewed = h.first(r"own desktop and windows instead", 3.9)[0]
    verdict(viewed is not None, f"off console with the view at {viewed} s")
    verdict(len(h.all(r"^Streaming a synthetic test pattern", 6.5)) >= 1, "the Desktop asked again off console, and streamed")
    verdict(not h.all(r"^Headless display"), f"no Headless display line at all: {h.all(r'^Headless display')}")


def run_screenless(out):
    print("== screenless: the stand-in alone and steady, locked; a second connection; a monitor back with a device", flush=True)
    d, l = files(out, "screenless", STANDIN, "1")
    h = Host(out, "screenless", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c1 = client(h, out, "screenless-c1", 4, ["desktop"], start=1.0)
    c1.join()
    c2 = client(h, out, "screenless-c2", 14, ["desktop"], start=7.0)
    h.at(14.0); write(d, ONE)                    # a monitor back, the lid closed, a device connected, locked
    c2.join(); h.at(23.0); h.stop()
    looked, created = h.first(LOOKING)[0], h.first(CREATED)[0]
    verdict(h.first(r"^Locked: this Mac's screen is locked")[0] is not None, "locked from the start (#298's Mac)")
    verdict(looked is not None and created is not None and 0.9 <= created - looked <= 1.5,
            f"made a second after the Desktop asked: looking at {looked}, created at {created}")
    verdict(len(h.all(CREATED)) == 1, f"one display for both connections: {h.all(CREATED)}")
    removed = h.all(REMOVED)
    verdict(len(removed) == 1 and 1.9 <= removed[0] - 14.0 <= 2.6, f"the monitor back at 14 s: gone at {removed} (two seconds after)")
    verdict(len(h.all(r"^Streaming a synthetic test pattern", 14.0)) >= 1, "the Desktop moved off it (restarted) when it went")


def run_flicker(out):
    print("== flicker: Sill's display made, a monitor flickering 6 s, then staying", flush=True)
    d, l = files(out, "flicker", STANDIN, "0")
    h = Host(out, "flicker", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "flicker-c1", 20, ["desktop"], start=1.0)
    for k in range(12):
        h.at(6.0 + 0.5 * k); write(d, ONE if k % 2 == 0 else STANDIN)
    h.at(12.0); write(d, ONE)
    c.join(); h.at(23.0); h.stop()
    created, removed = h.all(CREATED), h.all(REMOVED)
    verdict(len(created) == 1, f"made once: {created}")
    verdict(len(removed) == 1 and 13.9 <= removed[0] <= 14.7, f"kept through the flicker, gone two seconds after it stayed (12 s): {removed}")


def run_waiting(out):
    print("== waiting: a monitor flickering while the Desktop waits for the display", flush=True)
    d, l = files(out, "waiting", STANDIN, "0")
    h = Host(out, "waiting", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "waiting-c1", 12, ["desktop"], start=1.0)
    k = 0
    while h.now() < 9.0:
        h.at(1.2 + 0.5 * k); write(d, ONE if k % 2 == 0 else STANDIN); k += 1
    write(d, STANDIN)
    c.join(); h.at(15.0); h.stop()
    looked, created = h.first(LOOKING)[0], h.all(CREATED)
    verdict(looked is not None, f"the Desktop waited: 'looking again' at {looked}")
    verdict(len(created) <= 1 and all(t - looked <= 3.3 for t in created), f"decided once, by three seconds: created {created}")
    verdict(not h.all(REMOVED), f"nothing made and removed in a loop: removed {h.all(REMOVED)}")


def dry_wakes(h, after=0.0, before=1e9):
    """The seconds whose stats line counts a declaration a test host only counts (disp.wakeDry)."""
    return h.all(r"\[1s\].*disp\.wakeDry", after, before)


def run_sleep(out):
    print("== sleep: 03:56, the screens asleep with the lid closed and a device on the Desktop; the Desktop asked again", flush=True)
    d, l = files(out, "sleep", TWO, "1")
    h = Host(out, "sleep", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    # The capture's stop (the host selects nothing) and the device's own request for the Desktop at once, as at 03:56:20.
    c = client(h, out, "sleep-c1", 22, ["desktop", "--pick=none@5.0", "--pick=desktop@5.05"], start=1.0)
    h.at(5.5); write(d, TWO_ASLEEP)              # the lock screen's idle timer: both monitors asleep, the screens asleep
    asked = h.wait_for(STREAMING, 5.6, 9.5)      # the Desktop started again, the screens asleep
    h.at(14.0); write(d, TWO)                    # a key at the Mac, or a tap on the device: awake, the monitors working
    c.join(); h.at(25.0); h.stop()
    verdict(h.first(r"^Locked: this Mac's screen is locked")[0] is not None, "locked from the start, on the console")
    verdict(asked is not None, f"the Desktop asked again while the screens slept: streaming again at {asked} s")
    lines = h.all(ASLEEP_NOT_GONE)
    verdict(len(lines) == 1 and asked is not None and lines[0] >= 5.5, f"one 'asleep, not gone' line, at the request: {lines}")
    verdict(not h.all(LOOKING) and not h.all(CREATED) and not h.all(REMOVED),
            f"nothing made or removed, no wait for one: looking {h.all(LOOKING)}, created {h.all(CREATED)}, removed {h.all(REMOVED)}")
    connect = dry_wakes(h, 0, 4.0)
    verdict(len(connect) >= 1 and not dry_wakes(h, 4.0), f"a declaration counted at the connect ({connect}) and none after (idle: {dry_wakes(h, 4.0)})")


def run_goneasleep(out):
    print("== goneasleep: the only monitor unplugged while the screens sleep; they wake with no monitor", flush=True)
    d, l = files(out, "goneasleep", ONE, "1")
    h = Host(out, "goneasleep", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "goneasleep-c1", 22, ["desktop", "--pick=none@6.0", "--pick=desktop@6.05"], start=1.0)
    h.at(4.0); write(d, "real asleep\nlid closed\nscreens asleep\n")
    h.at(5.0); write(d, "standin asleep\nlid closed\nscreens asleep\n")   # unplugged while asleep: the stand-in alone, dark
    h.at(12.0); write(d, STANDIN)                # the screens awake (a person's tap on a real Mac), still no monitor
    woke = 12.0
    c.join(); h.at(25.0); h.stop()
    waits = h.all(WAITS_FOR_WAKE)
    verdict(len(waits) == 1 and 6.5 <= waits[0] < woke, f"the Desktop asked while they slept: one 'none made until they wake' line: {waits}")
    created = h.all(CREATED)
    verdict(not [t for t in created if t < woke], f"nothing made while the screens slept: created {created}")
    looked = h.first(LOOKING, woke)[0]
    verdict(looked is not None and looked - woke < 0.6, f"the wake asked again: 'looking again' at {looked} s")
    verdict(len(created) == 1 and 1.9 <= created[0] - woke <= 2.7, f"made two seconds after the wake (12 s): {created}")
    verdict(not h.all(REMOVED), f"kept: removed {h.all(REMOVED)}")


def run_dropoff(out):
    print("== dropoff: a Mac mini's monitor drops off as the screens sleep, back 1.2 s after they wake", flush=True)
    d, l = files(out, "dropoff", "real\n", "0")
    h = Host(out, "dropoff", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "dropoff-c1", 20, ["desktop", "--pick=none@5.0", "--pick=desktop@5.05"], start=1.0)
    h.at(4.0); write(d, "screens asleep\n")      # asleep, and its monitor gone from the list
    h.at(10.0); write(d, "")                     # awake, nothing online yet
    h.at(11.2); write(d, "real\n")               # the monitor back
    c.join(); h.at(23.0); h.stop()
    waits = h.all(WAITS_FOR_WAKE)
    verdict(len(waits) == 1 and waits[0] < 10.0, f"asked while asleep: one 'none made until they wake' line: {waits}")
    looked, none = h.first(LOOKING, 10.0)[0], h.first(NONE, 10.0)[0]
    verdict(looked is not None and none is not None and none > 11.2,
            f"the wake asked again and waited: 'looking again' at {looked}, 'none made' at {none} (the monitor back at 11.2)")
    verdict(not h.all(CREATED) and not h.all(REMOVED), f"nothing made or removed: {h.all(CREATED)}, {h.all(REMOVED)}")


def run_after(out):
    print("== after: a device connects to a closed-lid Mac whose monitors sleep", flush=True)
    d, l = files(out, "after", TWO_ASLEEP, "1")
    h = Host(out, "after", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "after-c1", 10, ["desktop"], start=2.0)
    c.join(); h.at(14.0); h.stop()
    verdict(len(dry_wakes(h, 1.5, 5.0)) >= 1, f"the connect's declaration counted (a Mac's wakes the monitors): {dry_wakes(h, 1.5, 5.0)}")
    verdict(len(h.all(ASLEEP_NOT_GONE)) == 1, f"one 'asleep, not gone' line: {h.all(ASLEEP_NOT_GONE)}")
    verdict(not h.all(LOOKING) and not h.all(CREATED), f"nothing made, no wait: {h.all(LOOKING)}, {h.all(CREATED)}")


def run_nodevice(out):
    print("== nodevice: no device; the screens sleep, the monitors go, they wake, the monitors back", flush=True)
    d, l = files(out, "nodevice", TWO, "1")
    h = Host(out, "nodevice", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    h.at(3.0); write(d, TWO_ASLEEP)
    h.at(6.0); write(d, "standin asleep\nlid closed\nscreens asleep\n")
    h.at(9.0); write(d, STANDIN)
    h.at(12.0); write(d, TWO)
    h.at(15.0); h.stop()
    verdict(not h.all(r"^Headless display"), f"no Headless display line at all: {h.all(r'^Headless display')}")
    verdict(not h.all(r"^Client connected"), "no device connected")


def run_lidclose(out):
    print("== lidclose: the lid closed with nothing attached (#61), macOS saying the screens slept while its stand-in draws", flush=True)
    d, l = files(out, "lidclose", "standin\nlid closed\nscreens asleep\n", "1")
    h = Host(out, "lidclose", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "lidclose-c1", 8, ["desktop"], start=1.0)
    c.join(); h.at(11.0); h.stop()
    looked, created = h.first(LOOKING)[0], h.all(CREATED)
    verdict(not h.all(WAITS_FOR_WAKE), f"a display working (the stand-in) is awake: no 'until they wake' line: {h.all(WAITS_FOR_WAKE)}")
    verdict(looked is not None and len(created) == 1 and 0.9 <= created[0] - looked <= 2.6,
            f"made as before, by two seconds after the Desktop asked (the connect's wake counts): looking at {looked}, created {created}")


def run_tapwake(out):
    print("== tapwake: the only monitor gone while the screens sleep, unlocked; a tap on the device is their wake", flush=True)
    d, l = files(out, "tapwake", ONE, "0")
    h = Host(out, "tapwake", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "tapwake-c1", 18, ["desktop", "--pick=none@6.0", "--pick=desktop@6.05", "--tap=0.5,0.5@10.0"], start=1.0)
    h.at(4.0); write(d, "real asleep\nlid closed\nscreens asleep\n")
    h.at(5.0); write(d, "standin asleep\nlid closed\nscreens asleep\n")   # the file says asleep from here to the end
    c.join(); h.at(22.0); h.stop()
    waits = h.all(WAITS_FOR_WAKE)
    verdict(len(waits) == 1 and waits[0] < 10.5, f"the Desktop asked while they slept: one 'until they wake' line: {waits}")
    tap = dry_wakes(h, 10.5, 13.0)
    verdict(len(tap) >= 1, f"the tap's declaration counted (a Mac's wakes the screens): {tap}")
    created = h.all(CREATED)
    verdict(len(created) == 1 and 1.9 <= created[0] - 11.0 <= 3.0,
            f"the tap is the wake: made two seconds after it (about 11 s), the file still asleep: {created}")


def run_ownlid(out):
    print("== ownlid: #517, the lid closed with nothing attached, its own screen online and dark, the sleep said", flush=True)
    d, l = files(out, "ownlid", "builtin asleep\nlid closed\nscreens asleep\n", "0")
    h = Host(out, "ownlid", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "ownlid-c1", 8, ["desktop"], start=1.0)
    c.join(); h.at(11.0); h.stop()
    verdict(not h.all(ASLEEP_NOT_GONE), f"a closed lid's own screen is gone: no 'asleep, not gone' line: {h.all(ASLEEP_NOT_GONE)}")
    looked, created = h.first(LOOKING)[0], h.all(CREATED)
    verdict(looked is not None and len(created) == 1 and created[0] - looked <= 2.6,
            f"made by two seconds after the Desktop asked (the connect's wake): looking at {looked}, created {created}")


def run_ownlidawake(out):
    print("== ownlidawake: the lid closed with sleep disabled (Noah's case D): its own screen works and counts", flush=True)
    d, l = files(out, "ownlidawake", "builtin\nlid closed\nsleep disabled\n", "0")
    h = Host(out, "ownlidawake", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "ownlidawake-c1", 6, ["desktop"], start=1.0)
    c.join(); h.at(9.0); h.stop()
    verdict(not h.all(r"^Headless display"), f"no Headless display line at all: {h.all(r'^Headless display')}")
    verdict(len(h.all(STREAMING, 1.0)) >= 1, f"the Desktop streams: {h.all(STREAMING, 1.0)}")


LID_LOCK = r"^Lid: closed with no real screen working"
DRY_LOCK = r"^Privacy \(dry run\): would lock this Mac now"


def run_lidlock(out):
    print("== lidlock: the lid closes with nothing but Sill's display: locked once a closing (Noah, 2026-12-15)", flush=True)
    d, l = files(out, "lidlock", "builtin\n", "0")
    h = Host(out, "lidlock", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "lidlock-c1", 16, ["desktop"], start=1.0)
    h.at(3.0); write(d, "builtin asleep\nlid closed\n")
    h.at(6.0); write(l, "1")
    h.at(8.0); write(l, "0")
    h.at(11.0); write(d, "builtin\n")
    h.at(12.0); write(d, "builtin asleep\nlid closed\n")
    c.join(); h.at(19.0); h.stop()
    first, again = h.all(LID_LOCK, 0, 11.0), h.all(LID_LOCK, 11.0)
    verdict(len(first) == 1 and 3.9 <= first[0] <= 5.0, f"locked once, a second after the closing: {first}")
    verdict(len(h.all(DRY_LOCK, 0, 11.0)) == 1, f"through the privacy lock's locker (its dry run here): {h.all(DRY_LOCK)}")
    verdict(not h.all(LID_LOCK, 5.0, 11.0), f"the unlock from the device with the lid still closed stands: {h.all(LID_LOCK, 5.0, 11.0)}")
    verdict(len(again) == 1 and 12.9 <= again[0] <= 14.0, f"opened and closed once more: locked again: {again}")


def run_lidmonitor(out):
    print("== lidmonitor: the lid closes with a monitor working: nothing locked", flush=True)
    d, l = files(out, "lidmonitor", "real\nbuiltin\n", "0")
    h = Host(out, "lidmonitor", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "lidmonitor-c1", 7, ["desktop"], start=1.0)
    h.at(3.0); write(d, "real\nbuiltin asleep\nlid closed\n")
    c.join(); h.at(9.0); h.stop()
    verdict(not h.all(LID_LOCK) and not h.all(DRY_LOCK), f"macOS's own behaviour: no lock: {h.all(LID_LOCK)} {h.all(DRY_LOCK)}")


LID_KEEP = r"^Lid: the lid closed and no real screen works while a device is shown this Mac; making Sill's display now"
LID_WAITS = r"^Headless display: no real screen(; looking again|, and the screens are asleep)"


def run_lidfreeze(out):
    print("== lidfreeze: the plain Desktop, the lid closes, the screens said asleep, locked: Sill's display at once", flush=True)
    d, l = files(out, "lidfreeze", "builtin\n", "0")
    h = Host(out, "lidfreeze", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "lidfreeze-c1", 9, ["desktop"], start=1.0)
    h.at(3.0); write(d, "builtin asleep\nlid closed\nscreens asleep\n")
    h.at(3.2); write(l, "1")
    c.join(); h.at(11.0); h.stop()
    keep, made = h.all(LID_KEEP, 2.5), h.all(TEST_LINE, 2.5)
    verdict(len(keep) == 1 and 3.0 <= keep[0] <= 3.6, f"the closing makes Sill's display at once, once: {keep}")
    verdict(len(made) == 1 and made[0] <= 3.7, f"made (said) within 0.7 s of the closing: {made}")
    verdict(not h.all(LID_WAITS, 2.5), f"no settle and no wait for a wake: {h.all(LID_WAITS, 2.5)}")


def run_lidalone(out):
    print("== lidalone: the lid closes with no device connected: nothing made", flush=True)
    d, l = files(out, "lidalone", "builtin\n", "0")
    h = Host(out, "lidalone", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    h.at(2.0); write(d, "builtin asleep\nlid closed\nscreens asleep\n")
    h.at(5.0); h.stop()
    verdict(not h.all(LID_KEEP) and not h.all(TEST_LINE), f"nothing made or held: {h.all(LID_KEEP)} {h.all(TEST_LINE)}")


# Phase 2a (virtual-desktop-2a, 2026-11-18): the display sized to the device that asked, its rate held, the guard for #380.
TEST_LINE = r"\(TEST ONLY: none made, SILL_TEST_HEADLESS\)"
GUARD_HELD = r"^Headless display: no real screen, but Sill stopped while making its displays 2 runs in a row"


def streaming_fps(h, after=0.0):
    """Each 'Streaming a synthetic test pattern … at W×H, N fps' line's rate, from `after` on."""
    rx = re.compile(r"^Streaming a synthetic test pattern.* at \d+×\d+, (\d+) fps")
    return [int(m.group(1)) for t, l in list(h.lines) if t - h.start >= after and (m := rx.search(l))]


def run_size(out):
    print("== size: a screenless Mac, locked (#298); an iPad mini's viewport at 30 Hz, then an iPhone at 60 joins", flush=True)
    d, l = files(out, "size", STANDIN, "1")
    h = Host(out, "size", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    ipad = '{"width":1133,"height":744,"fps":30}'
    iphone = '{"width":852,"height":393,"fps":60}'
    c1 = client(h, out, "size-c1", 16, ["desktop", "--hello=0.6.3", "--device=iPad mini", f"--raw9={ipad}@0.2"], start=1.0)
    c2 = client(h, out, "size-c2", 8, ["desktop", "--hello=0.6.3", "--device=iPhone", f"--raw9={iphone}@0.2"], start=8.0)
    c1.join(); c2.join(); h.at(19.0); h.stop()
    created = h.first(CREATED)
    verdict(created[1] is not None and created[1].startswith("Headless display: created 1218×800 pt @2× at 120 Hz ")
            and re.search(TEST_LINE + r" for iPad mini, its screen\.$", created[1]) is not None,
            f"made at the asking iPad mini's size, grown to 800, at 120 Hz whatever it asks: {created[1]!r}")
    rates = streaming_fps(h, created[0] or 99)
    # The iPhone here picks the Desktop as it joins, before it says its size: a start more at the rate there is.
    changes = [r for i, r in enumerate(rates) if i == 0 or r != rates[i - 1]]
    verdict(changes == [30, 60, 30], f"the Desktop at the iPad's 30, at 60 while the iPhone is there: {rates}")
    verdict(not h.all(RAISED), "the display's rate never changed")
    verdict(len(h.all(CREATED)) == 1, f"one display for both: {h.all(CREATED)}")


def run_screen60(out):
    print("== screen60: a screenless Mac; an iPad mini that says its 60 Hz screen, then a 120 Hz iPhone in Low Power Mode", flush=True)
    d, l = files(out, "screen60", STANDIN, "0")
    h = Host(out, "screen60", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    ipad = '{"width":1133,"height":744,"fps":60,"screen":{"pixelWidth":1488,"pixelHeight":2266,"scale":2,"phone":false,"hz":60}}'
    iphone = '{"width":852,"height":393,"fps":60,"screen":{"pixelWidth":1179,"pixelHeight":2556,"scale":3,"phone":true,"hz":120}}'
    c1 = client(h, out, "screen60-c1", 14, ["desktop", "--hello=0.8.0", "--device=iPad mini", f"--raw9={ipad}@0.2"], start=1.0)
    c2 = client(h, out, "screen60-c2", 5, ["desktop", "--hello=0.8.0", "--device=iPhone", f"--raw9={iphone}@0.2"], start=8.0)
    c1.join(); c2.join(); h.at(16.0); h.stop()
    created = h.first(CREATED)[1]
    verdict(created is not None and created.startswith("Headless display: created 1218×800 pt @2× at 60 Hz "), f"made at its screen's 60 Hz: {created!r}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(RAISED), "one display, its rate never changed")


def vp9(w, h, room=None, factor=None, screen=None, fps=60):
    d = {"width": w, "height": h, "fps": fps}
    if room is not None: d["room"] = {"width": room[0], "height": room[1]}
    if screen is not None: d["screen"] = screen
    if factor is not None: d["desktopSpace"] = factor
    return json.dumps(d, separators=(",", ":"))

def run_fit(out):
    print("== fit: no screen, Sill's only display fits the device in use by lasting identity, live, never removed", flush=True)
    d, l = files(out, "fit", STANDIN, "0")
    h = Host(out, "fit", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    iphone_screen = {"pixelWidth": 1179, "pixelHeight": 2556, "scale": 3, "phone": True, "hz": 120}
    ipad_screen = {"pixelWidth": 2064, "pixelHeight": 2752, "scale": 2, "phone": False, "hz": 120}
    iphone = vp9(393, 793, room=(393, 793), screen=iphone_screen)
    ipad_land = vp9(1376, 1032, room=(1376, 1032), factor="more", screen=ipad_screen)
    ipad_up = vp9(1032, 1376, room=(1032, 1376), factor="more", screen=ipad_screen)
    duo_open = vp9(951, 669, room=(951, 669))
    duo_fold = vp9(669, 951, room=(669, 951))
    cs = []
    cs.append(client(h, out, "fit-c1-iphone", 3, ["desktop", "--hello=0.8.0", "--device=iPhone (iPhone19,4)", f"--raw9={iphone}@0.1"], start=1.0))
    cs.append(client(h, out, "fit-c2-ipad", 6, ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)",
                                                 f"--raw9={ipad_land}@0.1", f"--raw9={ipad_up}@3.0"], start=5.0))
    cs.append(client(h, out, "fit-c3-ipad-back", 2, ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)", f"--raw9={ipad_up}@0.1"], start=12.0))
    cs.append(client(h, out, "fit-c4-iphone-here", 2.5, ["none", "--no-select", "--hello=0.8.0", "--device=iPhone (iPhone19,4)",
                                                          f"--raw9={iphone}@0.1"], start=12.5))
    cs.append(client(h, out, "fit-c5-ipad-again", 3, ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)", f"--raw9={ipad_up}@0.1"], start=16.0))
    cs.append(client(h, out, "fit-c6-duo", 6, ["desktop", "--hello=0.8.0", "--device=iPhone Duo",
                                                f"--raw9={duo_open}@0.1", f"--raw9={duo_fold}@3.0"], start=21.0))
    for c in cs: c.join()
    h.at(29.0); h.stop()
    created = h.all(CREATED)
    verdict(len(created) == 1, f"one display, never made again: {created}")
    verdict(not h.all(REMOVED), f"never removed to resize: {h.all(REMOVED)}")
    first = h.first(CREATED)[1]
    verdict(first is not None and "created 589×1189 pt @2×" in first and "for iPhone (iPhone19,4), its screen" in first,
            f"made for the first device, the iPhone's pixel-for-pixel size: {first!r}")
    follows = [(t, l) for t, l in list(h.lines) if "Headless display:" in l and "followed in place" in l]
    def followed(lo, hi, needle):
        return [(round(t - h.start, 2), l) for t, l in follows if lo <= t - h.start < hi and needle in l]
    took = followed(5.0, 7.0, "1720×1290 pt @2×")
    verdict(len(took) == 1 and "iPad (iPad16,6) shows it now" in took[0][1],
            f"the iPad took over from the iPhone: 1720×1290 pt More Space ({[(t - h.start, l) for t, l in follows]})")
    turn = followed(8.0, 11.0, "1290×1720 pt @2×")
    verdict(len(turn) == 1 and "iPad (iPad16,6) turned" in turn[0][1],
            "the iPad turned: 1290×1720 pt upright after the settle")
    verdict(not followed(11.2, 20.9, ""), f"reconnect and a merely connected iPhone change nothing: {[(t - h.start, l) for t, l in follows if 11.2 <= t - h.start < 20.9]}")
    dtook = followed(21.0, 24.5, "1137×800 pt @2×")
    verdict(len(dtook) == 1 and "iPhone Duo shows it now" in dtook[0][1], "the Duo took over: 1137×800 pt")
    dfold = followed(24.0, 27.0, "800×1137 pt @2×")
    verdict(len(dfold) == 1 and "iPhone Duo turned" in dfold[0][1], "the Duo folded: 800×1137 pt after the settle")
    verdict(streaming_fps(h) != [], f"the picture kept streaming: {streaming_fps(h)}")

    print("== fit-refused: a size macOS will not take stays at the size it had, never removed, not asked again", flush=True)
    d2, l2 = files(out, "fitrefused", STANDIN, "0")
    h2 = Host(out, "fitrefused", {"SILL_TEST_HEADLESS": d2, "SILL_TEST_LOCKED_FILE": l2, "SILL_TEST_VD_STEPS": "late"})
    c1 = client(h2, out, "fitrefused-c1", 3, ["desktop", "--hello=0.8.0", "--device=iPhone (iPhone19,4)", f"--raw9={iphone}@0.1"], start=1.0)
    c2 = client(h2, out, "fitrefused-c2", 7, ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)",
                                               f"--raw9={ipad_land}@0.1", f"--raw9={ipad_land}@3.0"], start=5.0)
    c1.join(); c2.join(); h2.at(13.0); h2.stop()
    verdict(len(h2.all(CREATED)) == 1 and not h2.all(REMOVED), f"one display, never removed: created {h2.all(CREATED)}, removed {h2.all(REMOVED)}")
    fallbacks = [l for t, l in h2.lines if "not followed in place" in l and "kept the display" not in l]
    verdict(len(fallbacks) == 1 and "back at 589×1189 pt @2×" in fallbacks[0] and "the next one is made at 1720×1290 pt" in fallbacks[0],
            f"refused More Space: back at the iPhone's size, calm, once ({fallbacks})")
    verdict(len([l for t, l in h2.lines if "followed in place" in l and "not followed in place" not in l and "1720×1290" in l]) == 0,
            "never landed at the refused size")
    falls = h2.all(r"not followed in place")
    restarts = h2.all(STREAMING, after=falls[0] if falls else 0)
    verdict(len(falls) == 1 and restarts == [], f"refused resize kept the working capture, no restart after it: fallback {falls}, later streams {restarts}")
    verdict(streaming_fps(h2) != [], f"the picture kept streaming after the refusal: {streaming_fps(h2)}")


def run_fit_retry(out):
    print("== fitretry: a failed make of Sill's display retries with pauses while the stand-in stays on screen", flush=True)
    iphone_screen = {"pixelWidth": 1179, "pixelHeight": 2556, "scale": 3, "phone": True, "hz": 120}
    iphone = vp9(393, 793, room=(393, 793), screen=iphone_screen)
    FAILED = r"^Headless display: could not create virtual display"
    STREAMING = r"^Streaming a synthetic test pattern"
    # Two makes fail, the third works: the picture stays on macOS's stand-in until the display exists, then moves over.
    d, l = files(out, "fitretry-two", STANDIN, "0")
    h = Host(out, "fitretry-two", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l,
                                   "SILL_TEST_VD_STEPS": "make-fails-2", "SILL_TEST_HEADLESS_RETRY": "0.2,0.3,0.4,0.5,1.0"})
    c = client(h, out, "fitretry-two-c", 8, ["desktop", "--hello=0.8.0", "--device=iPhone (iPhone19,4)", f"--raw9={iphone}@0.1"], start=1.0)
    c.join(); h.at(10.0); h.stop()
    fails = h.all(FAILED)
    created = h.all(CREATED)
    streams = h.all(STREAMING)
    verdict(len(fails) == 2, f"two makes failed, then it worked: {fails}")
    verdict(len(created) == 1 and not h.all(REMOVED), f"one display made, never removed: created {created}, removed {h.all(REMOVED)}")
    verdict(len(streams) >= 2 and streams[0] < created[0] and len([s for s in streams if s >= created[0]]) >= 1,
            f"the picture stayed on the stand-in and moved over only once the display existed: streams {streams}, created {created}")
    # Always failing: one initial try, four fast retries, then slowly (about once a minute in use). A second device
    # connecting in the middle of a retry does not cancel it or start over: the tries go on, one at a time, and the
    # picture stays on the stand-in throughout.
    d2, l2 = files(out, "fitretry-always", STANDIN, "0")
    h2 = Host(out, "fitretry-always", {"SILL_TEST_HEADLESS": d2, "SILL_TEST_LOCKED_FILE": l2,
                                       "SILL_TEST_VD_STEPS": "make-refused", "SILL_TEST_HEADLESS_RETRY": "0.2,0.3,0.4,0.5,2.5"})
    c1 = client(h2, out, "fitretry-always-c1", 12.0, ["desktop", "--hello=0.8.0", "--device=iPhone (iPhone19,4)", f"--raw9={iphone}@0.1"], start=1.0)
    deadline = time.time() + 6
    while len(h2.all(FAILED)) < 4 and time.time() < deadline:
        time.sleep(0.01)
    c2 = client(h2, out, "fitretry-always-c2", 0.6, ["none", "--no-select", "--hello=0.8.0", "--device=iPhone (iPhone19,4)"], start=0.0)
    c1.join(); c2.join(); h2.at(13.8); h2.stop()
    fails2 = h2.all(FAILED)
    verdict(len(fails2) >= 6, f"the second device connecting did not cancel or reset the retries: failures {fails2}")
    verdict(len(fails2) > 5 and fails2[4] - fails2[3] >= 0.8 and fails2[5] - fails2[4] >= 2.5
            and fails2[5] - fails2[4] > fails2[4] - fails2[3] + 0.8,
            f"fast pauses then the slow one, one at a time: {fails2}")
    verdict(not h2.all(CREATED) and not h2.all(REMOVED), f"never made, never removed: created {h2.all(CREATED)}, removed {h2.all(REMOVED)}")
    streams2 = h2.all(STREAMING)
    verdict(len(streams2) >= 1 and h2.all(r"^Source: the Desktop → nothing", before=12.9) == [],
            f"the picture stayed on the stand-in: streams {streams2}")



DESKTOP_FOLLOW = r"^Desktop: Sill's display is (\d+)×(\d+) pt now; restarting at its size\.$"
SCK_ROLLBACK = r"^Headless display: capture never listed .* pt; returning to the working size\.$"


def run_fitorder(out):
    print("== fitorder: headless resizes wait for ScreenCaptureKit's listing, without disturbing the live capture", flush=True)
    iphone_screen = {"pixelWidth": 1179, "pixelHeight": 2556, "scale": 3, "phone": True, "hz": 120}
    ipad_screen = {"pixelWidth": 2064, "pixelHeight": 2752, "scale": 2, "phone": False, "hz": 120}
    iphone = vp9(393, 793, room=(393, 793), screen=iphone_screen)
    ipad_land = vp9(1376, 1032, room=(1376, 1032), factor="more", screen=ipad_screen)

    def setup(label):
        d, l = files(out, label, STANDIN, "0")
        lp = os.path.join(out, label + ".listing")
        write(lp, "1")
        h = Host(out, label, {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l,
                              "SILL_TEST_HEADLESS_LISTING": lp})
        return h, l, lp

    def iphone_args(extra=()):
        return ["desktop", "--hello=0.8.0", "--device=iPhone (iPhone19,4)", f"--raw9={iphone}@0.1", *extra]

    def ipad_args(extra=()):
        return ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)", f"--raw9={ipad_land}@0.1", *extra]

    def wait_follow(h, after, size, limit):
        return h.wait_for(r"^Headless display: .*followed in place in \d+ ms: " + size + r" pt @2×", after, limit)

    # A fresh Desktop ask during an already live capture: the old picture keeps streaming until the resized display
    # is listed; only then does the Desktop restart once at its size. Nothing is removed.
    print("  fresh: an iPad asks for the Desktop while the iPhone's capture is already live; listing withheld", flush=True)
    h, l, lp = setup("fitorder-fresh")
    c1 = client(h, out, "fitorder-fresh-c1", 16, iphone_args(), start=1.0)
    first_made = h.wait_for(CREATED, 1.0, 7.0)
    first_live = h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-fresh-c2", 10, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    h.at((follow if follow is not None else 11.0) + 1.0)
    avail = h.now(); write(lp, "1")
    restarted = h.wait_for(DESKTOP_FOLLOW, avail - 0.05, avail + 5.0)
    after = h.wait_for(STREAMING, (restarted or avail) - 0.05, avail + 6.0)
    c1.join(); c2.join(); h.at(18.0); h.stop()
    verdict(first_made is not None and first_live is not None, f"the iPhone's Desktop was live before the ask: created {first_made}, streaming {first_live}")
    verdict(follow is not None, f"the iPad's resize followed in place while the listing was withheld: {follow}")
    verdict(not h.all(STREAMING, 7.5, avail - 0.05) and not h.all(DESKTOP_FOLLOW, 7.5, avail - 0.05),
            f"no capture restart since the iPad's ask before the resized display was listed: streams {h.all(STREAMING, 7.5, avail)}, followers {h.all(DESKTOP_FOLLOW, 7.5, avail)}")
    verdict(restarted is not None and "1720×1290" in (h.first(DESKTOP_FOLLOW, avail - 0.05)[1] or ""),
            f"listing available: the Desktop restarts at the listed size: {h.all(DESKTOP_FOLLOW)}")
    verdict(after is not None and len(h.all(STREAMING, avail - 0.05)) == 1,
            f"one restart, after the listing: streaming {h.all(STREAMING, avail - 0.05)}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, never removed: created {h.all(CREATED)}, removed {h.all(REMOVED)}")

    # Quick iPad / phone switches while the listing is withheld: the last device and size win; no intermediate or
    # duplicate restart, only one at the final listed size.
    print("  quick: iPad, then iPhone, then iPad again while the listing is withheld; the final size wins", flush=True)
    h, l, lp = setup("fitorder-quick")
    c1 = client(h, out, "fitorder-quick-c1", 20, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-quick-c2", 14, ipad_args(), start=7.5)
    f1 = wait_follow(h, 7.5, "1720×1290", 12.5)
    t3 = h.now() + 0.2
    c3 = client(h, out, "fitorder-quick-c3", 9, iphone_args(), start=t3)
    f2 = wait_follow(h, t3, "589×1189", t3 + 6.0)
    t4 = h.now() + 0.2
    c4 = client(h, out, "fitorder-quick-c4", 7, ipad_args(), start=t4)
    f3 = wait_follow(h, t4, "1720×1290", t4 + 6.0)
    h.at((f3 if f3 is not None else 16.0) + 0.3)
    write(lp, "589x1189")   # a late catalog response with the phone's size, not the current iPad mode
    h.at(h.now() + 2.3)    # at least one ordinary poll can see the stale response
    avail = h.now(); write(lp, "1")
    restart = h.wait_for(DESKTOP_FOLLOW, avail - 0.05, avail + 5.0)
    after = h.wait_for(STREAMING, (restart or avail) - 0.05, avail + 6.0)
    c1.join(); c2.join(); c3.join(); c4.join(); h.at(22.0); h.stop()
    verdict(f1 is not None and f2 is not None and f3 is not None,
            f"all three quick switches followed in place: iPad {f1}, iPhone {f2}, iPad {f3}")
    verdict(not h.all(STREAMING, 7.5, avail - 0.05) and not h.all(DESKTOP_FOLLOW, 7.5, avail - 0.05),
            f"no capture restart since the first switch before the listing: streams {h.all(STREAMING, 7.5, avail)}, followers {h.all(DESKTOP_FOLLOW, 7.5, avail)}")
    verdict(restart is not None and len(h.all(DESKTOP_FOLLOW, avail - 0.05)) == 1 and "1720×1290" in (h.first(DESKTOP_FOLLOW, avail - 0.05)[1] or ""),
            f"only the final size restarts, once, after listing: {h.all(DESKTOP_FOLLOW)}")
    verdict(after is not None and len(h.all(STREAMING, avail - 0.05)) == 1,
            f"one capture restart at the final size: {h.all(STREAMING, avail - 0.05)}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, never removed: created {h.all(CREATED)}, removed {h.all(REMOVED)}")

    # A source pick to nothing during a withheld listing: the pending capture move does not select the Desktop
    # behind the pick; picking the Desktop again later starts the capture once at the listed size.
    print("  pick: a pick of nothing while the resized display's listing is withheld, then the Desktop picked again", flush=True)
    h, l, lp = setup("fitorder-pick")
    c1 = client(h, out, "fitorder-pick-c1", 19, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-pick-c2", 13, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    t_none = h.now() + 0.2
    c3 = client(h, out, "fitorder-pick-c3", 3, ["none", "--no-select", "--pick=none@0.1"], start=t_none)
    none_line = h.wait_for(r"^Source: the Desktop → nothing:", t_none, t_none + 3.0)
    h.at(t_none + 1.2)
    none_at = h.now(); write(lp, "1")
    h.at(none_at + 3.0)
    t_back = h.now() + 0.2
    c4 = client(h, out, "fitorder-pick-c4", 6, ["none", "--no-select", "--hello=0.8.0", "--device=iPad (iPad16,6)",
                                                f"--raw9={ipad_land}@0.05", "--pick=desktop@0.1"], start=t_back)
    back_stream = h.wait_for(STREAMING, t_back, t_back + 6.0)
    c1.join(); c2.join(); c3.join(); c4.join(); h.at(max(21.0, (back_stream or t_back) + 2.0)); h.stop()
    verdict(follow is not None and none_line is not None, f"resize followed {follow}, then the source picked nothing at {none_line}")
    verdict(not h.all(STREAMING, 7.5, t_back) and not h.all(DESKTOP_FOLLOW, 7.5, t_back),
            f"nothing selected or restarted from the ask until the Desktop was picked again: streams {h.all(STREAMING, 7.5, t_back)}, followers {h.all(DESKTOP_FOLLOW, 7.5, t_back)}")
    verdict(back_stream is not None and len(h.all(STREAMING, t_back)) == 1,
            f"the Desktop picked again streams once at the listed size: {h.all(STREAMING, t_back)}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, never removed: created {h.all(CREATED)}, removed {h.all(REMOVED)}")

    # A disconnect during a withheld listing: with no devices left the pending capture move must not start the
    # Desktop; reconnecting later starts it once at the listed size.
    print("  disconnect: every device leaves while the resized display's listing is withheld, then reconnects", flush=True)
    h, l, lp = setup("fitorder-disconnect")
    c1 = client(h, out, "fitorder-disconnect-c1", 10.5, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-disconnect-c2", 4.0, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    c1.join(); c2.join()
    h.at(12.5)
    leaves = h.all(r"^Client left")
    last_leave = max(leaves) if leaves else 12.0
    write(lp, "1")
    h.at(16.0)
    t_back = h.now() + 0.2
    c3 = client(h, out, "fitorder-disconnect-c3", 6, ipad_args(), start=t_back)
    back_stream = h.wait_for(STREAMING, t_back, t_back + 6.0)
    c3.join(); h.at(max(20.0, (back_stream or t_back) + 2.0)); h.stop()
    verdict(follow is not None and len(leaves) >= 2, f"both clients left during the withheld listing: follow {follow}, leaves {leaves}")
    verdict(not h.all(STREAMING, 7.5, t_back) and not h.all(DESKTOP_FOLLOW, 7.5, t_back),
            f"no capture started while the listing was withheld or with nobody connected: streams {h.all(STREAMING, 7.5, t_back)}, followers {h.all(DESKTOP_FOLLOW, 7.5, t_back)}")
    verdict(back_stream is not None and len(h.all(STREAMING, t_back)) == 1,
            f"reconnecting starts one capture at the listed size: {h.all(STREAMING, t_back)}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, kept through the disconnect: created {h.all(CREATED)}, removed {h.all(REMOVED)}")

    # Lock during the pending listing: no capture move while locked even after the listing arrives; on unlock the
    # Desktop resumes once at the listed size, keeping the display.
    print("  lock: the Mac locks while the resized display's listing is withheld, the listing arrives locked, then unlocks", flush=True)
    h, l, lp = setup("fitorder-lock")
    c1 = client(h, out, "fitorder-lock-c1", 21, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-lock-c2", 15, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    h.at((follow if follow is not None else 11.0) + 0.2)
    lock_at = h.now(); write(l, "1")
    locked = h.wait_for(r"^Locked: this Mac's screen is locked", lock_at, lock_at + 3.0)
    h.at((locked or lock_at) + 0.4)
    write(lp, "1")
    h.at((locked or lock_at) + 3.0)
    unlock_at = h.now(); write(l, "0")
    resumed = h.wait_for(STREAMING, unlock_at, unlock_at + 6.0)
    c1.join(); c2.join(); h.at(max(21.0, (resumed or unlock_at) + 2.0)); h.stop()
    verdict(follow is not None and locked is not None, f"resize followed {follow}, then the Mac locked at {locked}")
    verdict(not h.all(STREAMING, 7.5, unlock_at) and not h.all(DESKTOP_FOLLOW, 7.5, unlock_at),
            f"nothing restarted or moved to the listed display from the ask until unlock: streams {h.all(STREAMING, 7.5, unlock_at)}, followers {h.all(DESKTOP_FOLLOW, 7.5, unlock_at)}")
    verdict(resumed is not None and len(h.all(STREAMING, unlock_at)) == 1,
            f"unlocking resumes the Desktop once at the listed size: {h.all(STREAMING, unlock_at)}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, never removed: created {h.all(CREATED)}, removed {h.all(REMOVED)}")

    print("  lock-never: locking must not spend the catalog wait for a mode that is still unlisted on return", flush=True)
    h, l, lp = setup("fitorder-lock-never")
    c1 = client(h, out, "fitorder-lock-never-c1", 34, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-lock-never-c2", 29, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    h.at((follow if follow is not None else 11.0) + 0.3)
    lock_at = h.now(); write(l, "1")
    locked = h.wait_for(r"^Locked: this Mac's screen is locked", lock_at, lock_at + 3)
    h.at((locked or lock_at) + 1.0)
    unlock_at = h.now(); write(l, "0")
    rollback = h.wait_for(SCK_ROLLBACK, unlock_at, unlock_at + 21)
    c1.join(); c2.join(); h.stop()
    verdict(follow is not None and locked is not None and rollback is not None,
            f"after a lock with the new mode unlisted, unlocking still permits rollback: follow {follow}, lock {locked}, rollback {rollback}")
    verdict(not h.all(SCK_ROLLBACK, 0, unlock_at) and not h.all(DESKTOP_FOLLOW, lock_at),
            f"no rollback while locked and no restart to the unlisted mode: {h.all(SCK_ROLLBACK)}, {h.all(DESKTOP_FOLLOW)}")

    # WindowServer can take Sill's display away altogether (for example, this session goes off
    # console). Interrupt a slow mode operation with that lifecycle, then try another size on return.
    print("  role: the display goes while a mode operation is pending, then the replacement can still resize", flush=True)
    d, l = files(out, "fitorder-role", STANDIN, "0")
    h = Host(out, "fitorder-role", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_VD_STEPS": "late"})
    c1 = client(h, out, "fitorder-role-c1", 21, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 7.0)
    c2 = client(h, out, "fitorder-role-c2", 16, ipad_args(), start=7.0)
    h.at(7.8); write(l, "2")
    gone = h.wait_for(OFF_CONSOLE_REMOVED, 7.8, 11.5)
    back_at = h.now() + 0.2
    h.at(back_at); write(l, "0")
    made_again = h.wait_for(CREATED, back_at, back_at + 5)
    live_again = h.wait_for(STREAMING, made_again or back_at, back_at + 6)
    phone_at = h.now() + 0.2
    c3 = client(h, out, "fitorder-role-c3", 7, iphone_args(), start=phone_at)
    tried_again = h.wait_for(r"^Headless display: .*not followed in place.*next one is made at 589×1189 pt", phone_at, phone_at + 6)
    c1.join(); c2.join(); c3.join(); h.stop()
    verdict(gone is not None and len(h.all(OFF_CONSOLE_REMOVED)) == 1, f"only the off-console transition removed the said display: {gone}")
    verdict(made_again is not None and live_again is not None, f"back on the console, the Desktop resumed on a new display: {made_again}, {live_again}")
    verdict(tried_again is not None, f"the replacement was not left busy; the phone's resize reached the mode operation again: {tried_again}")

    # The listing withheld for 10 s and then available: below the 15 s timeout the old capture keeps streaming, then
    # the Desktop restarts once at the listed size; there is no rollback.
    print("  listing10: the resized display's listing is withheld for 10 s, then arrives before the 15 s timeout", flush=True)
    h, l, lp = setup("fitorder-listing10")
    c1 = client(h, out, "fitorder-listing10-c1", 25, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-listing10-c2", 23, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    h.at((follow if follow is not None else 11.0) + 10.25)
    avail = h.now(); write(lp, "1")
    restart = h.wait_for(DESKTOP_FOLLOW, avail - 0.05, avail + 5.0)
    after = h.wait_for(STREAMING, (restart or avail) - 0.05, avail + 6.0)
    c1.join(); c2.join(); h.at(max(25.0, avail + 5.0)); h.stop()
    verdict(follow is not None, f"resize followed while listing withheld: {follow}")
    verdict(not h.all(STREAMING, 7.5, avail - 0.05) and not h.all(DESKTOP_FOLLOW, 7.5, avail - 0.05),
            f"no restart from the ask during the 10 s wait: streams {h.all(STREAMING, 7.5, avail)}, followers {h.all(DESKTOP_FOLLOW, 7.5, avail)}")
    verdict(restart is not None and "1720×1290" in (h.first(DESKTOP_FOLLOW, avail - 0.05)[1] or ""), f"the late listing restarts the Desktop at its size: {h.all(DESKTOP_FOLLOW)}")
    verdict(after is not None and len(h.all(STREAMING, avail - 0.05)) == 1,
            f"one restart after the late listing: {h.all(STREAMING, avail - 0.05)}")
    verdict(not h.all(SCK_ROLLBACK), f"the listing came before the timeout: no rollback: {h.all(SCK_ROLLBACK)}")
    try:
        with open(os.path.join(out, "fitorder-listing10-c1.client.log")) as log:
            seconds_with_frames = [float(t) for t, frames in re.findall(r"^t=\s*([0-9.]+)s frames=\s*(\d+)", log.read(), re.M) if int(frames)]
    except FileNotFoundError:
        seconds_with_frames = []
    verdict(any(9 <= t <= 14 for t in seconds_with_frames),
            f"the first client still received frames during the delayed listing: {seconds_with_frames}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, never removed: created {h.all(CREATED)}, removed {h.all(REMOVED)}")

    # The listing is never available: after 15 s the display returns to the working size in place and the old capture
    # keeps streaming; the display is never removed and nothing restarts.
    print("  never: the resized display is never listed; after 15 s it returns to the working size in place", flush=True)
    h, l, lp = setup("fitorder-never")
    c1 = client(h, out, "fitorder-never-c1", 25, iphone_args(), start=1.0)
    h.wait_for(STREAMING, 1.0, 8.0)
    h.at(7.0); write(lp, "0")
    c2 = client(h, out, "fitorder-never-c2", 21, ipad_args(), start=7.5)
    follow = wait_follow(h, 7.5, "1720×1290", 12.5)
    f_at = follow if follow is not None else 11.0
    rollback = h.wait_for(SCK_ROLLBACK, f_at + 10.0, f_at + 20.0)
    landed = h.wait_for(r"^Headless display: in place .*; at 589×1189 @2× at \+\d+ ms", rollback or 24.0, h.now() + 3)
    if landed is not None:
        write(lp, "1")   # the catalog now sees the restored mode; it needs no restart
    c1.join(); c2.join(); h.at(max(24.0, (landed or rollback or 24.0) + 2.5)); h.stop()
    verdict(follow is not None, f"resize followed while listing withheld: {follow}")
    verdict(landed is not None and rollback is not None and follow is not None and 14.0 <= rollback - follow <= 17.5,
            f"after 15 s unlisted, the display reads the working size again: rollback {rollback}, landed {landed} (follow {follow})")
    verdict(len(h.all(SCK_ROLLBACK)) == 1, f"one rollback line: {h.all(SCK_ROLLBACK)}")
    verdict(not h.all(STREAMING, 7.5, (rollback if rollback is not None else 24.0) + 2.0) and not h.all(DESKTOP_FOLLOW, 7.5),
            f"the old capture keeps streaming, nothing restarts: streams {h.all(STREAMING, 7.5)}, followers {h.all(DESKTOP_FOLLOW, 7.5)}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, never removed: created {h.all(CREATED)}, removed {h.all(REMOVED)}")


def run_lockedkeys(out):
    print("== lockkeys: paired keyboard on a locked screen while the headless live mode differs from the capture", flush=True)
    d, l = files(out, "lockkeys", STANDIN, "0")
    lp = os.path.join(out, "lockkeys.listing"); write(lp, "1")
    remote = os.path.join(out, "lockkeys.remote"); os.makedirs(remote, exist_ok=True); os.chmod(remote, 0o700)
    h = Host(out, "lockkeys", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HEADLESS_LISTING": lp,
                                "SILL_TEST_INPUT_LOG": "1", "SILL_TEST_REMOTE_DIR": remote, "SILL_TEST_REQUIRE_PAIRING": "0"},
             args=["--pairing"])
    link = h.wait_for(r"sill://pair", 0.0, 6.0)
    _, line = h.first(r"sill://pair")
    m = re.search(r"(sill://pair\S+)", line or "")
    idp = os.path.join(out, "lockkeys.idP")
    if link is None or not m:
        h.stop(); verdict(False, "the pairing host printed no sill://pair link"); return
    pair = subprocess.run([sys.executable, "-I", CLIENT, h.port, "2", "none", f"--pair-url={m.group(1)}", f"--identity={idp}"],
                          capture_output=True, text=True, timeout=30, env={**os.environ, **BASE_ENV})
    open(os.path.join(out, "lockkeys-pair.client.log"), "w").write(pair.stdout + pair.stderr)
    finish = h.now() + 20.0
    def secs(): return max(1.0, finish - h.now())
    def text(s, at): return "--input=" + json.dumps({"text": {"_0": s}}, ensure_ascii=False) + f"@{at}"
    def key(usage, down, at):
        return "--input=" + json.dumps({"key": {"hidUsage": usage, "down": down, "modifiers": 0}}) + f"@{at}"
    ipad_screen = {"pixelWidth": 2064, "pixelHeight": 2752, "scale": 2, "phone": False, "hz": 120}
    land = vp9(1376, 1032, room=(1376, 1032), factor="more", screen=ipad_screen)
    up = vp9(1032, 1376, room=(1032, 1376), factor="more", screen=ipad_screen)
    s_start = h.now() + 0.2
    setup = client(h, out, "lockkeys-setup", secs(), ["desktop", "--tls", f"--identity={idp}", "--hello=0.8.0",
                   "--device=iPad (iPad16,6)", f"--raw9={land}@0.1"], start=s_start)
    made = h.wait_for(CREATED, s_start, s_start + 8.0)
    stream = h.wait_for(STREAMING, s_start, s_start + 9.0)
    verdict(made is not None and stream is not None and "1720×1290" in (h.first(CREATED, s_start)[1] or ""),
            f"the paired iPad's headless display is made and streaming at its landscape size: {h.first(CREATED, s_start)[1]!r}")
    lock_at = h.now() + 0.2; h.at(lock_at); write(l, "1")
    locked1 = h.wait_for(r"^Locked: this Mac's screen is locked", lock_at, lock_at + 5.0)
    c_start = h.now() + 0.2
    control = client(h, out, "lockkeys-agreed", 2.0, ["none", "--no-select", "--tls", f"--identity={idp}",
                      key(0x04, True, 0.3), key(0x04, False, 0.5)], start=c_start)
    control.join()
    ctrl_down = h.all(r"^Test input: key \d+ down", c_start, c_start + 2.6)
    ctrl_up = h.all(r"^Test input: key \d+ up", c_start, c_start + 2.6)
    verdict(locked1 is not None and bool(ctrl_down) and bool(ctrl_up),
            f"agreed size, locked, paired: the keyboard goes through LockPolicy (down {ctrl_down}, up {ctrl_up})")
    unlock_at = h.now() + 0.2; h.at(unlock_at); write(l, "0")
    unlocked = h.wait_for(r"^Unlocked:", unlock_at, unlock_at + 6.0)
    write(lp, "0")
    r_start = h.now() + 0.2
    resize = client(h, out, "lockkeys-resize", secs(), ["desktop", "--tls", f"--identity={idp}", "--hello=0.8.0",
                     "--device=iPad (iPad16,6)", f"--raw9={up}@0.1"], start=r_start)
    follow = h.wait_for(r"^Headless display: .*followed in place in \d+ ms: 1290×1720 pt @2×", r_start, r_start + 7.0)
    verdict(unlocked is not None and follow is not None,
            f"unlocked, the iPad turned the display in place while listing was withheld: unlocked {unlocked}, follow {follow}")
    late_streams = h.all(STREAMING, (stream or 0) + 0.2)
    verdict(follow is not None and late_streams == [],
            f"the capture still streams the old geometry while the live display is upright: streams {late_streams}")
    lock2_at = h.now() + 0.2; h.at(lock2_at); write(l, "1")
    locked2 = h.wait_for(r"^Locked: this Mac's screen is locked", lock2_at, lock2_at + 5.0)
    p_start = h.now() + 0.2
    text_value, password = "sillprobe", "fictive"
    usages = [4 + ord(ch) - ord("a") for ch in password]
    pargs = ["none", "--no-select", "--tls", f"--identity={idp}", text(text_value, 0.5),
             key(0x28, True, 2.0), key(0x28, False, 2.2)]
    for i, u in enumerate(usages):
        pargs.append(key(u, True, 3.8 + 0.08 * i)); pargs.append(key(u, False, 3.84 + 0.08 * i))
    paired = client(h, out, "lockkeys-paired", 5.8, pargs, start=p_start)
    paired.join()
    # The injector logs native events, not incoming wire messages. A text message may post
    # a row per character, and physical key downs can report their corresponding glyph too.
    t_text, _ = h.first(r'^Test input: typing "s', p_start)
    probe = ""
    if t_text is not None:
        for at, line in h.lines:
            m = re.match(r"^Test input: typing (.+)$", line)
            if t_text <= at - h.start < t_text + 0.5 and m:
                probe += json.loads(m.group(1))
    def codes(direction, after, before):
        return [int(m.group(1)) for at, line in h.lines
                if after <= at - h.start < before
                and (m := re.match(rf"^Test input: key (\d+) {direction} \(", line))]
    t_text = t_text if t_text is not None else 1e9
    key_downs = codes("down", t_text + 0.6, t_text + 2.4)
    key_ups = codes("up", t_text + 0.6, t_text + 2.6)
    pw_downs = codes("down", t_text + 2.8, p_start + 6.0)
    pw_ups = codes("up", t_text + 2.8, p_start + 6.0)
    expected_pw = [3, 34, 8, 17, 34, 9, 14]  # macOS virtual key codes for the seven HID usages above
    verdict(locked2 is not None and probe == text_value, f"mismatch, locked: the paired session's text goes ({probe!r})")
    verdict(key_downs == [36] and key_ups == [36],
            f"mismatch, locked: the paired session's Return key goes (down {key_downs}, up {key_ups})")
    verdict(pw_downs == expected_pw and pw_ups == expected_pw,
            f"mismatch, locked: the fictitious password goes as {len(usages)} HID key down/up pairs ({pw_downs}, {pw_ups})")
    host_log = "\n".join(l for _, l in h.lines)
    client_log = open(os.path.join(out, "lockkeys-paired.client.log")).read()
    verdict(password not in host_log and password not in client_log,
            "the fictitious password's letters appear nowhere in the emitted host or client logs")
    setup.join(); resize.join(); h.at(finish + 0.3); h.stop()


def run_fitleave(out):
    print("== fitleave: an unlisted resize's rollback stays owed after the requesting iPad leaves, the phone staying", flush=True)
    d, l = files(out, "fitleave", STANDIN, "0")
    lp = os.path.join(out, "fitleave.listing"); write(lp, "1")
    h = Host(out, "fitleave", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HEADLESS_LISTING": lp})
    iphone_screen = {"pixelWidth": 1179, "pixelHeight": 2556, "scale": 3, "phone": True, "hz": 120}
    ipad_screen = {"pixelWidth": 2064, "pixelHeight": 2752, "scale": 2, "phone": False, "hz": 120}
    iphone = vp9(393, 793, room=(393, 793), screen=iphone_screen)
    ipad_land = vp9(1376, 1032, room=(1376, 1032), factor="more", screen=ipad_screen)
    phone_start = h.now() + 0.2
    phone = client(h, out, "fitleave-phone", 25, ["desktop", "--hello=0.8.0", "--device=iPhone (iPhone19,4)", f"--raw9={iphone}@0.1"], start=phone_start)
    made = h.wait_for(CREATED, phone_start, phone_start + 8.0)
    first_stream = h.wait_for(STREAMING, phone_start, phone_start + 9.0)
    write(lp, "0")
    ipad_start = h.now() + 0.2
    ipad = client(h, out, "fitleave-ipad", 8, ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)", f"--raw9={ipad_land}@0.1"], start=ipad_start)
    follow = h.wait_for(r"^Headless display: .*followed in place in \d+ ms: 1720×1290 pt @2×", ipad_start, ipad_start + 6.0)
    ipad.join()
    ipad_left = h.wait_for(r"^Client left", follow or ipad_start, ipad_start + 12.0)
    rollback = h.wait_for(SCK_ROLLBACK, ipad_start, (follow or ipad_start) + 22.0)
    landed = h.wait_for(r"^Headless display: in place .*; at 589×1189 @2× at \+\d+ ms", rollback, rollback + 3.0) if rollback is not None else None
    phone.join(); h.at(h.now() + 0.2); h.stop()
    verdict(made is not None and first_stream is not None, f"the phone made its Desktop and streamed it: created {made}, streaming {first_stream}")
    verdict(follow is not None, f"the iPad's resize landed in place while listing was withheld: {follow}")
    verdict(ipad_left is not None and rollback is not None and rollback > ipad_left,
            f"the requesting iPad left at {ipad_left}; the rollback still ran after it: {rollback}")
    verdict(landed is not None, f"the display returned in place to the working phone size: {landed}")
    verdict(rollback is not None and follow is not None and 14.0 <= rollback - follow <= 17.5,
            f"one bounded 15 s wait from the unlisted resize: follow {follow}, rollback {rollback}")
    verdict(len(h.all(SCK_ROLLBACK)) == 1, f"one rollback line: {h.all(SCK_ROLLBACK)}")
    leaves = h.all(r"^Client left", 0, rollback or 99.0)
    verdict(len(leaves) == 1, f"the phone stayed while the iPad left: {leaves}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED),
            f"one display, kept through the resize, departure and rollback: created {h.all(CREATED)}, removed {h.all(REMOVED)}")
    late_streams = h.all(STREAMING, (first_stream or 0) + 0.2)
    verdict(late_streams == [] and not h.all(DESKTOP_FOLLOW),
            f"the working capture never restarted after the phone's first stream: streams {late_streams}, followers {h.all(DESKTOP_FOLLOW)}")
    try:
        rows = [(float(t), int(n)) for t, n in re.findall(r"^t=\s*([0-9.]+)s frames=\s*(\d+)", open(os.path.join(out, "fitleave-phone.client.log")).read(), re.M)]
    except FileNotFoundError:
        rows = []
    last_live = max([t for t, n in rows if n > 0], default=None)
    verdict(last_live is not None and ipad_left is not None and last_live >= ipad_left - phone_start - 1.5,
            f"the phone still received frames after the iPad left: last frames at {last_live} s in, iPad left at {(ipad_left or 0) - phone_start:.1f} s in")


def run_rateunlisted(out, *, permission=False):
    label = "ratepermission" if permission else "rateunlisted"
    print(f"== {label}: a 60 fps device stays when the 120 fps one leaves while the headless display is unlisted", flush=True)
    d, l = files(out, label, STANDIN, "0")
    lp = os.path.join(out, label + ".listing"); write(lp, "1")
    env = {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HEADLESS_LISTING": lp,
           "SILL_TEST_SOFTWARE_ENCODER": "120"}
    if permission:
        probe = os.path.join(out, label + ".probe")
        write(probe, "34 yes")
        env["SILL_TEST_SCREEN_RECORDING"] = probe
    h = Host(out, label, env)
    ipad_screen = {"pixelWidth": 2064, "pixelHeight": 2752, "scale": 2, "phone": False, "hz": 120}
    phone_screen = {"pixelWidth": 1179, "pixelHeight": 2556, "scale": 3, "phone": True, "hz": 60}
    land = vp9(1376, 1032, room=(1376, 1032), factor="more", screen=ipad_screen, fps=120)
    up = vp9(1032, 1376, room=(1032, 1376), factor="more", screen=ipad_screen, fps=120)
    phone_vp = vp9(393, 793, room=(393, 793), screen=phone_screen, fps=60)
    a_start = h.now() + 0.2
    a = client(h, out, label + "-ipad", 16, ["desktop", "--hello=0.8.0", "--device=iPad (iPad16,6)",
                 f"--raw9={land}@0.1", f"--raw9={up}@10.0"], start=a_start)
    first = h.wait_for(STREAMING, a_start, a_start + 9.0)
    rates_before = streaming_fps(h, first or 1e9)
    verdict(first is not None and rates_before[:1] == [120], f"the iPad's Desktop streams at 120 fps first: {rates_before}")
    b_start = h.now() + 0.2
    b = client(h, out, label + "-phone", 45 if permission else 20, ["none", "--no-select", "--hello=0.8.0", "--device=iPhone (iPhone19,4)",
                 f"--raw9={phone_vp}@0.1"], start=b_start)
    # The initial capture needs a listed mode. Withhold only the later upright mode.
    h.at(a_start + 8.0)
    write(lp, "0")
    follow = h.wait_for(r"^Headless display: .*followed in place in \d+ ms: 1290×1720 pt @2×", a_start, a_start + 15.0)
    if permission:
        # macOS never lists the upright size. It still lists the previous size, so the rollback
        # lets the geometry wait end without requiring an intervening capture restart.
        write(lp, "1720x1290")
    a.join()
    leaves = h.all(r"^Client left", follow or a_start, 1e9)
    a_left = leaves[0] if leaves else None
    if permission:
        rollback = h.wait_for(SCK_ROLLBACK, a_left or a_start, (follow or a_start) + 22)
        back = h.wait_for(r"^Headless display: in place .*; at 1720×1290 @2× at \+\d+ ms", rollback, rollback + 3) if rollback is not None else None
        answer = h.wait_for(r"^TEST ONLY: Screen Recording probe answered yes", a_start, a_start + 40)
        verdict(back is not None and a_left is not None and a_left < back and answer is not None and back < answer,
                f"rollback ends the size wait after departure and before permission answers: {a_left}, {back}, {answer}")
        restore_at = answer if answer is not None else h.now()
    else:
        h.at((a_left or h.now()) + 2.5)
        restore_at = h.now()
        write(lp, "1")
    restarted = h.wait_for(STREAMING, restore_at, restore_at + 7.0)
    b.join(); h.at(h.now() + 0.2); h.stop()
    verdict(follow is not None, f"the iPad turned the display in place while unlisted: {follow}")
    verdict(a_left is not None and follow is not None and a_left > follow,
            f"the 120 fps iPad left after the unlisted resize landed: follow {follow}, left {a_left}")
    during = h.all(STREAMING, (follow or 1e9) + 0.05, restore_at)
    verdict(during == [], f"while unlisted, the 120 to 60 fps change did not tear the working capture: streams {during}")
    verdict(restarted is not None and len(h.all(STREAMING, restore_at)) == 1,
            f"both waits cleared: one restart applies the change: {h.all(STREAMING, restore_at)}")
    after_rates = streaming_fps(h, restore_at)
    verdict(after_rates == [60], f"the Desktop restarted once at the remaining phone's 60 fps: {after_rates}")


def review_ipad_viewports():
    screen = {"pixelWidth": 2064, "pixelHeight": 2752, "scale": 2, "phone": False, "hz": 60}
    return (vp9(1376, 1032, room=(1376, 1032), factor="more", screen=screen),
            vp9(1032, 1376, room=(1032, 1376), factor="more", screen=screen))


def run_fitreturn(out):
    """An unlisted mode rolls back even in the gap between the last departure and the next arrival."""
    label = "fitreturn"
    d, l = files(out, label, STANDIN, "0")
    listing = os.path.join(out, label + ".listing"); write(listing, "1")
    h = Host(out, label, {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HEADLESS_LISTING": listing})
    try:
        land, up = review_ipad_viewports()
        start = h.now() + 0.2
        a = client(h, out, label + "-before", 11,
                   ["desktop", "--device=iPad (iPad16,6)", f"--raw9={land}@0.1", f"--raw9={up}@7.0"], start=start)
        seated = h.wait_for(r"^Headless display: (?:created |.*followed in place in \d+ ms: )1720×1290 pt", start, start + 6)
        first = h.wait_for(STREAMING, seated or start, start + 7)
        # As on a poll returning yesterday's dimensions, only the old mode is listed.
        write(listing, "1720x1290")
        follow = h.wait_for(r"^Headless display: .*followed in place.*1290×1720 pt", start + 6, start + 12)
        a.join()
        left = h.wait_for(r"^Client left", follow or start, start + 14)
        back = h.wait_for(SCK_ROLLBACK, left or start, (follow or start + 8) + 20)
        b_start = h.now() + 0.1
        b = client(h, out, label + "-return", 7,
                   ["desktop", "--device=iPad (iPad16,6)", f"--raw9={land}@0.1"], start=b_start)
        resumed = h.wait_for(STREAMING, b_start, b_start + 6)
        b.join()
        verdict(seated is not None and first is not None and follow is not None,
                "the first picture at the landscape size and the later unlisted resize both ran")
        verdict(left is not None and back is not None and left < back < b_start and
                14 <= back - (follow or 0) <= 18,
                f"rollback was owed with nobody watching: resize {follow}, left {left}, rollback {back}")
        verdict(resumed is not None and len(h.all(CREATED)) == 1,
                f"the returning iPad streamed again on the same display: {resumed}")
    finally:
        h.stop()


def run_fitinput(out):
    """A catalog with the new size does not authorize a position before the first new picture."""
    label = "fitinput"
    d, l = files(out, label, STANDIN, "0")
    listing = os.path.join(out, label + ".listing"); write(listing, "1")
    h = Host(out, label, {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HEADLESS_LISTING": listing,
                          "SILL_TEST_CAPTURE_STOP": "ok,wait:4", "SILL_TEST_INPUT_LOG": "1"})
    try:
        land, up = review_ipad_viewports()
        start = h.now() + 0.2
        a = client(h, out, label + "-ipad", 23,
                   ["desktop", "--device=iPad (iPad16,6)", f"--raw9={land}@0.1", f"--raw9={up}@7.0"], start=start)
        paused = h.wait_for(r"^Test capture: waiting before the test pattern starts", start + 6, start + 14)
        b_start = h.now() + 0.1
        b = client(h, out, label + "-taps", 9,
                   ["none", "--no-select", "--tap=0.5,0.5@0.8", "--key=4@1.7", "--tap=0.5,0.5@6.0"], start=b_start)
        new = h.wait_for(r"^Test input: Desktop position geometry published", paused or b_start, b_start + 7)
        b.join(); a.join()
        taps = r"^Test input: left mouse down"
        verdict(paused is not None and new is not None and not h.all(taps, b_start, new),
                f"no absolute tap landed before the replacement picture: waiting {paused}, new picture {new}")
        verdict(new is not None and bool(h.all(r"^Test input: key 0 down", b_start, new)),
                "the non-positional key still reached the host during the replacement wait")
        verdict(new is not None and len(h.all(taps, new)) == 1,
                f"a tap landed after the new encoder showed its picture: {h.all(taps, new or 0)}")
    finally:
        h.stop()


def run_fitowner(out, *, background=False):
    """An iPad's admission wait must not keep the watching phone without a picture."""
    label = "fitownerbg" if background else "fitownerleave"
    d, l = files(out, label, STANDIN, "0")
    h = Host(out, label, {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_CAPTURE_STOP": "defer:8"})
    try:
        land, _ = review_ipad_viewports()
        start = h.now() + 0.2
        args = ["desktop", "--device=iPad (iPad16,6)", f"--raw9={land}@0.1"]
        if background: args.append('--raw65={"picture":false}@5.0')
        a = client(h, out, label + "-ipad", 16 if background else 5, args, start=start)
        waiting = h.wait_for(r"^Test capture: earlier starts hold admission", start, start + 6)
        phone = client(h, out, label + "-phone", 16,
                       ["none", "--no-select", "--device=iPhone (iPhone19,4)"], start=h.now() + 0.1)
        gone = h.wait_for(r"takes no picture for now" if background else r"^Client left", waiting or start, start + 8)
        fresh = h.wait_for(STREAMING, gone or start, start + 15)
        phone.join(); a.join()
        text = open(os.path.join(out, label + "-phone.client.log")).read()
        frames = [int(n) for n in re.findall(r"^t=\s*[0-9.]+s frames=\s*(\d+)", text, re.M)]
        verdict(waiting is not None and gone is not None and fresh is not None and fresh > gone and
                any(n > 0 for n in frames), f"the watching phone got a fresh Desktop: wait {waiting}, departure {gone}, picture {fresh}")
        verdict(len(h.all(STREAMING)) == 1, "only one recovery owner started a picture")
    finally:
        h.stop()

def run_nosize(out):
    print("== nosize: a screenless Mac; a client that sends no viewport", flush=True)
    d, l = files(out, "nosize", STANDIN, "0")
    h = Host(out, "nosize", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "nosize-c1", 8, ["desktop"], start=1.0)
    c.join(); h.at(11.0); h.stop()
    created = h.first(CREATED)[1]
    verdict(created == "Headless display: created 1920×1080 pt @2× at 120 Hz (TEST ONLY: none made, SILL_TEST_HEADLESS) at 1920×1080: no device's screen known yet.",
            f"no viewport: #200's 1920×1080, at 120 Hz, said so: {created!r}")


def run_software120(out):
    print("== software120: a late 120 fps viewport on the software encoder", flush=True)
    d, l = files(out, "software120", STANDIN, "0")
    h = Host(out, "software120", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "software120-c1", 10, ["desktop", "--fps=60", "--fps-after=120@6"], start=1.0)
    c.join(); h.stop()
    made_at, created = h.first(CREATED)
    verdict(created is not None and " at 120 Hz " in created and len(h.all(CREATED)) == 1,
            f"one display made at 120 Hz: {created!r}")
    rates = streaming_fps(h, made_at or 99)
    verdict(rates == [60], f"the late 120 fps request did not restart the 60 fps software stream: {rates}")


RAISED = r"^Headless display: (\d+) Hz now \(was (\d+) Hz\), in place in (\d+) ms: "
REFUSED = r"^Headless display: did not take (\d+) Hz in place \(applySettings: answered NO, after \d+ ms\); it stays at (\d+) Hz until a device connects again\."


def run_raise(out):
    print("== raise: come up at 30 Hz, an iPad at 30 on it, an iPhone at 60 joins", flush=True)
    d, l = files(out, "raise", STANDIN, "0")
    h = Host(out, "raise", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_VD_STEPS": "made-30"})
    a = client(h, out, "raise-ipad", 18, ["desktop", "--fps=30", "--panel=1133x744", "--device=iPad mini"], start=1.0)
    b = client(h, out, "raise-iphone", 6, ["none", "--no-select", "--fps=60", "--device=iPhone"], start=7.0)
    a.join(); b.join(); h.stop()
    made_at, created = h.first(CREATED)
    verdict(created is not None and " at 30 Hz " in created and len(h.all(CREATED)) == 1, f"one display, made at 30 Hz: {created!r}")
    at, line = h.first(RAISED)
    m = re.match(RAISED, line or "")
    verdict(m is not None and m.group(1) == "60" and m.group(2) == "30" and 250 <= int(m.group(3)) <= 900 and len(h.all(RAISED)) == 1,
            f"60 Hz in place, once: {line!r}")
    rates = streaming_fps(h, made_at or 99)
    verdict(rates == [30, 60, 30], f"the Desktop at 30, once more at 60, and at the iPad's 30 once the iPhone left: {rates}")
    verdict(len(h.all(r"^Headless display: ")) == len(h.all(CREATED)) + len(h.all(RAISED)) + len(h.all(LOOKING)), "the display stays at 60 Hz: no other line of it")


def run_raiseno(out):
    print("== raiseno: a display that will not change its rate", flush=True)
    d, l = files(out, "raiseno", STANDIN, "0")
    h = Host(out, "raiseno", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_VD_STEPS": "made-30,rate-refused"})
    a = client(h, out, "raiseno-a", 10, ["desktop", "--fps=30", "--fps-after=60@4", "--fps-after=60@6", "--room-after=1100x700@7"], start=1.0)
    a.join()
    b = client(h, out, "raiseno-b", 7, ["desktop", "--fps=60"], start=13.0)
    b.join(); h.stop()
    refused = h.all(REFUSED)
    verdict(len(refused) == 2 and refused[0] < 12.5 < refused[1], f"asked once in each session: {refused}")
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), "the display stays: it is the Mac's only screen")
    rates = streaming_fps(h, 0)
    verdict(bool(rates) and set(rates) == {30}, f"the Desktop at the display's own 30 throughout: {rates}")


def run_guard(out):
    print("== guard: the last two runs ended while making a display (#380): none made by itself", flush=True)
    d, l = files(out, "guard", STANDIN, "1")
    g = os.path.join(out, "guard.dir")
    os.makedirs(g, exist_ok=True)
    write(os.path.join(g, "making-display"), "desktop 2026-11-18T11:06:40Z\n")
    write(os.path.join(g, "display-make-stops"), "1\n")
    h = Host(out, "guard", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_MAKE_GUARD": g})
    c = client(h, out, "guard-c1", 8, ["desktop", "--pick=none@4.0", "--pick=desktop@4.05"], start=1.0)
    c.join(); h.at(11.0); h.stop()
    verdict(h.first(r"^Test guard: .*2 stops in a row: it holds\.$")[0] is not None, "the test's folder taken: two stops, it holds")
    launch = h.first(r"^Sill stopped while making a display last time")[1]
    verdict(launch == "Sill stopped while making a display last time (2 runs in a row: its Desktop display, 2026-11-18T11:06:40Z); "
                      "it makes none by itself until you choose Try Again in Settings › Virtual Display.", f"the launch's line: {launch!r}")
    held = h.all(GUARD_HELD)
    verdict(len(held) == 1, f"the Desktop with no real screen: one line, asked twice: {held}")
    verdict(not h.all(CREATED) and not h.all(LOOKING), f"nothing made, nothing waited for: {h.all(CREATED)} {h.all(LOOKING)}")
    verdict(not os.path.exists(os.path.join(g, "making-display")), "the marker taken at launch")
    stops = open(os.path.join(g, "display-make-stops")).read().strip()
    verdict(stops == "2", f"the count kept: {stops}")


def run_guardok(out):
    print("== guardok: one stop kept and no marker: made as before, inside the marker, and the count back to 0", flush=True)
    d, l = files(out, "guardok", STANDIN, "0")
    g = os.path.join(out, "guardok.dir")
    os.makedirs(g, exist_ok=True)
    for f in ("making-display",):
        try: os.remove(os.path.join(g, f))
        except FileNotFoundError: pass
    write(os.path.join(g, "display-make-stops"), "1\n")
    h = Host(out, "guardok", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_MAKE_GUARD": g})
    c = client(h, out, "guardok-c1", 8, ["desktop"], start=1.0)
    c.join(); h.at(11.0); h.stop()
    verdict(h.first(r"^Test guard: .*1 stop in a row\.$")[0] is not None, "the test's folder taken: one stop, not holding")
    verdict(h.first(r"^Sill stopped while making")[0] is None, "no marker left: no launch line")
    verdict(len(h.all(CREATED)) == 1 and not h.all(GUARD_HELD), f"made as before: {h.all(CREATED)}")
    verdict(not os.path.exists(os.path.join(g, "making-display")), "the marker gone once it was made")
    stops = open(os.path.join(g, "display-make-stops")).read().strip()
    verdict(stops == "0", f"a display that came up resets the count: {stops}")


def run_guardkill(out):
    print("== guardkill: two runs killed a second after their display came up (#380); then one that lived with it", flush=True)
    g = os.path.join(out, "guardkill.dir")
    os.makedirs(g, exist_ok=True)
    for f in ("making-display", "display-make-stops"):
        try: os.remove(os.path.join(g, f))
        except FileNotFoundError: pass

    def stops():
        try: return open(os.path.join(g, "display-make-stops")).read().strip()
        except FileNotFoundError: return "0"

    def life(n, lives):
        """A run whose device asks for the Desktop on a screenless Mac, killed `lives` seconds after its display came up (or 6 s
        after its start when none did): the host, and when that was."""
        d, l = files(out, f"guardkill{n}", STANDIN, "0")
        h = Host(out, f"guardkill{n}", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_MAKE_GUARD": g})
        c = client(h, out, f"guardkill{n}-c1", int(lives) + 8, ["desktop"], start=0.5)
        made = h.wait_for(CREATED, 0.5, 6.0)
        if made is not None: h.at(made + lives)
        os.killpg(h.p.pid, signal.SIGKILL); h.p.wait()       # a crash, as far as the next run can tell
        h.stop(); c.join()
        return h, made

    STOPPED = r"^Sill stopped while making a display last time"
    first, made = life(1, 1.0)
    verdict(made is not None and first.first(STOPPED)[0] is None, f"the first run makes its display: {made}")
    verdict(os.path.exists(os.path.join(g, "making-display")), "killed a second after: its marker is there")
    second, made = life(2, 1.0)
    line = second.first(STOPPED)[1]
    verdict(line is not None and "after 2 runs in a row it makes none by itself" in line and stops() == "1", f"the second counts one stop, and tries: {line!r}")
    verdict(made is not None, f"it makes one: {made}")
    third, made = life(3, 1.0)
    verdict(stops() == "2" and "2 runs in a row" in (third.first(STOPPED)[1] or ""), f"the third counts two: {third.first(STOPPED)[1]!r}")
    verdict(made is None and len(third.all(GUARD_HELD)) == 1, f"and makes none, saying so once: {third.all(CREATED)} {third.all(GUARD_HELD)}")
    write(os.path.join(g, "display-make-stops"), "1\n")       # one stop kept, as the second run had
    fourth, made = life(4, 6.0)
    verdict(made is not None and not os.path.exists(os.path.join(g, "making-display")) and stops() == "0",
            f"killed after six seconds with its display: no marker, the count {stops()}")
    fifth, made = life(5, 0.2)
    verdict(fifth.first(STOPPED)[0] is None and made is not None, f"no stop at the next launch, and a display: {made}")


def run_hang(out):
    print("== hang: the main queue held for 7.5 s soon after the display came up (#380)", flush=True)
    d, l = files(out, "hang", STANDIN, "0")
    h = Host(out, "hang", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_MAIN_STALL": "5 7.5"})
    c = client(h, out, "hang-c1", 14, ["desktop"], start=0.5)
    c.join(); h.at(17.0); h.stop()
    made = h.first(CREATED)[0]
    hung, line = h.first(r"^Watch: Sill's main thread has not answered for ")
    back = h.all(r"^Watch: Sill's main thread answers again")
    verdict(made is not None and made < 4.5, f"the display is there before the hold (at 5 s): {made}")
    verdict(hung is not None and 9.5 <= hung <= 11.8 and " for 5 s " in line, f"said five to six seconds into it: {hung} {line!r}")
    verdict(len(h.all(r"^Watch: Sill's main thread has not answered")) == 1 and len(back) == 1 and 12.3 <= back[0] <= 14.0, f"once, and that it answers again: {back}")


OFF_CONSOLE_REMOVED = r"^Headless display: this session is off the console; removed Sill's display"


def run_offconsole(out):
    print("== offconsole: Sill's display made on a screenless Mac, then another user on the screen, then back", flush=True)
    d, l = files(out, "offconsole", STANDIN, "1")
    h = Host(out, "offconsole", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "offconsole-c1", 22, ["desktop"], start=1.0)
    made = h.wait_for(CREATED, 1.0, 8.0)
    h.at(9.0); write(l, "2")                     # another user on the screen
    h.at(15.0); write(l, "1")                    # back on the console, locked: the stand-in alone still
    c.join(); h.at(25.0); h.stop()
    verdict(made is not None, f"made on the screenless, locked Mac: {made}")
    gone = h.all(OFF_CONSOLE_REMOVED)
    verdict(len(gone) == 1 and 9.0 <= gone[0] <= 10.5, f"off console: removed at once, once: {gone}")
    verdict(not h.all(CREATED, 9.0, 15.0), f"none made off console: {h.all(CREATED, 9.0, 15.0)}")
    back = h.all(CREATED, 15.0)
    verdict(len(back) == 1 and 15.9 <= back[0] <= 18.5, f"back on the console with no screen: made again after the return's settle: {back}")



def run_kept(out):
    print("== kept: Sill's display made, the device leaves: kept with nobody connected; a monitor back: gone 2 s later", flush=True)
    d, l = files(out, "kept", STANDIN, "1")
    h = Host(out, "kept", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l})
    c = client(h, out, "kept-c1", 5, ["desktop"], start=1.0)
    c.join()                                     # the device gone at about 6 s
    h.at(12.0); write(d, ONE)                    # a monitor back, nobody connected
    h.at(17.0); h.stop()
    made = h.all(CREATED)
    verdict(len(made) == 1 and made[0] < 6.0, f"made while the device showed the Desktop: {made}")
    left = h.first(r"^Client left", 5.0)[0]
    verdict(not h.all(REMOVED, 0.0, 12.0), f"kept after the device left ({left} s), nobody connected, no real screen: {h.all(REMOVED, 0.0, 12.0)}")
    gone = h.all(REMOVED)
    verdict(len(gone) == 1 and 13.9 <= gone[0] <= 15.0, f"a monitor back at 12 s with nobody connected: gone two seconds after: {gone}")


SWITCHED_OFF = r"^Headless display: no real screen, but Sill's display for a Mac with no screen is turned off; none made\.$"


def run_switchoff(out):
    print("== switchoff: its switch off (--no-headless-display); a screenless Mac, locked (#298), the Desktop asked twice", flush=True)
    d, l = files(out, "switchoff", STANDIN, "1")
    h = Host(out, "switchoff", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l}, args=["--no-headless-display"])
    c = client(h, out, "switchoff-c1", 8, ["desktop", "--pick=none@4.0", "--pick=desktop@4.05"], start=1.0)
    c.join(); h.at(11.0); h.stop()
    off = h.all(SWITCHED_OFF)
    verdict(len(off) == 1, f"no real screen and the switch off: one line, asked twice: {off}")
    verdict(not h.all(CREATED) and not h.all(LOOKING), f"nothing made, nothing waited for: {h.all(CREATED)} {h.all(LOOKING)}")
    verdict(len(h.all(STREAMING, 1.0)) >= 2, f"the Desktop streams as before, at each ask: {h.all(STREAMING, 1.0)}")


def run_hdr(out):
    print("== hdr: a screenless Mac, Color on HDR, a device whose screen shows it; SDR chosen later", flush=True)
    d, l = files(out, "hdr", STANDIN, "0")
    h = Host(out, "hdr", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HDR": "off@10"}, args=["--hdr=hdr"])
    c = client(h, out, "hdr-c1", 13, ["desktop", "--device=iPhone Duo", "--hdr"], start=1.0)
    c.join(); h.at(16.0); h.stop()
    verdict(len(h.all(CREATED)) == 1 and len(h.all(r"^HDR: that display is said to be an HDR one")) == 1, f"one display, an HDR one: {h.all(CREATED)}")
    first, off = h.first(STREAMING), h.first(STREAMING, 10.0)
    verdict(first[1] is not None and "HDR (PQ, 10-bit)" in first[1], f"10-bit from the first stream: {first}")
    verdict(off[1] is not None and "HDR" not in off[1], f"SDR chosen: today's picture: {off}")
    verdict(not h.all(r"^HDR: Sill's display for this Mac"), "nothing waits")


def run_hdrlate(out):
    print("== hdrlate: a screenless Mac, Color on SDR as its display is made; HDR chosen later", flush=True)
    d, l = files(out, "hdrlate", STANDIN, "0")
    h = Host(out, "hdrlate", {"SILL_TEST_HEADLESS": d, "SILL_TEST_LOCKED_FILE": l, "SILL_TEST_HDR": "pq@8"})
    c = client(h, out, "hdrlate-c1", 12, ["desktop", "--device=iPhone Duo", "--hdr"], start=1.0)
    c.join(); h.at(15.0); h.stop()
    verdict(len(h.all(CREATED)) == 1 and not h.all(REMOVED), f"one display, left where it is: {h.all(CREATED)}")
    swapped = h.all(r"^Headless display: Color changed, so it is an HDR display now, in place")
    verdict(len(swapped) == 1 and swapped[0] >= 8, f"in place, once: {swapped}")
    last = h.all(STREAMING + r".*HDR \(PQ, 10-bit\)")
    verdict(len(last) >= 1 and last[0] >= 8, f"and 10-bit from then on: {last}")


def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    out = os.path.abspath(sys.argv[1]); os.makedirs(out, exist_ok=True)
    which = sys.argv[2:] or ["all"]          # one gate or several
    if not os.path.exists(HOST): sys.exit(f"live.py: no {HOST} (swift build -c release)")
    for name, run in (("switch", run_switch), ("view", run_view), ("screenless", run_screenless), ("flicker", run_flicker),
                      ("waiting", run_waiting), ("sleep", run_sleep), ("goneasleep", run_goneasleep), ("dropoff", run_dropoff),
                      ("after", run_after), ("nodevice", run_nodevice), ("lidclose", run_lidclose), ("tapwake", run_tapwake),
                      ("ownlid", run_ownlid), ("ownlidawake", run_ownlidawake),
                      ("size", run_size), ("fit", run_fit), ("fitretry", run_fit_retry), ("fitorder", run_fitorder), ("lockkeys", run_lockedkeys), ("fitleave", run_fitleave), ("rateunlisted", run_rateunlisted),
                      ("ratepermission", lambda out: run_rateunlisted(out, permission=True)),
                      ("fitreturn", run_fitreturn), ("fitinput", run_fitinput), ("fitownerleave", run_fitowner),
                      ("fitownerbg", lambda out: run_fitowner(out, background=True)),
                      ("screen60", run_screen60), ("nosize", run_nosize), ("software120", run_software120),
                      ("raise", run_raise), ("raiseno", run_raiseno), ("guard", run_guard), ("guardok", run_guardok),
                      ("guardkill", run_guardkill), ("hang", run_hang),
                      ("offconsole", run_offconsole), ("kept", run_kept), ("switchoff", run_switchoff),
                      ("lidlock", run_lidlock), ("lidmonitor", run_lidmonitor), ("lidfreeze", run_lidfreeze),
                      ("lidalone", run_lidalone), ("hdr", run_hdr), ("hdrlate", run_hdrlate)):
        if name in which or "all" in which: run(out)
    bad = [w for ok, w in verdicts if not ok]
    print(f"{len(verdicts) - len(bad)} of {len(verdicts)} verdicts passed")
    sys.exit(1 if bad else 0)


main()
