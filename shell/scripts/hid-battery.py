#!/usr/bin/env python3
"""Battery of 2.4 GHz peripherals that don't report it to the kernel.

Their receivers expose no standard HID battery usage, so /sys/class/power_supply
and UPower see nothing. Instead we speak each vendor's own protocol over hidraw
(the nodes carry a uaccess ACL, so no root needed).

Supported:
- WLMOUSE Beast X family 8K receivers (vendor 0x36A7): 64-byte feature report on
  the 0xFFFF vendor collection. SET_FEATURE `.. .. 02 02 00 83`, wait ~100 ms,
  GET_FEATURE -> byte 8 is the battery %. Packet sniffed by
  github.com/mee7ya/wlmouse-cli (Beast X 8K); verified on Beast X Pro 8K (a870).

Not supported: Keychron keyboards on the 2.4 GHz "Keychron Link" receiver. The
QMK firmware only sends its battery level to the wireless module (lkbt51) and
neither the receiver nor Keychron Launcher exposes it to the host. In Bluetooth
mode BlueZ's Battery1 has it, which bt-battery.py already shows.

Prints one JSON line {text, tooltip, class} whenever the rendered state changes.
"""

from battery_state import BatteryState
from pathlib import Path
import fcntl
import glob
import json
import os
import sys
import time

POLL_INTERVAL = 30  # seconds
# A device that is asleep can't be read; keep showing its last reading for this
# long (a mouse sleeps seconds after you let go of it).
STALE_AFTER = 6 * 3600

ICON_MOUSE = chr(0xF037D)  # nf-md-mouse
ICON_KEYBOARD = chr(0xF030C)  # nf-md-keyboard


def _ioc(nr: int, size: int) -> int:
    # _IOC(_IOC_READ|_IOC_WRITE, 'H', nr, size)
    return (3 << 30) | (size << 16) | (ord("H") << 8) | nr


HIDIOCSFEATURE = lambda n: _ioc(0x06, n)  # noqa: E731
HIDIOCGFEATURE = lambda n: _ioc(0x07, n)  # noqa: E731


def hidraw_nodes():
    """Yield (devnode, vendor, product, name, report_descriptor) per hidraw."""
    for sysdir in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
        try:
            with open(f"{sysdir}/device/uevent") as f:
                ev = dict(line.rstrip("\n").split("=", 1) for line in f if "=" in line)
            with open(f"{sysdir}/device/report_descriptor", "rb") as f:
                desc = f.read()
        except OSError:
            continue
        try:
            _bus, vid, pid = ev["HID_ID"].split(":")
        except (KeyError, ValueError):
            continue
        yield (
            "/dev/" + os.path.basename(sysdir),
            int(vid, 16),
            int(pid, 16),
            " ".join(ev.get("HID_NAME", "").split()),
            desc,
        )


# --- WLMOUSE ---

WL_VENDOR = 0x36A7
# Vendor collection: Usage Page 0xFFFF, Usage 0x00, Collection(Application).
WL_DESC_PREFIX = bytes.fromhex("06ffff0900a101")
WL_REPORT_LEN = 65  # report id 0 + 64 data bytes


class WLMouse:
    kind = "mouse"

    def __init__(self, node: str, name: str):
        self.node = node
        # "WL WLMOUSE BEAST X PRO 8K RECEIVER" -> "WLMOUSE Beast X Pro 8K"
        model = name.replace("WL WLMOUSE", "").replace("RECEIVER", "").strip().title()
        self.name = f"WLMOUSE {model}"

    @staticmethod
    def matches(vid: int, desc: bytes) -> bool:
        return vid == WL_VENDOR and desc.startswith(WL_DESC_PREFIX)

    def read(self) -> int | None:
        req = bytearray(WL_REPORT_LEN)
        req[3], req[4], req[6] = 0x02, 0x02, 0x83
        fd = os.open(self.node, os.O_RDWR)
        try:
            fcntl.ioctl(fd, HIDIOCSFEATURE(WL_REPORT_LEN), bytes(req))
            time.sleep(0.1)  # the receiver needs a moment to fetch it from the mouse
            buf = bytearray(WL_REPORT_LEN)
            fcntl.ioctl(fd, HIDIOCGFEATURE(WL_REPORT_LEN), buf, True)
        finally:
            os.close(fd)
        # [1] = 0xA1 while the mouse is awake and linked, 0xA0 once it sleeps
        # (a few seconds without motion) or is off; the receiver then answers on
        # its behalf with battery 0. [3..6] echo our command.
        if buf[1] != 0xA1 or buf[3] != 0x02 or buf[6] != 0x83:
            return None
        pct = buf[8]
        return pct if 0 < pct <= 100 else None


