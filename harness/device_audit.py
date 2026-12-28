#!/usr/bin/env python3
"""
Reusable dual-platform physical device audit & objective telemetry CLI for OmniReader.

Safety redlines enforced by this tool:
- Hard-refuses emulator serial `127.0.0.1:5555`.
- Never uninstalls apps or clears user data.
- Enforces whitelisted test books only (`android-device`: 龙族, omni_debug_log; `harmony-device`: 龙族, 献给阿尔吉侬的花束, omni_debug_log).
- Always exits `scrub` and restores `android-device` auto-rotation `0 / 0` in `finally`.
- Uses pure Python 3 stdlib; optional Pillow (PIL) enhances contact sheets and pixel-variance checks.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path
from typing import Any

DEFAULT_ANDROID_SERIAL = os.environ.get("OMNI_ANDROID_SERIAL", "").strip()
DEFAULT_HARMONY_SERIAL = os.environ.get("OMNI_HARMONY_SERIAL", "").strip()
FORBIDDEN_EMULATOR_SERIAL = "127.0.0.1:5555"

ANDROID_PKG = "com.omnireader.app"
ANDROID_ACTIVITY = f"{ANDROID_PKG}/.MainActivity"
ANDROID_RECEIVER = f"{ANDROID_PKG}/.debug.OmniAuditReceiver"

HARMONY_BUNDLE = "com.omnireader.harmony"
HARMONY_ABILITY = "EntryAbility"

WHITELIST_BOOKS = {
    "android": ("龙族", "omni_debug_log", "dragon_raja"),
    "harmony": ("龙族", "献给阿尔吉侬的花束", "omni_debug_log", "dragon_raja"),
}

try:
    from PIL import Image, ImageDraw  # type: ignore

    HAS_PIL = True
except Exception:
    HAS_PIL = False


def find_tool(name: str, extra_candidates: list[str]) -> str:
    found = shutil.which(name)
    if found:
        return found
    for cand in extra_candidates:
        if os.path.isfile(cand):
            return cand
    return name


def get_adb_bin() -> str:
    local_app = os.environ.get("LOCALAPPDATA", "")
    return find_tool(
        "adb",
        [
            os.path.join(local_app, "Android", "Sdk", "platform-tools", "adb.exe"),
            os.path.expanduser("~/AppData/Local/Android/Sdk/platform-tools/adb.exe"),
        ],
    )


def get_hdc_bin() -> str:
    local_app = os.environ.get("LOCALAPPDATA", "")
    return find_tool(
        "hdc",
        [
            r"D:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe",
            r"C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe",
            os.path.join(local_app, "Huawei", "Sdk", "openharmony", "toolchains", "hdc.exe"),
        ],
    )


def validate_serial(serial: str) -> None:
    cleaned = serial.strip()
    if not cleaned:
        raise RuntimeError(
            "Device serial is required: pass --serial / --android-serial / --harmony-serial "
            "or set OMNI_ANDROID_SERIAL / OMNI_HARMONY_SERIAL"
        )
    if cleaned == FORBIDDEN_EMULATOR_SERIAL:
        raise RuntimeError(f"Refusing forbidden emulator serial: {FORBIDDEN_EMULATOR_SERIAL}")


def validate_book_whitelist(device: str, book: str) -> None:
    if not book:
        return
    allowed = WHITELIST_BOOKS.get(device, ())
    if not any(kw in book for kw in allowed):
        raise RuntimeError(f"Book '{book}' is not in {device} whitelist: {allowed}")


def run_cmd(cmd: list[str], timeout: int = 30, check: bool = False) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )
    if check and proc.returncode != 0:
        raise RuntimeError(f"Command failed ({proc.returncode}): {' '.join(cmd)}\n{proc.stderr}\n{proc.stdout}")
    return proc


def android_adb(serial: str, *args: str, timeout: int = 30, check: bool = False) -> subprocess.CompletedProcess[str]:
    validate_serial(serial)
    return run_cmd([get_adb_bin(), "-s", serial, *args], timeout=timeout, check=check)


def harmony_hdc(serial: str, *args: str, timeout: int = 30, check: bool = False) -> subprocess.CompletedProcess[str]:
    validate_serial(serial)
    return run_cmd([get_hdc_bin(), "-t", serial, *args], timeout=timeout, check=check)


def send_android_cmd(serial: str, extras: dict[str, Any]) -> None:
    cmd = ["shell", "am", "broadcast", "-n", ANDROID_RECEIVER]
    for k, v in extras.items():
        if v is None:
            continue
        cmd.extend(["--es", k, str(v)])
    android_adb(serial, *cmd)


def send_harmony_cmd(serial: str, extras: dict[str, Any]) -> None:
    cmd = ["shell", "aa", "start", "-a", HARMONY_ABILITY, "-b", HARMONY_BUNDLE]
    for k, v in extras.items():
        if v is None:
            continue
        cmd.extend(["--ps", f"omni_audit_{k}", str(v)])
    harmony_hdc(serial, *cmd)


def read_android_json(serial: str, file_name: str) -> dict[str, Any] | None:
    remote = f"/sdcard/Android/data/{ANDROID_PKG}/files/audit/{file_name}"
    proc = android_adb(serial, "shell", "cat", remote)
    text = proc.stdout.strip()
    if proc.returncode != 0 or not text.startswith("{"):
        return None
    try:
        return json.loads(text)
    except Exception:
        return None


def read_harmony_json(serial: str, file_name: str, local_tmp: Path) -> dict[str, Any] | None:
    local_tmp.parent.mkdir(parents=True, exist_ok=True)
    remote = f"/data/app/el2/100/base/{HARMONY_BUNDLE}/haps/entry/files/audit/{file_name}"
    # Fallback via hilog OMNI_AUDIT_JSON when file recv is restricted on non-root retail devices
    if file_name == "telemetry.json":
        proc = harmony_hdc(serial, "shell", "hilog", "-x")
        lines = [ln for ln in proc.stdout.splitlines() if "OMNI_AUDIT_JSON" in ln and "{" in ln]
        if lines:
            raw = lines[-1]
            idx = raw.find("{")
            try:
                return json.loads(raw[idx:])
            except Exception:
                pass
    proc = harmony_hdc(serial, "file", "recv", remote, str(local_tmp))
    if proc.returncode == 0 and local_tmp.exists():
        try:
            return json.loads(local_tmp.read_text(encoding="utf-8", errors="replace"))
        except Exception:
            return None
    return None


def capture_screen(device: str, serial: str, out_path: Path) -> bool:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if device == "android":
        remote = "/data/local/tmp/omni_audit_cap.png"
        android_adb(serial, "shell", "screencap", "-p", remote)
        proc = android_adb(serial, "pull", remote, str(out_path))
        android_adb(serial, "shell", "rm", "-f", remote)
        return proc.returncode == 0 and out_path.exists() and out_path.stat().st_size > 100
    else:
        remote = "/data/local/tmp/omni_audit_cap.jpeg"
        harmony_hdc(serial, "shell", "snapshot_display", "-f", remote)
        proc = harmony_hdc(serial, "file", "recv", remote, str(out_path))
        harmony_hdc(serial, "shell", "rm", "-f", remote)
        return proc.returncode == 0 and out_path.exists() and out_path.stat().st_size > 100


def get_screen_size(device: str, serial: str) -> tuple[int, int]:
    if device == "android":
        proc = android_adb(serial, "shell", "wm", "size")
        for line in proc.stdout.splitlines():
            if "size:" in line:
                part = line.split("size:")[-1].strip()
                if "x" in part:
                    w, h = part.split("x", 1)
                    return int(w.strip()), int(h.strip())
        return 1080, 2400
    else:
        proc = harmony_hdc(serial, "shell", "hidumper", "-s", "RenderService", "-a", "screen")
        for line in proc.stdout.splitlines():
            if "physical resolution" in line.lower() and "x" in line:
                nums = [tok for tok in line.replace("=", " ").replace(":", " ").split() if "x" in tok]
                for tok in nums:
                    parts = tok.split("x")
                    if len(parts) == 2 and parts[0].isdigit() and parts[1].isdigit():
                        return int(parts[0]), int(parts[1])
        return 1260, 2720


def set_android_rotation(serial: str, auto: int, user_rot: int) -> None:
    android_adb(serial, "shell", "settings", "put", "system", "accelerometer_rotation", str(auto))
    android_adb(serial, "shell", "settings", "put", "system", "user_rotation", str(user_rot))


def do_jump(
    device: str,
    serial: str,
    book: str,
    col: int | None,
    mode: str | None,
    theme: str | None,
    chapter: int | None = None,
    char_offset: int | None = None,
    wait_s: float = 1.6,
    tmp_dir: Path = Path(".tmp/audit"),
) -> dict[str, Any] | None:
    validate_book_whitelist(device, book)
    if device == "android":
        android_adb(serial, "shell", "am", "start", "-n", ANDROID_ACTIVITY)
        time.sleep(0.4)
        extras: dict[str, Any] = {"cmd": "jump"}
        if book:
            extras["book"] = book
        if col in (1, 2):
            extras["columnCount"] = col
        if mode:
            extras["mode"] = mode
        if theme:
            extras["theme"] = theme
        if chapter is not None:
            extras["chapter"] = chapter
        if char_offset is not None:
            extras["charOffset"] = char_offset
        send_android_cmd(serial, extras)
        deadline = time.time() + wait_s
        last: dict[str, Any] | None = None
        while time.time() < deadline:
            time.sleep(0.25)
            st = read_android_json(serial, "audit_state.json")
            if st is not None:
                last = st
                if st.get("ready") is True:
                    return st
        return last
    else:
        extras = {"cmd": "jump"}
        if book:
            extras["book"] = book
        if col in (1, 2):
            extras["columnCount"] = col
        if mode:
            extras["mode"] = mode
        if theme:
            extras["theme"] = theme
        if chapter is not None:
            extras["chapter"] = chapter
        if char_offset is not None:
            extras["charOffset"] = char_offset
        send_harmony_cmd(serial, extras)
        deadline = time.time() + max(wait_s, 3.0)
        last: dict[str, Any] | None = None
        while time.time() < deadline:
            time.sleep(0.35)
            st = read_harmony_json(serial, "audit_state.json", tmp_dir / "harmony_state.json")
            if st is not None:
                last = st
                if st.get("ready") is True:
                    return st
        return last


def do_scrub(
    device: str,
    serial: str,
    active: bool,
    direction: str = "next",
    progress: float = 0.5,
    tx: float = -1.0,
    ty: float = 0.5,
    out_path: Path | None = None,
) -> bool:
    extras: dict[str, Any] = {
        "cmd": "scrub",
        "active": "true" if active else "false",
        "direction": direction,
        "progress": f"{max(0.0, min(1.0, progress)):.3f}",
        "touchYRatio": f"{max(0.02, min(0.98, ty)):.3f}",
    }
    if 0.0 <= tx <= 1.0:
        extras["touchXRatio"] = f"{tx:.3f}"
    if device == "android":
        send_android_cmd(serial, extras)
    else:
        send_harmony_cmd(serial, extras)
    time.sleep(0.30 if active else 0.15)
    if active and out_path is not None:
        return capture_screen(device, serial, out_path)
    return True


def do_drag_path(
    device: str,
    serial: str,
    points: list[tuple[float, float]],
    duration_ms: int = 520,
    release: bool = True,
) -> None:
    """Injects a frame-paced multi-point drag polyline into the audit-enabled production gesture path."""
    pts_str = ";".join(f"{max(0.01, min(0.99, x)):.3f},{max(0.01, min(0.99, y)):.3f}" for x, y in points)
    extras: dict[str, Any] = {
        "cmd": "drag_path",
        "points": pts_str,
        "durationMs": str(max(80, min(3000, int(duration_ms)))),
        "release": "true" if release else "false",
    }
    if device == "android":
        send_android_cmd(serial, extras)
    else:
        send_harmony_cmd(serial, extras)
    time.sleep(duration_ms / 1000.0 + 0.45)


def do_telemetry(
    device: str,
    serial: str,
    action: str,
    tmp_dir: Path = Path(".tmp/audit"),
) -> dict[str, Any] | None:
    if action == "reset":
        if device == "android":
            android_adb(serial, "logcat", "-c")
            send_android_cmd(serial, {"cmd": "telemetry_reset"})
        else:
            harmony_hdc(serial, "shell", "hilog", "-r")
            send_harmony_cmd(serial, {"cmd": "telemetry_reset"})
        return {"action": "reset", "ok": True}
    else:
        if device == "android":
            send_android_cmd(serial, {"cmd": "telemetry_dump"})
            time.sleep(0.4)
            data = read_android_json(serial, "telemetry.json")
            if data is None:
                proc = android_adb(serial, "logcat", "-d", "-s", "OMNI_AUDIT_JSON:I")
                for line in reversed(proc.stdout.splitlines()):
                    if "{" in line:
                        try:
                            data = json.loads(line[line.find("{") :])
                            break
                        except Exception:
                            pass
            return data
        else:
            send_harmony_cmd(serial, {"cmd": "telemetry_dump"})
            time.sleep(0.4)
            return read_harmony_json(serial, "telemetry.json", tmp_dir / "harmony_telemetry.json")


def analyze_flap_variance(image_path: Path, direction: str = "next", progress: float = 0.5) -> dict[str, Any]:
    """Computes RGB std-dev over the pure blank paper-back flap belly ROI (PIL optional)."""
    if not HAS_PIL or not image_path.exists():
        return {"available": False, "fileSize": image_path.stat().st_size if image_path.exists() else 0}
    try:
        img = Image.open(image_path).convert("RGB")
        w, h = img.size
        # For single-column bounded-roll simulation curl at p=0.50:
        # - `next` places crease at 0.50*W and blank paper-back roll in [0.24*W, 0.50*W] -> ROI [0.30*W, 0.44*W].
        # - `prev` places crease at 0.50*W and blank paper-back roll in [0.50*W, 0.76*W] -> ROI [0.56*W, 0.70*W].
        # - Near p>=0.90, check center-right settled destination sheet.
        if progress >= 0.90:
            box = (int(w * 0.55), int(h * 0.35), int(w * 0.75), int(h * 0.65))
        elif direction == "prev":
            box = (int(w * 0.56), int(h * 0.35), int(w * 0.70), int(h * 0.65))
        else:
            box = (int(w * 0.30), int(h * 0.35), int(w * 0.44), int(h * 0.65))
        crop = img.crop(box)
        if hasattr(crop, "get_flattened_data"):
            pixels = list(crop.get_flattened_data())
        else:
            pixels = list(crop.getdata())
        n = max(1, len(pixels))
        mr = sum(p[0] for p in pixels) / n
        mg = sum(p[1] for p in pixels) / n
        mb = sum(p[2] for p in pixels) / n
        var_r = sum((p[0] - mr) ** 2 for p in pixels) / n
        var_g = sum((p[1] - mg) ** 2 for p in pixels) / n
        var_b = sum((p[2] - mb) ** 2 for p in pixels) / n
        return {
            "available": True,
            "roi": list(box),
            "meanRgb": [round(mr, 1), round(mg, 1), round(mb, 1)],
            "stdRgb": [round(math.sqrt(var_r), 2), round(math.sqrt(var_g), 2), round(math.sqrt(var_b), 2)],
        }
    except Exception as exc:
        return {"available": False, "error": str(exc)}


def make_contact_sheet(images: list[tuple[str, Path]], out_path: Path) -> bool:
    if not HAS_PIL:
        return False
    loaded: list[tuple[str, Any]] = []
    for label, p in images:
        if p.exists():
            try:
                loaded.append((label, Image.open(p).convert("RGB")))
            except Exception:
                pass
    if not loaded:
        return False
    cols = min(4, len(loaded))
    rows = math.ceil(len(loaded) / cols)
    tw, th = 360, 260
    sheet = Image.new("RGB", (cols * tw, rows * (th + 24)), (24, 24, 28))
    draw = ImageDraw.Draw(sheet)
    for idx, (label, img) in enumerate(loaded):
        r, c = divmod(idx, cols)
        resized = img.copy()
        resized.thumbnail((tw - 8, th - 8))
        px = c * tw + (tw - resized.width) // 2
        py = r * (th + 24) + 22 + (th - resized.height) // 2
        sheet.paste(resized, (px, py))
        draw.text((c * tw + 8, r * (th + 24) + 4), label, fill=(230, 230, 235))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path)
    return True


def check_crashes(device: str, serial: str) -> int:
    if device == "android":
        proc = android_adb(serial, "logcat", "-d")
        return sum(1 for ln in proc.stdout.splitlines() if "FATAL EXCEPTION" in ln or "ANR in " in ln)
    else:
        proc = harmony_hdc(serial, "shell", "hilog", "-x")
        markers = ("cppcrash", "jscrash", "appfreeze", "JSERROR")
        return sum(
            1
            for ln in proc.stdout.splitlines()
            if "I C01310/" not in ln and any(m in ln for m in markers)
        )


def run_stress_gestures(device: str, serial: str) -> None:
    w, h = get_screen_size(device, serial)
    tap_x, tap_y = int(w * 0.84), int(h * 0.50)
    x0, x1, y0 = int(w * 0.82), int(w * 0.22), int(h * 0.52)
    if device == "android":
        for _ in range(15):
            android_adb(serial, "shell", "input", "tap", str(tap_x), str(tap_y))
            time.sleep(0.18)
        for _ in range(10):
            android_adb(serial, "shell", "input", "swipe", str(x0), str(y0), str(x1), str(y0), "180")
            time.sleep(0.24)
    else:
        for _ in range(15):
            harmony_hdc(serial, "shell", "uitest", "uiInput", "click", str(tap_x), str(tap_y))
            time.sleep(0.20)
        for _ in range(10):
            harmony_hdc(serial, "shell", "uitest", "uiInput", "swipe", str(x0), str(y0), str(x1), str(y0), "500")
            time.sleep(0.26)


def mean_abs_pixel_diff(img_a_path: Path, img_b_path: Path, x0_r: float, x1_r: float, y0_r: float = 0.20, y1_r: float = 0.80) -> float | None:
    if not HAS_PIL or not img_a_path.exists() or not img_b_path.exists():
        return None
    try:
        ia = Image.open(img_a_path).convert("RGB")
        ib = Image.open(img_b_path).convert("RGB")
        if ia.size != ib.size:
            return None
        w, h = ia.size
        box = (int(w * x0_r), int(h * y0_r), int(w * x1_r), int(h * y1_r))
        ca = ia.crop(box).resize((64, 64))
        cb = ib.crop(box).resize((64, 64))
        pa = list(ca.get_flattened_data() if hasattr(ca, "get_flattened_data") else ca.getdata())
        pb = list(cb.get_flattened_data() if hasattr(cb, "get_flattened_data") else cb.getdata())
        n = max(1, len(pa))
        total = sum(abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2]) for a, b in zip(pa, pb))
        return round(total / (n * 3.0), 3)
    except Exception:
        return None


def parse_harmony_fps_counts(stdout: str) -> dict[str, int]:
    """Parses `hidumper -s 10 -a 'fpsCount'` RefreshRateCounts into total counts per Hz."""
    totals: dict[str, int] = {}
    for line in stdout.splitlines():
        low = line.lower()
        if "refresh rate:" in low and "count:" in low:
            parts = line.replace(";", "").split(",")
            hz = ""
            cnt = 0
            for p in parts:
                if ":" not in p:
                    continue
                k, v = p.split(":", 1)
                if "rate" in k.lower():
                    hz = v.strip()
                elif "count" in k.lower():
                    try:
                        cnt = int(v.strip())
                    except Exception:
                        cnt = 0
            if hz:
                totals[hz] = totals.get(hz, 0) + cnt
    return totals


def diff_fps_counts(before: dict[str, int], after: dict[str, int]) -> dict[str, Any]:
    deltas: dict[str, int] = {}
    total = 0
    weighted = 0.0
    for k, v_after in after.items():
        d = max(0, v_after - before.get(k, 0))
        if d > 0:
            deltas[k] = d
            total += d
            try:
                weighted += int(k) * d
            except Exception:
                pass
    avg_hz = round(weighted / total, 2) if total > 0 else 0.0
    return {"deltas": deltas, "totalSamples": total, "avgRefreshHz": avg_hz}


def run_dual_spine_perf(
    device: str,
    serial: str,
    out_dir: Path,
    theme: str = "sepia",
    book: str = "龙族",
) -> dict[str, Any]:
    """Profiles dual-column simulation (slow drags + 15 page turns) + real hardware refresh-rate counts."""
    perf_dir = out_dir / f"dual_spine_perf_{theme}"
    perf_dir.mkdir(parents=True, exist_ok=True)
    jump_state = do_jump(device, serial, book, 2, "simulation", theme, wait_s=1.8, tmp_dir=perf_dir)
    w, h = get_screen_size(device, serial)
    if jump_state and isinstance(jump_state.get("viewport"), str) and "x" in jump_state["viewport"]:
        vp_parts = jump_state["viewport"].split("x", 1)
        if vp_parts[0].isdigit() and vp_parts[1].isdigit():
            vp_w, vp_h = int(vp_parts[0]), int(vp_parts[1])
            if (vp_w > vp_h) != (w > h):
                w, h = h, w

    fps_before: dict[str, int] = {}
    if device == "harmony":
        fps_before = parse_harmony_fps_counts(harmony_hdc(serial, "shell", "hidumper", "-s", "10", "-a", "fpsCount").stdout)

    do_telemetry(device, serial, "reset", perf_dir)

    # 6 slow continuous drags across center spine
    x_r, x_l, y_m = int(w * 0.86), int(w * 0.14), int(h * 0.50)
    for i in range(6):
        sx, ex = (x_r, x_l) if i % 2 == 0 else (x_l, x_r)
        if device == "android":
            android_adb(serial, "shell", "input", "swipe", str(sx), str(y_m), str(ex), str(y_m), "550")
        else:
            harmony_hdc(serial, "shell", "uitest", "uiInput", "swipe", str(sx), str(y_m), str(ex), str(y_m), "550")
        time.sleep(0.32)

    # 15 consecutive tap turns (alternating chunks to stay well inside chapter)
    next_x, prev_x = int(w * 0.84), int(w * 0.16)
    for i in range(15):
        tx = next_x if i < 9 else prev_x
        if device == "android":
            android_adb(serial, "shell", "input", "tap", str(tx), str(y_m))
        else:
            harmony_hdc(serial, "shell", "uitest", "uiInput", "click", str(tx), str(y_m))
        time.sleep(0.38)

    time.sleep(0.45)
    tel = do_telemetry(device, serial, "dump", perf_dir) or {}
    fps_diff: dict[str, Any] = {}
    if device == "harmony":
        fps_after = parse_harmony_fps_counts(harmony_hdc(serial, "shell", "hidumper", "-s", "10", "-a", "fpsCount").stdout)
        fps_diff = diff_fps_counts(fps_before, fps_after)
    crashes = check_crashes(device, serial)
    return {
        "theme": theme,
        "col": 2,
        "telemetry": tel,
        "refreshRateStats": fps_diff,
        "crashes": crashes,
    }


def run_dual_spine_audit(
    device: str,
    serial: str,
    out_dir: Path,
    book: str = "龙族",
) -> dict[str, Any]:
    """Deterministic scrub audit for dual-column center-spine hinged two-phase simulation (`spineX = W/2`)."""
    spine_dir = out_dir / "dual_spine"
    spine_dir.mkdir(parents=True, exist_ok=True)
    captured: list[tuple[str, Path]] = []
    half_checks: dict[str, float | None] = {}

    do_jump(device, serial, book, 2, "simulation", "sepia", wait_s=1.6, tmp_dir=spine_dir)
    p0_path = spine_dir / "sepia_p000.png"
    p100_path = spine_dir / "sepia_p100.png"
    do_scrub(device, serial, True, direction="next", progress=0.0, ty=0.50, out_path=p0_path)
    do_scrub(device, serial, True, direction="next", progress=1.0, ty=0.50, out_path=p100_path)

    for p, tag in ((0.15, "n15"), (0.25, "n25"), (0.35, "n35"), (0.50, "n50"), (0.65, "n65"), (0.75, "n75"), (0.85, "n85")):
        cap = spine_dir / f"sepia_{tag}.png"
        if do_scrub(device, serial, True, direction="next", progress=p, ty=0.50, out_path=cap):
            captured.append((f"S_{tag}", cap))
    for p, tag in ((0.15, "p15"), (0.35, "p35"), (0.50, "p50"), (0.65, "p65"), (0.85, "p85")):
        cap = spine_dir / f"sepia_{tag}.png"
        if do_scrub(device, serial, True, direction="prev", progress=p, ty=0.50, out_path=cap):
            captured.append((f"S_{tag}", cap))

    half_checks["nextP25_leftVsP0_mad"] = mean_abs_pixel_diff(p0_path, spine_dir / "sepia_n25.png", 0.04, 0.44)
    half_checks["nextP75_rightVsP100_mad"] = mean_abs_pixel_diff(p100_path, spine_dir / "sepia_n75.png", 0.56, 0.96)

    do_scrub(device, serial, False)
    do_jump(device, serial, book, 2, "simulation", "dark", wait_s=1.5, tmp_dir=spine_dir)
    for p, tag in ((0.25, "dn25"), (0.50, "dn50"), (0.75, "dn75")):
        cap = spine_dir / f"dark_{tag}.png"
        if do_scrub(device, serial, True, direction="next", progress=p, ty=0.50, out_path=cap):
            captured.append((f"D_{tag}", cap))
    do_scrub(device, serial, False)

    crashes = check_crashes(device, serial)
    sheet_path = spine_dir / "contact_sheet.png"
    make_contact_sheet(captured, sheet_path)

    left_mad = half_checks.get("nextP25_leftVsP0_mad")
    right_mad = half_checks.get("nextP75_rightVsP100_mad")
    left_ok = left_mad is None or left_mad <= 3.0
    right_ok = right_mad is None or right_mad <= 3.0
    return {
        "passed": left_ok and right_ok and crashes == 0,
        "halfChecks": half_checks,
        "crashes": crashes,
        "contactSheet": str(sheet_path) if sheet_path.exists() else None,
    }


def run_drag_continuity(
    device: str,
    serial: str,
    out_dir: Path,
    col: int = 1,
    book: str = "龙族",
) -> dict[str, Any]:
    """Tests mid-screen drag starts (0.5W), reverse PREV drag, diagonal corners, and short-drag cancel."""
    drag_dir = out_dir / "drag_continuity"
    drag_dir.mkdir(parents=True, exist_ok=True)
    jump_state = do_jump(device, serial, book, col, "simulation", "sepia", wait_s=1.5, tmp_dir=drag_dir)
    w, h = get_screen_size(device, serial)
    if jump_state and isinstance(jump_state.get("viewport"), str) and "x" in jump_state["viewport"]:
        vp_parts = jump_state["viewport"].split("x", 1)
        if vp_parts[0].isdigit() and vp_parts[1].isdigit():
            vp_w, vp_h = int(vp_parts[0]), int(vp_parts[1])
            if (vp_w > vp_h) != (w > h):
                w, h = h, w

    def send_swipe(x0: int, y0: int, x1: int, y1: int, dur_ms: int) -> None:
        if device == "android":
            android_adb(serial, "shell", "input", "swipe", str(x0), str(y0), str(x1), str(y1), str(dur_ms))
        else:
            harmony_hdc(serial, "shell", "uitest", "uiInput", "swipe", str(x0), str(y0), str(x1), str(y1), "700")

    do_telemetry(device, serial, "reset", drag_dir)
    captured: list[tuple[str, Path]] = []

    # 1. Mid-screen (0.5W) left drag -> forward NEXT (checks maxFirstDragJumpRatio <= 0.08)
    send_swipe(int(w * 0.50), int(h * 0.50), int(w * 0.12), int(h * 0.50), 520)
    cap1 = drag_dir / "mid_next_after.png"
    if capture_screen(device, serial, cap1):
        captured.append(("mid_next", cap1))
    time.sleep(0.50)

    # 2. Mid-screen (0.5W) right drag -> reverse PREV (checks unobstructed prev reveal & zero jump)
    send_swipe(int(w * 0.50), int(h * 0.50), int(w * 0.88), int(h * 0.50), 520)
    cap1b = drag_dir / "mid_prev_after.png"
    if capture_screen(device, serial, cap1b):
        captured.append(("mid_prev", cap1b))
    time.sleep(0.50)

    # 3. Bottom-right diagonal corner drag commit
    send_swipe(int(w * 0.90), int(h * 0.85), int(w * 0.35), int(h * 0.62), 450)
    cap2 = drag_dir / "br_after.png"
    if capture_screen(device, serial, cap2):
        captured.append(("br_commit", cap2))
    time.sleep(0.50)

    # 4. Top-right diagonal corner drag commit
    send_swipe(int(w * 0.90), int(h * 0.18), int(w * 0.35), int(h * 0.40), 450)
    cap3 = drag_dir / "tr_after.png"
    if capture_screen(device, serial, cap3):
        captured.append(("tr_commit", cap3))
    time.sleep(0.50)

    # 5. Short drag cancel (below 0.22 threshold -> smooth snap back with zero tail flash)
    send_swipe(int(w * 0.88), int(h * 0.80), int(w * 0.80), int(h * 0.78), 380)
    cap4 = drag_dir / "cancel_after.png"
    if capture_screen(device, serial, cap4):
        captured.append(("cancel_end", cap4))
    time.sleep(0.50)

    tel = do_telemetry(device, serial, "dump", drag_dir) or {}

    # Cross-zone multi-point drag trajectories (single-column simulation continuity + separated draw fluency)
    cross_zone_specs: list[tuple[str, str, list[tuple[float, float]]]] = [
        ("top_to_bottom_mid", "next", [(0.86, 0.16), (0.62, 0.50), (0.38, 0.84), (0.16, 0.50)]),
        ("top_to_bottom_mid", "prev", [(0.16, 0.16), (0.40, 0.50), (0.64, 0.84), (0.86, 0.50)]),
        ("mid_up_down_horiz", "next", [(0.86, 0.50), (0.66, 0.18), (0.42, 0.82), (0.16, 0.50)]),
        ("mid_up_down_horiz", "prev", [(0.16, 0.50), (0.36, 0.18), (0.60, 0.82), (0.86, 0.50)]),
        ("bottom_to_top_mid", "next", [(0.86, 0.84), (0.62, 0.50), (0.38, 0.16), (0.16, 0.50)]),
        ("bottom_to_top_mid", "prev", [(0.16, 0.84), (0.40, 0.50), (0.64, 0.16), (0.86, 0.50)]),
    ]
    speed_profiles: list[tuple[str, int]] = [("slow", 620), ("fast", 240)]
    cross_zone_runs: list[dict[str, Any]] = []
    agg_err_p50: list[float] = []
    agg_err_p95: list[float] = []
    agg_err_max = 0.0
    agg_cross_jump_max = 0.0
    agg_steady_jump_max = 0.0
    agg_mode_switches = 0
    agg_horiz_only_mid_runs = 0
    agg_drag_frames = 0
    agg_touch_lat_p50: list[float] = []
    agg_touch_lat_p95: list[float] = []
    agg_over_budget = 0
    agg_interval_p95: list[float] = []
    agg_interval_p99: list[float] = []
    agg_draw_p95: list[float] = []
    agg_draw_max = 0.0
    agg_sync_max_ms = 0.0
    agg_sync_hit_rates: list[float] = []
    detected_hz = 0.0

    if col == 1:
        # Advance 2 pages so prev trajectories never hit page 0 boundary
        for _ in range(2):
            send_swipe(int(w * 0.85), int(h * 0.50), int(w * 0.15), int(h * 0.50), 260)
            time.sleep(0.35)
        for speed_name, dur_ms in speed_profiles:
            for traj_name, direction, pts in cross_zone_specs:
                do_telemetry(device, serial, "reset", drag_dir)
                time.sleep(0.08)
                do_drag_path(device, serial, pts, duration_ms=dur_ms, release=True)
                run_tel = do_telemetry(device, serial, "dump", drag_dir) or {}
                deform = run_tel.get("deformation") or {}
                perf = run_tel.get("performance") or {}
                err_p50 = float(deform.get("cornerYErrorP50", 0.0))
                err_p95 = float(deform.get("cornerYErrorP95", 0.0))
                err_max = float(deform.get("cornerYErrorMax", 0.0))
                cross_jump = float(deform.get("maxCrossZoneCornerJumpRatio", 0.0))
                steady_jump = float(deform.get("maxCornerJumpSteadyProgressRatio", 0.0))
                mode_sw = int(deform.get("modeSwitchCount", 0))
                horiz_frames = int(deform.get("horizontalOnlyFrameCount", 0))
                cont_frames = int(deform.get("continuousCurlFrameCount", 0))
                agg_drag_frames += int(deform.get("dragFrameCount", 0))
                if traj_name == "mid_up_down_horiz" and horiz_frames > 0 and cont_frames == 0:
                    agg_horiz_only_mid_runs += 1
                agg_err_p50.append(err_p50)
                agg_err_p95.append(err_p95)
                agg_err_max = max(agg_err_max, err_max)
                agg_cross_jump_max = max(agg_cross_jump_max, cross_jump)
                agg_steady_jump_max = max(agg_steady_jump_max, steady_jump)
                agg_mode_switches += mode_sw
                agg_touch_lat_p50.append(float(deform.get("touchToRenderP50Ms", 0.0)))
                agg_touch_lat_p95.append(float(deform.get("touchToRenderP95Ms", 0.0)))

                detected_hz = max(detected_hz, float(perf.get("refreshRateHz", 0.0)))
                agg_over_budget += int(perf.get("overBudgetFrames", 0))
                agg_interval_p95.append(float(perf.get("frameIntervalP95Ms", run_tel.get("p95Ms", 0.0))))
                agg_interval_p99.append(float(perf.get("frameIntervalP99Ms", run_tel.get("p99Ms", 0.0))))
                agg_draw_p95.append(float(perf.get("drawP95Ms", run_tel.get("drawP95Ms", 0.0))))
                agg_draw_max = max(agg_draw_max, float(perf.get("drawMaxMs", run_tel.get("drawMaxMs", 0.0))))
                agg_sync_max_ms = max(agg_sync_max_ms, float(perf.get("dragStartSyncMaxMs", 0.0)))
                if int(perf.get("dragStartSyncCount", 0)) > 0:
                    agg_sync_hit_rates.append(float(perf.get("dragStartSyncHitRate", 1.0)))

                cross_zone_runs.append({
                    "trajectory": traj_name,
                    "direction": direction,
                    "speed": speed_name,
                    "durationMs": dur_ms,
                    "deformation": deform,
                    "performance": perf,
                })

    # Also capture static single-col scrub frames for bounded-roll, corner-arc, and unobstructed PREV review
    for direction, prog, ty, tag in (
        ("next", 0.50, 0.50, "scrub_h50"),
        ("prev", 0.25, 0.50, "scrub_p25"),
        ("prev", 0.50, 0.50, "scrub_p50"),
        ("next", 0.50, 0.85, "scrub_br50"),
        ("next", 0.50, 0.18, "scrub_tr50"),
    ):
        cap_s = drag_dir / f"{tag}.png"
        if do_scrub(device, serial, True, direction=direction, progress=prog, ty=ty, out_path=cap_s):
            captured.append((tag, cap_s))
    do_scrub(device, serial, False)

    crashes = check_crashes(device, serial)
    sheet_path = drag_dir / "contact_sheet.png"
    make_contact_sheet(captured, sheet_path)

    max_first_jump = float(tel.get("maxFirstDragJumpRatio", 0.0))
    max_rel_jump = float(tel.get("maxReleaseJumpRatio", 0.0))
    max_cancel_snap = float(tel.get("maxCancelSnapRatio", 0.0))
    deformation_continuity = {
        "passed": (
            (col != 1 or agg_drag_frames > 0)
            and max_first_jump <= 0.08
            and max_rel_jump <= 0.12
            and max_cancel_snap <= 0.03
            and agg_cross_jump_max <= 0.16
            and agg_steady_jump_max <= 0.16
            and agg_horiz_only_mid_runs == 0
            and crashes == 0
        ),
        "totalDragFrames": agg_drag_frames,
        "maxFirstDragJumpRatio": round(max_first_jump, 3),
        "maxReleaseJumpRatio": round(max_rel_jump, 3),
        "maxCancelSnapRatio": round(max_cancel_snap, 3),
        "cornerYErrorP50Avg": round(sum(agg_err_p50) / len(agg_err_p50), 3) if agg_err_p50 else 0.0,
        "cornerYErrorP95Max": round(max(agg_err_p95), 3) if agg_err_p95 else 0.0,
        "cornerYErrorMax": round(agg_err_max, 3),
        "maxCrossZoneCornerJumpRatio": round(agg_cross_jump_max, 3),
        "maxCornerJumpSteadyProgressRatio": round(agg_steady_jump_max, 3),
        "modeSwitchCountTotal": agg_mode_switches,
        "midLockedHorizontalRuns": agg_horiz_only_mid_runs,
        "touchToRenderP50AvgMs": round(sum(agg_touch_lat_p50) / len(agg_touch_lat_p50), 2) if agg_touch_lat_p50 else 0.0,
        "touchToRenderP95MaxMs": round(max(agg_touch_lat_p95), 2) if agg_touch_lat_p95 else 0.0,
    }
    draw_fluency = {
        "refreshRateHz": round(detected_hz, 2),
        "frameBudgetMs": round(1000.0 / detected_hz, 2) if detected_hz >= 30.0 else 16.67,
        "overBudgetFramesTotal": agg_over_budget,
        "frameIntervalP95MaxMs": round(max(agg_interval_p95), 2) if agg_interval_p95 else 0.0,
        "frameIntervalP99MaxMs": round(max(agg_interval_p99), 2) if agg_interval_p99 else 0.0,
        "drawP95MaxMs": round(max(agg_draw_p95), 2) if agg_draw_p95 else 0.0,
        "drawMaxMs": round(agg_draw_max, 2),
        "dragStartSyncHitRateMin": round(min(agg_sync_hit_rates), 3) if agg_sync_hit_rates else 1.0,
        "dragStartSyncMaxMs": round(agg_sync_max_ms, 2),
    }
    passed = bool(deformation_continuity["passed"])
    return {
        "col": col,
        "passed": passed,
        "deformationContinuity": deformation_continuity,
        "drawFluency": draw_fluency,
        "crossZoneRuns": cross_zone_runs,
        "maxFirstDragJumpRatio": max_first_jump,
        "maxReleaseJumpRatio": max_rel_jump,
        "maxCancelSnapRatio": max_cancel_snap,
        "crashes": crashes,
        "telemetry": tel,
        "contactSheet": str(sheet_path) if sheet_path.exists() else None,
    }


def run_rapid_burst(
    device: str,
    serial: str,
    mode: str,
    out_dir: Path,
    col: int = 1,
    book: str = "龙族",
) -> dict[str, Any]:
    """High-frequency rapid-tap & reversal stress test (100-120ms cadence)."""
    burst_dir = out_dir / f"rapid_{mode}"
    burst_dir.mkdir(parents=True, exist_ok=True)
    jump_state = do_jump(device, serial, book, col, mode, "sepia", wait_s=1.5, tmp_dir=burst_dir)
    w, h = get_screen_size(device, serial)
    if jump_state and isinstance(jump_state.get("viewport"), str) and "x" in jump_state["viewport"]:
        vp_parts = jump_state["viewport"].split("x", 1)
        if vp_parts[0].isdigit() and vp_parts[1].isdigit():
            vp_w, vp_h = int(vp_parts[0]), int(vp_parts[1])
            if (vp_w > vp_h) != (w > h):
                w, h = h, w
    next_x, prev_x, tap_y = int(w * 0.84), int(w * 0.16), int(h * 0.50)

    def send_tap(tx: int) -> None:
        if device == "android":
            android_adb(serial, "shell", "input", "tap", str(tx), str(tap_y))
        else:
            harmony_hdc(serial, "shell", "uitest", "uiInput", "click", str(tx), str(tap_y))

    do_telemetry(device, serial, "reset", burst_dir)
    captured: list[tuple[str, Path]] = []

    # 8 consecutive forward taps (105ms gap)
    for i in range(8):
        send_tap(next_x)
        if i in (2, 5, 7):
            cap = burst_dir / f"fwd_{i}.png"
            if capture_screen(device, serial, cap):
                captured.append((f"{mode}_f{i}", cap))
        time.sleep(0.105)

    # 8 consecutive backward taps (105ms gap)
    for i in range(8):
        send_tap(prev_x)
        if i in (2, 5, 7):
            cap = burst_dir / f"rev_{i}.png"
            if capture_screen(device, serial, cap):
                captured.append((f"{mode}_r{i}", cap))
        time.sleep(0.105)

    # 6 alternating forward/backward taps (110ms gap)
    for i in range(6):
        send_tap(next_x if (i % 2 == 0) else prev_x)
        if i in (1, 4):
            cap = burst_dir / f"alt_{i}.png"
            if capture_screen(device, serial, cap):
                captured.append((f"{mode}_a{i}", cap))
        time.sleep(0.11)

    time.sleep(0.45)
    tel = do_telemetry(device, serial, "dump", burst_dir) or {}
    crashes = check_crashes(device, serial)
    sheet_path = burst_dir / "contact_sheet.png"
    make_contact_sheet(captured, sheet_path)

    violations = {
        "selfFlipCount": int(tel.get("selfFlipCount", -1)),
        "monotonicViolationCount": int(tel.get("monotonicViolationCount", -1)),
        "droppedAnimCount": int(tel.get("droppedAnimCount", -1)),
        "staleSessionCallbackCount": int(tel.get("staleSessionCallbackCount", -1)),
        "snapshotHitRate": float(tel.get("snapshotHitRate", 0.0)),
        "crashes": crashes,
    }
    passed = (
        violations["selfFlipCount"] == 0
        and violations["monotonicViolationCount"] == 0
        and violations["droppedAnimCount"] == 0
        and violations["staleSessionCallbackCount"] == 0
        and violations["snapshotHitRate"] >= 0.999
        and crashes == 0
    )
    return {
        "mode": mode,
        "col": col,
        "passed": passed,
        "violations": violations,
        "telemetry": tel,
        "contactSheet": str(sheet_path) if sheet_path.exists() else None,
    }


def audit_one_device(device: str, serial: str, out_dir: Path) -> dict[str, Any]:
    dev_dir = out_dir / device
    dev_dir.mkdir(parents=True, exist_ok=True)
    result: dict[str, Any] = {
        "device": device,
        "serial": serial,
        "layoutChecks": [],
        "scrubStats": {},
        "telemetry": None,
        "progressPreservation": {},
        "crashes": 0,
        "contactSheet": None,
    }
    try:
        # 1. Jump + static 1-col & 2-col layout checks
        captured_items: list[tuple[str, Path]] = []
        for col, theme in ((1, "sepia"), (1, "dark"), (2, "sepia"), (2, "dark")):
            st = do_jump(device, serial, "龙族", col, "simulation", theme, wait_s=1.8, tmp_dir=dev_dir)
            cap = dev_dir / f"rest_c{col}_{theme}.png"
            ok_cap = capture_screen(device, serial, cap)
            if ok_cap:
                captured_items.append((f"c{col}_{theme}", cap))
            result["layoutChecks"].append({"col": col, "theme": theme, "state": st, "captured": ok_cap})

        # 2. Deterministic single-column scrub sweep (next + prev + diagonal corner drag)
        do_jump(device, serial, "龙族", 1, "simulation", "sepia", wait_s=1.6, tmp_dir=dev_dir)
        sweep_specs = [
            ("next", 0.01, 0.50, "n_001"),
            ("next", 0.25, 0.50, "n_025"),
            ("next", 0.50, 0.50, "n_050"),
            ("next", 0.75, 0.50, "n_075"),
            ("next", 0.98, 0.50, "n_098"),
            ("prev", 0.50, 0.50, "p_050"),
            ("next", 0.50, 0.85, "d_050"),
        ]
        for direction, prog, ty, tag in sweep_specs:
            cap = dev_dir / f"scrub_{tag}.png"
            ok = do_scrub(device, serial, True, direction=direction, progress=prog, ty=ty, out_path=cap)
            if ok:
                captured_items.append((tag, cap))
                if tag in ("n_050", "n_098", "p_050"):
                    result["scrubStats"][tag] = analyze_flap_variance(cap, direction=direction, progress=prog)
        do_scrub(device, serial, False)

        # 3. Continuous stress telemetry (15 taps + 10 drags)
        do_telemetry(device, serial, "reset", dev_dir)
        run_stress_gestures(device, serial)
        result["telemetry"] = do_telemetry(device, serial, "dump", dev_dir)
        result["crashes"] = check_crashes(device, serial)

        # 4. Mode & column-switch progress preservation
        s0 = do_jump(device, serial, "龙族", 1, "simulation", "sepia", wait_s=1.5, tmp_dir=dev_dir)
        s1 = do_jump(device, serial, "龙族", 2, "simulation", "sepia", wait_s=1.5, tmp_dir=dev_dir)
        s2 = do_jump(device, serial, "龙族", 1, "simulation", "sepia", wait_s=1.5, tmp_dir=dev_dir)
        for m in ("slide", "none", "scroll", "simulation"):
            do_jump(device, serial, "龙族", 1, m, "sepia", wait_s=1.2, tmp_dir=dev_dir)
        s_end = do_jump(device, serial, "龙族", 1, "simulation", "sepia", wait_s=1.5, tmp_dir=dev_dir)
        result["progressPreservation"] = {
            "startCharOffset": s0.get("charOffset") if s0 else None,
            "col2CharOffset": s1.get("charOffset") if s1 else None,
            "col1ReturnCharOffset": s2.get("charOffset") if s2 else None,
            "afterAllModesCharOffset": s_end.get("charOffset") if s_end else None,
        }

        # 5. Rapid-burst stress checks for SLIDE and SIMULATION
        result["rapidBurst"] = {
            "slide": run_rapid_burst(device, serial, "slide", dev_dir, col=1),
            "simulation": run_rapid_burst(device, serial, "simulation", dev_dir, col=1),
        }

        # 6. Single-column mid-screen drag-to-release continuity & corner-arc / cancel checks
        result["dragContinuity"] = run_drag_continuity(device, serial, dev_dir, col=1)

        # 7. Dual-column center-spine hinged two-phase scrub audit
        result["dualSpine"] = run_dual_spine_audit(device, serial, dev_dir)

        sheet_path = dev_dir / "contact_sheet.png"
        if make_contact_sheet(captured_items, sheet_path):
            result["contactSheet"] = str(sheet_path)
    finally:
        # Guaranteed clean teardown
        try:
            do_scrub(device, serial, False)
        except Exception:
            pass
        if device == "android":
            try:
                set_android_rotation(serial, 0, 0)
            except Exception:
                pass
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="OmniReader dual-platform device audit CLI")
    sub = parser.add_subparsers(dest="command", required=True)

    p_jump = sub.add_parser("jump", help="Jump directly to a book/col/mode/theme state")
    p_jump.add_argument("--device", choices=["android", "harmony"], required=True)
    p_jump.add_argument("--serial", default=None)
    p_jump.add_argument("--book", default="龙族")
    p_jump.add_argument("--col", type=int, choices=[1, 2], default=None)
    p_jump.add_argument("--mode", choices=["simulation", "slide", "none", "scroll"], default=None)
    p_jump.add_argument("--theme", choices=["light", "sepia", "green", "dark"], default=None)
    p_jump.add_argument("--chapter", type=int, default=None)
    p_jump.add_argument("--char-offset", type=int, default=None)

    p_scrub = sub.add_parser("scrub", help="Freeze page turn deterministically at exact progress")
    p_scrub.add_argument("--device", choices=["android", "harmony"], required=True)
    p_scrub.add_argument("--serial", default=None)
    p_scrub.add_argument("--dir", dest="direction", choices=["next", "prev"], default="next")
    p_scrub.add_argument("--progress", type=float, default=0.5)
    p_scrub.add_argument("--tx", type=float, default=-1.0)
    p_scrub.add_argument("--ty", type=float, default=0.5)
    p_scrub.add_argument("--out", default=None)

    p_off = sub.add_parser("scrub-off", help="Exit scrub freeze state")
    p_off.add_argument("--device", choices=["android", "harmony"], required=True)
    p_off.add_argument("--serial", default=None)

    p_tel = sub.add_parser("telemetry", help="Reset or dump ring-buffer telemetry JSON")
    p_tel.add_argument("--device", choices=["android", "harmony"], required=True)
    p_tel.add_argument("--serial", default=None)
    p_tel.add_argument("--action", choices=["reset", "dump"], required=True)

    p_audit = sub.add_parser("audit", help="Run full automated device audit including rapid-burst")
    p_audit.add_argument("--device", choices=["android", "harmony", "both"], required=True)
    p_audit.add_argument("--android-serial", default=DEFAULT_ANDROID_SERIAL)
    p_audit.add_argument("--harmony-serial", default=DEFAULT_HARMONY_SERIAL)
    p_audit.add_argument("--out", default=".tmp/audit")

    p_burst = sub.add_parser("rapid-burst", help="Run 100-120ms rapid-tap and reversal stress test")
    p_burst.add_argument("--device", choices=["android", "harmony"], required=True)
    p_burst.add_argument("--serial", default=None)
    p_burst.add_argument("--mode", choices=["slide", "simulation"], required=True)
    p_burst.add_argument("--col", type=int, choices=[1, 2], default=1)
    p_burst.add_argument("--book", default="龙族")
    p_burst.add_argument("--out", default=".tmp/rapid_burst")

    p_drag = sub.add_parser("drag-continuity", help="Run single-col mid-screen/corner drag continuity and cancel checks")
    p_drag.add_argument("--device", choices=["android", "harmony"], required=True)
    p_drag.add_argument("--serial", default=None)
    p_drag.add_argument("--col", type=int, choices=[1, 2], default=1)
    p_drag.add_argument("--book", default="龙族")
    p_drag.add_argument("--out", default=".tmp/drag_continuity")

    p_spine = sub.add_parser("dual-spine", help="Run dual-column center-spine hinged two-phase scrub audit")
    p_spine.add_argument("--device", choices=["android", "harmony"], required=True)
    p_spine.add_argument("--serial", default=None)
    p_spine.add_argument("--book", default="龙族")
    p_spine.add_argument("--out", default=".tmp/dual_spine")

    p_sperf = sub.add_parser("dual-spine-perf", help="Profile dual-column simulation draw/raster/refresh-rate perf")
    p_sperf.add_argument("--device", choices=["android", "harmony"], required=True)
    p_sperf.add_argument("--serial", default=None)
    p_sperf.add_argument("--theme", choices=["sepia", "dark"], default="sepia")
    p_sperf.add_argument("--book", default="龙族")
    p_sperf.add_argument("--out", default=".tmp/dual_spine_perf")

    args = parser.parse_args()

    def resolve_serial(dev: str, override: str | None) -> str:
        s = override if override else (DEFAULT_ANDROID_SERIAL if dev == "android" else DEFAULT_HARMONY_SERIAL)
        validate_serial(s)
        return s

    if args.command == "jump":
        serial = resolve_serial(args.device, args.serial)
        st = do_jump(
            args.device, serial, args.book, args.col, args.mode, args.theme,
            chapter=args.chapter, char_offset=args.char_offset,
        )
        print(json.dumps(st, ensure_ascii=False, indent=2))
        return 0

    if args.command == "scrub":
        serial = resolve_serial(args.device, args.serial)
        out_p = Path(args.out) if args.out else None
        ok = do_scrub(args.device, serial, True, args.direction, args.progress, args.tx, args.ty, out_p)
        print(json.dumps({"ok": ok, "out": str(out_p) if out_p else None}))
        return 0 if ok else 1

    if args.command == "scrub-off":
        serial = resolve_serial(args.device, args.serial)
        do_scrub(args.device, serial, False)
        print(json.dumps({"ok": True}))
        return 0

    if args.command == "telemetry":
        serial = resolve_serial(args.device, args.serial)
        data = do_telemetry(args.device, serial, args.action)
        print(json.dumps(data, ensure_ascii=False, indent=2))
        return 0 if data is not None else 1

    if args.command == "drag-continuity":
        serial = resolve_serial(args.device, args.serial)
        out_dir = Path(args.out)
        out_dir.mkdir(parents=True, exist_ok=True)
        res = run_drag_continuity(args.device, serial, out_dir, col=args.col, book=args.book)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res["passed"] else 1

    if args.command == "dual-spine-perf":
        serial = resolve_serial(args.device, args.serial)
        out_dir = Path(args.out)
        out_dir.mkdir(parents=True, exist_ok=True)
        res = run_dual_spine_perf(args.device, serial, out_dir, theme=args.theme, book=args.book)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res["crashes"] == 0 else 1

    if args.command == "dual-spine":
        serial = resolve_serial(args.device, args.serial)
        out_dir = Path(args.out)
        out_dir.mkdir(parents=True, exist_ok=True)
        res = run_dual_spine_audit(args.device, serial, out_dir, book=args.book)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res["passed"] else 1

    if args.command == "rapid-burst":
        serial = resolve_serial(args.device, args.serial)
        out_dir = Path(args.out)
        out_dir.mkdir(parents=True, exist_ok=True)
        res = run_rapid_burst(args.device, serial, args.mode, out_dir, col=args.col, book=args.book)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res["passed"] else 1

    if args.command == "audit":
        out_dir = Path(args.out)
        out_dir.mkdir(parents=True, exist_ok=True)
        report: dict[str, Any] = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%S"), "devices": {}}
        targets = ["android", "harmony"] if args.device == "both" else [args.device]
        for dev in targets:
            ser = args.android_serial if dev == "android" else args.harmony_serial
            validate_serial(ser)
            report["devices"][dev] = audit_one_device(dev, ser, out_dir)
        report_path = out_dir / "report.json"
        report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        print(json.dumps(report, ensure_ascii=False, indent=2))
        return 0

    return 1


if __name__ == "__main__":
    sys.exit(main())
