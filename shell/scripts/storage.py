"""Drives, filesystems and removable media from UDisks2, shared by all screens.

Prints a JSON object per change. Hotplug and mounts arrive as D-Bus signals.
Only free space is polled, with temperature and throughput added while the
panel is open. Commands are JSON lines on stdin:

  {"open": true}                     panel shown (or hidden)
  {"action": "mount", "id": "..."}   mount or unmount a volume
  {"action": "eject", "id": "..."}   unmount everything on a drive, power it off
"""
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import time

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

SERVICE = "org.freedesktop.UDisks2"
ROOT = "/org/freedesktop/UDisks2"
IFACE = SERVICE + "."
STATE = Path(os.getenv("XDG_STATE_HOME", Path.home() / ".local/state")) / "cinna-bar/storage.json"
FULL = (90, 95)  # percent, each worth a message
PATIENCE = 900  # seconds, unmounting flushes everything still in the page cache


def text(raw):
    return bytes(raw).rstrip(b"\0").decode(errors="replace")


def usage(mount):
    try:
        fs = os.statvfs(mount)
    except OSError:
        return {}
    used = (fs.f_blocks - fs.f_bfree) * fs.f_frsize
    free = fs.f_bavail * fs.f_frsize
    if used + free <= 0:
        return {}
    # Same rounding as df.
    return dict(total=fs.f_blocks * fs.f_frsize, used=used, free=free,
                percent=math.ceil(100 * used / (used + free)),
                readonly=bool(fs.f_flag & os.ST_RDONLY))


def sys_read(*parts):
    try:
        return Path("/sys/class/block", *parts).read_text().strip()
    except OSError:
        return ""


def find_drive(objects, block, disk):
    """UDisks leaves Block.Drive empty for NVMe namespaces. Match the serial."""
    path = str(block["Drive"])
    if path in objects:
        return path
    serial = sys_read(disk, "device/serial")
    if serial:
        for path, interfaces in objects.items():
            if str(interfaces.get(IFACE + "Drive", {}).get("Serial", "")).strip() == serial:
                return path
    return ""


def kind(disk, drive, bus):
    media = [str(m) for m in drive.get("MediaCompatibility", [])]
    if any(m.startswith("optical") for m in media):
        return "optical"
    if bus == "sdio" or any(m.startswith("flash") for m in media):
        return "card"
    if bus == "usb":
        return "usb"
    if disk.startswith("nvme"):
        return "nvme"
    return "hdd" if drive.get("RotationRate", 0) else "ssd"


def layout(objects):
    """Group volumes by physical drive. Loop devices are skipped (snaps, images)."""
    unlocked = {str(i[IFACE + "Block"].get("CryptoBackingDevice", "/"))
                for i in objects.values() if IFACE + "Block" in i}
    drives = {}
    for path, interfaces in sorted(objects.items()):
        block = interfaces.get(IFACE + "Block")
        if not block or IFACE + "Loop" in interfaces:
            continue
        # LUKS: walk from the unlocked device to the one that holds it.
        holder = path
        while str(objects[holder][IFACE + "Block"].get("CryptoBackingDevice", "/")) in objects:
            holder = str(objects[holder][IFACE + "Block"]["CryptoBackingDevice"])
        table = str(objects[holder].get(IFACE + "Partition", {}).get("Table", ""))
        whole = objects.get(table, objects[holder])[IFACE + "Block"]
        disk = os.path.basename(text(whole["Device"]))
        drive_path = find_drive(objects, whole, disk)
        interfaces_drive = objects.get(drive_path, {})
        drive = interfaces_drive.get(IFACE + "Drive", {})
        bus = str(drive.get("ConnectionBus", ""))

        mounts = sorted((text(m) for m in interfaces.get(IFACE + "Filesystem", {}).get("MountPoints", [])),
                        key=lambda m: (len(m), m))
        locked = str(block["IdUsage"]) == "crypto" and path not in unlocked
        volume = None
        if mounts or ((IFACE + "Filesystem" in interfaces or locked) and not block["HintIgnore"]):
            system = bool(block["HintSystem"])
            volume = dict(id=path, device=text(block["Device"]), label=str(block["IdLabel"]),
                          uuid=str(block.get("IdUUID", "")),
                          fs=str(block["IdType"]), size=int(block["Size"]), mounts=mounts, locked=locked,
                          # Never offer to unmount what the system itself mounted.
                          managed=not locked and (not mounts or not system
                                                  or mounts[0].startswith("/run/media/")))
        removable = bool(bus in ("usb", "sdio") or drive.get("Removable") or not whole["HintSystem"])
        if not volume and not (removable and int(whole["Size"])):
            continue
        entry = drives.setdefault(disk, dict(
            id=disk, path=drive_path, removable=removable, kind=kind(disk, drive, bus),
            name=" ".join(f'{drive.get("Vendor", "")} {drive.get("Model", "")}'.split())
                 or str(block["IdLabel"]) or disk,
            size=int(whole["Size"]), volumes=[],
            ejectable=removable and bool(drive.get("CanPowerOff") or drive.get("Ejectable")),
            failing=bool(interfaces_drive.get(IFACE + "Drive.Ata", {}).get("SmartFailing")
                         or interfaces_drive.get(IFACE + "NVMe.Controller", {}).get("SmartCriticalWarning"))))
        if volume:
            entry["volumes"].append(volume)
    for entry in drives.values():
        entry["volumes"].sort(key=lambda v: (not v["mounts"], len((v["mounts"] or [""])[0]), v["device"]))
    # The system drive first, then fixed drives, then whatever is plugged in.
    return sorted(drives.values(), key=lambda d: (d["removable"], not any("/" in v["mounts"] for v in d["volumes"]),
                                                  d["id"]))


