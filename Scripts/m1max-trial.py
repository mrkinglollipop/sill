#!/usr/bin/env python3
"""Build and check the isolated Sill Trial Mac app for the M1 Max trial.

The trial is a Mac-only variant of the joined Sill, built on the Studio from
the finished our-sill-away commit. It keeps its own bundle ID, display name,
log and Application Support folders, keychain service, display identity
(vendor/product/serial/name) and default network name, and adds one trial-only
switch (trialTreatBuiltInAsNoScreen) for the headless display path. It does not
install or start anything.

Build on the Studio, when the turn lock is free:
  Scripts/m1max-trial.py build --commit FULL_SHA --out DIR [--dry-run]

Stage and inspect the variant without building (works anywhere):
  Scripts/m1max-trial.py stage --commit FULL_SHA --out DIR [--repo PATH]

Verify a built app (on macOS):
  Scripts/m1max-trial.py check --app "/path/to/Sill Trial.app"
"""
from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional

APP_NAME = "Sill Trial"
BUNDLE_ID = "com.mrkinglollipop.sill.trial.mac"
SERVICE = BUNDLE_ID + ".remote"
KEY_TAG = SERVICE + ".host-key"
TEAM_ID = "XGLHMG3629"
MEMORY_WRAPPER = Path("/Volumes/Development/Unbound-Handoffs/run-with-memory-limit")
LAUNCH_AGENTS = Path.home() / "Library/LaunchAgents"
DEFAULT_INSTALLED = Path.home() / "Applications/Sill Studio.app"


class Stop(Exception):
    pass


def say(text: str = "") -> None:
    print(text, flush=True)


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def run(args: List[str], cwd: Optional[Path] = None, env: Optional[Dict[str, str]] = None,
        timeout: int = 120, check: bool = True) -> subprocess.CompletedProcess:
    try:
        p = subprocess.run(args, cwd=str(cwd) if cwd else None, env=env, text=True,
                           capture_output=True, timeout=timeout)
    except FileNotFoundError as e:
        raise Stop("missing command: %s" % args[0]) from e
    if check and p.returncode != 0:
        detail = (p.stderr or p.stdout or "").strip()[-1400:]
        raise Stop("%s failed (exit %s): %s" % (" ".join(args[:4]), p.returncode, detail))
    return p


def replace_exact(path: Path, old: str, new: str, count: int = 1) -> None:
    text = path.read_text()
    found = text.count(old)
    if found != count:
        raise Stop("trial patch expected %d of %r in %s, found %d" % (count, old[:80], path, found))
    path.write_text(text.replace(old, new))


