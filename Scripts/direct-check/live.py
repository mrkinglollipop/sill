#!/usr/bin/env python3
"""TEST ONLY: Direct Wireless Connection resting (DirectRest), on synthetic hosts on loopback: the software encoder, no
router, no screen, no Bonjour service at all, so this Mac's AWDL is never turned on (a listener without a service counts as
none). Each host lives under 45 s. The hop itself is hop.py's, which is not for an agent to run.

- rest: a device connects: the Mac rests 2 s later, on the same port, and the device's frames go on through the listener's
  replacement; it leaves and another comes within 10 s: it goes on resting; that one leaves: offered again 10 s later, on the
  same port, and a third device gets in.
- direct: a device that counts as directly connected (SILL_TEST_PEER_TO_PEER_INTERFACE=lo0): nothing rests under it.
- off: the setting off: not one line about it.
- timeout: inject the DNS registration timeout on AWDL re-offer; confirm ordinary home discovery,
  leave the remote listener's socket alone, and stream after the fallback.

    Scripts/direct-check/live.py OUT

Needs .build/release/SillHost. Exits 1 when a verdict fails."""
import importlib.util, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
spec = importlib.util.spec_from_file_location("privacy_live", os.path.join(ROOT, "Scripts/privacy-check/live.py"))
privacy = importlib.util.module_from_spec(spec); spec.loader.exec_module(privacy)
Host, client, verdict = privacy.Host, privacy.client, privacy.verdict
REST, ON = r"^Direct wireless resting: listening on port (\d+) again\.$", r"^Direct wireless on: listening on port (\d+) again\.$"


def frames(out, label):
    text = open(os.path.join(out, label + ".client.log")).read()
    m = re.search(r"TOTAL (\d+) frames .* in (\d+)s", text)
    return (int(m.group(1)), int(m.group(2)), "EXIT 0" in text) if m else (0, 0, False)


def port(host, pattern):
    lines = host.all(pattern)
    return re.search(pattern, lines[0][1]).group(1) if lines else None


def rest(out):
    print("== rest: it rests under a device, and is offered again once none is left", flush=True)
    h = Host(out, "rest", {}, args=("--direct-wireless",))
    a = client(h, out, "rest-a", 1.0, 12, args=("desktop",)); a.join()
    came = h.first(r"^Client connected"); R = h.first(REST)
    verdict(came is not None and R is not None and 3.3 <= R - came <= 5.0, f"rests 2 s after the device came, listening again by 3.5 s ({R} s; it came at {came} s)")
    verdict(port(h, REST) == str(h.port), "on the same port")
    n, seconds, ok = frames(out, "rest-a")
    verdict(ok and seconds >= 11 and n > 0 and len(h.all(r"^Client left")) == 1, f"the device stayed through it ({n} frames in {seconds} s, one departure, its own)")
    left = h.wait_for(r"^Client left", timeout=4) or h.now()
    b = client(h, out, "rest-b", left + 4, 4); b.join()
    left2 = h.wait_for(r"^Client left", after=left + 5, timeout=6)
    O = h.wait_for(ON, timeout=15)
    verdict(len(h.all(r"^Client connected")) == 2, "a second device gets in while it rests")
    verdict(left2 is not None and O is not None and 11.3 <= O - left2 <= 13.0, f"back within 10 s kept it resting; offered again 10 s after the last left ({O} s; it left at {left2} s)")
    verdict(port(h, ON) == str(h.port), "on the same port")
    c = client(h, out, "rest-c", h.now() + 0.2, 1); c.join()
    verdict(len(h.all(r"^Client connected")) == 3, "a third device gets in")
    h.stop()
    verdict(len(h.all(REST)) == 1 and len(h.all(ON)) == 1 and not h.all(r"disconnecting|Listener failed"), "one rest, one offer, nobody disconnected for it")