class KernelPeripheral:
    """HID++ and other peripherals reporting capacity through power_supply."""
    def __init__(self, path):
        self.path = path
        model = path / "model_name"
        self.name = model.read_text().strip() if model.exists() else path.name
        self.kind = "mouse" if "mouse" in self.name.lower() else "keyboard"
        self.node = str(path)
        self.charging = None

    def read(self):
        try:
            status = (self.path/"status").read_text().strip()
            self.charging = {"Charging": True, "Discharging": False}.get(status)
        except OSError:
            self.charging = None
        try:
            capacity = int((self.path/"capacity").read_text())
            return capacity if 0 <= capacity <= 100 else None
        except (ValueError, OSError):
            return None


tracker = BatteryState()
BACKENDS = [WLMouse]


def discover():
    devices = []
    for node, vid, _pid, name, desc in hidraw_nodes():
        for backend in BACKENDS:
            if backend.matches(vid, desc):
                devices.append(backend(node, name))
    for path in Path("/sys/class/power_supply").glob("*"):
        try:
            # Bus 0005 is Bluetooth. bt-battery.py already reports those.
            bluetooth = (path/"device").resolve().name.startswith("0005:")
            if not bluetooth and (path/"scope").read_text().strip() == "Device" and (path/"capacity").exists():
                devices.append(KernelPeripheral(path))
        except OSError:
            continue
    return devices


def render(readings) -> str:
    """readings: list of (device, pct, age_seconds)."""
    text, tooltip, klass = [], [], ""
    devices = []
    for dev, pct, age in readings:
        icon = ICON_MOUSE if dev.kind == "mouse" else ICON_KEYBOARD
        devices.append(dict(name=dev.name, percentage=pct, charging=getattr(dev, "charging", None),
                            readAt=int(time.time()-age), source="HID"))
        text.append(f"{icon} {pct}%")
        when = "" if age < POLL_INTERVAL * 2 else f" (asleep, read {int(age // 60)} min ago)"
        tooltip.append(f"{dev.name}: {pct}%{when}")
        if pct <= 10:
            klass = "critical"
        elif pct <= 20 and klass != "critical":
            klass = "warning"
    if not text:
        return json.dumps({"text": "", "tooltip": "", "class": "empty"})
    return json.dumps({"text": "  ".join(text), "tooltip": "\n".join(tooltip), "class": klass, "devices": tracker.enrich(devices)})


def main() -> None:
    last_out = None
    known: dict[str, tuple[int, float]] = {}  # name -> (pct, monotonic time read)
    while True:
        now = time.monotonic()
        readings = []
        for dev in discover():
            try:
                pct = dev.read()
            except OSError as e:
                print(f"{dev.node}: {e}", file=sys.stderr)
                pct = None
            if pct is not None:
                known[dev.name] = (pct, now)
            if dev.name in known:
                pct, t = known[dev.name]
                if now - t <= STALE_AFTER:
                    readings.append((dev, pct, now - t))
        out = render(readings)
        # Minute-granular age in the tooltip would re-emit every poll; that's fine
        # (one short line every 30 s), and it keeps the tooltip honest.
        if out != last_out:
            print(out, flush=True)
            last_out = out
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    main()
