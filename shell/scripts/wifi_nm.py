"""The commands of wifi.py for NetworkManager.

It lists access points, while the panel wants networks. So a network is known here
by its name and security, "<ssid in hex>:<type>".
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
WIFI = "802-11-wireless"
SECURITY = WIFI + "-security"
SCAN = Path(os.getenv("XDG_RUNTIME_DIR", "/tmp")) / "cinna-bar-wifi-scan"
CONNECTED, FAILED = 100, 120  # device states
# Why a device failed, NMDeviceStateReason.
NO_SECRETS, NOT_FOUND = 7, 53
NO_ADDRESS = (5, 6, 15, 16, 17)


class Failed(Exception):
    def __init__(self, text):
        self.text = text  # for the panel


class Session:
    def __init__(self, bus):
        self.bus = bus
        self.objects = self.call("/org/freedesktop", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects")
        self.device = next((path for path, item in self.objects.items() if f"{NM}.Device.Wireless" in item), None)

    def call(self, path, interface, method, *args, timeout=30):
        proxy = self.bus.get_object(NM, path, introspect=False)
        return getattr(dbus.Interface(proxy, interface), method)(*args, timeout=timeout)

    def get(self, path, interface):
        return self.objects.get(path, {}).get(f"{NM}.{interface}" if interface else NM, {})

    def powered(self):
        root = self.get(ROOT, "")
        return bool(root.get("WirelessEnabled") and root.get("WirelessHardwareEnabled", True))

    def saved(self):
        """(ssid, has a password) -> path of the connection, the last used one."""
        found = {}
        for path in self.objects:
            if f"{NM}.Settings.Connection" in self.objects[path]:
                try:
                    settings = self.call(path, f"{NM}.Settings.Connection", "GetSettings")
                except dbus.DBusException:
                    continue  # another user's, or gone meanwhile
                if WIFI in settings:
                    used = int(settings["connection"].get("timestamp", 0))
                    key = bytes(settings[WIFI]["ssid"]), SECURITY in settings
                    found[key] = max(found.get(key, (-1, "")), (used, str(path)))
        return {key: path for key, (_, path) in found.items()}

    def networks(self):
        """The strongest access point of each network, or the one in use."""
        wireless = self.get(self.device, "Device.Wireless")
        best = {}
        for path in wireless.get("AccessPoints", []):
            point = self.get(path, "AccessPoint")
            ssid = bytes(point.get("Ssid", b""))
            if ssid.strip(b"\0"):  # the others are hidden
                key = ssid, kind(point)
                rank = path == wireless.get("ActiveAccessPoint"), int(point["Strength"])
                best[key] = max(best.get(key, (False, -1)), rank)
        return best


def kind(point):
    keys = int(point["WpaFlags"]) | int(point["RsnFlags"])
    if keys & 0x2200:
        return "8021x"
    if keys & 0x100:
        return "psk"
    if keys & 0x400:
        return "sae"
    if keys & 0x1800:
        return "owe"  # encrypted, but without a password
    return "wep" if int(point["Flags"]) & 1 else "open"


def secure(name):
    return name not in ("open", "owe")


def session():
    return Session(dbus.SystemBus())


def cmd_list():
    nm = session()
    if not nm.device:
        return {"ok": True, "present": False, "powered": False, "networks": []}
    saved = nm.saved()
    device = nm.get(nm.device, "Device")
    state = int(device.get("State", 0))
    result = {
        "ok": True, "present": True, "powered": nm.powered(), "device": device.get("Interface", ""),
        "saved": sorted([dict(name=ssid.decode(errors="replace"), knownPath=path) for (ssid, _), path in saved.items()],
                        key=lambda network: network["name"]),
        "scanning": scanning(nm), "networks": [],
        "state": "connected" if state == CONNECTED else "connecting" if state > 30 else "disconnected",
    }
    if not result["powered"]:
        return result
    for (ssid, name), (active, strength) in nm.networks().items():
        known = saved.get((ssid, secure(name)), "")
        result["networks"].append(dict(
            path=f"{ssid.hex()}:{name}", name=ssid.decode(errors="replace"), type=name, secure=secure(name),
            connected=bool(active and state == CONNECTED), known=bool(known), knownPath=known, strength=strength))
    result["networks"].sort(key=lambda n: (not n["connected"], not n["known"], -n["strength"], n["name"]))
    return result


def scanning(nm):
    """NetworkManager does not say so. It is over once the last scan is newer than our request."""
    try:
        asked = float(SCAN.read_text())
    except (OSError, ValueError):
        return False
    now = time.clock_gettime(time.CLOCK_BOOTTIME)
    return 0 <= now - asked < 10 and nm.get(nm.device, "Device.Wireless").get("LastScan", -1) / 1000 < asked


def cmd_scan():
    nm = session()
    if nm.device and nm.powered():
        SCAN.write_text(str(time.clock_gettime(time.CLOCK_BOOTTIME)))
        try:
            nm.call(nm.device, f"{NM}.Device.Wireless", "RequestScan", dbus.Dictionary({}, signature="sv"))
        except dbus.DBusException as error:
            # Refused shortly after another scan, whose results are as good.
            if not (error.get_dbus_name() or "").endswith("NotAllowed"):
                raise
    return {"ok": True}


def profile(ssid, name, password, hidden=False):
    settings = {"connection": dict(type=WIFI, id=ssid.decode(errors="replace")),
                WIFI: dict(ssid=dbus.ByteArray(ssid), mode="infrastructure", hidden=hidden)}
    if name == "owe":
        settings[SECURITY] = {"key-mgmt": "owe"}
    elif secure(name):
        settings[SECURITY] = {"key-mgmt": "sae" if name == "sae" else "wpa-psk", "psk": password}
    return dbus.Dictionary({key: dbus.Dictionary(value, signature="sv") for key, value in settings.items()},
                           signature="sa{sv}")


def activate(ssid, name, password="", hidden=False):
    """Connect, and wait for how it goes. A new profile that does not work is removed."""
    nm = Session(dbus.SystemBus(private=True, mainloop=DBusGMainLoop()))
    if not nm.device or not nm.powered():
        raise Failed("Wi-Fi is off")
    loop = GLib.MainLoop()
    outcome = []

    def changed(state, previous, reason):
        if state in (CONNECTED, FAILED):
            outcome.append((state, reason))
            loop.quit()

    nm.bus.add_signal_receiver(changed, "StateChanged", f"{NM}.Device", NM, nm.device)
    known = "" if hidden else nm.saved().get((ssid, secure(name)), "")
    if known and not password:
        added = ""
        nm.call(ROOT, NM, "ActivateConnection", dbus.ObjectPath(known), nm.device, dbus.ObjectPath("/"))
    elif name in ("8021x", "wep"):
        raise Failed("This network is not supported")
    else:
        added, _ = nm.call(ROOT, NM, "AddAndActivateConnection", profile(ssid, name, password, hidden),
                           nm.device, dbus.ObjectPath("/"))
    GLib.timeout_add_seconds(45, loop.quit)
    loop.run()
    state, reason = outcome[0] if outcome else (None, None)
    if state == CONNECTED:
        return {"ok": True}
    if added:
        nm.call(added, f"{NM}.Settings.Connection", "Delete")
    raise Failed("Timed out" if state is None else "Network not found" if reason == NOT_FOUND
                 else "The network gave no address" if reason in NO_ADDRESS
                 else "Connection failed — wrong password?" if password
                 else "Saved password is missing · forget the network and connect again" if reason == NO_SECRETS
                 else "Connection failed")


def read_password():
    return json.loads(sys.stdin.readline())


def split(path):
    ssid, _, name = path.partition(":")
    return bytes.fromhex(ssid), name


def cmd_connect_hidden(ssid):
    password = read_password()
    return activate(ssid.encode(), "psk" if password else "open", password, hidden=True)


def cmd_disconnect():
    nm = session()
    nm.call(nm.device, f"{NM}.Device", "Disconnect")
    return {"ok": True}


def cmd_forget(path):
    session().call(path, f"{NM}.Settings.Connection", "Delete")
    return {"ok": True}


def cmd_power(state):
    if state == "on":
        subprocess.run(["rfkill", "unblock", "wlan"], capture_output=True)
    session().call(ROOT, dbus.PROPERTIES_IFACE, "Set", NM, "WirelessEnabled", dbus.Boolean(state == "on", variant_level=1))
    return {"ok": True}


HANDLERS = {
    "list": cmd_list,
    "scan": cmd_scan,
    "connect": lambda path: activate(*split(path)),
    "connect-new": lambda path: activate(*split(path), read_password()),
    "connect-hidden": cmd_connect_hidden,
    "disconnect": cmd_disconnect,
    "forget": cmd_forget,
    "power": cmd_power,
}
MESSAGES = {
    "NotActive": "Not connected",
    "PermissionDenied": "Permission denied",
    "InvalidProperty": "Invalid password format",
    "InvalidConnection": "Invalid password format",
}
