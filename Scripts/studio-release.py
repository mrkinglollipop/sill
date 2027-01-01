#!/usr/bin/env python3
"""Build, back up, install and roll back the Sill Studio test app on this Mac Studio.

Run it on the Studio. It never logs in to Apple, creates a certificate or a
provisioning profile, or changes the keychain. Signing is done inside the
logged-in desktop session through a temporary LaunchAgent; a swap keeps running
there if the terminal or the Sill connection goes away.

Ordinary use:
  studio-release.py profiles
  studio-release.py build --commit FULL_SHA --out DIR [--dry-run]
  studio-release.py backup [--old-ios-app PATH]
  studio-release.py install-all --build DIR [--dry-run]
  studio-release.py install-mac --build DIR [--dry-run]
  studio-release.py install-device iphone|ipad --build DIR [--dry-run]
  studio-release.py rollback-mac [--backup LABEL] [--dry-run]
  studio-release.py status
  studio-release.py check --build DIR

Device identifiers and names are not written into the repository. Overrides
through SILL_STUDIO_APP, SILL_STUDIO_LOG, SILL_STUDIO_STATE_ROOT,
SILL_STUDIO_BACKUPS_ROOT, SILL_STUDIO_GUARD_PAUSE and SILL_STUDIO_BUNDLE_ID are
for the stand-in swap test only.
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import os
import plistlib
import re
import shutil
import signal
import stat
import subprocess
import sys
import time
import traceback
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

APP_NAME = "Sill Studio"
MAC_BUNDLE_ID = "com.mrkinglollipop.sill.studiotest.mac"
IOS_BUNDLE_ID = "com.mrkinglollipop.sill.studiotest"
TEAM_ID = "XGLHMG3629"
APP_GROUP = "group.me.saffer.sill"
DISPLAY_NAME = "Sill Studio"

LOCK_PATH = Path("/Volumes/Development/studio-cache/sill-turn.lock")
MEMORY_WRAPPER = Path("/Volumes/Development/Unbound-Handoffs/run-with-memory-limit")
XCODE_PROFILES = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
MOBILE_PROFILES = Path.home() / "Library/MobileDevice/Provisioning Profiles"
LAUNCH_AGENTS = Path.home() / "Library/LaunchAgents"
DEFAULT_STATE_ROOT = Path.home() / "Library/Application Support/SillStudioRelease"
DEFAULT_BACKUPS_ROOT = DEFAULT_STATE_ROOT / "backups"
DEFAULT_APP = Path.home() / "Applications" / (APP_NAME + ".app")
DEFAULT_LOG = Path.home() / "Library/Logs" / APP_NAME / "Sill.log"
DEFAULT_SUPPORT = Path.home() / "Library/Application Support" / APP_NAME
DEFAULT_GUARD_PAUSE = Path.home() / "Library/Application Support/studio-guard/state/pause-sill"


class Stop(Exception):
    pass


def say(text: str = "") -> None:
    print(text, flush=True)


def shq(parts: List[Any]) -> str:
    return " ".join(str(p) for p in parts)


def run(args: List[Any], cwd: Optional[Path] = None, env: Optional[Dict[str, str]] = None,
        timeout: int = 120, check: bool = True, input_text: Optional[str] = None) -> subprocess.CompletedProcess:
    cmd = [str(a) for a in args]
    try:
        p = subprocess.run(cmd, cwd=str(cwd) if cwd else None, env=env, input=input_text,
                           text=True, capture_output=True, timeout=timeout)
    except FileNotFoundError as error:
        raise Stop("missing command: " + cmd[0]) from error
    except subprocess.TimeoutExpired as error:
        raise Stop("command timed out after %ss: %s" % (timeout, shq(cmd))) from error
    if check and p.returncode != 0:
        detail = (p.stderr or p.stdout or "").strip()
        if len(detail) > 1400:
            detail = detail[-1400:]
        raise Stop("%s failed (exit %s): %s" % (shq(cmd[:3]), p.returncode, detail))
    return p


def uid() -> int:
    return os.getuid()


def state_root() -> Path:
    return Path(os.environ.get("SILL_STUDIO_STATE_ROOT", str(DEFAULT_STATE_ROOT)))


def backups_root() -> Path:
    return Path(os.environ.get("SILL_STUDIO_BACKUPS_ROOT", str(DEFAULT_BACKUPS_ROOT)))


def installed_app() -> Path:
    return Path(os.environ.get("SILL_STUDIO_APP", str(DEFAULT_APP)))


def installed_log() -> Path:
    return Path(os.environ.get("SILL_STUDIO_LOG", str(DEFAULT_LOG)))


def mac_bundle_id() -> str:
    return os.environ.get("SILL_STUDIO_BUNDLE_ID", MAC_BUNDLE_ID)


def guard_pause_path() -> Optional[Path]:
    raw = os.environ.get("SILL_STUDIO_GUARD_PAUSE", str(DEFAULT_GUARD_PAUSE))
    if raw in ("", "none", "off"):
        return None
    return Path(raw)


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def json_write(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")
    tmp.replace(path)


def read_info(app: Path) -> Dict[str, Any]:
    candidates = [app / "Contents/Info.plist", app / "Info.plist"]
    info = next((path for path in candidates if path.is_file()), None)
    if info is None:
        raise Stop("not an app bundle (no Info.plist): %s" % app)
    try:
        return plistlib.loads(info.read_bytes())
    except Exception as error:
        raise Stop("cannot read %s: %s" % (info, error)) from error


def app_version(app: Path) -> Tuple[str, str, str]:
    info = read_info(app)
    return (str(info.get("CFBundleIdentifier", "")),
            str(info.get("CFBundleShortVersionString", "")),
            str(info.get("CFBundleVersion", "")))


def app_executable(app: Path) -> Path:
    info = read_info(app)
    name = info.get("CFBundleExecutable")
    if not name:
        raise Stop("app has no CFBundleExecutable: %s" % app)
    return app / "Contents/MacOS" / str(name)


def designated_requirement(path: Path) -> str:
    p = subprocess.run(["/usr/bin/codesign", "-d", "-r-", str(path)], text=True,
                       capture_output=True, timeout=30)
    out = (p.stdout or "") + "\n" + (p.stderr or "")
    lines = [line.strip() for line in out.splitlines() if "designated =>" in line]
    if not lines:
        raise Stop("no designated requirement for %s: %s" % (path, out.strip()[-400:]))
    return max(lines, key=len)


def signature_info(path: Path) -> Dict[str, Any]:
    p = subprocess.run(["/usr/bin/codesign", "-dv", "--verbose=4", str(path)], text=True,
                       capture_output=True, timeout=30)
    out = (p.stdout or "") + "\n" + (p.stderr or "")
    info: Dict[str, Any] = {"authorities": [], "raw": out}
    for line in out.splitlines():
        if line.startswith("Identifier="):
            info["identifier"] = line.split("=", 1)[1].strip()
        elif line.startswith("TeamIdentifier="):
            info["team"] = line.split("=", 1)[1].strip()
        elif line.startswith("Authority="):
            info["authorities"].append(line.split("=", 1)[1].strip())
    return info


def entitlements(path: Path) -> Dict[str, Any]:
    p = subprocess.run(["/usr/bin/codesign", "-d", "--entitlements", ":-", str(path)], text=True,
                       capture_output=True, timeout=30)
    out = (p.stdout or "") + "\n" + (p.stderr or "")
    start = out.find("<?xml")
    if start < 0:
        return {}
    end = out.find("</plist>", start)
    if end < 0:
        raise Stop("unreadable entitlements for %s" % path)
    xml = out[start:end + len("</plist>")] + "\n"
    try:
        value = plistlib.loads(xml.encode())
    except Exception as error:
        raise Stop("cannot parse entitlements for %s: %s" % (path, error)) from error
    return value if isinstance(value, dict) else {}


def verify_codesign(app: Path) -> None:
    run(["/usr/bin/codesign", "--verify", "--strict", "--deep", str(app)], timeout=60)


def ditto(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    run(["/usr/bin/ditto", str(src), str(dst)], timeout=180)


def copy_regular_tree(src: Path, dst: Path) -> None:
    if not src.exists():
        return
    for base, dirs, files in os.walk(src, followlinks=False):
        rel = Path(base).relative_to(src)
        target = dst / rel
        target.mkdir(parents=True, exist_ok=True)
        for d in list(dirs):
            p = Path(base) / d
            if p.is_symlink():
                dirs.remove(d)
                os.symlink(os.readlink(p), target / d)
        for f in files:
            p = Path(base) / f
            try:
                mode = p.lstat().st_mode
            except OSError:
                continue
            if stat.S_ISSOCK(mode) or stat.S_ISFIFO(mode) or not stat.S_ISREG(mode):
                continue
            shutil.copy2(p, target / f)


# ---------------------------------------------------------------------------
# Provisioning profiles and devices


_PROFILE_CACHE: Optional[List[Dict[str, Any]]] = None


def profile_expiry(profile: Dict[str, Any]) -> Optional[datetime]:
    value = profile.get("ExpirationDate")
    if not isinstance(value, datetime):
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def decode_profile(path: Path) -> Optional[Dict[str, Any]]:
    p = subprocess.run(["/usr/bin/security", "cms", "-D", "-i", str(path)], capture_output=True, timeout=30)
    if p.returncode != 0:
        return None
    try:
        value = plistlib.loads(p.stdout)
    except Exception:
        return None
    if not isinstance(value, dict):
        return None
    value["_path"] = str(path)
    return value


def all_profiles() -> List[Dict[str, Any]]:
    global _PROFILE_CACHE
    if _PROFILE_CACHE is not None:
        return _PROFILE_CACHE
    found: List[Dict[str, Any]] = []
    for folder in (XCODE_PROFILES, MOBILE_PROFILES):
        if not folder.is_dir():
            continue
        for path in sorted(folder.iterdir()):
            if path.suffix not in (".mobileprovision", ".provisionprofile"):
                continue
            decoded = decode_profile(path)
            if decoded is not None:
                found.append(decoded)
    _PROFILE_CACHE = found
    return found


def profile_app_id(profile: Dict[str, Any]) -> str:
    return str(profile.get("Entitlements", {}).get("application-identifier", ""))


def profile_covers(profile: Dict[str, Any], bundle_id: str) -> bool:
    app_id = profile_app_id(profile)
    if not app_id:
        return False
    return fnmatch.fnmatchcase(TEAM_ID + "." + bundle_id, app_id)


def profile_grants_app_group(profile: Dict[str, Any]) -> bool:
    value = profile.get("Entitlements", {}).get("com.apple.security.application-groups", [])
    if not isinstance(value, list):
        return False
    return any(fnmatch.fnmatchcase(APP_GROUP, str(pattern)) for pattern in value)


def physical_devices() -> List[Dict[str, str]]:
    p = run(["xcrun", "devicectl", "list", "devices", "--json-output", "-"], timeout=60, check=False)
    if p.returncode != 0:
        raise Stop("devicectl list devices failed: %s" % ((p.stderr or p.stdout).strip()[-600:]))
    try:
        data = json.loads(p.stdout)
        raw = data["result"]["devices"]
    except Exception as error:
        raise Stop("could not parse devicectl device list: %s" % error) from error
    result: List[Dict[str, str]] = []
    for item in raw:
        hardware = item.get("properties", {}).get("hardware", {})
        if hardware.get("fidelity") != "physical":
            continue
        family = str(hardware.get("productFamily") or hardware.get("deviceType") or "")
        if family not in ("iPhone", "iPad"):
            continue
        udid = str(hardware.get("udid") or item.get("identifier") or "")
        if not udid:
            continue
        result.append({"slot": "ipad" if family == "iPad" else "iphone",
                       "udid": udid, "product": str(hardware.get("productType") or family)})
    return result


def device_for_slot(slot: str) -> Dict[str, str]:
    matches = [d for d in physical_devices() if d["slot"] == slot]
    if len(matches) != 1:
        raise Stop("expected exactly one physical %s, found %d" % (slot, len(matches)))
    return matches[0]


def device_installed(udid: str) -> Tuple[Optional[Dict[str, str]], Optional[str]]:
    p = run(["xcrun", "devicectl", "device", "info", "apps", "--device", udid,
             "--bundle-id", IOS_BUNDLE_ID, "--json-output", "-"], timeout=60, check=False)
    if p.returncode != 0:
        err = ((p.stderr or "") + " " + (p.stdout or "")).lower()
        return None, "locked" if "locked" in err else "unavailable"
    try:
        data = json.loads(p.stdout)
        apps = data.get("result", {}).get("apps", [])
        if not apps:
            return None, "not installed"
        item = apps[0]
        return {"version": str(item.get("version", "")), "build": str(item.get("bundleVersion", ""))}, None
    except Exception:
        return None, "unreadable"


def profile_rows() -> Tuple[List[Dict[str, Any]], List[str]]:
    devices = physical_devices()
    slots = {}
    for slot in ("iphone", "ipad"):
        matches = [d for d in devices if d["slot"] == slot]
        slots[slot] = matches[0]["udid"] if len(matches) == 1 else None
    now = datetime.now(timezone.utc)
    rows = []
    for profile in all_profiles():
        team = profile.get("TeamIdentifier", [])
        if TEAM_ID not in team:
            continue
        app_id = profile_app_id(profile)
        name = str(profile.get("Name", ""))
        relevant = (profile_covers(profile, IOS_BUNDLE_ID) or profile_covers(profile, IOS_BUNDLE_ID + ".widgets")
                    or "sill" in app_id.lower() or "sill" in name.lower())
        if not relevant:
            continue
        exp = profile_expiry(profile)
        provisioned = set(profile.get("ProvisionedDevices", []))
        all_devices = bool(profile.get("ProvisionsAllDevices"))
        rows.append({
            "uuid": str(profile.get("UUID", "")),
            "name": name,
            "app_id": app_id,
            "path": profile.get("_path", ""),
            "expires": exp.strftime("%Y-%m-%d %H:%M:%SZ") if exp else "unknown",
            "valid": bool(exp and exp > now),
            "devices": len(provisioned),
            "iphone": all_devices or (slots["iphone"] in provisioned if slots["iphone"] else False),
            "ipad": all_devices or (slots["ipad"] in provisioned if slots["ipad"] else False),
            "ipad_udid_known": slots["ipad"] is not None,
            "get_task_allow": profile.get("Entitlements", {}).get("get-task-allow") is True,
            "app_group": profile_grants_app_group(profile),
        })
    return rows, devices


def choose_profile() -> Dict[str, Any]:
    rows, devices = profile_rows()
    slots = {}
    for slot in ("iphone", "ipad"):
        matches = [d for d in devices if d["slot"] == slot]
        if len(matches) != 1:
            raise Stop("need exactly one physical %s connected/paired to check the profile" % slot)
        slots[slot] = matches[0]["udid"]
    candidates = []
    for row in rows:
        if not row["valid"] or not row["get_task_allow"]:
            continue
        if not (fnmatch.fnmatchcase(TEAM_ID + "." + IOS_BUNDLE_ID, row["app_id"])
                and fnmatch.fnmatchcase(TEAM_ID + "." + IOS_BUNDLE_ID + ".widgets", row["app_id"])):
            continue
        profile = next(p for p in all_profiles() if str(p.get("UUID", "")) == row["uuid"])
        provisioned = set(profile.get("ProvisionedDevices", []))
        if not profile.get("ProvisionsAllDevices"):
            if slots["iphone"] not in provisioned or slots["ipad"] not in provisioned:
                continue
        exp = profile_expiry(profile) or datetime.fromtimestamp(0, timezone.utc)
        candidates.append((exp, profile))
    if not candidates:
        raise Stop("no valid provisioning profile covers both app IDs and both devices; run: studio-release.py profiles")
    candidates.sort(key=lambda pair: pair[0], reverse=True)
    return candidates[0][1]


# ---------------------------------------------------------------------------
# Build staging


def replace_exact(path: Path, old: str, new: str, count: int = 1) -> None:
    text = path.read_text()
    found = text.count(old)
    if found != count:
        raise Stop("staging patch expected %d of %r in %s, found %d" % (count, old[:70], path, found))
    path.write_text(text.replace(old, new))


def apply_mac_studio_variant(root: Path) -> None:
    host = root / "Sources/SillHost"
    menu = root / "Sources/SillMenuBar"
    new_id = MAC_BUNDLE_ID
    replace_exact(host / "DisplayMakeGuard.swift", 'support.appendingPathComponent("Sill", isD', 'support.appendingPathComponent("Sill Studio", isD')
    replace_exact(host / "PrivacyWatchdog.swift", '.appendingPathComponent("Sill", isD', '.appendingPathComponent("Sill Studio", isD')
    replace_exact(host / "Reopener.swift", '.appendingPathComponent("Sill", isD', '.appendingPathComponent("Sill Studio", isD')
    replace_exact(host / "LastRunStore.swift", '"Sill/running"', '"Sill Studio/running"')
    replace_exact(host / "FolderSync.swift", '"Sill/Sync"', '"Sill Studio/Sync"')
    replace_exact(menu / "TerminalPairingLink.swift", 'support.appendingPathComponent("Sill/Terminal"', 'support.appendingPathComponent("Sill Studio/Terminal"')
    kh = host / "KeychainIdentityStore.swift"
    replace_exact(kh, 'Data("me.saffer.sill.remote.host-key"', 'Data("%s.remote.host-key"' % new_id)
    replace_exact(kh, 'label = "Sill Remote Access"', 'label = "Sill Studio Remote Access"')
    replace_exact(kh, 'service = "me.saffer.sill.remote"', 'service = "%s.remote"' % new_id)
    replace_exact(menu / "DebugHooks.swift", 'appendingPathComponent("Logs/Sill/Sill.log")', 'appendingPathComponent("Logs/Sill Studio/Sill.log")')
    replace_exact(menu / "HostSettings.swift", 'static let wiredHomeOnly = "wiredHomeOnly"', 'static let wiredHomeOnly = "StudioEthernetOnly"')
    replace_exact(host / "StreamCoordinator.swift", 'NameRules.macName(Host.current().localizedName ?? "")\n        return n.isEmpty ? "Mac" : n', 'NameRules.macName((Host.current().localizedName ?? "Mac") + " (Studio Test)")\n        return n.isEmpty ? "Mac" : n')
    replace_exact(host / "StreamServer.swift", 'NameRules.macName(Host.current().localizedName ?? "")', 'NameRules.macName((Host.current().localizedName ?? "Mac") + " (Studio Test)")')
    plist = root / "Packaging/Info.plist"
    replace_exact(plist, "<string>me.saffer.sill.mac</string>", "<string>%s</string>" % new_id)
    replace_exact(plist, "<key>CFBundleDisplayName</key>\n\t<string>Sill</string>", "<key>CFBundleDisplayName</key>\n\t<string>Sill Studio</string>")
    replace_exact(plist, "<key>CFBundleName</key>\n\t<string>Sill</string>", "<key>CFBundleName</key>\n\t<string>Sill Studio</string>")


def patch_make_app_for_staging(root: Path) -> None:
    path = root / "Scripts/make-app.sh"
    replace_exact(path,
                  'build_number="$(git rev-list --count HEAD 2>/dev/null || echo 1)"',
                  'build_number="${SILL_BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"')
    old = '''if built_from="$(git rev-parse --verify -q HEAD 2>/dev/null)"; then
    [ -z "$(git status --porcelain -- Package.swift Sources Packaging design Scripts/make-app.sh Scripts/camera-stamp.sh 2>/dev/null)" ] || built_from="$built_from+changes"'''
    new = '''if built_from="${SILL_COMMIT:-$(git rev-parse --verify -q HEAD 2>/dev/null)}"; then
    [ -n "${SILL_COMMIT:-}" ] || [ -z "$(git status --porcelain -- Package.swift Sources Packaging design Scripts/make-app.sh Scripts/camera-stamp.sh 2>/dev/null)" ] || built_from="$built_from+changes"'''
    replace_exact(path, old, new)


def apply_ios_studio_variant(root: Path) -> None:
    project = root / "iOSClient/Sill.xcodeproj/project.pbxproj"
    replace_exact(project, "DEVELOPMENT_TEAM = 9B2KKVM937;", "DEVELOPMENT_TEAM = %s;" % TEAM_ID, 2)
    replace_exact(project, "PRODUCT_BUNDLE_IDENTIFIER = me.saffer.sill.widgets;",
                  "PRODUCT_BUNDLE_IDENTIFIER = %s.widgets;" % IOS_BUNDLE_ID, 2)
    replace_exact(project, "PRODUCT_BUNDLE_IDENTIFIER = me.saffer.sill;",
                  "PRODUCT_BUNDLE_IDENTIFIER = %s;" % IOS_BUNDLE_ID, 2)


def stage_source(repo: Path, commit: str, source_dir: Path) -> None:
    source_dir.mkdir(parents=True, exist_ok=True)
    git = subprocess.Popen(["git", "-C", str(repo), "archive", "--format=tar", commit], stdout=subprocess.PIPE)
    tar = subprocess.Popen(["/usr/bin/tar", "-xf", "-", "-C", str(source_dir)], stdin=git.stdout)
    if git.stdout is not None:
        git.stdout.close()
    tar_code = tar.wait()
    git_code = git.wait()
    if git_code != 0 or tar_code != 0:
        raise Stop("git archive/tar failed for commit %s (git %s, tar %s)" % (commit, git_code, tar_code))
    apply_mac_studio_variant(source_dir)
    patch_make_app_for_staging(source_dir)
    apply_ios_studio_variant(source_dir)


def source_versions(source_dir: Path) -> Tuple[str, str]:
    mac_info = plistlib.loads((source_dir / "Packaging/Info.plist").read_bytes())
    mac_version = str(mac_info.get("CFBundleShortVersionString", ""))
    project = (source_dir / "iOSClient/Sill.xcodeproj/project.pbxproj").read_text()
    versions = set(re.findall(r"MARKETING_VERSION = ([0-9.]+);", project))
    if len(versions) != 1:
        raise Stop("iOS project has more than one MARKETING_VERSION: %s" % sorted(versions))
    return mac_version, next(iter(versions))


# ---------------------------------------------------------------------------
# Verification


def verify_mac_against_installed(app: Path, installed: Optional[Path] = None) -> Dict[str, Any]:
    installed = installed or installed_app()
    verify_codesign(app)
    bundle_id, version, build = app_version(app)
    expected_id = mac_bundle_id()
    if bundle_id != expected_id:
        raise Stop("built Mac bundle id is %s, expected %s" % (bundle_id, expected_id))
    display = str(read_info(app).get("CFBundleDisplayName", ""))
    if display != DISPLAY_NAME:
        raise Stop("built Mac display name is %r, expected %r" % (display, DISPLAY_NAME))
    info = read_info(app)
    si = signature_info(app)
    if si.get("team") != TEAM_ID:
        raise Stop("built Mac is signed by team %r, not %s" % (si.get("team"), TEAM_ID))
    if not si.get("authorities"):
        raise Stop("built Mac has no signing authority")
    req = designated_requirement(app)
    ent = entitlements(app)
    driver = app / "Contents/Library/Audio/Sill Microphone.driver"
    real_app = bundle_id == MAC_BUNDLE_ID
    if real_app and not driver.is_dir():
        raise Stop("built Mac is missing the Sill Microphone driver")
    result: Dict[str, Any] = {
        "bundle_id": bundle_id, "version": version, "build": build,
        "display_name": display, "team": si.get("team"),
        "authorities": si.get("authorities", []), "requirement": req,
        "entitlements": ent, "commit": info.get("SillCommit"),
        "driver_requirement": designated_requirement(driver) if real_app else "",
    }
    if installed.exists() and installed.resolve() != app.resolve():
        old_id, old_version, old_build = app_version(installed)
        old_si = signature_info(installed)
        old_req = designated_requirement(installed)
        old_ent = entitlements(installed)
        old_driver_req = designated_requirement(installed / "Contents/Library/Audio/Sill Microphone.driver") if real_app else ""
        if old_id != expected_id:
            raise Stop("installed app is not %s: %s" % (expected_id, old_id))
        if int(build) <= int(old_build):
            raise Stop("new Mac build %s is not above installed %s" % (build, old_build))
        if req != old_req:
            raise Stop("designated requirement changed:\n  installed: %s\n  built:     %s" % (old_req, req))
        if ent != old_ent:
            raise Stop("Mac entitlements changed: installed %s, built %s" % (old_ent, ent))
        if old_driver_req != result["driver_requirement"]:
            raise Stop("Sill Microphone driver requirement changed:\n  installed: %s\n  built:     %s" % (old_driver_req, result["driver_requirement"]))
        if old_si.get("authorities", [None])[0] != si.get("authorities", [None])[0]:
            raise Stop("Mac signing certificate changed: installed %s, built %s" % (old_si.get("authorities"), si.get("authorities")))
        result["installed"] = {"version": old_version, "build": old_build,
                               "requirement": old_req, "entitlements": old_ent}
    return result


def verify_ios_app(app: Path, profile: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    verify_codesign(app)
    bundle_id, version, build = app_version(app)
    if bundle_id != IOS_BUNDLE_ID:
        raise Stop("built iOS bundle id is %s, expected %s" % (bundle_id, IOS_BUNDLE_ID))
    display = str(read_info(app).get("CFBundleDisplayName", ""))
    if display != DISPLAY_NAME:
        raise Stop("built iOS display name is %r, expected %r" % (display, DISPLAY_NAME))
    widget = app / "PlugIns/SillWidgets.appex"
    if not widget.is_dir():
        raise Stop("built iOS app is missing PlugIns/SillWidgets.appex")
    verify_codesign(widget)
    w_id, w_version, w_build = app_version(widget)
    if w_id != IOS_BUNDLE_ID + ".widgets":
        raise Stop("widget bundle id is %s, expected %s.widgets" % (w_id, IOS_BUNDLE_ID))
    if w_version != version or w_build != build:
        raise Stop("widget version/build %s (%s) differs from app %s (%s)" % (w_version, w_build, version, build))
    for bundle in (app, widget):
        embedded = bundle / "embedded.mobileprovision"
        if not embedded.is_file():
            raise Stop("missing embedded.mobileprovision in %s" % bundle)
    si = signature_info(app)
    if si.get("team") != TEAM_ID:
        raise Stop("built iOS app team is %r, not %s" % (si.get("team"), TEAM_ID))
    app_ent = entitlements(app)
    widget_ent = entitlements(widget)
    allowed = {"application-identifier", "com.apple.developer.team-identifier", "get-task-allow",
               "com.apple.security.application-groups"}
    for name, ent in (("app", app_ent), ("widget", widget_ent)):
        if not set(ent.keys()).issubset(allowed):
            raise Stop("%s has unexpected entitlements: %s" % (name, sorted(ent.keys())))
        if ent.get("com.apple.developer.team-identifier") != TEAM_ID or ent.get("get-task-allow") is not True:
            raise Stop("%s entitlements are not a development build: %s" % (name, ent))
    if app_ent.get("application-identifier") != TEAM_ID + "." + IOS_BUNDLE_ID:
        raise Stop("app application-identifier is %r" % app_ent.get("application-identifier"))
    if widget_ent.get("application-identifier") != TEAM_ID + "." + IOS_BUNDLE_ID + ".widgets":
        raise Stop("widget application-identifier is %r" % widget_ent.get("application-identifier"))
    app_prof = decode_profile(app / "embedded.mobileprovision")
    widget_prof = decode_profile(widget / "embedded.mobileprovision")
    if not app_prof or not widget_prof:
        raise Stop("cannot decode embedded provisioning profile")
    if str(app_prof.get("UUID")) != str(widget_prof.get("UUID")):
        raise Stop("app and widget do not carry the same provisioning profile")
    exp = profile_expiry(app_prof)
    if not exp or exp <= datetime.now(timezone.utc):
        raise Stop("embedded provisioning profile has expired")
    if not profile_covers(app_prof, IOS_BUNDLE_ID) or not profile_covers(app_prof, IOS_BUNDLE_ID + ".widgets"):
        raise Stop("embedded profile does not cover the app and widget IDs")
    if not profile_grants_app_group(app_prof):
        if "com.apple.security.application-groups" in app_ent or "com.apple.security.application-groups" in widget_ent:
            raise Stop("app carries an App Group entitlement the wildcard profile does not grant")
    if profile is not None and str(profile.get("UUID")) != str(app_prof.get("UUID")):
        raise Stop("embedded profile UUID differs from the chosen profile")
    return {
        "bundle_id": bundle_id, "version": version, "build": build,
        "display_name": display, "widget_id": w_id, "widget_build": w_build,
        "entitlements": app_ent, "widget_entitlements": widget_ent,
        "profile_uuid": str(app_prof.get("UUID", "")),
        "profile_name": str(app_prof.get("Name", "")),
        "profile_expires": exp.strftime("%Y-%m-%dT%H:%M:%SZ") if exp else "",
        "profile_app_id": profile_app_id(app_prof),
        "app_group": "com.apple.security.application-groups" in app_ent,
    }


def build_app_path(build_dir: Path, which: str) -> Path:
    if build_dir.is_dir() and build_dir.suffix == ".app":
        return build_dir
    candidates = [build_dir / which / (APP_NAME + ".app"), build_dir / "mac" / (APP_NAME + ".app"),
                  build_dir / "ios" / (APP_NAME + ".app"), build_dir / (APP_NAME + ".app")]
    for candidate in candidates:
        if candidate.is_dir():
            return candidate
    if build_dir.is_dir() and which == "mac" and (build_dir / "Contents/Info.plist").is_file():
        return build_dir
    raise Stop("no %s app found under %s" % (which, build_dir))


def verify_build_dir(build_dir: Path, against_installed: bool = True) -> Dict[str, Any]:
    mac = build_app_path(build_dir, "mac")
    ios = build_app_path(build_dir, "ios")
    profile = choose_profile()
    mac_report = verify_mac_against_installed(mac, installed=installed_app() if against_installed else mac)
    ios_report = verify_ios_app(ios, profile)
    devices = physical_devices()
    by_slot = {}
    for slot in ("iphone", "ipad"):
        matches = [d for d in devices if d["slot"] == slot]
        if len(matches) == 1:
            state, err = device_installed(matches[0]["udid"])
            by_slot[slot] = state if state else {"error": err}
    return {"mac": mac_report, "ios": ios_report, "profile": {
        "uuid": str(profile.get("UUID", "")), "name": str(profile.get("Name", "")),
        "expires": profile_expiry(profile).strftime("%Y-%m-%dT%H:%M:%SZ") if profile_expiry(profile) else "",
        "app_id": profile_app_id(profile), "app_group": profile_grants_app_group(profile),
    }, "installed_ios": by_slot}


# ---------------------------------------------------------------------------
# Aqua jobs (LaunchAgent)


def aqua_python_job(kind: str, request: Dict[str, Any], job_dir: Path, wait: bool = True,
                    timeout: int = 3600, log_path: Optional[Path] = None) -> Tuple[int, Dict[str, Any]]:
    job_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    label = "com.mrkinglollipop.sill.studio-release.%s.%s.%s" % (kind.replace("-", ""), stamp, os.getpid())
    plist = LAUNCH_AGENTS / (label + ".plist")
    status_path = job_dir / "status.json"
    job_log = log_path or (job_dir / "job.log")
    script_copy = job_dir / "worker.py"
    shutil.copyfile(Path(__file__).resolve(), script_copy)
    os.chmod(script_copy, 0o700)
    request = dict(request)
    request.update({"job_dir": str(job_dir), "status_path": str(status_path),
                    "job_log": str(job_log), "plist_path": str(plist), "label": label})
    request_path = job_dir / "request.json"
    json_write(request_path, request)
    json_write(status_path, {"state": "starting", "kind": kind, "step": "prepared", "updated": now_iso()})
    plist_text = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>%s</string>
<key>LimitLoadToSessionType</key><string>Aqua</string>
<key>ProcessType</key><string>Interactive</string>
<key>ProgramArguments</key><array><string>/usr/bin/python3</string><string>-I</string><string>%s</string><string>_job</string><string>%s</string></array>
<key>RunAtLoad</key><true/>
<key>StandardOutPath</key><string>%s</string>
<key>StandardErrorPath</key><string>%s</string>
</dict></plist>
''' % (label, script_copy, request_path, job_dir / "launchd.out", job_dir / "launchd.err")
    plist.parent.mkdir(parents=True, exist_ok=True)
    plist.write_text(plist_text)
    os.chmod(plist, 0o644)
    p = subprocess.run(["/bin/launchctl", "bootstrap", "gui/%d" % uid(), str(plist)],
                       text=True, capture_output=True, timeout=30)
    if p.returncode != 0:
        detail = ((p.stderr or "") + " " + (p.stdout or "")).strip()
        try:
            plist.unlink()
        except OSError:
            pass
        raise Stop("launchctl could not start the desktop helper (is Matthew's desktop session logged in?): %s" % detail)
    if not wait:
        return 0, {"state": "running", "job_dir": str(job_dir), "label": label}
    seen_pos = 0
    start = time.monotonic()
    terminal = ("done", "failed", "rolled_back", "old_failed")
    try:
        while True:
            if job_log.exists():
                try:
                    text = job_log.read_text(errors="replace")
                    if len(text) > seen_pos:
                        say(text[seen_pos:].rstrip())
                        seen_pos = len(text)
                except OSError:
                    pass
            try:
                status = json.loads(status_path.read_text())
            except Exception:
                status = {}
            state = status.get("state")
            if state in terminal:
                if job_log.exists():
                    text = job_log.read_text(errors="replace")
                    if len(text) > seen_pos:
                        say(text[seen_pos:].rstrip())
                return (0 if state == "done" else (2 if state == "rolled_back" else 1)), status
            pid = status.get("pid")
            if pid and not process_alive(int(pid)):
                time.sleep(0.5)
                try:
                    status = json.loads(status_path.read_text())
                except Exception:
                    status = {}
                if status.get("state") not in terminal:
                    err = ""
                    for extra in ("launchd.err", "launchd.out"):
                        path = job_dir / extra
                        if path.exists() and path.stat().st_size:
                            err += "\n" + path.read_text(errors="replace").strip()[-1000:]
                    raise Stop("desktop helper exited without a final status%s" % err)
                continue
            if time.monotonic() - start > timeout:
                say("still running after %ss; job folder: %s" % (timeout, job_dir))
                return 3, status
            time.sleep(0.35)
    finally:
        subprocess.run(["/bin/launchctl", "bootout", "gui/%d/%s" % (uid(), label)],
                       capture_output=True, timeout=20)
        try:
            if plist.exists():
                plist.unlink()
        except OSError:
            pass


def process_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


# ---------------------------------------------------------------------------
# Worker (runs in Aqua): processes, listeners, log lines


def running_pids(exe: Path) -> List[int]:
    pattern = "^" + re.sub(r'([.^$*+?(){}\[\]|\\])', lambda m: "\\" + m.group(1), str(exe)) + "($| )"
    last_error = None
    for _ in range(2):
        try:
            p = subprocess.run(["/usr/bin/pgrep", "-f", pattern], text=True, capture_output=True, timeout=10)
        except subprocess.TimeoutExpired as error:
            last_error = error
            continue
        if p.returncode == 1:
            return []
        if p.returncode != 0:
            last_error = Stop("pgrep failed: %s" % (p.stderr or "").strip())
            time.sleep(0.2)
            continue
        return [int(x) for x in (p.stdout or "").split() if x.isdigit()]
    raise TimeoutError("could not inspect processes for %s: %s" % (exe, last_error))


def listening_ports(pid: int) -> List[str]:
    try:
        p = subprocess.run(["/usr/sbin/lsof", "-nP", "-a", "-p", str(pid), "-iTCP", "-sTCP:LISTEN"],
                           text=True, capture_output=True, timeout=8)
    except subprocess.TimeoutExpired as error:
        raise TimeoutError("lsof timed out for pid %s" % pid) from error
    ports: List[str] = []
    for line in (p.stdout or "").splitlines()[1:]:
        cols = line.split()
        if len(cols) >= 9:
            for col in reversed(cols):
                if ":" in col:
                    port = col.rsplit(":", 1)[-1]
                    if port.isdigit():
                        ports.append(port)
                        break
    return sorted(set(ports))


def stop_running(exe: Path, graceful: float = 10.0, force: bool = False) -> List[int]:
    pids = running_pids(exe)
    for pid in pids:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    deadline = time.monotonic() + graceful
    while time.monotonic() < deadline:
        pids = [pid for pid in pids if process_alive(pid)]
        if not pids:
            return []
        time.sleep(0.2)
    pids = [pid for pid in pids if process_alive(pid)]
    if force and pids:
        for pid in pids:
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
        deadline = time.monotonic() + 3.0
        while time.monotonic() < deadline:
            pids = [pid for pid in pids if process_alive(pid)]
            if not pids:
                break
            time.sleep(0.2)
    return pids


def open_app(app: Path) -> None:
    p = subprocess.run(["/usr/bin/open", "-g", str(app)], text=True, capture_output=True, timeout=30)
    if p.returncode != 0:
        raise Stop("open -g %s failed: %s" % (app, (p.stderr or p.stdout).strip()[-500:]))


def log_baseline(path: Path) -> Dict[str, int]:
    if path.exists():
        try:
            st = path.stat()
            return {"ino": int(st.st_ino), "size": int(st.st_size)}
        except OSError:
            pass
    return {"ino": 0, "size": 0}


def added_log_text(path: Path, baseline: Dict[str, int]) -> str:
    if not path.exists():
        return ""
    try:
        st = path.stat()
        if baseline["ino"] and st.st_ino == baseline["ino"] and st.st_size >= baseline["size"]:
            with path.open("rb") as f:
                f.seek(baseline["size"])
                return f.read().decode("utf-8", "replace")
        if baseline["ino"] == 0 and st.st_ino == baseline["ino"] and st.st_size >= baseline["size"]:
            return ""
        return path.read_text(errors="replace")
    except OSError:
        return ""


def health_markers(version: str, build: str, app: Path, require_remote: bool) -> List[str]:
    markers = ["Home door:", "Sill %s (%s) running from %s" % (version, build, app)]
    if require_remote:
        markers.append("Remote access: listening")
    return markers


def wait_healthy(exe: Path, app: Path, log_path: Path, version: str, build: str,
                 require_remote: bool, timeout: float, settle: float,
                 baseline: Dict[str, int]) -> Tuple[bool, Dict[str, Any]]:
    markers = health_markers(version, build, app, require_remote)
    started = time.monotonic()
    first_seen: Optional[float] = None
    last_seen: Optional[float] = None
    last_ports: List[str] = []
    last_text = ""
    while time.monotonic() - started < timeout:
        now = time.monotonic()
        try:
            pids = running_pids(exe)
        except Exception:
            time.sleep(0.4)
            continue
        if not pids:
            if first_seen is not None and now - (last_seen or now) > 2.5:
                break
            time.sleep(0.25)
            continue
        first_seen = first_seen or now
        last_seen = now
        pid = pids[0]
        try:
            ports = listening_ports(pid)
        except Exception:
            time.sleep(0.4)
            continue
        last_ports = ports
        if not ports:
            time.sleep(0.25)
            continue
        text = added_log_text(log_path, baseline)
        last_text = text
        if all(marker in text for marker in markers):
            ready_at = time.monotonic()
            settle_until = ready_at + settle
            still_ok = True
            while time.monotonic() < settle_until:
                try:
                    if not running_pids(exe) or not listening_ports(pid):
                        still_ok = False
                        break
                except Exception:
                    pass
                time.sleep(0.3)
            if still_ok:
                confirmed = time.monotonic()
                return True, {"pid": pid, "ports": ports,
                              "elapsed_ms": int((confirmed - started) * 1000),
                              "ready_ms": int((ready_at - started) * 1000),
                              "ready_at": ready_at,
                              "markers": markers}
        time.sleep(0.25)
    new_text = added_log_text(log_path, baseline) or last_text
    tail = "\n".join(new_text.splitlines()[-12:])
    return False, {"elapsed_ms": int((time.monotonic() - started) * 1000),
                   "markers": markers, "ports": last_ports, "log_tail": tail[-1600:],
                   "reason": "did not show listening + startup lines within %.1fs" % timeout}


def write_job_log(req: Dict[str, Any], text: str) -> None:
    path = Path(req.get("job_log", str(Path(req["job_dir"]) / "job.log")))
    line = "%s %s\n" % (time.strftime("%H:%M:%S"), text)
    with path.open("a") as f:
        f.write(line)
    print(line, end="", flush=True)


def update_status(status_path: Path, **values: Any) -> Dict[str, Any]:
    try:
        current = json.loads(status_path.read_text())
    except Exception:
        current = {}
    current.update(values)
    current["updated"] = now_iso()
    json_write(status_path, current)
    return current


def guard_pause(req: Dict[str, Any]) -> Tuple[Optional[Path], bool]:
    raw = req.get("guard_pause")
    if not raw:
        return None, False
    path = Path(raw)
    if path.exists():
        return path, False
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(str(int(time.time())))
    return path, True


def guard_resume(path: Optional[Path], created: bool) -> None:
    if path is not None and created:
        try:
            path.unlink()
        except OSError:
            pass



TCC_DB = Path("/Library/Application Support/com.apple.TCC/TCC.db")


def read_tcc_permissions(bundle_id: str) -> Dict[str, Optional[bool]]:
    """Read the system TCC grants for Sill's two services without asking macOS anything."""
    result: Dict[str, Optional[bool]] = {"screenRecording": None, "accessibility": None}
    if not TCC_DB.is_file():
        return result
    query = ("select service, auth_value from access where client = '%s' and service in "
             "('kTCCServiceScreenCapture','kTCCServiceAccessibility');" % bundle_id.replace("'", "''"))
    try:
        p = subprocess.run(["/usr/bin/sqlite3", str(TCC_DB), query], text=True, capture_output=True, timeout=10)
    except Exception:
        return result
    if p.returncode != 0:
        return result
    for line in (p.stdout or "").splitlines():
        parts = line.split("|")
        if len(parts) != 2:
            continue
        if parts[0] == "kTCCServiceScreenCapture":
            result["screenRecording"] = parts[1].strip() == "2"
        elif parts[0] == "kTCCServiceAccessibility":
            result["accessibility"] = parts[1].strip() == "2"
    return result


