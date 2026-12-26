"""AMD and Intel graphics cards, from what the kernel shows in /sys. NVIDIA's are in nvml.py.

Units are those of the bar: percent, °C, MiB, MHz and watts. What a card does not
tell is None, such as the memory of one that uses the computer's.
"""
from pathlib import Path
import re
import subprocess
import time

DRM = Path("/sys/class/drm")
AMD, INTEL = "0x1002", "0x8086"


def text(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def number(path, scale=1):
    value = text(path)
    return int(value) / scale if value.lstrip("-").isdigit() else None


def first(*values):
    return next((value for value in values if value is not None), None)


def title(vendor, folder):
    """The name from the hardware database of udev: "Navi 31 [Radeon RX 7900 XTX]"."""
    maker = "AMD" if vendor == AMD else "Intel"
    try:
        found = subprocess.run(["udevadm", "info", "-q", "property", "-p", str(folder.resolve())],
                               capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        found = ""
    name = re.search(r"^ID_MODEL_FROM_DATABASE=(.+)", found, re.MULTILINE)
    name = re.search(r"\[(.+?)\]", name[1]) or name if name else None
    name = name[1] if name else "Graphics"
    return f"{maker} {name if len(name) <= 40 else name[:39] + '…'}"


class Card:
    def __init__(self, folder, vendor):
        self.folder = folder
        self.device = folder / "device"
        self.vendor = vendor
        self.pci = self.device.resolve().name
        self.name = title(vendor, self.device)
        self.counters = {}

    def sleeps(self):
        """Without a monitor the driver may switch it off, as the second card of a laptop."""
        return text(self.device / "power/control") == "auto" and not any(
            text(port) == "enabled" for port in self.folder.glob(self.folder.name + "-*/enabled"))

    def asleep(self):
        return text(self.device / "power/runtime_status") == "suspended"

    def rate(self, path, now):
        """How fast a counter goes up per second."""
        value = number(path)
        old = self.counters.get(path)
        self.counters[path] = now, value
        if value is None or not old or old[1] is None or now <= old[0] or value < old[1]:
            return None
        return (value - old[1]) / (now - old[0])

    def read(self):
        # Intel has more of them, for the parts of a card.
        hwmon = next((folder for folder in self.device.glob("hwmon/hwmon*") if "_gt" not in text(folder / "name")),
                     Path("/nonexistent"))
        data = self.amd(hwmon) if self.vendor == AMD else self.intel(hwmon, time.monotonic())
        return dict(data, name=self.name, pci=self.pci)

    def amd(self, hwmon):
        fan, fastest = number(hwmon / "fan1_input"), number(hwmon / "fan1_max")
        return dict(util=number(self.device / "gpu_busy_percent"),
                    temp=number(hwmon / "temp1_input", 1000),
                    used=number(self.device / "mem_info_vram_used", 1048576),
                    total=number(self.device / "mem_info_vram_total", 1048576),
                    watts=first(number(hwmon / "power1_average", 1e6), number(hwmon / "power1_input", 1e6)),
                    limit=number(hwmon / "power1_cap", 1e6),
                    clock=number(hwmon / "freq1_input", 1e6), memClock=number(hwmon / "freq2_input", 1e6),
                    fan=100 * fan / fastest if fan is not None and fastest else None)

    def intel(self, hwmon, now):
        # There is no load. The time it does not sleep between two frames comes close.
        engines = [*self.folder.glob("gt/gt*/rc6_residency_ms"), *self.device.glob("tile*/gt*/gtidle/idle_residency_ms")]
        idle = [rate for rate in (self.rate(path, now) for path in engines) if rate is not None]
        clocks = [number(path) for path in (*self.folder.glob("gt/gt*/rps_act_freq_mhz"),
                                            *self.device.glob("tile*/gt*/freq0/act_freq"))]
        watts = first(*(self.rate(hwmon / name, now) for name in ("energy1_input", "energy2_input")))
        return dict(util=min(100, max(0, 100 - min(idle) / 10)) if idle else 0 if engines else None,
                    temp=first(number(hwmon / "temp2_input", 1000), number(hwmon / "temp1_input", 1000)),
                    used=None, total=None, watts=None if watts is None else watts / 1e6,
                    limit=number(hwmon / "power1_max", 1e6) or None, clock=max(filter(None, clocks), default=None),
                    memClock=None, fan=None)


def find():
    cards = []
    for folder in sorted(DRM.glob("card*")):
        vendor = text(folder / "device/vendor")
        if re.fullmatch(r"card\d+", folder.name) and vendor in (AMD, INTEL):
            cards.append(Card(folder, vendor))
    # The one with the most memory of its own is the one that games use.
    return sorted(cards, key=lambda card: -(number(card.device / "mem_info_vram_total") or 0))


def programs(pci):
    """Graphics memory of the user's own programs in MiB, from the DRM lines in /proc."""
    found = {}
    for process in Path("/proc").glob("[0-9]*"):
        clients = {}
        try:
            for link in (process / "fd").iterdir():
                if not str(link.readlink()).startswith("/dev/dri/"):
                    continue
                info = dict(re.findall(r"^(drm-[\w-]+):\s*(.*)$", text(process / "fdinfo" / link.name), re.MULTILINE))
                if info.get("drm-pdev") != pci:
                    continue
                sizes = {}
                for key, value in info.items():
                    kind = re.fullmatch(r"drm-(?:memory|resident)-(vram|local|gtt|system)\d*", key)
                    amount, _, unit = value.partition(" ")
                    if kind and amount.isdigit():
                        scale = {"KiB": 1 / 1024, "MiB": 1}.get(unit, 1 / 1048576)
                        own = kind[1] in ("vram", "local")
                        sizes[own] = max(sizes.get(own, 0), int(amount) * scale)
                # Its own memory, or the computer's for a card without any.
                clients[info.get("drm-client-id")] = sizes.get(True) or sizes.get(False, 0)
            total = sum(clients.values())
            if total >= 1:
                name = text(process / "comm")
                found[name] = found.get(name, 0) + total
        except OSError:
            continue  # another user's, or gone
    return found