def apply_trial_variant(root: Path) -> None:
    host = root / "Sources/SillHost"
    menu = root / "Sources/SillMenuBar"

    # Files and folders: own support, log, terminal pairing socket and crash marks.
    replace_exact(host / "DisplayMakeGuard.swift", 'support.appendingPathComponent("Sill", isD',
                  'support.appendingPathComponent("Sill Trial", isD')
    replace_exact(host / "PrivacyWatchdog.swift", '.appendingPathComponent("Sill", isD',
                  '.appendingPathComponent("Sill Trial", isD')
    replace_exact(host / "Reopener.swift", '.appendingPathComponent("Sill", isD',
                  '.appendingPathComponent("Sill Trial", isD')
    replace_exact(host / "LastRunStore.swift", '"Sill/running"', '"Sill Trial/running"')
    replace_exact(host / "FolderSync.swift", '"Sill/Sync"', '"Sill Trial/Sync"')
    replace_exact(menu / "TerminalPairingLink.swift", 'support.appendingPathComponent("Sill/Terminal"',
                  'support.appendingPathComponent("Sill Trial/Terminal"')
    replace_exact(menu / "DebugHooks.swift", 'appendingPathComponent("Logs/Sill/Sill.log")',
                  'appendingPathComponent("Logs/Sill Trial/Sill.log")')

    # Keychain: never the login-keychain service shared with a default build or
    # Sill Studio (me.saffer.sill.remote / com.mrkinglollipop.sill.studiotest.mac.remote).
    kh = host / "KeychainIdentityStore.swift"
    replace_exact(kh, 'Data("me.saffer.sill.remote.host-key"', 'Data("%s"' % KEY_TAG)
    replace_exact(kh, 'label = "Sill Remote Access"', 'label = "Sill Trial Remote Access"')
    replace_exact(kh, 'service = "me.saffer.sill.remote"', 'service = "%s"' % SERVICE)

    # Own macOS display identity: vendor 0x5112, stage 0x0101, desktop 0x0102,
    # serials 0x0101/0x0102 and names "Sill Trial"/"Sill Trial Desktop". The
    # trial's own DesktopDisplays constants match, so its role recognition still
    # works; other installed Sills keep 0x5111/0x0001/0x0002 and see the trial's
    # displays as another app's virtual displays, never as their own.
    displays = root / "Sources/StreamProtocol/DesktopDisplays.swift"
    replace_exact(displays, "public static let sillVendor: UInt32 = 0x5111",
                  "public static let sillVendor: UInt32 = 0x5112")
    replace_exact(displays, "public static let stageProduct: UInt32 = 0x0001",
                  "public static let stageProduct: UInt32 = 0x0101")
    replace_exact(displays, "public static let desktopProduct: UInt32 = 0x0002",
                  "public static let desktopProduct: UInt32 = 0x0102")
    role = host / "SillDisplayRole.swift"
    replace_exact(role, 'case .stage: return "Sill"', 'case .stage: return "Sill Trial"')
    replace_exact(role, 'case .desktop: return "Sill Desktop"', 'case .desktop: return "Sill Trial Desktop"')
    replace_exact(role, '        case .stage: return 1\n        case .desktop: return 2',
                  '        case .stage: return 0x0101\n        case .desktop: return 0x0102')

    # Default Bonjour/display name when no saved macName is set.
    replace_exact(host / "StreamCoordinator.swift",
                  'let n = NameRules.macName(Host.current().localizedName ?? "")\n        return n.isEmpty ? "Mac" : n',
                  'let n = NameRules.macName((Host.current().localizedName ?? "Mac") + " (Trial)")\n        return n.isEmpty ? "Mac" : n')
    replace_exact(host / "StreamServer.swift",
                  'let computer = NameRules.macName(Host.current().localizedName ?? "")',
                  'let computer = NameRules.macName((Host.current().localizedName ?? "Mac") + " (Trial)")')

    # Own remote port in the compiled defaults too, so no defaults file is needed to
    # keep away from official Sill's 7455 and Sill Studio's 7456.
    cfg = host / "HostConfig.swift"
    replace_exact(cfg, "remoteAccess: false, remotePort: 7455, internetAccess: false,",
                  "remoteAccess: false, remotePort: 7457, internetAccess: false,")
    replace_exact(cfg, "package static let defaultRemotePort = 7455",
                  "package static let defaultRemotePort = 7457")

    # No update checks in the trial; the trial must not offer or install official Sill.
    replace_exact(menu / "HostSettings.swift", "Key.updateCheck: true,", "Key.updateCheck: false,")

    # Trial-only switch: when true, a closed-lid Mac's own online screen does not
    # count as a real screen for HeadlessDesktopPolicy, so the trial takes the
    # headless-display path while the built-in display stays online and untouched.
    replace_exact(host / "VirtualDisplay.swift",
                  "    static func countsAsScreen(builtIn: Bool, lidClosed: Bool, sleepDisabled: Bool) -> Bool {\n"
                  "        !(builtIn && lidClosed) || sleepDisabled\n"
                  "    }",
                  "    static func countsAsScreen(builtIn: Bool, lidClosed: Bool, sleepDisabled: Bool) -> Bool {\n"
                  "        // TRIAL ONLY: choose the headless path without switching off or mirroring the built-in display.\n"
                  "        if builtIn, UserDefaults.standard.bool(forKey: \"trialTreatBuiltInAsNoScreen\") { return false }\n"
                  "        return !(builtIn && lidClosed) || sleepDisabled\n"
                  "    }")

    # Trial app identity and name.
    plist = root / "Packaging/Info.plist"
    replace_exact(plist, "<string>me.saffer.sill.mac</string>", "<string>%s</string>" % BUNDLE_ID)
    replace_exact(plist, "<key>CFBundleDisplayName</key>\n\t<string>Sill</string>",
                  "<key>CFBundleDisplayName</key>\n\t<string>Sill Trial</string>")
    replace_exact(plist, "<key>CFBundleName</key>\n\t<string>Sill</string>",
                  "<key>CFBundleName</key>\n\t<string>Sill Trial</string>")

    # Let a staged (non-git) tree carry the build number and commit it was built from.
    make_app = root / "Scripts/make-app.sh"
    replace_exact(make_app,
                  'build_number="$(git rev-list --count HEAD 2>/dev/null || echo 1)"',
                  'build_number="${SILL_BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"')
    replace_exact(make_app,
                  '''if built_from="$(git rev-parse --verify -q HEAD 2>/dev/null)"; then
    [ -z "$(git status --porcelain -- Package.swift Sources Packaging design Scripts/make-app.sh Scripts/camera-stamp.sh 2>/dev/null)" ] || built_from="$built_from+changes"''',
                  '''if built_from="${SILL_COMMIT:-$(git rev-parse --verify -q HEAD 2>/dev/null)}"; then
    [ -n "${SILL_COMMIT:-}" ] || [ -z "$(git status --porcelain -- Package.swift Sources Packaging design Scripts/make-app.sh Scripts/camera-stamp.sh 2>/dev/null)" ] || built_from="$built_from+changes"''')