def permission_missing_from_text(text: str) -> Dict[str, bool]:
    """Only a confirmed refusal of Screen Recording counts. A momentary refusal from the
    screen-recording-asks branch, and a transient Status line, do not."""
    missing: Dict[str, bool] = {}
    if "Capture: macOS now answers the Screen Recording check no" in text:
        missing["screenRecording"] = True
    if "Accessibility is still off" in text or "Accessibility: Not Allowed" in text:
        missing["accessibility"] = True
    return missing


def check_new_permissions(log_path: Path, baseline: Dict[str, int], bundle_id: str,
                          old_tcc: Dict[str, Optional[bool]], wait_seconds: float = 5.0) -> Tuple[bool, Dict[str, Any]]:
    """Compare the new app's own startup/status report and TCC with what the old app had."""
    old_required = {
        "screenRecording": old_tcc.get("screenRecording") is not False,
        "accessibility": old_tcc.get("accessibility") is not False,
    }
    deadline = time.monotonic() + wait_seconds
    text = ""
    missing: Dict[str, bool] = {}
    while True:
        text = added_log_text(log_path, baseline)
        missing = permission_missing_from_text(text)
        if missing:
            break
        if any(line.strip().startswith("Status:") and "Status: Starting" not in line for line in text.splitlines()):
            break
        if time.monotonic() >= deadline:
            break
        time.sleep(0.25)
    new_tcc = read_tcc_permissions(bundle_id)
    reasons: List[str] = []
    for key, label in (("screenRecording", "Screen Recording"), ("accessibility", "Accessibility")):
        if not old_required.get(key):
            continue
        if missing.get(key):
            reasons.append("new app reports %s off (old app had it)" % label)
        if old_tcc.get(key) is True and new_tcc.get(key) is not True:
            reasons.append("%s TCC grant changed from 2 to %r" % (label, new_tcc.get(key)))
    return (not reasons, {"reason": "; ".join(reasons) if reasons else "ok",
                          "old_tcc": old_tcc, "new_tcc": new_tcc, "missing": missing,
                          "log_tail": "\\n".join(text.splitlines()[-8:])})


