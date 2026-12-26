"""A NetworkManager stand-in for a private bus, with the networks of fake_iwd.py.

The right password is always "correct".
"""
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

from private_bus import StrictObject

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
DEVICE = ROOT + "/Devices/3"
WIFI, SECURITY = "802-11-wireless", "802-11-wireless-security"
PSK, SAE, EAP = 0x100, 0x400, 0x200
profiles = {}


class Error(dbus.DBusException):
    def __init__(self, name):
        super().__init__("Operacja nie powiodła się", name=f"{NM}.{name}")


class Exported(StrictObject):
    def __init__(self, path, interface, **values):
        super().__init__(bus, path)
        self.path, self.interface, self.values = path, interface, values
        objects[path] = self

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ssv")
    def Set(self, interface, name, value):
        assert interface == self.interface
        self.values[name] = value


class Manager(Exported):
    @dbus.service.method(NM, in_signature="ooo", out_signature="o")
    def ActivateConnection(self, connection, device, point):
        ssid = bytes(profiles[connection].settings[WIFI]["ssid"])
        start(ssid, profiles[connection].settings.get(SECURITY, {}).get("psk"))
        return ROOT + "/ActiveConnection/1"

    @dbus.service.method(NM, in_signature="a{sa{sv}}oo", out_signature="oo")
    def AddAndActivateConnection(self, settings, device, point):
        password = settings.get(SECURITY, {}).get("psk")
        if password == "short":
            raise Error("Settings.Connection.InvalidProperty")
        profile = add(settings)
        start(bytes(settings[WIFI]["ssid"]), password, settings[WIFI]["hidden"])
        return profile.path, ROOT + "/ActiveConnection/1"


class Device(Exported):
    @dbus.service.signal(NM + ".Device", signature="uuu")
    def StateChanged(self, state, previous, reason):
        self.values["State"] = dbus.UInt32(state)

    @dbus.service.method(NM + ".Device")
    def Disconnect(self):
        if self.values["State"] != 100:
            raise Error("Device.NotActive")
        use(None)
        self.StateChanged(30, 100, 39)

    @dbus.service.method(NM + ".Device.Wireless", in_signature="a{sv}")
    def RequestScan(self, options):
        if self.values["LastScan"] > 0:
            raise Error("Device.NotAllowed")

        def done():
            self.values["LastScan"] = dbus.Int64(time.clock_gettime(time.CLOCK_BOOTTIME) * 1000)
        GLib.timeout_add(400, done)


class Profile(Exported):
    settings = {}

    @dbus.service.method(NM + ".Settings.Connection", out_signature="a{sa{sv}}")
    def GetSettings(self):
        # Secrets are left out, as NetworkManager does.
        return dbus.Dictionary({name: dbus.Dictionary({k: v for k, v in part.items() if k != "psk"}, signature="sv")
                                for name, part in self.settings.items()}, signature="sa{sv}")

    @dbus.service.method(NM + ".Settings.Connection")
    def Delete(self):
        del profiles[self.path], objects[self.path]
        self.remove_from_connection()


class Root(StrictObject):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        found = {}
        for path, item in objects.items():
            values = dbus.Dictionary(item.values, signature="sv")
            found[path] = {item.interface: values}
            if item is device:
                found[path][NM + ".Device.Wireless"] = values
        return dbus.Dictionary(found, signature="oa{sa{sv}}")


def add(settings):
    path = f"{ROOT}/Settings/{len(profiles) + 10 * (max([0, *(int(p.rpartition('/')[2]) for p in profiles)]) + 1)}"
    profiles[path] = Profile(path, NM + ".Settings.Connection", Filename="")
    profiles[path].settings = settings
    return profiles[path]


def use(ssid):
    point = next((path for path, item in objects.items() if bytes(item.values.get("Ssid", b"")) == ssid), "/") if ssid else "/"
    device.values["ActiveAccessPoint"] = dbus.ObjectPath(point)


def start(ssid, password, hidden=False):
    def finish():
        known = [bytes(item.values["Ssid"]) for item in objects.values() if "Ssid" in item.values] + [b"Cellar"]
        if ssid not in known:
            device.StateChanged(120, 50, 53)
        elif password not in (None, "correct") or ssid == b"Forgotten password":
            device.StateChanged(120, 60, 7)
        else:
            use(ssid)
            device.StateChanged(100, 90, 0)
    device.StateChanged(50, 30, 0)
    GLib.timeout_add(20, finish)


def point(number, name, strength, wpa=0, rsn=0, flags=0):
    return Exported(f"{ROOT}/AccessPoint/{number}", NM + ".AccessPoint", Ssid=dbus.ByteArray(name.encode()),
                    Strength=dbus.Byte(strength), WpaFlags=dbus.UInt32(wpa), RsnFlags=dbus.UInt32(rsn),
                    Flags=dbus.UInt32(flags)).path


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    objects = {}
    Manager(ROOT, NM, WirelessEnabled=True, WirelessHardwareEnabled=True)
    points = [point(1, "Home", 60, rsn=PSK, flags=1), point(2, "Home", 90, rsn=PSK | SAE, flags=1),
              point(3, "Neighbour", 70, wpa=PSK, flags=1), point(4, "Cafe", 60), point(5, "<b>Bold</b>", 50, rsn=SAE, flags=1),
              point(6, "Office", 40, rsn=EAP, flags=1), point(7, "Forgotten password", 20, rsn=PSK, flags=1),
              point(8, "", 80, rsn=PSK, flags=1)]
    device = Device(DEVICE, NM + ".Device", Interface="wlan0", DeviceType=dbus.UInt32(2), State=dbus.UInt32(30),
                    AccessPoints=dbus.Array(points, signature="o"), ActiveAccessPoint=dbus.ObjectPath("/"),
                    LastScan=dbus.Int64(-1))
    for known in ("Home", "Forgotten password"):
        add({"connection": {"id": known, "timestamp": dbus.UInt64(5)}, WIFI: {"ssid": dbus.ByteArray(known.encode())},
             SECURITY: {"psk": "correct"}})
    add({"connection": {"id": "Wired"}, "802-3-ethernet": {}})
    Root(bus, "/org/freedesktop")
    name = dbus.service.BusName(NM, bus)
    print("ready", flush=True)
    GLib.MainLoop().run()