def level(drives):
    """Worst state of the fixed drives. A full USB stick is not a problem."""
    worst = max((v["usage"]["percent"] for d in drives if not d["removable"] for v in d["volumes"]
                 if v.get("usage") and not v["usage"]["readonly"]), default=0)
    if worst >= 95 or any(d["failing"] for d in drives):
        return "critical"
    return "warning" if worst >= 90 else ""


def size(count):
    """Decimal units, like the panel."""
    for unit in ("B", "kB", "MB", "GB", "TB", "PB"):
        if count < 999.5 or unit == "PB":
            return f"{count:.0f} {unit}" if count >= 9.95 or unit in ("B", "kB") else f"{count:.1f} {unit}"
        count /= 1000


def alerts(drives, known):
    """Messages about fixed drives that are worse than in `known`, and what to remember of them."""
    messages, state = [], dict(known)
    for drive in drives:
        if drive["removable"]:
            continue
        if drive["failing"] and not known.get(drive["id"]):
            messages.append((f'{drive["name"]} reports a failure', "Back up your data", "critical"))
        state[drive["id"]] = drive["failing"]
        for volume in drive["volumes"]:
            use = volume.get("usage")
            if not use or use["readonly"]:
                continue
            key = volume["uuid"] or volume["device"]
            old, percent = known.get(key, 0), use["percent"]
            level = max((step for step in FULL if percent >= step), default=0)
            if level < old <= percent + 2:
                level = old  # it only wobbles around the limit
            if level > old:
                name = "The system drive" if "/" in volume["mounts"] else volume["label"] or volume["mounts"][0]
                messages.append((f"{name} is {percent}% full", f'{size(use["free"])} free', "normal"))
            state[key] = level
    return messages, {key: value for key, value in state.items() if value}


def notify(title, body="", urgency="normal"):
    try:
        subprocess.Popen(["notify-send", "-a", "Storage", "-u", urgency, "--", title, body])
    except OSError:
        pass


def friendly(error):
    name = error.get_dbus_name() or ""
    if name.endswith("DeviceBusy"):
        return "In use · close open files first"
    if "NotAuthorized" in name:
        return "Permission denied"
    if name.endswith(("NoReply", "Timeout", "TimedOut")):
        return "Drive is not responding"
    return "Action failed · " + (error.get_dbus_message() or name).splitlines()[0][:90]