def read_log_progress(path: Path, state: Dict[str, int]) -> Tuple[str, Dict[str, int]]:
    if not path.exists():
        return "", state
    try:
        st = path.stat()
        ino = int(st.st_ino)
        size = int(st.st_size)
        if int(state.get("ino", 0)) == 0:
            return path.read_text(errors="replace"), {"ino": ino, "size": size}
        if ino == int(state.get("ino", 0)) and size >= int(state.get("size", 0)):
            with path.open("rb") as f:
                f.seek(int(state.get("size", 0)))
                data = f.read()
            return data.decode("utf-8", "replace"), {"ino": ino, "size": size}
        return path.read_text(errors="replace"), {"ino": ino, "size": size}
    except OSError:
        return "", state


def start_probation(req: Dict[str, Any], install_job_dir: Path, baseline: Dict[str, int],
                    old_tcc: Dict[str, Optional[bool]], old_version: str, old_build: str,
                    new_version: str, new_build: str, settle: float) -> Path:
    prob_dir = Path(req["state_root"]) / "jobs" / ("probation-%s-%s" % (time.strftime("%Y%m%d-%H%M%S"), os.getpid()))
    if prob_dir.exists():
        prob_dir = Path(str(prob_dir) + "-2")
    prob_req = {
        "kind": "probation", "app": req["app"], "bundle_id": req.get("bundle_id"),
        "log_file": req["log_file"], "state_root": req["state_root"],
        "guard_pause": req.get("guard_pause", ""), "old_live_app": str(install_job_dir / "old.app"),
        "install_job_dir": str(install_job_dir), "install_job_id": install_job_dir.name,
        "old_app_backup": req.get("old_app_backup"), "old_version": old_version, "old_build": old_build,
        "new_version": new_version, "new_build": new_build, "new_start_baseline": baseline,
        "old_permissions": old_tcc, "require_remote": bool(req.get("require_remote", True)),
        "probation_seconds": float(req.get("probation_seconds", 1800)),
        "picture_grace": float(req.get("picture_grace", 20)),
        "restart_limit": int(req.get("restart_limit", 3)), "settle": settle,
    }
    aqua_python_job("probation", prob_req, prob_dir, wait=False)
    return prob_dir


