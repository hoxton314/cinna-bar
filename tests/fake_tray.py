"""Tray icons for a private bus, one for each name given. What is done to them is printed."""
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

ITEM = "org.kde.StatusNotifierItem"
WATCHER = "org.kde.StatusNotifierWatcher"


class Item(dbus.service.Object):
    def __init__(self, name, colour):
        # Every icon has a connection of its own, like the apps.
        self.bus = dbus.SessionBus(private=True)
        super().__init__(self.bus, "/StatusNotifierItem")
        self.name = name
        self.values = dict(Id=name, Title=name.title(), Category="ApplicationStatus", Status="Active", IconName="",
                           IconPixmap=dbus.Array([(16, 16, dbus.ByteArray(bytes((255, *colour)) * 256))], signature="(iiay)"),
                           ItemIsMenu=False, Menu=dbus.ObjectPath("/NoMenu"),
                           ToolTip=dbus.Struct(("", dbus.Array([], signature="(iiay)"), name.title(), "<b>All</b> is well"),
                                               signature="sa(iiay)ss"))
        self.bus.watch_name_owner(WATCHER, self.register)

    def register(self, owner):
        if owner:
            self.bus.get_object(owner, "/StatusNotifierWatcher", introspect=False).RegisterStatusNotifierItem(
                "/StatusNotifierItem", dbus_interface=WATCHER, reply_handler=lambda: None, error_handler=print)

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return dbus.Dictionary(self.values, signature="sv")

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values[name]

    @dbus.service.method(ITEM, in_signature="ii")
    def Activate(self, x, y):
        print(self.name, "activate", flush=True)

    @dbus.service.method(ITEM, in_signature="ii")
    def SecondaryActivate(self, x, y):
        print(self.name, "second", flush=True)

    @dbus.service.method(ITEM, in_signature="is")
    def Scroll(self, delta, orientation):
        print(self.name, "scroll", delta, orientation, flush=True)


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    colours = [(255, 90, 90), (90, 255, 90), (90, 160, 255), (255, 220, 90), (220, 90, 255)]
    items = [Item(name, colours[i % 5]) for i, name in enumerate(sys.argv[1:])]
    print("ready", flush=True)
    GLib.MainLoop().run()