class Storage:
    def __init__(self, bus):
        self.bus = bus
        self.objects = {}
        self.drives = []
        self.counters = {}
        self.busy = {}
        self.notice = {}
        self.opened = False
        self.pending = 0
        self.printed = ""
        try:
            self.known = json.loads(STATE.read_text())
        except (OSError, ValueError):
            self.known = {}

    # Reading --------------------------------------------------------------
    def reload(self):
        self.pending = 0
        try:
            root = self.bus.get_object(SERVICE, ROOT, introspect=False)
            self.objects = dbus.Interface(root, "org.freedesktop.DBus.ObjectManager").GetManagedObjects(timeout=10)
            self.drives = layout(self.objects)
        except (dbus.DBusException, KeyError) as error:
            print(f"UDisks2: {error}", file=sys.stderr)
            self.objects, self.drives = {}, []
        self.emit()
        return False

    def changed(self, *args):
        # One plugged drive sends a burst of signals.
        if not self.pending:
            self.pending = GLib.timeout_add(200, self.reload)

    def throughput(self, disk):
        fields = sys_read(disk, "stat").split()
        if len(fields) < 7:
            return {}
        now, read, written = time.monotonic(), int(fields[2]) * 512, int(fields[6]) * 512
        old = self.counters.get(disk)
        self.counters[disk] = now, read, written
        if not old or now - old[0] < 0.2:
            return {}
        return dict(read=max(0, read - old[1]) / (now - old[0]), write=max(0, written - old[2]) / (now - old[0]))

    def temperature(self, disk):
        for sensor in Path("/sys/class/block", disk, "device").glob("hwmon*/temp1_input"):
            try:
                return round(int(sensor.read_text()) / 1000)
            except (OSError, ValueError):
                pass
        return None

    def emit(self):
        for drive in self.drives:
            for volume in drive["volumes"]:
                volume["usage"] = usage(volume["mounts"][0]) if volume["mounts"] else {}
            if self.opened:
                drive.update(temp=self.temperature(drive["id"]), io=self.throughput(drive["id"]))
        self.warn()
        state = json.dumps(dict(drives=self.drives, root=usage("/"), level=level(self.drives),
                                busy=self.busy, notice=self.notice))
        if state != self.printed:
            self.printed = state
            print(state, flush=True)

    def warn(self):
        messages, known = alerts(self.drives, self.known)
        for message in messages:
            notify(*message)
        if known != self.known:
            self.known = known
            # Remembered, or every start of the bar would repeat the message.
            STATE.parent.mkdir(parents=True, exist_ok=True)
            STATE.write_text(json.dumps(known))

    def tick(self):
        self.emit()
        self.timer = GLib.timeout_add(2000 if self.opened else 30000, self.tick)
        return False

    # Actions ----------------------------------------------------------------
    def run(self, key, label, steps, done=""):
        """Call D-Bus methods one after another, stopping at the first error."""
        if key in self.busy:
            return
        self.notice = {}
        self.busy[key] = label
        steps = iter(steps)

        def finish(error=None):
            del self.busy[key]
            if error is not None:
                self.notice = dict(text=friendly(error), error=True)
            elif done:
                self.notice = dict(text=done, error=False)
            # Flushing a slow stick takes minutes, the panel may be closed by now.
            if self.notice and not self.opened:
                notify("Storage", self.notice["text"])
            self.emit()
            self.changed()

        def following(*result):
            step = next(steps, None)
            if step is None:
                return finish()
            path, interface, method = step
            try:
                proxy = self.bus.get_object(SERVICE, path, introspect=False)
                getattr(dbus.Interface(proxy, IFACE + interface), method)(
                    dbus.Dictionary({}, signature="sv"),
                    reply_handler=following, error_handler=finish, timeout=PATIENCE)
            except dbus.DBusException as error:
                finish(error)

        following()
        self.emit()

    def act(self, action, target):
        for drive in self.drives:
            if action == "eject" and drive["id"] == target and drive["ejectable"]:
                return self.run(target, "Writing data…", self.eject_steps(drive),
                                f'{drive["name"]} can be unplugged')
            for volume in drive["volumes"]:
                if volume["id"] == target and volume["managed"] and action in ("mount", "unmount"):
                    if bool(volume["mounts"]) == (action == "unmount"):
                        label = "Mounting…" if action == "mount" else "Writing data…"
                        return self.run(target, label, [(target, "Filesystem", action.capitalize())])

    def eject_steps(self, drive):
        steps = []
        for volume in drive["volumes"]:
            steps += [(volume["id"], "Filesystem", "Unmount")] * len(volume["mounts"])
            holder = str(self.objects[volume["id"]][IFACE + "Block"].get("CryptoBackingDevice", "/"))
            if holder in self.objects:
                steps.append((holder, "Encrypted", "Lock"))
        can_power_off = self.objects[drive["path"]][IFACE + "Drive"].get("CanPowerOff")
        return steps + [(drive["path"], "Drive", "PowerOff" if can_power_off else "Eject")]

    def command(self, stream, condition):
        line = stream.readline()
        if not line:
            self.loop.quit()
            return False
        request = json.loads(line)
        if "open" in request:
            self.opened = request["open"]
            self.notice = {}
            self.counters.clear()
            for drive in self.drives:
                drive.pop("io", None)
            GLib.source_remove(self.timer)
            self.tick()
        else:
            self.act(request["action"], request["id"])
        return True

    def start(self):
        self.loop = GLib.MainLoop()
        for interface, signal in (("org.freedesktop.DBus.ObjectManager", None),
                                  (dbus.PROPERTIES_IFACE, "PropertiesChanged")):
            self.bus.add_signal_receiver(self.changed, signal, interface, bus_name=SERVICE)
        self.bus.watch_name_owner(SERVICE, lambda owner: owner and self.changed())
        self.reload()
        self.tick()
        GLib.io_add_watch(sys.stdin.buffer.raw, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.command)
        self.loop.run()


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    Storage(dbus.SystemBus()).start()