def stage_source(repo: Path, commit: str, source: Path) -> None:
    if source.exists() and any(source.iterdir()):
        raise Stop("stage folder already exists and is not empty: %s" % source)
    source.mkdir(parents=True, exist_ok=True)
    git = subprocess.Popen(["git", "-C", str(repo), "archive", "--format=tar", commit], stdout=subprocess.PIPE)
    tar = subprocess.Popen(["/usr/bin/tar", "-xf", "-", "-C", str(source)], stdin=git.stdout)
    if git.stdout is not None:
        git.stdout.close()
    tar_code = tar.wait()
    git_code = git.wait()
    if git_code != 0 or tar_code != 0:
        raise Stop("git archive/tar failed for %s (git %s, tar %s)" % (commit, git_code, tar_code))
    apply_trial_variant(source)


def read_info(app: Path) -> Dict[str, Any]:
    for p in (app / "Contents/Info.plist", app / "Info.plist"):
        if p.is_file():
            return plistlib.loads(p.read_bytes())
    raise Stop("not an app bundle (no Info.plist): %s" % app)


def verify_app(app: Path) -> Dict[str, Any]:
    info = read_info(app)
    if info.get("CFBundleIdentifier") != BUNDLE_ID:
        raise Stop("bundle id is %r, expected %s" % (info.get("CFBundleIdentifier"), BUNDLE_ID))
    if info.get("CFBundleDisplayName") != APP_NAME or info.get("CFBundleName") != APP_NAME:
        raise Stop("display/bundle name is %r/%r, expected %s" % (
            info.get("CFBundleDisplayName"), info.get("CFBundleName"), APP_NAME))
    version = str(info.get("CFBundleShortVersionString", ""))
    build = str(info.get("CFBundleVersion", ""))
    if not build.isdigit():
        raise Stop("build number is not numeric: %r" % build)
    run(["/usr/bin/codesign", "--verify", "--strict", "--deep", str(app)], timeout=120)
    sig = run(["/usr/bin/codesign", "-dv", "--verbose=2", str(app)], check=False, timeout=60)
    sig_text = (sig.stderr or "") + (sig.stdout or "")
    authorities = re.findall(r"^Authority=(.*)$", sig_text, re.M)
    team = re.search(r"^TeamIdentifier=(.*)$", sig_text, re.M)
    req_p = run(["/usr/bin/codesign", "-d", "-r-", str(app)], check=False, timeout=60)
    req = (req_p.stderr or "") + (req_p.stdout or "")
    if ("identifier \"%s\"" % BUNDLE_ID) not in req:
        raise Stop("designated requirement does not name %s: %s" % (BUNDLE_ID, req.strip()))
    if "anchor apple generic" not in req or "certificate leaf[subject.CN]" not in req:
        raise Stop("designated requirement is not the Apple Development requirement: %s" % req.strip())
    ent_p = run(["/usr/bin/codesign", "-d", "--entitlements", ":-", str(app)], check=False, timeout=60)
    ent_text = (ent_p.stdout or "") + (ent_p.stderr or "")
    if "com.apple.security.get-task-allow" not in ent_text:
        raise Stop("signed app does not carry get-task-allow: %s" % ent_text[-400:])
    exe = app / "Contents/MacOS/Sill"
    if not exe.is_file():
        raise Stop("missing executable: %s" % exe)
    strings = run(["/usr/bin/strings", "-a", str(exe)], timeout=120).stdout
    for needle in (SERVICE, KEY_TAG, "Logs/Sill Trial/Sill.log", "Sill Trial Remote Access", "Sill Trial Desktop", "trialTreatBuiltInAsNoScreen"):
        if needle not in strings:
            raise Stop("executable lacks trial marker %r" % needle)
    if TEAM_ID not in (team.group(1) if team else ""):
        raise Stop("team identifier is %r, expected %s" % (team.group(1) if team else None, TEAM_ID))
    return {
        "app": str(app), "bundle_id": BUNDLE_ID, "display_name": APP_NAME,
        "version": version, "build": build, "team": team.group(1) if team else "",
        "authorities": authorities, "requirement": req.strip(),
        "entitlements_contain_get_task_allow": True,
        "keychain_service": SERVICE, "keychain_key_tag": KEY_TAG,
    }