def update_last_install(req: Dict[str, Any], **values: Any) -> None:
    path = Path(req.get("state_root", str(state_root()))) / "last-install.json"
    try:
        data = json.loads(path.read_text())
    except Exception:
        return
    if data.get("job_id") and req.get("install_job_id") and data["job_id"] != req["install_job_id"]:
        return
    data.update(values)
    json_write(path, data)


def probation_rollback(req: Dict[str, Any], trigger: str, detail: Dict[str, Any],
                       status_path: Path) -> Dict[str, Any]:
    app = Path(req["app"])
    log_path = Path(req["log_file"])
    job_dir = Path(req["job_dir"])
    install_dir = Path(req.get("install_job_dir", str(job_dir)))
    exe = app_executable(app)
    require_remote = bool(req.get("require_remote", True))
    settle = float(req.get("settle", 2))
    old_live = Path(req.get("old_live_app", str(install_dir / "old.app")))
    old_backup = Path(req["old_app_backup"]) if req.get("old_app_backup") else None
    pause, created = guard_pause(req)
    restore = job_dir / "restore-old.app"
    failed = job_dir / "failed-probation.app"
    try:
        if old_live.is_dir():
            old_source = old_live
            copy_needed = False
        elif old_backup is not None and old_backup.is_dir():
            old_source = old_backup
            copy_needed = True
        else:
            raise Stop("neither the staged old app nor its backup is present")
        old_id, old_version, old_build = app_version(old_source)
        if app.exists():
            _, cur_version, cur_build = app_version(app)
            if cur_version == old_version and cur_build == old_build:
                update_status(status_path, state="done", step="finished", already=True, trigger=trigger)
                return {"ok": True, "state": "done", "already": True}
        if copy_needed:
            if restore.exists():
                shutil.rmtree(restore)
            ditto(old_source, restore)
            verify_codesign(restore)
        t_stop = time.monotonic()
        stop_running(exe, graceful=8.0, force=True)
        t_stop = time.monotonic()
        if app.exists():
            if failed.exists():
                shutil.rmtree(failed)
            os.rename(str(app), str(failed))
        if copy_needed:
            os.rename(str(restore), str(app))
        else:
            os.rename(str(old_live), str(app))
        baseline = log_baseline(log_path)
        open_app(app)
        write_job_log(req, "probation rollback (%s): old app put back; waiting up to 15s for it to listen" % trigger)
        ok, od = wait_healthy(exe, app, log_path, old_version, old_build, require_remote,
                              15.0, settle, baseline)
        if ok:
            t_old = float(od.get("ready_at", time.monotonic()))
            result: Dict[str, Any] = {
                "ok": False, "state": "rolled_back", "trigger": trigger, "detail": detail,
                "old_version": old_version, "old_build": old_build,
                "old_pid": od["pid"], "old_ports": od["ports"], "old_started_ms": od["elapsed_ms"],
                "failed_app": str(failed),
                "unreachable_ms": int((t_old - t_stop) * 1000),
            }
            write_job_log(req, "PROBATION ROLLED BACK old app: pid %s ports %s; reason %s" %
                          (od["pid"], ",".join(od["ports"]), trigger))
            update_status(status_path, step="finished", **result)
            return result
        result = {"ok": False, "state": "old_failed", "trigger": trigger, "detail": detail,
                  "old_version": old_version, "old_build": old_build, "old_failure": od,
                  "unreachable_ms": int((time.monotonic() - t_stop) * 1000)}
        write_job_log(req, "PROBATION ROLLBACK OLD APP DID NOT LISTEN: %s" % od.get("reason"))
        update_status(status_path, step="finished", **result)
        return result
    finally:
        guard_resume(pause, created)


def _connection_endpoint(line: str) -> Optional[str]:
    if "Client connected:" in line:
        return line.split("Client connected:", 1)[1].strip()
    if "Remote client connected:" in line:
        tail = line.split("Remote client connected:", 1)[1].strip()
        match = re.search(r"\(([^()]*)\)\s*$", tail)
        return match.group(1) if match else None
    return None


def _left_endpoint(line: str) -> Optional[str]:
    if "Client left:" in line:
        return line.split("Client left:", 1)[1].strip()
    return None


def _is_picture_request(line: str) -> bool:
    return "Source:" in line and (" asked for it" in line or " picked it" in line)


def _marks_locked(line: str) -> bool:
    if "Locked:" in line and ("screen is locked" in line or "another user" in line
                              or "login window" in line or "macOS did not say" in line):
        return True
    return "the Mac is locked" in line or "placeholder (this Mac is locked" in line


def _marks_unlocked(line: str) -> bool:
    return "Unlocked:" in line and "screen is unlocked" in line


def _marks_display_unavailable(line: str) -> bool:
    return any(text in line for text in ("Woke the display for", "display read asleep",
                                         "Could not wake the display", "screens are asleep",
                                         "display reads asleep", "while the display reads asleep"))


def job_probation(req: Dict[str, Any], status: Dict[str, Any]) -> Dict[str, Any]:
    app = Path(req["app"])
    log_path = Path(req["log_file"])
    status_path = Path(req["status_path"])
    exe = app_executable(app)
    old_version, old_build = str(req["old_version"]), str(req["old_build"])
    new_version, new_build = str(req["new_version"]), str(req["new_build"])
    old_required = {
        "screenRecording": req.get("old_permissions", {}).get("screenRecording") is not False,
        "accessibility": req.get("old_permissions", {}).get("accessibility") is not False,
    }
    duration = float(req.get("probation_seconds", 1800))
    grace = float(req.get("picture_grace", 20))
    restart_limit = int(req.get("restart_limit", 3))
    state: Dict[str, int] = dict(req.get("new_start_baseline") or {"ino": 0, "size": 0})
    started = time.monotonic()
    deadline = started + duration
    startup_marker = "Sill %s (%s) running from %s" % (new_version, new_build, app)
    startup_count = 0
    restarts = 0
    connections = 0
    pictures = 0
    active: Dict[str, Dict[str, Any]] = {}
    locked = False
    partial = ""
    trigger: Optional[str] = None
    trigger_detail: Dict[str, Any] = {}
    write_job_log(req, "probation started: %.0fs, picture grace %.0fs, restart limit %d" %
                  (duration, grace, restart_limit))
    update_status(status_path, state="running", step="probation", duration_seconds=int(duration))
    last_status = 0.0
    last_superseded_check = 0.0
    while time.monotonic() < deadline:
        now = time.monotonic()
        if now - last_superseded_check >= 5.0:
            last_superseded_check = now
            try:
                if app.exists():
                    _, cur_version, cur_build = app_version(app)
                    if cur_build != new_build or cur_version != new_version:
                        update_status(status_path, state="done", step="finished", reason="superseded",
                                      restarts=restarts, connections=connections, pictures=pictures)
                        write_job_log(req, "probation superseded: installed %s (%s)" % (cur_version, cur_build))
                        update_last_install(req, probation_state="superseded", probation_finished_at=now_iso())
                        return {"ok": True, "state": "done", "superseded": True}
            except Stop:
                pass
        chunk, state = read_log_progress(log_path, state)
        if chunk:
            partial += chunk
            lines = partial.splitlines(keepends=True)
            if lines and not lines[-1].endswith("\n"):
                partial = lines.pop()
            else:
                partial = ""
            for line in lines:
                if startup_marker in line:
                    startup_count += 1
                    if startup_count > 1:
                        restarts = startup_count - 1
                        write_job_log(req, "probation: restart %d seen" % restarts)
                    if restarts >= restart_limit and trigger is None:
                        trigger = "restarts"
                        trigger_detail = {"restarts": restarts, "limit": restart_limit}
                if _marks_locked(line):
                    locked = True
                    for cstate in active.values():
                        cstate["exempt"] = True
                if _marks_unlocked(line):
                    locked = False
                if _marks_display_unavailable(line):
                    for cstate in active.values():
                        cstate["exempt"] = True
                endpoint = _connection_endpoint(line)
                if endpoint:
                    connections += 1
                    active[endpoint] = {"pending": None, "exempt": locked, "request": ""}
                    write_job_log(req, "probation: device connected (#%d); waiting for a picture request" % connections)
                leaving = _left_endpoint(line)
                if leaving and leaving in active:
                    cstate = active.pop(leaving)
                    if cstate.get("pending") is not None:
                        write_job_log(req, "probation: device left before a picture; no rollback for it")
                if _is_picture_request(line) and active:
                    endpoint = list(active.keys())[-1]
                    cstate = active[endpoint]
                    if locked or "the Mac is locked" in line:
                        cstate["exempt"] = True
                        locked = True
                    cstate["pending"] = time.monotonic()
                    cstate["request"] = line.strip()[-220:]
                    write_job_log(req, "probation: device asked for a picture; waiting up to %.0fs for net.sent" % grace)
                if re.search(r"\[1s\].*?\bnet\.sent\s+([1-9][0-9]*)", line):
                    pictures += 1
                    for cstate in active.values():
                        cstate["pending"] = None
                    write_job_log(req, "probation: picture frame sent (%d counted)" % pictures)
                if old_required["screenRecording"] and "Capture: macOS now answers the Screen Recording check no" in line and trigger is None:
                    trigger = "permission"
                    trigger_detail = {"reason": "confirmed Screen Recording no during probation"}
                if old_required["accessibility"] and ("Accessibility is still off" in line or "Accessibility: Not Allowed" in line) and trigger is None:
                    trigger = "permission"
                    trigger_detail = {"reason": "new app reports Accessibility off during probation"}
        now = time.monotonic()
        for endpoint, cstate in active.items():
            if cstate.get("pending") is not None and not cstate.get("exempt") and now - cstate["pending"] >= grace:
                trigger = "no-picture"
                trigger_detail = {"connected": sum(1 for c in active.values() if c.get("pending") is not None),
                                  "pictures": pictures, "grace_seconds": grace,
                                  "request": cstate.get("request", "")}
                break
        if trigger is not None:
            break
        if now - last_status >= 5.0:
            pending = any(c.get("pending") is not None and not c.get("exempt") for c in active.values())
            update_status(status_path, state="running", step="probation",
                          seconds_left=max(0, int(deadline - now)), restarts=restarts,
                          connections=connections, pictures=pictures,
                          pending_picture=pending)
            last_status = now
        time.sleep(0.5)
    if trigger is None:
        update_status(status_path, state="done", step="finished", passed=True, restarts=restarts,
                      connections=connections, pictures=pictures)
        write_job_log(req, "probation passed after %.0fs (connections %d, pictures %d, restarts %d)" %
                      (duration, connections, pictures, restarts))
        update_last_install(req, probation_state="passed", probation_finished_at=now_iso())
        return {"ok": True, "state": "done", "passed": True, "restarts": restarts,
                "connections": connections, "pictures": pictures}
    write_job_log(req, "probation trigger %s: %s" % (trigger, json.dumps(trigger_detail, sort_keys=True)))
    update_status(status_path, state="running", step="probation rollback: %s" % trigger,
                  trigger=trigger, detail=trigger_detail, restarts=restarts,
                  connections=connections, pictures=pictures)
    result = probation_rollback(req, trigger, trigger_detail, status_path)
    update_last_install(req, probation_state=result.get("state"), probation_finished_at=now_iso(),
                        probation_reason=trigger)
    return result


