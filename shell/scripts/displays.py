"""Hyprland display previews, with a rollback timer outside the bar."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import time

RUNTIME = Path(os.getenv("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "cinna-bar-display-preview"
SAVED = Path(os.getenv("XDG_CONFIG_HOME", Path.home()/".config")) / "cinna-bar/displays.json"
DDC = "ddcutil"
BACKLIGHT = Path("/sys/class/backlight")  # laptop panels


def run(*args, timeout=7):
    return subprocess.check_output(args, timeout=timeout, text=True, stderr=subprocess.DEVNULL,
                                   env=dict(os.environ, LC_ALL="C")).strip()


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(data))
    temp.replace(path)


def connectors(text):
    result = {}
    for block in text.split("\n\n"):
        bus = re.search(r"/dev/i2c-(\d+)", block)
        port = re.search(r"DRM connector:\s+card\d+-(\S+)", block)
        if block.startswith("Display ") and bus and port:
            result[port[1]] = bus[1]
    return result


def panels(names):
    """Outputs whose light the kernel controls. The bus is "backlight:" and its folder."""
    found = {}
    inner = [name for name in names if name.startswith(("eDP", "LVDS", "DSI"))]
    # Firmware knows best when a panel has several entries, says the kernel.
    for folder in sorted(BACKLIGHT.glob("*"), key=lambda f: ["raw", "platform", "firmware"].index((f / "type").read_text().strip())):
        port = re.fullmatch(r"card\d+-(.+)", (folder / "device").resolve().name)
        maximum, value = (int((folder / name).read_text()) for name in ("max_brightness", "brightness"))
        for name in [port[1]] if port and port[1] in names else inner[:1]:
            found[name] = dict(bus="backlight:" + folder.name, value=round(100 * value / maximum), maximum=maximum)
    return found


def backlights(names):
    try:
        found = panels(names)
    except (OSError, ValueError, ZeroDivisionError):
        found = {}
    names = [name for name in names if name not in found]
    return found | (external(names) if names and shutil.which(DDC) else {})


def external(names):
    try:
        ports = connectors(run(DDC, "detect", "--brief", timeout=15))
    except (OSError, subprocess.SubprocessError):
        return {}

    def read(name):
        try:
            values = run(DDC, "-b", ports[name], "getvcp", "10", "--brief").split()
            val, maximum = map(int, values[-2:])
            return dict(bus=ports[name], value=round(100 * val / maximum), maximum=maximum)
        except (OSError, ValueError, ZeroDivisionError, subprocess.SubprocessError):
            return None

    with ThreadPoolExecutor(3) as pool:
        return {name: data for name, data in zip(names, pool.map(read, names)) if data}


def outputs():
    result = []
    for m in json.loads(run("hyprctl", "monitors", "all", "-j")):
        modes = [s.removesuffix("Hz") for s in m["availableModes"]]
        mode = f'{m["width"]}x{m["height"]}@{m["refreshRate"]:.2f}'
        enabled = not m["disabled"]
        if not enabled:
            mode = modes[0] if modes else "preferred"
        elif mode not in modes:
            modes.insert(0, mode)
        result.append(dict(name=m["name"], model=m.get("model", ""), enabled=enabled,
                           modes=modes, mode=mode, scale=m["scale"] or 1,
                           x=m["x"], y=m["y"], transform=m.get("transform", 0)))
    return sorted(result, key=lambda m: m["x"])


def commands(rows):
    if not any(r["enabled"] for r in rows):
        raise ValueError("Keep at least one display enabled")
    lines = []
    for r in sorted(rows, key=lambda m: not m["enabled"]):
        name = r["name"]
        if not re.fullmatch(r"[A-Za-z0-9._-]+", name):
            raise ValueError("Unknown display")
        opts = f'output = "{name}", disabled = {str(not r["enabled"]).lower()}'
        if r["enabled"]:
            mode = r["mode"]
            scale = float(r["scale"])
            if not re.fullmatch(r"preferred|\d+x\d+@\d+(?:\.\d+)?", mode) or not 0.5 <= scale <= 4:
                raise ValueError("Invalid mode or scale")
            opts += (f', mode = "{mode}", position = "{int(r["x"])}x{int(r["y"])}", '
                     f'scale = {scale}, transform = {int(r["transform"])}')
        lines.append("hl.monitor({ " + opts + " })")
    return "; ".join(lines)


def apply(rows):
    if run("hyprctl", "eval", commands(rows)) != "ok":
        raise RuntimeError("Display update rejected")


def main(action, payload):
    if action == "revert":
        if RUNTIME.exists():
            old = json.loads(RUNTIME.read_text())
            if old["id"] == payload:
                apply(old["rows"])
                RUNTIME.unlink(missing_ok=True)
        return {}
    if action == "keep":
        preview = json.loads(RUNTIME.read_text()) if RUNTIME.exists() else {}
        if preview.get("id") != payload or time.time() >= preview["expires"]:
            raise ValueError("Preview expired")
        RUNTIME.unlink()
        levels = preview.get("levels", {})
        if levels:
            lights = backlights(list(levels))
            for name, light in lights.items():
                main("light", [light["bus"], levels[name], light["maximum"]])
            return {"lights": backlights(list(levels))}
        return {}
    if action == "light":
        bus, value, maximum = payload
        kernel = re.fullmatch(r"backlight:([\w.:-]+)", str(bus))
        if not (kernel or str(bus).isdigit()) or not 0 <= value <= 100 or not 1 <= maximum <= (2**32 - 1 if kernel else 65535):
            raise ValueError
        if kernel:  # logind lets the user of the session write it. At 0 some panels go dark.
            run("busctl", "--system", "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto",
                "org.freedesktop.login1.Session", "SetBrightness", "ssu", "backlight", kernel[1],
                str(max(1, round(max(1, value) * maximum / 100))))
            return {}
        run(DDC, "-b", str(bus), "setvcp", "10", str(round(value * maximum / 100)))
        return {}
    current = outputs()
    if action == "nudge":  # from the wheel over the icon, for the laptop's own panel
        for light in panels([r["name"] for r in current if r["enabled"]]).values():
            value = min(100, max(1, light["value"] + payload))
            main("light", [light["bus"], value, light["maximum"]])
            return {"value": value}
        return {}
    if action == "list" and RUNTIME.exists():
        preview = json.loads(RUNTIME.read_text())
        if time.time() > preview["expires"] + 2:
            main("revert", preview["id"])
            current = outputs()
    if action == "lights":
        return {"lights": backlights([r["name"] for r in current if r["enabled"]])}
    saved = json.loads(SAVED.read_text()) if SAVED.exists() else {}
    if action == "forget":
        saved.pop(payload, None)
        write(SAVED, saved)
        return {"saved": saved}
    if action in ("apply", "save"):
        rows = payload["rows"]
        if sorted(r["name"] for r in rows) != sorted(r["name"] for r in current):
            raise ValueError("Displays changed. Reopen the panel")
        commands(rows)
        if action == "save":
            saved[payload["name"]] = rows
            write(SAVED, saved)
            return {"saved": saved}
        if RUNTIME.exists():
            raise ValueError("Another preview is active")
        token = secrets.token_hex(8)
        levels = {r["name"]: r["brightness"] for r in rows if r["enabled"] and r.get("brightness") is not None}
        write(RUNTIME, dict(id=token, rows=current, levels=levels, expires=time.time()+20))
        try:
            run("systemd-run", "--user", "--collect", "--on-active=20s", "--timer-property=AccuracySec=1s",
                "--setenv=HYPRLAND_INSTANCE_SIGNATURE=" + os.environ["HYPRLAND_INSTANCE_SIGNATURE"],
                sys.executable, str(Path(__file__).resolve()), "revert", token)
        except Exception:
            RUNTIME.unlink(missing_ok=True)
            raise
        try:
            apply(rows)
        except Exception:
            main("revert", token)
            raise
        current = rows
    pending = json.loads(RUNTIME.read_text()) if RUNTIME.exists() else {}
    return {"rows": current, "saved": saved, "pending": pending.get("id", ""), "expires": pending.get("expires", 0)}


if __name__ == "__main__":
    try:
        print(json.dumps(main(sys.argv[1], json.loads(sys.argv[2]) if sys.argv[1] != "revert" else sys.argv[2])))
    except Exception as exc:
        print(json.dumps({"error": str(exc) if type(exc) is ValueError and str(exc) else "Display action failed"}))
        if sys.argv[1] == "revert":
            sys.exit(1)
