"""A UDisks2 stand-in for a private bus, with a USB stick and an encrypted one.

Run with DBUS_SYSTEM_BUS_ADDRESS pointing at that bus. org.example.Test plugs
and unplugs the sticks and makes the next unmount fail.
"""
import os
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

from private_bus import StrictObject

NAME = "org.freedesktop.UDisks2"
ROOT = "/org/freedesktop/UDisks2"
B = ROOT + "/block_devices/"
D = ROOT + "/drives/"
objects = {}
exported = {}
state = dict(busy=False, delay=float(os.environ.get("FAKE_DELAY", "0")))
mount_dir = sys.argv[1]


def raw(value):
    return dbus.ByteArray(value.encode() + b"\0")


def block(device, size, drive="/", system=False, **extra):
    values = dict(Device=raw(device), Size=dbus.UInt64(size), Drive=dbus.ObjectPath(drive), HintSystem=system,
                  HintIgnore=False, IdUsage="", IdType="", IdLabel="", CryptoBackingDevice=dbus.ObjectPath("/"))
    return {NAME + ".Block": dbus.Dictionary(values | extra, signature="sv")}


def mounts(*paths):
    return {NAME + ".Filesystem": dbus.Dictionary(
        dict(MountPoints=dbus.Array([raw(p) for p in paths], signature="ay")), signature="sv")}


def drive(vendor, model, **extra):
    return {NAME + ".Drive": dbus.Dictionary(dict(Vendor=vendor, Model=model, ConnectionBus="usb", Removable=True,
            Ejectable=True, CanPowerOff=True, RotationRate=0,
            MediaCompatibility=dbus.Array([], signature="s")) | extra, signature="sv")}


def partition(table):
    return {NAME + ".Partition": dbus.Dictionary(dict(Table=dbus.ObjectPath(B + table)), signature="sv")}


FIXED = {
    D + "system": drive("", "System SSD", ConnectionBus="", Removable=False, Ejectable=False, CanPowerOff=False),
    B + "fake0": block("/dev/fake0", 2000 * 10**9, D + "system", True),
    B + "fake0p1": block("/dev/fake0p1", 1000 * 10**9, D + "system", True, IdUsage="filesystem", IdType="btrfs")
                   | mounts("/", "/home") | partition("fake0"),
    B + "fake0p2": block("/dev/fake0p2", 10**9, D + "system", True, IdUsage="filesystem", IdType="vfat",
                         HintIgnore=True) | mounts() | partition("fake0"),
    B + "loop0": block("/dev/loop0", 10**9, system=True, IdUsage="filesystem") | mounts("/snap/x")
                 | {NAME + ".Loop": dbus.Dictionary({}, signature="sv")},
}
STICK = {
    D + "stick": drive("SanDisk", "Ultra"),
    B + "fakeb": block("/dev/fakeb", 64 * 10**9, D + "stick"),
    B + "fakeb1": block("/dev/fakeb1", 64 * 10**9, D + "stick", IdUsage="filesystem", IdType="exfat", IdLabel="PHOTOS")
                  | mounts() | partition("fakeb"),
}
VAULT = {
    D + "vault": drive("Kingston", "Vault"),
    B + "fakec": block("/dev/fakec", 32 * 10**9, D + "vault"),
    B + "fakec1": block("/dev/fakec1", 32 * 10**9, D + "vault", IdUsage="crypto", IdType="crypto_LUKS")
                  | {NAME + ".Encrypted": dbus.Dictionary({}, signature="sv")} | partition("fakec"),
}
CLEAR = {B + "dm_2d0": block("/dev/dm-0", 32 * 10**9, IdUsage="filesystem", IdType="ext4", IdLabel="secret",
                             CryptoBackingDevice=dbus.ObjectPath(B + "fakec1")) | mounts(mount_dir)}


class Node(StrictObject):
    def later(self, action, ok):
        GLib.timeout_add(int(state["delay"] * 1000), lambda: (action(), ok()) and False)

    def remount(self, *paths):
        objects[self._object_path].update(mounts(*paths))
        self.PropertiesChanged(NAME + ".Filesystem", objects[self._object_path][NAME + ".Filesystem"], [])

    @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method(NAME + ".Filesystem", "a{sv}", "s", async_callbacks=("ok", "fail"))
    def Mount(self, options, ok, fail):
        self.later(lambda: self.remount(mount_dir), lambda: ok(mount_dir))

    @dbus.service.method(NAME + ".Filesystem", "a{sv}", "", async_callbacks=("ok", "fail"))
    def Unmount(self, options, ok, fail):
        if state.pop("busy", False):
            return fail(dbus.DBusException("target is busy", name=NAME + ".Error.DeviceBusy"))
        self.later(self.remount, ok)

    @dbus.service.method(NAME + ".Encrypted", "a{sv}", "")
    def Lock(self, options):
        assert not objects[B + "dm_2d0"][NAME + ".Filesystem"]["MountPoints"]
        remove(CLEAR)

    @dbus.service.method(NAME + ".Drive", "a{sv}", "")
    def PowerOff(self, options):
        stick = STICK if self._object_path == D + "stick" else VAULT
        assert not any(i.get(NAME + ".Filesystem", {}).get("MountPoints") for p, i in objects.items() if p in stick)
        remove(stick)


class Root(StrictObject):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return objects

    @dbus.service.signal("org.freedesktop.DBus.ObjectManager", signature="oa{sa{sv}}")
    def InterfacesAdded(self, path, interfaces):
        pass

    @dbus.service.signal("org.freedesktop.DBus.ObjectManager", signature="oas")
    def InterfacesRemoved(self, path, interfaces):
        pass

    @dbus.service.method("org.example.Test", "s")
    def Do(self, what):
        if what == "busy":
            state["busy"] = True
        else:
            verb, name = what.split()
            (add if verb == "plug" else remove)(dict(stick=STICK, vault=VAULT, clear=CLEAR)[name])


def add(group):
    for path, interfaces in group.items():
        objects[path] = dict(interfaces)
        exported[path] = Node(bus, path)
        root.InterfacesAdded(path, interfaces)


def remove(group):
    for path in group:
        if path in objects:
            root.InterfacesRemoved(path, list(objects.pop(path)))
            exported.pop(path).remove_from_connection()


DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
root = Root(bus, ROOT)
add(FIXED)
owned = dbus.service.BusName(NAME, bus)
print("ready", flush=True)
GLib.MainLoop().run()