def job_install(req: Dict[str, Any], status: Dict[str, Any]) -> Dict[str, Any]:
    app = Path(req["app"])
    new_app = Path(req["new_app"])
    job_dir = Path(req["job_dir"])
    log_path = Path(req["log_file"])
    require_remote = bool(req.get("require_remote", True))
    timeout = float(req.get("health_timeout", 20))
    settle = float(req.get("settle", 2))
    exe = app_executable(app)
    old_id, old_version, old_build = app_version(app)
    new_id, new_version, new_build = app_version(new_app)
    bundle_id = str(req.get("bundle_id", mac_bundle_id()))
    old_tcc = read_tcc_permissions(bundle_id)
    pause, created = guard_pause(req)
    status_path = Path(req["status_path"])
    old_live = job_dir / "old.app"
    failed_live = job_dir / "failed.app"
    if old_live.exists() or failed_live.exists():
        guard_resume(pause, created)
        raise Stop("job folder already has an old or failed app: %s" % job_dir)
    official_running = running_pids(OFFICIAL_SILL_APP / "Contents/MacOS/Sill")
    if official_running:
        guard_resume(pause, created)
        raise Stop("official Sill is running (pid %s); quit it first; nothing changed about it" % ",".join(map(str, official_running)))
    was_running = bool(running_pids(exe))
    t_stopped = time.monotonic()
    try:
        update_status(status_path, state="running", step="stopping old app", old_version=old_version,
                      old_build=old_build, new_version=new_version, new_build=new_build)
        write_job_log(req, "stopping installed app (was running: %s)" % was_running)
        if was_running:
            left = stop_running(exe, graceful=10.0, force=False)
            if left:
                raise Stop("installed app did not quit within 10s; nothing replaced")
        t_stopped = time.monotonic()
        os.rename(str(app), str(old_live))
        try:
            update_status(status_path, step="putting new app in place")
            os.rename(str(new_app), str(app))
        except Exception:
            if not app.exists() and old_live.exists():
                os.rename(str(old_live), str(app))
            raise
        try:
            baseline = log_baseline(log_path)
            update_status(status_path, step="opening new app")
            open_app(app)
            write_job_log(req, "opened new app; waiting up to %.0fs for listener and startup lines" % timeout)
            ok, detail = wait_healthy(exe, app, log_path, new_version, new_build, require_remote,
                                      timeout, settle, baseline)
        except Exception as error:
            ok = False
            detail = {"reason": "could not open or check new app: %s" % error, "log_tail": ""}
            baseline = log_baseline(log_path)
        probation_dir: Optional[Path] = None
        if ok:
            update_status(status_path, step="checking permissions")
            perm_ok, perm_detail = check_new_permissions(log_path, baseline, bundle_id, old_tcc)
            if not perm_ok:
                ok = False
                detail = perm_detail
            else:
                try:
                    probation_dir = start_probation(req, job_dir, baseline, old_tcc,
                                                    old_version, old_build, new_version, new_build, settle)
                except Exception as error:
                    ok = False
                    detail = {"reason": "could not start probation: %s" % error}
        if ok:
            t_healthy = float(detail.get("ready_at", time.monotonic()))
            result = {
                "ok": True, "state": "done", "new_version": new_version, "new_build": new_build,
                "old_version": old_version, "old_build": old_build,
                "old_was_running": was_running, "new_pid": detail["pid"], "new_ports": detail["ports"],
                "new_started_ms": detail["elapsed_ms"], "new_ready_ms": detail.get("ready_ms"),
                "permissions": perm_detail,
                "probation_job_dir": str(probation_dir) if probation_dir else "",
                "probation_seconds": float(req.get("probation_seconds", 1800)),
                "unreachable_ms": int((t_healthy - t_stopped) * 1000) if was_running else 0,
            }
            write_job_log(req, "NEW APP LISTENING: pid %s ports %s; Sill was unreachable for %s ms" %
                          (detail["pid"], ",".join(detail["ports"]), result["unreachable_ms"]))
            write_job_log(req, "permissions: %s; probation %s for %.0fs" %
                          (perm_detail.get("reason", "ok"), probation_dir,
                           float(req.get("probation_seconds", 1800))))
            last_install = {
                "installed_at": now_iso(), "job_id": job_dir.name,
                "app": str(app), "bundle_id": bundle_id,
                "old_version": old_version, "old_build": old_build,
                "new_version": new_version, "new_build": new_build,
                "backup_dir": req.get("backup_dir"),
                "old_app_backup": req.get("old_app_backup"),
                "old_live_app": str(old_live),
                "require_remote": require_remote,
                "log_file": str(log_path),
                "old_permissions": old_tcc,
                "probation_job_dir": str(probation_dir) if probation_dir else "",
                "probation_started_at": now_iso(),
                "probation_seconds": float(req.get("probation_seconds", 1800)),
                "picture_grace": float(req.get("picture_grace", 20)),
                "restart_limit": int(req.get("restart_limit", 3)),
            }
            json_write(Path(req["state_root"]) / "last-install.json", last_install)
            update_status(status_path, step="finished", **result)
            return result
        update_status(status_path, state="running", step="new app failed checks; restoring old app",
                      new_health=detail)
        write_job_log(req, "new app failed (%s)" % detail.get("reason"))
        tail_new = added_log_text(log_path, baseline)
        write_job_log(req, "new log tail:\n" + "\n".join(tail_new.splitlines()[-20:]))
        stop_running(exe, graceful=3.0, force=True)
        if app.exists():
            os.rename(str(app), str(failed_live))
        os.rename(str(old_live), str(app))
        old_baseline = log_baseline(log_path)
        open_app(app)
        write_job_log(req, "old app put back; waiting up to 15s for it to listen")
        old_ok, old_detail = wait_healthy(exe, app, log_path, old_version, old_build, require_remote,
                                          15.0, settle, old_baseline)
        if old_ok:
            t_old = float(old_detail.get("ready_at", time.monotonic()))
            result = {
                "ok": False, "state": "rolled_back", "failure": detail,
                "old_version": old_version, "old_build": old_build,
                "old_was_running": was_running, "old_pid": old_detail["pid"],
                "old_ports": old_detail["ports"], "new_version": new_version, "new_build": new_build,
                "old_started_ms": old_detail["elapsed_ms"], "old_ready_ms": old_detail.get("ready_ms"),
                "failed_app": str(failed_live),
                "unreachable_ms": int((t_old - t_stopped) * 1000) if was_running else 0,
            }
            write_job_log(req, "OLD APP BACK AND LISTENING: pid %s ports %s; unreachable %s ms" %
                          (old_detail["pid"], ",".join(old_detail["ports"]), result["unreachable_ms"]))
            tail_old = added_log_text(log_path, old_baseline)
            write_job_log(req, "old log tail:\n" + "\n".join(tail_old.splitlines()[-15:]))
            update_status(status_path, step="finished", **result)
            return result
        result = {
            "ok": False, "state": "old_failed", "failure": detail, "old_failure": old_detail,
            "old_version": old_version, "old_build": old_build,
            "new_version": new_version, "new_build": new_build,
            "failed_app": str(failed_live),
            "unreachable_ms": int((time.monotonic() - t_stopped) * 1000) if was_running else 0,
        }
        write_job_log(req, "OLD APP DID NOT START/LISTEN: %s" % old_detail.get("reason"))
        update_status(status_path, step="finished", **result)
        return result
    finally:
        guard_resume(pause, created)


def job_rollback(req: Dict[str, Any], status: Dict[str, Any]) -> Dict[str, Any]:
    app = Path(req["app"])
    source_old = Path(req["source_old_app"])
    job_dir = Path(req["job_dir"])
    log_path = Path(req["log_file"])
    require_remote = bool(req.get("require_remote", True))
    timeout = float(req.get("health_timeout", 20))
    settle = float(req.get("settle", 2))
    status_path = Path(req["status_path"])
    verify_codesign(source_old)
    old_id, old_version, old_build = app_version(source_old)
    if old_id != req.get("bundle_id", mac_bundle_id()):
        raise Stop("backup bundle id %s does not match %s" % (old_id, req.get("bundle_id")))
    exe = app_executable(app)
    pause, created = guard_pause(req)
    restore = job_dir / "restore.app"
    rolled_back = job_dir / "rolled-back-from.app"
    try:
        current_id, current_version, current_build = app_version(app)
        write_job_log(req, "rollback: installed %s (%s) -> backup %s (%s)" %
                      (current_version, current_build, old_version, old_build))
        if current_build == old_build and current_version == old_version and current_id == old_id:
            pids = running_pids(exe)
            if pids and listening_ports(pids[0]):
                update_status(status_path, state="done", step="finished", already=True,
                              old_version=old_version, old_build=old_build, unreachable_ms=0)
                return {"state": "done", "already": True, "ok": True}
            baseline = log_baseline(log_path)
            open_app(app)
            ok, detail = wait_healthy(exe, app, log_path, old_version, old_build, require_remote,
                                      timeout, settle, baseline)
            if not ok:
                raise Stop("already on old build, but it did not start/listen: %s" % detail.get("reason"))
            update_status(status_path, state="done", step="finished", already=True,
                          old_pid=detail["pid"], old_ports=detail["ports"], unreachable_ms=0, ok=True)
            return {"state": "done", "already": True, "ok": True}
        if restore.exists():
            shutil.rmtree(restore)
        ditto(source_old, restore)
        verify_codesign(restore)
        was_running = bool(running_pids(exe))
        update_status(status_path, state="running", step="stopping installed app")
        if was_running:
            left = stop_running(exe, graceful=10.0, force=False)
            if left:
                raise Stop("installed app did not quit within 10s; nothing restored")
        t_stopped = time.monotonic()
        if app.exists():
            os.rename(str(app), str(rolled_back))
        os.rename(str(restore), str(app))
        baseline = log_baseline(log_path)
        update_status(status_path, state="running", step="opening old app")
        open_app(app)
        write_job_log(req, "old app put back; waiting up to %.0fs for it to listen" % timeout)
        ok, detail = wait_healthy(exe, app, log_path, old_version, old_build, require_remote,
                                  timeout, settle, baseline)
        if ok:
            t_old = float(detail.get("ready_at", time.monotonic()))
            result = {
                "ok": True, "state": "done", "old_version": old_version, "old_build": old_build,
                "old_pid": detail["pid"], "old_ports": detail["ports"],
                "from_version": current_version, "from_build": current_build,
                "old_started_ms": detail["elapsed_ms"], "old_ready_ms": detail.get("ready_ms"),
                "unreachable_ms": int((t_old - t_stopped) * 1000) if was_running else 0,
                "rolled_back_to": str(rolled_back),
            }
            write_job_log(req, "OLD APP BACK AND LISTENING: pid %s ports %s; unreachable %s ms" %
                          (detail["pid"], ",".join(detail["ports"]), result["unreachable_ms"]))
            update_status(status_path, step="finished", **result)
            return result
        result = {"ok": False, "state": "old_failed", "old_version": old_version, "old_build": old_build,
                  "old_failure": detail,
                  "unreachable_ms": int((time.monotonic() - t_stopped) * 1000) if was_running else 0}
        write_job_log(req, "OLD APP DID NOT START/LISTEN: %s" % detail.get("reason"))
        update_status(status_path, step="finished", **result)
        return result
    finally:
        guard_resume(pause, created)


# ---------------------------------------------------------------------------
# Worker build


def tail_file(path: Path, lines: int = 30) -> str:
    try:
        return "\n".join(path.read_text(errors="replace").splitlines()[-lines:])
    except OSError:
        return ""


def run_logged(req: Dict[str, Any], log_file: Path, command: List[Any], cwd: Path,
               env: Dict[str, str], timeout: int, label: str) -> None:
    log_file.parent.mkdir(parents=True, exist_ok=True)
    write_job_log(req, "starting %s" % label)
    with log_file.open("w") as out:
        p = subprocess.run([str(a) for a in command], cwd=str(cwd), env=env, stdout=out,
                           stderr=subprocess.STDOUT, timeout=timeout)
    if p.returncode != 0:
        raise Stop("%s failed (exit %s); last lines of %s:\n%s" %
                   (label, p.returncode, log_file, tail_file(log_file)))
    write_job_log(req, "%s finished" % label)


def write_entitlements(path: Path, bundle_id: str, app_group: bool) -> None:
    data: Dict[str, Any] = {
        "application-identifier": TEAM_ID + "." + bundle_id,
        "com.apple.developer.team-identifier": TEAM_ID,
        "get-task-allow": True,
    }
    if app_group:
        data["com.apple.security.application-groups"] = [APP_GROUP]
    path.write_text(plistlib.dumps(data).decode())