def timeout(out, silent=False):
    label = "silent" if silent else "timeout"
    print(f"== {label}: AWDL re-offer loses Bonjour; ordinary LAN comes back, remote stays up", flush=True)
    h = Host(out, label, {"SILL_TEST_REGISTRATION_TIMEOUT": "silent" if silent else "1",
                              "SILL_TEST_SERVICE_TYPE": "_silltest._tcp",
                              "SILL_TEST_REMOTE_DIR": os.path.abspath(os.path.join(out, label + "-remote"))},
             args=("--direct-wireless", "--remote"), want_ports=2)
    try:
        line = r"^Remote access: listening on port (\d+)"
        h.wait_for(line)
        remote_port = port(h, line)
        if remote_port is None:
            verdict(False, "identified the remote listener")
            return
        remote = int(remote_port)
        h.port = next(p for p in h.ports if p != remote)

        def listener_fds():
            result = subprocess.run(["lsof", "-nP", "-a", "-p", str(h.p.pid), "-iTCP", "-sTCP:LISTEN"],
                                    check=True, capture_output=True, text=True)
            return {int(m.group(2)): m.group(1) for row in result.stdout.splitlines()
                    if (m := re.search(r"^\S+\s+\S+\s+\S+\s+(\S+).*127\.0\.0\.1:(\d+) \(LISTEN\)", row))}

        remote_fd = listener_fds().get(remote)
        client(h, out, label + "-trigger", h.now() + 0.1, 5, args=("desktop",)).join()
        failed = h.wait_for(r"^Listener failed: .*65568", timeout=15)
        verdict(failed is not None and h.first(r"retrying ordinary home discovery first") is not None,
                "the re-offered peer-to-peer listener failed with the Studio's DNS timeout")
        deadline = None
        during_backoff = None
        accepted = None
        if silent:
            quiet = h.wait_for(r"^Test registration: ordinary home listener stays silent")
            sockets = {p: fd for p, fd in listener_fds().items() if p != remote}
            deadline = h.wait_for(r"^Listener: replacement did not confirm its Bonjour registration")
            backoff = h.wait_for(r"^Listener: trying again in 5 s \(try 2\)", after=deadline or h.now())
            verdict(quiet is not None and deadline is not None and backoff is not None
                    and quiet < deadline <= backoff,
                    "a silent LAN bind reaches its own deadline and advances the normal backoff")
            if backoff is not None and len(sockets) == 1:
                home, fd = next(iter(sockets.items()))
                verdict(listener_fds().get(home) == fd, "the known home socket stays bound during the backoff")
                during_backoff = client(h, out, "silent-during-backoff", h.now() + 0.1, 12,
                                        args=("desktop",), port=str(home))
                accepted = h.wait_for(r"^Client connected", after=backoff, timeout=4)
            else:
                verdict(False, "identified the known home socket before the backoff")
            verdict(accepted is not None and accepted < backoff + 5,
                    "a device dialing the known home address gets in before the retry")
        recovered = h.wait_for(r"^Listener: listening on port \d+ again, advertised again\.", timeout=15)
        confirmed = h.first(r"^Test registration confirmed: peer-to-peer off", after=failed or h.now())
        verdict(failed is not None and confirmed is not None and recovered is not None
                and (deadline or failed) < confirmed <= recovered and recovered - (deadline or failed) < 11,
                "ordinary LAN registered before the recovery log")
        verdict(remote_fd is not None and listener_fds().get(remote) == remote_fd and len(h.all(line)) == 1,
                "the remote listener kept its original socket throughout recovery")
        if during_backoff is not None:
            during_backoff.join()
            with open(os.path.join(out, "silent-during-backoff.client.log")) as log:
                text = log.read()
            after = recovered - accepted + 1 if recovered is not None and accepted is not None else float("inf")
            verdict("EXIT 0" in text and any(float(t) > after and int(n) > 0
                    for t, n in re.findall(r"t=\s*([\d.]+)s frames=\s*(\d+)", text)),
                    "the client admitted during backoff still receives frames after listener replacement")
        elif silent:
            verdict(False, "the client admitted during backoff survives listener replacement")
        if recovered is not None:
            ready = r"^Listener: listening on port (\d+) again"
            client(h, out, label + "-recovered", h.now() + 0.1, 2, args=("desktop",), port=port(h, ready)).join()
            verdict(frames(out, label + "-recovered")[0] > 0, "ordinary LAN serves the next client")
        verdict(len(h.all(r"^Listener failed:")) == (2 if silent else 1) and not h.all(r"trying Direct Wireless again"),
                "confirmed LAN does not time out or immediately retry AWDL")
        probe = h.wait_for(r"^Listener: trying Direct Wireless again", timeout=20)
        direct_again = h.wait_for(r"^Test registration confirmed: peer-to-peer on", after=probe or h.now(), timeout=5)
        verdict(probe is not None and confirmed is not None and probe - confirmed >= 5
                and direct_again is not None,
                "Direct Wireless is offered again after the idle grace, without a second DNS failure")
    finally:
        h.stop()


def direct(out):
    print("== direct: nothing rests under a device connected directly", flush=True)
    h = Host(out, "direct", {"SILL_TEST_PEER_TO_PEER_INTERFACE": "lo0"}, args=("--direct-wireless",))
    client(h, out, "direct-a", 1.0, 8).join(); h.stop()
    verdict(h.first(r"^Client connected") is not None and not h.all(r"^Direct wireless (resting|on|off)"), "8 s with it connected: the listener is left alone")


def off(out):
    print("== off: the setting off", flush=True)
    h = Host(out, "off", {}, args=())
    client(h, out, "off-a", 1.0, 5).join(); h.at(18); h.stop()
    verdict(h.first(r"^Client connected") is not None and not h.all(r"(?i)direct wireless"), "a device comes and goes: no line, no replacement")


if __name__ == "__main__":
    if len(sys.argv) != 2: raise SystemExit(__doc__)
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    rest(out); direct(out); off(out); timeout(out); timeout(out, silent=True)
    bad = [w for ok, w in privacy.verdicts if not ok]
    print(f"direct-check: {len(privacy.verdicts) - len(bad)} of {len(privacy.verdicts)} hold")
    sys.exit(1 if bad else 0)
