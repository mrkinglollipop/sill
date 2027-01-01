#!/usr/bin/env python3
"""Full screen's Edge tab UI tests and loopback checks (Tests/uitest/README.md).

Builds the throwaway XCUITest project around Sill's already-built simulator app (SILL_APP) and SillHost
(SILLHOST), on one simulator (UDID, or one created, booted, shut down and deleted here), and runs:
  - testMenuRowsScreensAndShield: a real touch on each menu row, a Screens row, Close, and the shield beside the menu,
    with the DEBUG probe proving no touch reached the picture (the stream's input view);
  - testOpenCloseQuicklyAndRotateWithMenuOpen: a rapid double tap, and rotating with the menu open;
  - testLoopbackSwitchDisplayEndsOnAWorkingPicture: against a synthetic loopback host with three displays where the
    middle one goes while the Desktop streams on it, picking the third ends on a working picture;
  - testConnectionLostWithMenuOpen: against a synthetic loopback host that the runner kills while the menu is open.

Environment: SILL_APP, SILLHOST, UDID (optional), EDGE_UITEST_PYTHON (unused).
    Tests/uitest/run.py OUT
"""
import os, re, shutil, signal, socket, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
BASE_ENV = {"SILL_TEST_LOOPBACK": "1", "SILL_TEST_SOFTWARE_ENCODER": "1", "SILL_TEST_NO_ROUTER": "1", "SILL_TEST_NO_SCREEN": "1",
            "SILL_TEST_LOCK_IGNORE_MAC": "1"}
STOPS3 = "Built-in Retina Display:1512x982@1:60:0,0;DELL U2723QE:1920x1080@1:60:1512,0;LG HDR 4K:1920x1080@1:60:3432,0"
STOPS2 = "Built-in Retina Display:1512x982@1:60:0,0;DELL U2723QE:1920x1080@1:60:1512,0"
GONE = "DELL U2723QE"
KILL_AFTER_CONNECT = 10.0
BUNDLE = "me.saffer.sill"

verdicts = []


def verdict(ok, what):
    verdicts.append((ok, what))
    print(("ok   " if ok else "FAIL ") + what, flush=True)