def job_build(req: Dict[str, Any], status: Dict[str, Any]) -> Dict[str, Any]:
    session = subprocess.run(["/bin/launchctl", "managername"], capture_output=True, text=True, timeout=20).stdout.strip()
    if session != "Aqua":
        raise Stop("build worker is not in Matthew's Aqua session (launchctl managername=%r)" % session)
    source = Path(req["source"])
    run_dir = Path(req["run_dir"])
    out = Path(req["out"])
    logs = run_dir / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    work = run_dir / "work"
    work.mkdir(parents=True, exist_ok=True)
    tmp = work / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    memory_wrapper = Path(req["memory_wrapper"])
    identity = req["identity"]
    commit = req["commit"]
    mac_build = str(req["mac_build"])
    ios_build = str(req["ios_build"])
    version = req["version"]
    profile_path = Path(req["profile_path"])
    app_group = bool(req.get("app_group"))
    status_path = Path(req["status_path"])
    env = dict(os.environ)
    env["HOME"] = str(Path.home())
    env["PATH"] = "/Applications/Xcode.app/Contents/Developer/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin"
    env["TMPDIR"] = str(tmp)
    env["LC_ALL"] = "C"
    for key in ("SILL_CAMERA_EXTENSION", "SILL_UNIVERSAL", "SILL_RELEASE_NIGHTLY", "SILL_RELEASE_DRY_RUN",
                "SILL_PROVISION_PROFILE", "SILL_INSTALL_DIR"):
        env.pop(key, None)
    update_status(status_path, state="running", step="building Mac app")
    mac_out = out / "mac" / (APP_NAME + ".app")
    if mac_out.exists():
        shutil.rmtree(mac_out)
    mac_env = dict(env)
    mac_env.update({
        "SILL_SIGN_IDENTITY": identity,
        "SILL_APP_OUT": str(mac_out),
        "SILL_BUILD_NUMBER": mac_build,
        "SILL_COMMIT": commit,
    })
    run_logged(req, logs / "mac-build.log",
               [memory_wrapper, "/bin/bash", "Scripts/make-app.sh"], cwd=source, env=mac_env,
               timeout=1800, label="Mac build and sign")
    if not mac_out.is_dir():
        raise Stop("Mac build did not leave %s" % mac_out)
    verify_mac_against_installed(mac_out)
    write_job_log(req, "Mac app built and signed: %s (%s)" % (version, mac_build))

    update_status(status_path, state="running", step="building iOS app")
    derived = work / "DerivedData"
    command = [
        memory_wrapper, "/usr/bin/xcodebuild", "-project", "iOSClient/Sill.xcodeproj",
        "-scheme", "Sill", "-destination", "generic/platform=iOS", "-configuration", "Release",
        "-derivedDataPath", str(derived), "-jobs", "4", "CODE_SIGNING_ALLOWED=NO",
        "CODE_SIGNING_REQUIRED=NO", "ARCHS=arm64", "MARKETING_VERSION=%s" % version,
        "CURRENT_PROJECT_VERSION=%s" % ios_build, "INFOPLIST_KEY_CFBundleDisplayName=%s" % DISPLAY_NAME,
        "build",
    ]
    run_logged(req, logs / "ios-build.log", command, cwd=source, env=env,
               timeout=1800, label="iOS build")
    product = derived / "Build/Products/Release-iphoneos/Sill.app"
    if not product.is_dir():
        raise Stop("iOS build did not leave %s" % product)
    ios_out = out / "ios" / (APP_NAME + ".app")
    if ios_out.exists():
        shutil.rmtree(ios_out)
    ditto(product, ios_out)
    widget = ios_out / "PlugIns/SillWidgets.appex"
    if not widget.is_dir():
        raise Stop("iOS build did not embed SillWidgets.appex")

    update_status(status_path, state="running", step="signing iOS app")
    profile_bytes = profile_path.read_bytes()
    for bundle in (ios_out, widget):
        (bundle / "embedded.mobileprovision").write_bytes(profile_bytes)
        subprocess.run(["/usr/bin/xattr", "-c", str(bundle / "embedded.mobileprovision")],
                       capture_output=True, timeout=20)
    ents_dir = work / "ents"
    ents_dir.mkdir(parents=True, exist_ok=True)
    app_ents = ents_dir / "app.plist"
    widget_ents = ents_dir / "widget.plist"
    write_entitlements(app_ents, IOS_BUNDLE_ID, app_group)
    write_entitlements(widget_ents, IOS_BUNDLE_ID + ".widgets", app_group)
    nested: List[Path] = []
    for base, dirs, files in os.walk(ios_out):
        for d in list(dirs):
            p = Path(base) / d
            if p.suffix in (".framework", ".appex"):
                nested.append(p)
    for path in sorted(nested, key=lambda p: len(str(p)), reverse=True):
        if path.suffix == ".framework":
            run(["/usr/bin/codesign", "--force", "--sign", identity, "--timestamp=none",
                 "--generate-entitlement-der", str(path)], timeout=120)
    run(["/usr/bin/codesign", "--force", "--sign", identity, "--entitlements", str(widget_ents),
         "--timestamp=none", "--generate-entitlement-der", str(widget)], timeout=120)
    run(["/usr/bin/codesign", "--force", "--sign", identity, "--entitlements", str(app_ents),
         "--timestamp=none", "--generate-entitlement-der", str(ios_out)], timeout=120)
    report = verify_ios_app(ios_out)
    write_job_log(req, "iOS app built and signed: %s (%s), widget %s" %
                  (version, ios_build, report["widget_build"]))

    build_report = {
        "created_at": now_iso(), "commit": commit, "version": version,
        "mac_build": mac_build, "ios_build": ios_build,
        "mac_bundle_id": MAC_BUNDLE_ID, "ios_bundle_id": IOS_BUNDLE_ID,
        "team": TEAM_ID, "identity": identity,
        "profile_uuid": report["profile_uuid"], "profile_name": report["profile_name"],
        "profile_expires": report["profile_expires"], "profile_app_id": report["profile_app_id"],
        "ios_app_group": report["app_group"],
        "mac_requirement": designated_requirement(mac_out),
        "mac_entitlements": entitlements(mac_out),
        "ios_entitlements": report["entitlements"],
        "widget_entitlements": report["widget_entitlements"],
    }
    json_write(out / "build.json", build_report)
    update_status(status_path, state="done", step="finished", report=build_report,
                  log_files=[str(p) for p in sorted(logs.glob("*.log"))])
    return build_report


def job_main(request_path: str) -> int:
    req = json.loads(Path(request_path).read_text())
    status_path = Path(req["status_path"])
    update_status(status_path, state="running", pid=os.getpid(), step="starting")
    code = 0
    try:
        kind = req["kind"]
        if kind == "build":
            result = job_build(req, json.loads(status_path.read_text()))
        elif kind == "install-mac":
            result = job_install(req, json.loads(status_path.read_text()))
            code = 0 if result.get("ok") else (2 if result.get("state") == "rolled_back" else 1)
        elif kind == "rollback-mac":
            result = job_rollback(req, json.loads(status_path.read_text()))
            code = 0 if result.get("ok") else 1
        elif kind == "probation":
            result = job_probation(req, json.loads(status_path.read_text()))
            code = 0 if result.get("ok") else (2 if result.get("state") == "rolled_back" else 1)
        else:
            raise Stop("unknown job kind %r" % kind)
    except Exception as error:
        detail = str(error)
        write_job_log(req, "FAILED: " + detail)
        write_job_log(req, traceback.format_exc())
        update_status(status_path, state="failed", step="failed", error=detail)
        code = 1
    finally:
        plist = req.get("plist_path")
        if plist:
            try:
                Path(plist).unlink()
            except OSError:
                pass
    return code


# ---------------------------------------------------------------------------
# CLI commands


def cmd_profiles(args: Any) -> int:
    rows, devices = profile_rows()
    say("Physical devices seen: %s" % ", ".join(sorted(d["slot"] for d in devices)))
    if not rows:
        say("No provisioning profiles for team %s cover a Sill identifier." % TEAM_ID)
        return 1
    for row in rows:
        say("profile %s" % row["uuid"])
        say("  name: %s" % row["name"])
        say("  app id: %s" % row["app_id"])
        say("  expires: %s (%s)" % (row["expires"], "valid" if row["valid"] else "EXPIRED"))
        say("  covers iPhone: %s; covers iPad: %s; signed devices: %d" %
            ("yes" if row["iphone"] else "no", "yes" if row["ipad"] else "no", row["devices"]))
        say("  get-task-allow: %s; App Group '%s' granted: %s" %
            ("yes" if row["get_task_allow"] else "no", APP_GROUP, "yes" if row["app_group"] else "no"))
    try:
        chosen = choose_profile()
        say("Chosen for a build: %s (%s)" % (chosen.get("UUID"), chosen.get("Name")))
    except Stop as error:
        say("No usable profile: %s" % error)
        return 1
    return 0


def cmd_build(args: Any) -> int:
    if args.out is None:
        raise Stop("build needs --out DIR")
    out = Path(args.out).expanduser().resolve()
    repo = Path(args.repo).expanduser().resolve() if args.repo else Path(__file__).resolve().parent.parent
    commit = args.commit
    if not re.fullmatch(r"[0-9a-f]{40}", commit or ""):
        raise Stop("--commit needs the full 40-character commit")
    if not (repo / ".git").exists() and not (repo / "HEAD").exists():
        raise Stop("not a git clone: %s" % repo)
    p = run(["git", "-C", str(repo), "cat-file", "-t", commit], check=False, timeout=30)
    if p.returncode != 0 or p.stdout.strip() != "commit":
        raise Stop("commit %s is not in %s" % (commit, repo))
    count = run(["git", "-C", str(repo), "rev-list", "--count", commit], timeout=60).stdout.strip()
    if not count.isdigit():
        raise Stop("could not read commit count of %s" % commit)
    mac_build = str(count)
    profile = choose_profile()
    ios_build = str(args.ios_build) if args.ios_build else time.strftime("%Y%m%d%H%M", time.gmtime())
    if not ios_build.isdigit():
        raise Stop("--ios-build must be a whole number")
    if installed_app().exists():
        _, old_ver, old_build = app_version(installed_app())
        if int(mac_build) <= int(old_build):
            raise Stop("Mac build %s is not above installed %s; commit count must grow" % (mac_build, old_build))
    try:
        dev = device_for_slot("iphone")
        state, err = device_installed(dev["udid"])
        if state and int(ios_build) <= int(state.get("build", "0")):
            raise Stop("iOS build %s is not above installed iPhone build %s" % (ios_build, state.get("build")))
    except Stop as error:
        if "not above" in str(error):
            raise
    if out.exists() and any(out.iterdir()):
        raise Stop("--out already exists and is not empty: %s" % out)
    if args.dry_run:
        say("WOULD build commit %s from %s" % (commit, repo))
        say("  Mac: version from Packaging/Info.plist, build %s (commit count), team %s, identity from installed app" %
            (mac_build, TEAM_ID))
        say("  iPhone/iPad: version from Xcode project (must equal Mac version), build %s, bundle %s and %s.widgets" %
            (ios_build, IOS_BUNDLE_ID, IOS_BUNDLE_ID))
        say("  Profile: %s (%s), expires %s, App Group granted: %s" %
            (profile.get("UUID"), profile.get("Name"),
             profile_expiry(profile).strftime("%Y-%m-%dT%H:%M:%SZ") if profile_expiry(profile) else "?",
             "yes" if profile_grants_app_group(profile) else "no"))
        say("  Stage: git archive + studio variant patch into %s" % (state_root() / "work"))
        say("  Run inside Aqua via temporary LaunchAgent, under lockf %s and run-with-memory-limit" % LOCK_PATH)
        say("  Output: %s" % out)
        return 0
    if os.environ.get("SILL_STUDIO_LOCKED") != "1":
        say("waiting for the Sill build turn (%s)..." % LOCK_PATH)
        env = dict(os.environ)
        env["SILL_STUDIO_LOCKED"] = "1"
        child_args = _build_args_from_namespace(args)
        if "--ios-build" not in child_args:
            child_args += ["--ios-build", ios_build]
        cmd = ["/usr/bin/lockf", "-k", str(LOCK_PATH), sys.executable, str(Path(__file__).resolve()), "build"] + child_args
        return subprocess.run(cmd, env=env).returncode
    if not installed_app().exists():
        raise Stop("installed Mac app not found at %s; cannot compare permissions" % installed_app())
    identity = signature_info(installed_app()).get("authorities", [""])[0]
    if not identity:
        raise Stop("installed Mac app has no signing authority")
    run_dir = state_root() / "work" / ("build-%s-%s" % (time.strftime("%Y%m%d-%H%M%S"), os.getpid()))
    source = run_dir / "src"
    run_dir.mkdir(parents=True, exist_ok=True)
    say("staging %s into %s" % (commit[:12], run_dir))
    stage_source(repo, commit, source)
    mac_version, ios_version = source_versions(source)
    if args.version:
        version = args.version
    elif mac_version != ios_version:
        raise Stop("source Mac version %s differs from iOS version %s; pass --version" % (mac_version, ios_version))
    else:
        version = mac_version
    wrapper = run_dir / "tools" / "run-with-memory-limit"
    wrapper.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(MEMORY_WRAPPER, wrapper)
    os.chmod(wrapper, 0o755)
    logs = run_dir / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    job_dir = state_root() / "jobs" / ("build-%s-%s" % (time.strftime("%Y%m%d-%H%M%S"), os.getpid()))
    request = {
        "kind": "build", "source": str(source), "run_dir": str(run_dir),
        "out": str(run_dir / "out"), "memory_wrapper": str(wrapper),
        "commit": commit, "mac_build": mac_build, "ios_build": ios_build,
        "version": version, "identity": identity,
        "profile_path": profile.get("_path"), "app_group": profile_grants_app_group(profile),
    }
    say("building signed Mac, iPhone and iPad apps from %s in the desktop session" % commit[:12])
    code, status = aqua_python_job("build", request, job_dir, wait=True, timeout=3600)
    if code != 0 or status.get("state") != "done":
        say("build failed; work folder kept at %s" % run_dir)
        return 1
    out.parent.mkdir(parents=True, exist_ok=True)
    out.mkdir(parents=True, exist_ok=True)
    ditto(run_dir / "out/mac" / (APP_NAME + ".app"), out / "mac" / (APP_NAME + ".app"))
    ditto(run_dir / "out/ios" / (APP_NAME + ".app"), out / "ios" / (APP_NAME + ".app"))
    shutil.copy2(run_dir / "out/build.json", out / "build.json")
    (out / "logs").mkdir(exist_ok=True)
    for log in logs.glob("*.log"):
        shutil.copy2(log, out / "logs" / log.name)
    if (job_dir / "job.log").exists():
        shutil.copy2(job_dir / "job.log", out / "logs/job.log")
    checks = verify_build_dir(out, against_installed=True)
    manifest = json.loads((out / "build.json").read_text())
    manifest["verified"] = checks
    manifest["verified_at"] = now_iso()
    json_write(out / "build.json", manifest)
    say("BUILT AND VERIFIED %s, commit %s" % (version, commit))
    say("  Mac: build %s, requirement matches installed" % mac_build)
    say("  iPhone/iPad: build %s, profile %s valid to %s, both devices included, widgets embedded, App Group entitlement: %s" %
        (ios_build, checks["profile"]["uuid"], checks["profile"]["expires"],
         "included" if manifest["ios_app_group"] else "omitted (not granted by profile)"))
    say("  Output: %s" % out)
    if not args.keep_run:
        shutil.rmtree(run_dir, ignore_errors=True)
    return 0


def _build_args_from_namespace(args: Any) -> List[str]:
    cmd = ["--commit", args.commit, "--out", str(Path(args.out).expanduser())]
    if args.repo:
        cmd += ["--repo", str(Path(args.repo).expanduser())]
    if args.ios_build:
        cmd += ["--ios-build", str(args.ios_build)]
    if args.version:
        cmd += ["--version", args.version]
    if args.keep_run:
        cmd += ["--keep-run"]
    return cmd


def cmd_check(args: Any) -> int:
    build_dir = Path(args.build).expanduser().resolve()
    checks = verify_build_dir(build_dir, against_installed=True)
    say("CHECK PASSED")
    say("  Mac requirement: %s" % checks["mac"]["requirement"])
    say("  Mac entitlements: %s" % json.dumps(checks["mac"]["entitlements"], sort_keys=True))
    say("  iOS profile: %s (%s), expires %s" % (checks["profile"]["uuid"], checks["profile"]["name"], checks["profile"]["expires"]))
    say("  iOS entitlements: %s" % json.dumps(checks["ios"]["entitlements"], sort_keys=True))
    say("  Widget entitlements: %s" % json.dumps(checks["ios"]["widget_entitlements"], sort_keys=True))
    say("  Installed iOS: %s" % json.dumps(checks["installed_ios"], sort_keys=True))
    return 0