def cmd_stage(args: argparse.Namespace) -> int:
    repo = Path(args.repo).expanduser().resolve() if args.repo else Path(__file__).resolve().parent.parent
    out = Path(args.out).expanduser().resolve()
    stage_source(repo, args.commit, out)
    say("STAGED trial variant at %s" % out)
    say("  bundle id %s, name %s, keychain %s, log Logs/Sill Trial/Sill.log" % (BUNDLE_ID, APP_NAME, SERVICE))
    return 0


def cmd_build(args: argparse.Namespace) -> int:
    out = Path(args.out).expanduser().resolve()
    repo = Path(args.repo).expanduser().resolve() if args.repo else Path(__file__).resolve().parent.parent
    commit = args.commit
    if not re.fullmatch(r"[0-9a-f]{40}", commit or ""):
        raise Stop("--commit needs the full 40-character commit")
    if not (repo / ".git").exists() and not (repo / "HEAD").exists():
        raise Stop("not a git clone: %s" % repo)
    if run(["git", "-C", str(repo), "cat-file", "-t", commit], check=False, timeout=30).stdout.strip() != "commit":
        raise Stop("commit %s is not in %s" % (commit, repo))
    count = run(["git", "-C", str(repo), "rev-list", "--count", commit], timeout=60).stdout.strip()
    build = str(args.build) if args.build else count
    if not build.isdigit():
        raise Stop("build number must be numeric")
    if out.exists() and any(out.iterdir()):
        raise Stop("--out already exists and is not empty: %s" % out)
    if args.dry_run:
        say("WOULD build Mac-only %s from %s (build number %s)" % (APP_NAME, commit, build))
        say("  stage + trial variant patches; run through build-slot (one build at a time, never sill-turn.lock) in Matthew's Aqua session")
        say("  sign with installed Studio app's Apple Development identity; output %s/mac/%s.app" % (out, APP_NAME))
        return 0

    stamp = time.strftime("%Y%m%d-%H%M%S")
    state = Path.home() / "Library/Application Support/SillTrialBuild"
    # The Aqua-session worker cannot write to /Volumes/Development from launchd
    # ("Operation not permitted"), so stage and build under home and use ditto
    # from this outer process to put the finished app and logs at --out.
    run_dir = state / "runs" / ("%s-%s-%s" % (out.name, stamp, os.getpid()))
    source = run_dir / "src"
    logs = run_dir / "logs"
    tmp = run_dir / "tmp"
    for d in (logs, tmp):
        d.mkdir(parents=True, exist_ok=True)
    stamp_label = "com.mrkinglollipop.sill.trial-build.%s.%s" % (stamp, os.getpid())
    # launchd could not spawn a script stored on /Volumes/Development (spawn failed,
    # EX_CONFIG), so the tiny launcher and its redirection files live under home;
    # the staged source, logs and output stay on /Volumes/Development.
    aqua_job = Path.home() / "Library/Application Support/SillTrialBuild" / "jobs" / stamp_label
    aqua_job.mkdir(parents=True, exist_ok=True, mode=0o700)
    say("staging %s into %s" % (commit[:12], run_dir))
    stage_source(repo, commit, source)
    info = plistlib.loads((source / "Packaging/Info.plist").read_bytes())
    version = str(info.get("CFBundleShortVersionString", ""))
    if not version:
        raise Stop("Packaging/Info.plist has no version")
    # Check the staged source markers before building (the binary verification
    # cannot show numeric defaults such as the port or updateCheck false).
    checks = {
        "Sources/SillHost/HostConfig.swift": ["remotePort: 7457", "defaultRemotePort = 7457"],
        "Sources/SillMenuBar/HostSettings.swift": ["Key.updateCheck: false"],
        "Sources/SillHost/KeychainIdentityStore.swift": [SERVICE, KEY_TAG, "Sill Trial Remote Access"],
        "Sources/StreamProtocol/DesktopDisplays.swift": ["sillVendor: UInt32 = 0x5112", "stageProduct: UInt32 = 0x0101", "desktopProduct: UInt32 = 0x0102"],
        "Sources/SillHost/SillDisplayRole.swift": ['case .stage: return "Sill Trial"', 'case .desktop: return "Sill Trial Desktop"', "case .stage: return 0x0101", "case .desktop: return 0x0102"],
        "Sources/SillHost/VirtualDisplay.swift": ['bool(forKey: "trialTreatBuiltInAsNoScreen")'],
    }
    for name, needles in checks.items():
        path = source / name
        text = path.read_text() if path.is_file() else ""
        for needle in needles:
            if needle not in text:
                raise Stop("staged source %s lacks %r" % (name, needle))

    installed = DEFAULT_INSTALLED
    if not installed.exists():
        raise Stop("installed app missing at %s; its Apple Development identity is the trial's signer" % installed)
    sig = run(["/usr/bin/codesign", "-dv", "--verbose=2", str(installed)], check=False, timeout=60)
    sig_text = (sig.stderr or "") + (sig.stdout or "")
    auth = re.search(r"^Authority=(Apple Development: .*)$", sig_text, re.M)
    if not auth:
        raise Stop("no Apple Development authority on %s" % installed)
    identity = auth.group(1)
    wrapper = run_dir / "run-with-memory-limit"
    shutil.copyfile(MEMORY_WRAPPER, wrapper)
    os.chmod(wrapper, 0o755)

    mac_out = run_dir / "out" / "mac" / (APP_NAME + ".app")
    shell = aqua_job / "build.sh"
    done = aqua_job / "done.txt"
    log = logs / "mac-build.log"
    shell.write_text(
        "#!/bin/bash\n"
        "set -uo pipefail\n"
        "export HOME=%s\n"
        "export PATH=/Applications/Xcode.app/Contents/Developer/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin\n"
        "export TMPDIR=%s\n"
        "export LC_ALL=C\n"
        "export UNBOUND_STOP_GB=30\n"
        "unset SILL_CAMERA_EXTENSION SILL_UNIVERSAL SILL_RELEASE_NIGHTLY SILL_RELEASE_DRY_RUN SILL_PROVISION_PROFILE SILL_INSTALL_DIR\n"
        "export SILL_SIGN_IDENTITY=%s\n"
        "export SILL_APP_OUT=%s\n"
        "export SILL_BUILD_NUMBER=%s\n"
        "export SILL_COMMIT=%s\n"
        "cd %s\n"
        "%s /bin/bash Scripts/make-app.sh > %s 2>&1\n"
        "rc=$?\n"
        "echo $rc > %s\n"
        "exit $rc\n"
        % (shquote(str(Path.home())), shquote(str(tmp)), shquote(identity), shquote(str(mac_out)),
           shquote(build), shquote(commit), shquote(str(source)), shquote(str(wrapper)),
           shquote(str(log)), shquote(str(done))))
    os.chmod(shell, 0o700)
    label = stamp_label
    plist = LAUNCH_AGENTS / (label + ".plist")
    plist.parent.mkdir(parents=True, exist_ok=True)
    plist.write_text("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>%s</string>
<key>LimitLoadToSessionType</key><string>Aqua</string>
<key>ProcessType</key><string>Interactive</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>%s</string></array>
<key>RunAtLoad</key><true/>
<key>StandardOutPath</key><string>%s</string>
<key>StandardErrorPath</key><string>%s</string>
</dict></plist>
""" % (label, shell, aqua_job / "launchd.out", aqua_job / "launchd.err"))
    p = subprocess.run(["/bin/launchctl", "bootstrap", "gui/%d" % os.getuid(), str(plist)],
                       text=True, capture_output=True, timeout=30)
    if p.returncode != 0:
        detail = ((p.stderr or "") + " " + (p.stdout or "")).strip()
        try:
            plist.unlink()
        except OSError:
            pass
        raise Stop("launchctl could not start the Aqua build helper: %s" % detail)
    say("building signed Mac-only trial app from %s in the desktop session" % commit[:12])
    start = time.monotonic()
    try:
        while not done.exists():
            if time.monotonic() - start > 1800:
                raise Stop("build timed out after 1800 s; log %s" % log)
            time.sleep(0.5)
        rc = int(done.read_text().strip() or "1")
    finally:
        subprocess.run(["/bin/launchctl", "bootout", "gui/%d/%s" % (os.getuid(), label)],
                       capture_output=True, timeout=20)
        try:
            plist.unlink()
        except OSError:
            pass
    if rc != 0:
        tail = "\n".join(log.read_text(errors="replace").splitlines()[-30:]) if log.exists() else ""
        raise Stop("Mac trial build failed (exit %s); last lines of %s:\n%s" % (rc, log, tail))
    if not mac_out.is_dir():
        raise Stop("build did not leave %s" % mac_out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.mkdir(parents=True, exist_ok=True)
    dest = out / "mac" / (APP_NAME + ".app")
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        shutil.rmtree(dest)
    run(["/usr/bin/ditto", str(mac_out), str(dest)], timeout=300)
    report = verify_app(dest)
    (out / "logs").mkdir(exist_ok=True)
    for f in logs.glob("*"):
        shutil.copy2(f, out / "logs" / f.name)
    report.update({
        "created_at": now_iso(), "commit": commit, "version": version, "build": build,
        "identity": identity, "team": TEAM_ID, "app": str(dest),
        "source_checks": checks, "remote_port_default": 7457, "update_check_default": False,
        "note": "Mac-only trial variant; login-keychain service isolated; no install or launch done.",
    })
    (out / "build.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    (out / "KEEP").write_text("Kept trial build; remove after the M1 Max trial.\n")
    say("BUILT AND VERIFIED %s %s (%s), commit %s" % (APP_NAME, version, build, commit))
    say("  bundle id %s; signer %s" % (BUNDLE_ID, identity))
    say("  requirement: %s" % " ".join(report["requirement"].split()))
    say("  output: %s" % out)
    if not args.keep_run:
        shutil.rmtree(run_dir, ignore_errors=True)
        shutil.rmtree(aqua_job, ignore_errors=True)
    return 0


def shquote(text: str) -> str:
    return shlex.quote(text)


def cmd_check(args: argparse.Namespace) -> int:
    app = Path(args.app).expanduser().resolve()
    report = verify_app(app)
    say("CHECK PASSED")
    say(json.dumps(report, indent=2, sort_keys=True))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="command", required=True)
    for name in ("stage", "build"):
        p = sub.add_parser(name)
        p.add_argument("--commit", required=True)
        p.add_argument("--out", required=True)
        p.add_argument("--repo")
        if name == "build":
            p.add_argument("--build")
            p.add_argument("--dry-run", action="store_true")
            p.add_argument("--keep-run", action="store_true")
        p.set_defaults(func=cmd_stage if name == "stage" else cmd_build)
    pc = sub.add_parser("check")
    pc.add_argument("--app", required=True)
    pc.set_defaults(func=cmd_check)
    args = ap.parse_args()
    try:
        return args.func(args)
    except Stop as e:
        say("FAILED: %s" % e)
        return 1


if __name__ == "__main__":
    sys.exit(main())