class Host:
    """One synthetic loopback SillHost (the software encoder, no router, no screen), its port and its log lines."""

    def __init__(self, out, label, env, args=()):
        self.lines, self.out, self.label = [], out, label
        e = dict(os.environ); e.update(BASE_ENV); e.update(env)
        self.start = time.time()
        host = os.environ["SILLHOST"]
        self.p = subprocess.Popen(["nice", "-n", "10", host, "--synthetic", *args], stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, env=e, start_new_session=True, text=True, bufsize=1)
        self.reader = threading.Thread(target=self._read, daemon=True); self.reader.start()
        self.port = None
        for _ in range(150):
            time.sleep(0.1)
            r = subprocess.run(["lsof", "-nP", "-a", "-p", str(self.p.pid), "-iTCP", "-sTCP:LISTEN"], capture_output=True, text=True)
            ports = re.findall(r"127\.0\.0\.1:(\d+) \(LISTEN\)", r.stdout)
            if ports:
                self.port = int(ports[0]); break
        if self.port is None:
            self.stop(); raise SystemExit(f"{label}: the test host did not listen on loopback")

    def _read(self):
        for line in self.p.stdout:
            self.lines.append((time.time(), line.rstrip("\n")))

    def text(self):
        return "\n".join(line for _, line in self.lines)

    def alive(self):
        return self.p.poll() is None

    def kill(self, why=""):
        if self.p.poll() is None:
            print(f"host {self.label}: ending it {why}", flush=True)
            try:
                os.killpg(self.p.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                self.p.wait(4)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(self.p.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                self.p.wait()

    def stop(self):
        self.kill()
        self.reader.join(2)
        with open(os.path.join(self.out, self.label + ".host.log"), "w") as f:
            for t, l in self.lines:
                f.write(f"{t - self.start:8.3f} {l}\n")


def run(cmd, logpath=None, timeout=1800, env=None, check=True):
    print("+ " + " ".join(cmd), flush=True)
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env)
    out = r.stdout + r.stderr
    if logpath:
        with open(logpath, "w") as f:
            f.write(out)
    if check and r.returncode != 0:
        print(out[-4000:], flush=True)
        raise SystemExit(f"command failed ({r.returncode}): {' '.join(cmd[:4])} (log {logpath})")
    return r


def simulator(out):
    udid = os.environ.get("UDID") or ""
    made = False
    if not udid:
        r = run(["xcrun", "simctl", "list", "devicetypes", "-j"], check=True)
        import json
        types = json.loads(r.stdout)["devicetypes"]
        dt = next((t["identifier"] for t in types if "iPad-Pro-13-inch-M5-12GB" in t["identifier"]), None) \
            or next((t["identifier"] for t in types if "iPad Pro 13-inch" in t["name"]), None) \
            or next((t["identifier"] for t in types if "iPad Pro" in t["name"]), None)
        rt = run(["xcrun", "simctl", "list", "runtimes", "-j"], check=True)
        runtimes = [x for x in json.loads(rt.stdout)["runtimes"] if x.get("platform") == "iOS" and x.get("isAvailable", True)]
        runtimes.sort(key=lambda x: [int(p) for p in x["version"].split(".")], reverse=True)
        # Not the iPhone Duo's own iOS 27.2 runtime (com.apple...iOS-27-2-iPhone19-4): only a Duo takes it.
        preferred = next((x for x in runtimes if x["identifier"].endswith("iOS-27-2")), None) \
            or next((x for x in runtimes if "iPhone19-4" not in x["identifier"]), runtimes[0])
        runtime = preferred["identifier"]
        udid = run(["xcrun", "simctl", "create", "Edge UITests", dt, runtime], check=True).stdout.strip().splitlines()[-1]
        made = True
        print(f"created simulator Edge UITests {udid} ({dt}, {runtime})", flush=True)
        try:
            subprocess.run(["xcrun", "simctl", "boot", udid], capture_output=True, text=True, timeout=120)
            subprocess.run(["/usr/bin/lockf", "-k", "-t", "600", "/Volumes/Development/studio-cache/sim-boot.lock",
                            "xcrun", "simctl", "bootstatus", udid, "-b"], capture_output=True, text=True, timeout=660)
        except Exception as e:
            print("boot:", e, flush=True)
    return udid, made


def main(out):
    os.makedirs(out, exist_ok=True)
    app = os.environ.get("SILL_APP")
    if not app or not os.path.exists(app):
        raise SystemExit("SILL_APP must name the built Debug simulator Sill.app")
    if not os.environ.get("SILLHOST"):
        raise SystemExit("SILLHOST must name the built release SillHost")
    udid, made = simulator(out)
    try:
        run(["xcrun", "simctl", "install", udid, app], logpath=os.path.join(out, "install.log"), check=False)
        # Host A: three displays; the middle one goes 0.5 s after the Desktop streams on it.
        host_a = Host(out, "switch", {"SILL_TEST_DISPLAYS": STOPS3, "SILL_TEST_DISPLAY_GONE": f"{GONE}@stream:0.5"})
        # Host B: two displays; killed 10 s after the first client connects (the menu is open by then).
        host_b = Host(out, "cut", {"SILL_TEST_DISPLAYS": STOPS2})
        stop_b = threading.Event()
        def cut_watch():
            deadline = time.time() + 600
            while time.time() < deadline and not stop_b.is_set():
                if any("Client connected" in line for _, line in list(host_b.lines)):
                    if stop_b.wait(KILL_AFTER_CONNECT):
                        return
                    host_b.kill("while the menu is open (Client connected + %.0f s)" % KILL_AFTER_CONNECT)
                    return
                stop_b.wait(0.2)
        threading.Thread(target=cut_watch, daemon=True).start()
        try:
            work = os.path.join(out, "work")
            shutil.rmtree(work, ignore_errors=True)
            os.makedirs(work)
            run([sys.executable, os.path.join(HERE, "make_project.py"), work, str(host_a.port), str(host_b.port), GONE],
                logpath=os.path.join(out, "make_project.log"))
            project = os.path.join(work, "EdgeUITest.xcodeproj")
            derived = os.path.join(work, "DerivedData")
            dest = f"platform=iOS Simulator,id={udid}"
            build = run(["xcodebuild", "build-for-testing", "-project", project, "-scheme", "EdgeUITests",
                         "-destination", dest, "-derivedDataPath", derived, "CODE_SIGN_IDENTITY=-", "CODE_SIGNING_REQUIRED=NO"],
                        logpath=os.path.join(out, "xcodebuild-build.log"), timeout=1500)
            verdict(True, "the throwaway XCUITest project builds")
            tests = [
                ("testMenuRowsScreensAndShield", False),
                ("testOpenCloseQuicklyAndRotateWithMenuOpen", False),
                ("testSingleDisplayScreensSaysSoAndShowsDesktop", False),
                ("testLoopbackSwitchDisplayEndsOnAWorkingPicture", True),
                ("testConnectionLostWithMenuOpen", True),
            ]
            for name, needs_host in tests:
                if needs_host and not (host_a.alive() if name.startswith("testLoopback") else True):
                    verdict(False, f"{name}: its test host is not running")
                    continue
                r = run(["xcodebuild", "test-without-building", "-project", project, "-scheme", "EdgeUITests",
                         "-destination", dest, "-derivedDataPath", derived,
                         f"-only-testing:EdgeUITests/EdgeUITests/{name}"],
                        logpath=os.path.join(out, f"{name}.log"), timeout=900, check=False)
                ok = r.returncode == 0
                verdict(ok, f"XCUITest {name}")
                if not ok:
                    print((r.stdout + r.stderr)[-2500:], flush=True)
        finally:
            stop_b.set()
            host_a.stop()
            host_b.stop()
        # Host A's own side: the display went, and the Desktop streamed on a remaining display after it.
        a = host_a.text()
        lines = [l for _, l in host_a.lines]
        gone_at = next((i for i, l in enumerate(lines) if "gone" in l and GONE in l), None)
        verdict(gone_at is not None, f"host log: {GONE} went under the switch")
        streamed = [l for l in lines if "Streaming a synthetic test pattern" in l]
        verdict(bool(streamed) and GONE not in streamed[-1], "host log: the Desktop ended streaming on a remaining display")
        verdict("Client connected" in host_b.text(), "host log: the connection-lost test had connected first")
    finally:
        if made:
            subprocess.run(["xcrun", "simctl", "shutdown", udid], capture_output=True, timeout=120)
            subprocess.run(["xcrun", "simctl", "delete", udid], capture_output=True, timeout=120)
            print(f"deleted simulator {udid}", flush=True)
    failed = [w for ok, w in verdicts if not ok]
    with open(os.path.join(out, "report.txt"), "w") as f:
        for ok, w in verdicts:
            f.write(("ok   " if ok else "FAIL ") + w + "\n")
    print(f"{len(verdicts) - len(failed)} of {len(verdicts)} verdicts ok; report {os.path.join(out, 'report.txt')}", flush=True)
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: Tests/uitest/run.py OUT")
    main(sys.argv[1])