def keychain_metadata() -> Dict[str, Any]:
    service = MAC_BUNDLE_ID + ".remote"
    records = []
    for account in ("recognition-key", "paired-devices"):
        p = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", service, "-a", account],
                           text=True, capture_output=True, timeout=20)
        records.append({"account": account, "present": p.returncode == 0})
    p = subprocess.run(["/usr/bin/security", "dump-keychain"], text=True, capture_output=True, timeout=30)
    host_key = (service + ".host-key") in (p.stdout or "")
    return {"service": service, "items": records, "host_key_tag_present": host_key,
            "note": "Keychain items stay in the login keychain; no secret was exported. The build keeps the same designated requirement, keychain service and bundle id, so the app keeps them."}


def create_backup(label: str, old_ios_app: Optional[Path] = None, include_mac: bool = True,
                  include_devices: bool = True, dry_run: bool = False) -> Path:
    root = backups_root()
    folder = root / label
    if folder.exists():
        raise Stop("backup folder already exists (never overwritten): %s" % folder)
    if dry_run:
        say("WOULD create backup %s" % folder)
        return folder
    folder.mkdir(parents=True, mode=0o700)
    record: Dict[str, Any] = {"created_at": now_iso(), "label": label}
    if include_mac:
        mac_dir = folder / "Mac"
        mac_dir.mkdir()
        if installed_app().exists():
            bundle_id, version, build = app_version(installed_app())
            dest = mac_dir / ("%s %s (%s).app" % (APP_NAME, version, build))
            ditto(installed_app(), dest)
            verify_codesign(dest)
            record["mac"] = {
                "installed": {
                    "path": str(installed_app()), "bundle_id": bundle_id,
                    "version": version, "build": build,
                    "requirement": designated_requirement(installed_app()),
                    "entitlements": entitlements(installed_app()),
                    "team": signature_info(installed_app()).get("team"),
                    "authorities": signature_info(installed_app()).get("authorities", []),
                },
                "app_backup": str(dest),
            }
        else:
            record["mac"] = {"installed": None}
        settings = folder / "settings"
        settings.mkdir()
        p = subprocess.run(["/usr/bin/defaults", "export", mac_bundle_id(), str(settings / "settings.plist")],
                           text=True, capture_output=True, timeout=30)
        record["settings"] = {"exported": p.returncode == 0, "bundle_id": mac_bundle_id(),
                              "file": str(settings / "settings.plist")}
        support_dest = folder / "Support" / APP_NAME
        copy_regular_tree(DEFAULT_SUPPORT, support_dest)
        record["support"] = {"source": str(DEFAULT_SUPPORT), "copy": str(support_dest),
                             "exists": DEFAULT_SUPPORT.exists()}
        record["keychain"] = keychain_metadata()
    if include_devices:
        slots: Dict[str, Any] = {}
        for slot in ("iphone", "ipad"):
            try:
                dev = device_for_slot(slot)
                state, err = device_installed(dev["udid"])
                slots[slot] = {"installed": state, "error": err}
            except Stop as error:
                slots[slot] = {"installed": None, "error": str(error)}
        record["ios"] = {"slots": slots, "old_app_backup": None}
        if old_ios_app:
            old_path = old_ios_app.expanduser()
            if not old_path.is_dir():
                raise Stop("--old-ios-app is not an app bundle: %s" % old_path)
            verify_codesign(old_path)
            old_id, old_version, old_build = app_version(old_path)
            if old_id != IOS_BUNDLE_ID:
                raise Stop("--old-ios-app bundle id is %s, expected %s" % (old_id, IOS_BUNDLE_ID))
            dest = folder / "ios" / ("%s %s (%s).app" % (APP_NAME, old_version, old_build))
            ditto(old_path, dest)
            verify_codesign(dest)
            record["ios"]["old_app_backup"] = {
                "path": str(dest), "version": old_version, "build": old_build,
                "entitlements": entitlements(dest),
            }
        else:
            record["ios"]["old_app_backup_note"] = "No previous signed device app was supplied; an app cannot be pulled off a device with devicectl."
    json_write(folder / "backup.json", record)
    say("backup created: %s" % folder)
    return folder


def find_backup_for(kind: str, current: Dict[str, Any], require_app: bool = True) -> Optional[Path]:
    root = backups_root()
    if not root.is_dir():
        return None
    candidates: List[Tuple[float, Path]] = []
    for folder in root.iterdir():
        record_path = folder / "backup.json"
        if not record_path.is_file():
            continue
        try:
            record = json.loads(record_path.read_text())
        except Exception:
            continue
        if kind == "mac":
            mac = record.get("mac", {}).get("installed")
            if mac and str(mac.get("build")) == str(current.get("build")) and str(mac.get("version")) == str(current.get("version")):
                app_backup = record.get("mac", {}).get("app_backup")
                if not require_app or (app_backup and Path(app_backup).is_dir()):
                    candidates.append((folder.stat().st_mtime, folder))
        else:
            slot = record.get("ios", {}).get("slots", {}).get(kind)
            if slot:
                installed = slot.get("installed") or {}
                if str(installed.get("build")) == str(current.get("build")) and str(installed.get("version")) == str(current.get("version")):
                    candidates.append((folder.stat().st_mtime, folder))
    if not candidates:
        return None
    candidates.sort(key=lambda item: item[0], reverse=True)
    return candidates[0][1]


def ensure_mac_backup(new_build: str, dry_run: bool = False) -> Tuple[Path, Dict[str, Any]]:
    _, old_version, old_build = app_version(installed_app())
    existing = find_backup_for("mac", {"version": old_version, "build": old_build})
    if existing:
        record = json.loads((existing / "backup.json").read_text())
        return existing, record
    folder = create_backup("mac-before-%s" % new_build, include_mac=True, include_devices=False, dry_run=dry_run)
    record_path = folder / "backup.json"
    record = json.loads(record_path.read_text()) if record_path.is_file() else {}
    return folder, record


def ensure_ios_backup(slot: str, current: Dict[str, str], new_build: str, old_ios_app: Optional[Path],
                      dry_run: bool = False) -> Optional[Path]:
    existing = find_backup_for(slot, current)
    if existing:
        return existing
    return create_backup("ios-before-%s" % new_build, old_ios_app=old_ios_app, include_mac=False,
                         include_devices=True, dry_run=dry_run)


def cmd_backup(args: Any) -> int:
    label = args.label or ("before-" + time.strftime("%Y%m%d-%H%M%S", time.gmtime()))
    old = Path(args.old_ios_app).expanduser().resolve() if args.old_ios_app else None
    create_backup(label, old_ios_app=old, include_mac=True, include_devices=True, dry_run=args.dry_run)
    return 0


def require_remote_for(bundle_id: str, override: Optional[str]) -> bool:
    if override == "yes":
        return True
    if override == "no":
        return False
    p = subprocess.run(["/usr/bin/defaults", "read", bundle_id, "remoteAccess"],
                       text=True, capture_output=True, timeout=20)
    if p.returncode != 0:
        return True
    value = p.stdout.strip().lower()
    return value not in ("0", "false", "no")



OFFICIAL_SILL_APP = Path("/Applications/Sill.app")


def official_sill_preflight() -> Dict[str, Any]:
    """Read-only check that only Sill Studio runs and official Sill is not a login item."""
    official_exe = OFFICIAL_SILL_APP / "Contents/MacOS/Sill"
    studio_exes = {
        str(installed_app().resolve() / "Contents/MacOS/Sill"),
        str(DEFAULT_APP.resolve() / "Contents/MacOS/Sill"),
    }
    running_official = running_pids(official_exe)
    other_hosts: List[str] = []
    try:
        listed = subprocess.run(["/usr/bin/pgrep", "-f", "/Contents/MacOS/Sill"], text=True,
                                capture_output=True, timeout=10).stdout
    except Exception:
        listed = ""
    for pid_text in (listed or "").split():
        if not pid_text.isdigit():
            continue
        command = ""
        for _ in range(2):
            try:
                command = subprocess.run(["/bin/ps", "-p", pid_text, "-ww", "-o", "args="], text=True,
                                         capture_output=True, timeout=10).stdout.strip()
                break
            except Exception:
                command = ""
        if not command or any(exe in command for exe in studio_exes):
            continue
        if "/Library/Developer/" in command and "Sill.app/Contents/MacOS/Sill" not in command:
            continue
        other_hosts.append(command[:260])
    login_item: Dict[str, Any] = {"checked": False, "present": False, "error": None}
    try:
        q = subprocess.run(["/usr/bin/sudo", "-n", "/usr/bin/sfltool", "dumpbtm"], text=True,
                           capture_output=True, timeout=20)
        if q.returncode != 0:
            login_item["error"] = (q.stderr or q.stdout or "").strip()[-300:] or "sfltool failed"
        else:
            login_item["checked"] = True
            blocks = re.split(r"\n\s*#\d+:\n", q.stdout or "")
            for block in blocks:
                if re.search(r"\bme\.saffer\.sill\.mac\b|/Applications/Sill\.app\b", block):
                    login_item["present"] = True
                    login_item["block"] = "\n".join(block.strip().splitlines()[:12])
                    break
    except Exception as error:
        login_item["error"] = str(error)
    exists = OFFICIAL_SILL_APP.is_dir()
    info: Dict[str, Any] = {}
    if exists:
        try:
            info = read_info(OFFICIAL_SILL_APP)
        except Stop:
            info = {}
    return {
        "official_exists": exists, "official_bundle_id": str(info.get("CFBundleIdentifier", "")),
        "official_version": str(info.get("CFBundleShortVersionString", "")),
        "official_build": str(info.get("CFBundleVersion", "")),
        "running_official": running_official, "other_hosts": other_hosts,
        "running_only_studio": not other_hosts, "login_item": login_item,
    }


def require_official_sill_clear(preflight: Dict[str, Any]) -> None:
    problems: List[str] = []
    if preflight.get("running_official"):
        problems.append("official Sill is running (pid %s)" % ",".join(map(str, preflight["running_official"])))
    if preflight.get("other_hosts"):
        problems.append("another Sill host is running: %s" % "; ".join(preflight["other_hosts"]))
    li = preflight.get("login_item", {})
    if li.get("present"):
        problems.append("official Sill is set to open at login: %s" % li.get("block", "").replace("\n", " | "))
    elif not li.get("checked"):
        problems.append("could not read login items without prompting (%s)" % li.get("error"))
    if problems:
        raise Stop("official Sill preflight failed (nothing changed about it): " + "; ".join(problems))


def describe_official_sill(preflight: Dict[str, Any]) -> str:
    if not preflight.get("official_exists"):
        return "official Sill (/Applications/Sill.app): not present"
    li = preflight.get("login_item", {})
    state = "not checked" if not li.get("checked") else ("SET TO OPEN AT LOGIN" if li.get("present") else "not a login item")
    running = "running pid %s" % ",".join(map(str, preflight["running_official"])) if preflight.get("running_official") else "not running"
    other = "only Sill Studio runs" if preflight.get("running_only_studio") else "other Sill hosts running: " + "; ".join(preflight.get("other_hosts", []))
    return "official Sill (%s %s, %s): %s; %s; %s" % (
        preflight.get("official_version"), preflight.get("official_build"), OFFICIAL_SILL_APP, running, state, other)


def cmd_install_mac(args: Any) -> int:
    build_dir = Path(args.build).expanduser().resolve()
    new_app = build_app_path(build_dir, "mac")
    if not installed_app().exists():
        raise Stop("installed app not found: %s" % installed_app())
    _, old_version, old_build = app_version(installed_app())
    _, new_version, new_build = app_version(new_app)
    if old_build == new_build:
        raise Stop("build %s is already installed; use rollback-mac to go back" % new_build)
    check = verify_mac_against_installed(new_app)
    preflight = official_sill_preflight()
    require_official_sill_clear(preflight)
    require_remote = require_remote_for(mac_bundle_id(), args.require_remote)
    if not args.dry_run:
        backup_folder, backup_record = ensure_mac_backup(new_build)
        old_app_backup = backup_record.get("mac", {}).get("app_backup", "")
    else:
        existing = find_backup_for("mac", {"version": old_version, "build": old_build})
        backup_folder = existing or (backups_root() / ("mac-before-%s" % new_build))
        old_app_backup = str(backup_folder / "Mac" / ("%s %s (%s).app" % (APP_NAME, old_version, old_build)))
    if args.dry_run:
        say("WOULD install Mac app: %s (%s) -> %s (%s)" % (old_version, old_build, new_version, new_build))
        say("  backup: %s (copy of installed app, defaults, Application Support, keychain metadata)" % backup_folder)
        say("  requirement matches installed: %s" % check["requirement"])
        say("  %s" % describe_official_sill(preflight))
        say("  pause guard: %s" % guard_pause_path())
        say("  stop old app, swap atomically, open new, require process + TCP listener + log lines within %.0fs, settle %.0fs" %
            (args.health_timeout, args.settle))
        say("  check new app's permissions against old TCC grants and its own log (no prompt)")
        say("  probation: %.0fs, picture grace %.0fs, restart limit %d; old app stays ready" %
            (args.probation_seconds, args.picture_grace, args.restart_limit))
        say("  on failure: stop new, put old back, open old; rollback-mac uses %s" % old_app_backup)
        return 0
    job_dir = state_root() / "jobs" / ("install-mac-%s-%s" % (time.strftime("%Y%m%d-%H%M%S"), os.getpid()))
    stage_dir = state_root() / "stage" / job_dir.name
    stage_dir.mkdir(parents=True, exist_ok=True)
    staged = stage_dir / (APP_NAME + ".app")
    if staged.exists():
        shutil.rmtree(staged)
    ditto(new_app, staged)
    verify_codesign(staged)
    if designated_requirement(staged) != designated_requirement(installed_app()):
        raise Stop("staged app requirement differs from installed app")
    request = {
        "kind": "install-mac", "app": str(installed_app()), "bundle_id": mac_bundle_id(),
        "new_app": str(staged), "backup_dir": str(backup_folder), "old_app_backup": old_app_backup,
        "log_file": str(installed_log()), "health_timeout": args.health_timeout,
        "settle": args.settle, "require_remote": require_remote,
        "guard_pause": str(guard_pause_path()) if guard_pause_path() is not None else "",
        "state_root": str(state_root()),
        "probation_seconds": args.probation_seconds,
        "picture_grace": args.picture_grace,
        "restart_limit": args.restart_limit,
    }
    say("starting Mac swap in the desktop session; it continues even if this connection drops")
    code, status = aqua_python_job("install-mac", request, job_dir, wait=True, timeout=180)
    if status.get("state") == "done":
        say("MAC INSTALLED: %s (%s), unreachable %s ms, pid %s, ports %s" %
            (status.get("new_version"), status.get("new_build"),
             status.get("unreachable_ms"), status.get("new_pid"), status.get("new_ports")))
        say("permissions: %s" % (status.get("permissions", {}).get("reason", "ok")))
        say("probation running for %.0fs; old app stays ready at %s" %
            (status.get("probation_seconds", args.probation_seconds), status.get("probation_job_dir", "")))
        say("job log: %s" % (job_dir / "job.log"))
        return 0
    if status.get("state") == "rolled_back":
        say("MAC SWAP FAILED; OLD APP RESTORED: %s (%s), unreachable %s ms" %
            (status.get("old_version"), status.get("old_build"), status.get("unreachable_ms")))
        failure = status.get("failure")
        say("failure: %s" % (failure.get("reason") if isinstance(failure, dict) else failure))
        say("job log: %s" % (job_dir / "job.log"))
        return 2
    say("MAC SWAP FAILED AND OLD APP DID NOT LISTEN: %s" % status.get("old_failure", status.get("error", "")))
    say("job log: %s" % (job_dir / "job.log"))
    return 1


