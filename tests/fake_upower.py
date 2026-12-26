"""A laptop battery for a private bus, as UPower would show it. Lines on stdin set
its state: "charging 80 5400" is 80% and an hour and a half to full.
"""
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

from private_bus import StrictObject

NAME = "org.freedesktop.UPower"
ROOT = "/org/freedesktop/UPower"
STATES = dict(charging=1, discharging=2, full=4, waiting=5)


class Exported(StrictObject):
    def __init__(self, path, interface, **values):
        super().__init__(bus, path)
        self.interface, self.values = interface, values

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return dbus.Dictionary(self.values if interface == self.interface else {}, signature="sv")

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values[name]

    @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass


class Root(Exported):
    @dbus.service.method(NAME, out_signature="ao")
    def EnumerateDevices(self):
        return [ROOT + "/devices/battery_BAT0"]

    @dbus.service.method(NAME, out_signature="o")
    def GetDisplayDevice(self):
        return ROOT + "/devices/DisplayDevice"


def values(state, percent, seconds):
    return dict(State=dbus.UInt32(STATES[state]), Percentage=float(percent), Energy=percent * 0.5, EnergyRate=11.3,
                TimeToFull=dbus.Int64(seconds if state == "charging" else 0),
                TimeToEmpty=dbus.Int64(seconds if state == "discharging" else 0))


def command(stream, condition):
    line = stream.readline().decode().split()
    if line:
        for battery in batteries:
            battery.values.update(values(line[0], int(line[1]), int(line[2])))
            battery.PropertiesChanged(battery.interface, dbus.Dictionary(battery.values, signature="sv"), [])
    return bool(line)


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    root = Root(ROOT, NAME, OnBattery=True, DaemonVersion="1.91")
    batteries = [Exported(f"{ROOT}/devices/{name}", NAME + ".Device", Type=dbus.UInt32(2), PowerSupply=True, IsPresent=True,
                          EnergyFull=50.0, Capacity=capacity, IconName="battery", NativePath=path, Model="Cell",
                          **values("discharging", 64, 9000))
                 for name, path, capacity in (("DisplayDevice", "", 0.0), ("battery_BAT0", "BAT0", 87.0))]
    name = dbus.service.BusName(NAME, bus)
    GLib.io_add_watch(sys.stdin.buffer.raw, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, command)
    print("ready", flush=True)
    GLib.MainLoop().run()