def cmd_rollback_mac(args: Any) -> int:
    record_path = state_root() / "last-install.json"
    record: Dict[str, Any] = {}
    if record_path.is_file():
        try:
            record = json.loads(record_path.read_text())
        except Exception:
            record = {}
    old_app_backup: Optional[Path] = None
    app_path = Path(record.get("app", str(installed_app())))
    require_remote = bool(record.get("require_remote", True))
    bundle_id = str(record.get("bundle_id", mac_bundle_id()))
    log_path = str(record.get("log_file", str(installed_log())))
    if args.backup:
        folder = backups_root() / args.backup
        candidates = sorted((folder / "Mac").glob("*.app")) if (folder / "Mac").is_dir() else []
        if not candidates:
            raise Stop("no Mac app backup in %s" % folder)
        old_app_backup = candidates[0]
    elif args.old_app:
        old_app_backup = Path(args.old_app).expanduser().resolve()
    else:
        raw = record.get("old_app_backup")
        if raw and Path(raw).is_dir():
            old_app_backup = Path(raw)
        elif record.get("backup_dir") and (Path(record["backup_dir"]) / "Mac").is_dir():
            apps = sorted((Path(record["backup_dir"]) / "Mac").glob("*.app"))
            if apps:
                old_app_backup = apps[0]
    if not old_app_backup or not old_app_backup.is_dir():
        raise Stop("no old Mac app backup found; pass --backup LABEL or --old-app PATH")
    verify_codesign(old_app_backup)
    old_id, old_version, old_build = app_version(old_app_backup)
    if old_id != bundle_id:
        raise Stop("backup bundle id %s does not match expected %s" % (old_id, bundle_id))
    if args.dry_run:
        if app_path.exists():
            _, cur_version, cur_build = app_version(app_path)
            say("WOULD roll back Mac app: installed %s (%s) -> backup %s (%s)" %
                (cur_version, cur_build, old_version, old_build))
        else:
            say("WOULD install backup %s (%s) at %s" % (old_version, old_build, app_path))
        say("  backup app: %s" % old_app_backup)
        say("  pause guard: %s" % guard_pause_path())
        say("  uses a temporary Aqua LaunchAgent, so it works over plain SSH")
        return 0
    job_dir = state_root() / "jobs" / ("rollback-mac-%s-%s" % (time.strftime("%Y%m%d-%H%M%S"), os.getpid()))
    request = {
        "kind": "rollback-mac", "app": str(app_path), "bundle_id": bundle_id,
        "source_old_app": str(old_app_backup), "log_file": log_path,
        "health_timeout": 20.0, "settle": 2.0, "require_remote": require_remote,
        "guard_pause": str(guard_pause_path()) if guard_pause_path() is not None else "",
        "state_root": str(state_root()),
    }
    say("starting rollback in the desktop session; it continues even if this connection drops")
    code, status = aqua_python_job("rollback-mac", request, job_dir, wait=True, timeout=120)
    if status.get("state") == "done":
        say("ROLLED BACK: %s (%s), unreachable %s ms, pid %s, ports %s" %
            (status.get("old_version"), status.get("old_build"), status.get("unreachable_ms"),
             status.get("old_pid"), status.get("old_ports")))
        say("job log: %s" % (job_dir / "job.log"))
        return 0
    say("ROLLBACK FAILED: %s" % (status.get("old_failure", status.get("error", ""))))
    say("job log: %s" % (job_dir / "job.log"))
    return 1


def cmd_install_device(args: Any) -> int:
    slot = args.device
    build_dir = Path(args.build).expanduser().resolve()
    new_app = build_app_path(build_dir, "ios")
    verify_ios_app(new_app)
    _, new_version, new_build = app_version(new_app)
    dev = device_for_slot(slot)
    current, err = device_installed(dev["udid"])
    if current:
        if current["version"] == new_version and current["build"] == new_build:
            say("%s already has %s (%s)" % (slot, new_version, new_build))
            return 0
        if int(new_build) <= int(current["build"]):
            raise Stop("iOS build %s is not above installed %s build %s" % (new_build, slot, current["build"]))
    elif not args.dry_run:
        raise Stop("%s is %s; unlock it and run again (nothing installed)" % (slot, err))
    old_app = Path(args.old_ios_app).expanduser().resolve() if args.old_ios_app else None
    if args.dry_run:
        say("WOULD install on %s: %s -> %s (%s), bundle %s" %
            (slot, ("%s (%s)" % (current["version"], current["build"])) if current else "unknown (%s)" % err,
             new_version, new_build, IOS_BUNDLE_ID))
        if current:
            existing = find_backup_for(slot, current)
            say("  backup: %s" % (existing or (backups_root() / ("ios-before-%s" % new_build))))
        else:
            say("  backup: will record installed version once device is unlocked")
        say("  WOULD RUN: xcrun devicectl device install app --device <%s> %s" % (slot, new_app))
        return 0
    if old_app is not None:
        verify_codesign(old_app)
        old_id, _, _ = app_version(old_app)
        if old_id != IOS_BUNDLE_ID:
            raise Stop("--old-ios-app bundle id is %s" % old_id)
    ensure_ios_backup(slot, current, new_build, old_app)
    say("installing %s (%s) on %s..." % (new_version, new_build, slot))
    p = run(["xcrun", "devicectl", "device", "install", "app", "--device", dev["udid"], str(new_app)],
            timeout=300, check=False)
    if p.returncode != 0:
        detail = ((p.stderr or "") + " " + (p.stdout or "")).strip()
        if "locked" in detail.lower():
            raise Stop("%s was locked during install; unlock it and check the installed version" % slot)
        raise Stop("devicectl install on %s failed (exit %s): %s" % (slot, p.returncode, detail[-900:]))
    readback, read_err = device_installed(dev["udid"])
    if not readback or readback["version"] != new_version or readback["build"] != new_build:
        raise Stop("%s did not read back %s (%s): %s" % (slot, new_version, new_build, readback or read_err))
    say("%s INSTALLED: %s (%s)" % (slot.upper(), readback["version"], readback["build"]))
    return 0


def cmd_install_all(args: Any) -> int:
    build_dir = Path(args.build).expanduser().resolve()
    mac_app = build_app_path(build_dir, "mac")
    ios_app = build_app_path(build_dir, "ios")
    verify_mac_against_installed(mac_app)
    verify_ios_app(ios_app)
    preflight = official_sill_preflight()
    require_official_sill_clear(preflight)
    say(describe_official_sill(preflight))
    for slot in ("iphone", "ipad"):
        dev = device_for_slot(slot)
        state, err = device_installed(dev["udid"])
        if not state and not args.dry_run:
            raise Stop("%s is %s; unlock both devices first; nothing installed" % (slot, err))
    for slot in ("iphone", "ipad"):
        sub = argparse.Namespace(device=slot, build=str(build_dir), dry_run=args.dry_run,
                                 old_ios_app=args.old_ios_app)
        code = cmd_install_device(sub)
        if code != 0:
            return code
    sub = argparse.Namespace(build=str(build_dir), dry_run=args.dry_run, health_timeout=args.health_timeout,
                             settle=args.settle, require_remote=args.require_remote,
                             probation_seconds=args.probation_seconds, picture_grace=args.picture_grace,
                             restart_limit=args.restart_limit)
    return cmd_install_mac(sub)


def cmd_status(args: Any) -> int:
    app = installed_app()
    if app.exists():
        _, version, build = app_version(app)
        say("Installed Mac app: %s (%s) at %s" % (version, build, app))
        try:
            say("  requirement: %s" % designated_requirement(app))
        except Stop as error:
            say("  requirement unreadable: %s" % error)
        exe = app_executable(app)
        pids = running_pids(exe)
        if pids:
            ports: List[str] = []
            for pid in pids:
                ports += listening_ports(pid)
            say("  running: pid %s, listening TCP ports: %s" % (",".join(map(str, pids)), ",".join(sorted(set(ports))) or "none"))
        else:
            say("  running: no")
    else:
        say("Installed Mac app: missing at %s" % app)
    try:
        say(describe_official_sill(official_sill_preflight()))
    except Exception as error:
        say("official Sill preflight could not run: %s" % error)
    rec = state_root() / "last-install.json"
    if rec.is_file():
        try:
            data = json.loads(rec.read_text())
            say("Last Mac install: %s -> %s (%s), backup %s" %
                (data.get("old_build"), data.get("new_build"), data.get("installed_at"), data.get("backup_dir")))
            pjob = data.get("probation_job_dir")
            if pjob and (Path(pjob) / "status.json").is_file():
                try:
                    pst = json.loads((Path(pjob) / "status.json").read_text())
                    say("  probation: %s (%s)%s%s" %
                        (pst.get("state"), pst.get("step"),
                         ", reason %s" % pst.get("trigger") if pst.get("trigger") else "",
                         ", restarts %s, connections %s, pictures %s" %
                         (pst.get("restarts"), pst.get("connections"), pst.get("pictures"))
                         if pst.get("connections") is not None else ""))
                except Exception:
                    pass
        except Exception:
            pass
    else:
        say("Last Mac install: none recorded")
    jobs = state_root() / "jobs"
    if jobs.is_dir():
        listed = sorted([p for p in jobs.iterdir() if p.is_dir()], key=lambda p: p.stat().st_mtime, reverse=True)[:5]
        for job in listed:
            sp = job / "status.json"
            if sp.is_file():
                try:
                    st = json.loads(sp.read_text())
                    say("  job %s: %s (%s)%s" %
                        (job.name, st.get("state"), st.get("step"),
                         ", unreachable %s ms" % st.get("unreachable_ms") if st.get("unreachable_ms") is not None else ""))
                except Exception:
                    pass
    try:
        profile = choose_profile()
        say("Build profile: %s, expires %s, both devices included" %
            (profile.get("UUID"), profile_expiry(profile).strftime("%Y-%m-%dT%H:%M:%SZ") if profile_expiry(profile) else "?"))
    except Stop as error:
        say("Build profile: %s" % error)
    return 0


# ---------------------------------------------------------------------------
# Entry point


def add_dry(parser: Any) -> None:
    parser.add_argument("--dry-run", action="store_true", help="show what would happen; change nothing")


def main(argv: Optional[List[str]] = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    leading_dry = False
    if argv and argv[0] == "--dry-run":
        leading_dry = True
        argv = argv[1:]
    parser = argparse.ArgumentParser(description="Sill Studio build, backup, install and rollback helper")
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("profiles", help="list Sill/team provisioning profiles and validity")
    p.set_defaults(func=cmd_profiles)
    p = sub.add_parser("build", help="build signed Mac, iPhone and iPad apps from one commit")
    p.add_argument("--commit", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--repo")
    p.add_argument("--ios-build")
    p.add_argument("--version")
    p.add_argument("--keep-run", action="store_true")
    add_dry(p)
    p.set_defaults(func=cmd_build)
    p = sub.add_parser("check", help="read-only check of built artifacts against installed app/profile")
    p.add_argument("--build", required=True)
    p.set_defaults(func=cmd_check)
    p = sub.add_parser("backup", help="back up Mac app, settings, support data and device records")
    p.add_argument("--label")
    p.add_argument("--old-ios-app")
    add_dry(p)
    p.set_defaults(func=cmd_backup)
    p = sub.add_parser("install-mac", help="swap the Mac app with the desktop-session watchdog")
    p.add_argument("--build", required=True)
    p.add_argument("--health-timeout", type=float, default=20.0)
    p.add_argument("--settle", type=float, default=2.0)
    p.add_argument("--require-remote", choices=("auto", "yes", "no"), default="auto")
    p.add_argument("--probation-seconds", type=float, default=1800.0)
    p.add_argument("--picture-grace", type=float, default=20.0)
    p.add_argument("--restart-limit", type=int, default=3)
    add_dry(p)
    p.set_defaults(func=cmd_install_mac)
    p = sub.add_parser("rollback-mac", help="put the previous Mac app back and start it")
    p.add_argument("--backup")
    p.add_argument("--old-app")
    add_dry(p)
    p.set_defaults(func=cmd_rollback_mac)
    p = sub.add_parser("install-device", help="install the signed iOS app on iphone or ipad")
    p.add_argument("device", choices=("iphone", "ipad"))
    p.add_argument("--build", required=True)
    p.add_argument("--old-ios-app")
    add_dry(p)
    p.set_defaults(func=cmd_install_device)
    p = sub.add_parser("install-all", help="install iPhone, iPad, then Mac with the watchdog")
    p.add_argument("--build", required=True)
    p.add_argument("--old-ios-app")
    p.add_argument("--health-timeout", type=float, default=20.0)
    p.add_argument("--settle", type=float, default=2.0)
    p.add_argument("--require-remote", choices=("auto", "yes", "no"), default="auto")
    p.add_argument("--probation-seconds", type=float, default=1800.0)
    p.add_argument("--picture-grace", type=float, default=20.0)
    p.add_argument("--restart-limit", type=int, default=3)
    add_dry(p)
    p.set_defaults(func=cmd_install_all)
    p = sub.add_parser("status", help="show installed app, last jobs and profile")
    p.set_defaults(func=cmd_status)
    p = sub.add_parser("_job", help=argparse.SUPPRESS)
    p.add_argument("request")
    p.set_defaults(func=None)
    args = parser.parse_args(argv)
    if leading_dry and hasattr(args, "dry_run"):
        args.dry_run = True
    try:
        if args.command == "_job":
            return job_main(args.request)
        return int(args.func(args))
    except Stop as error:
        print("error: %s" % error, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
