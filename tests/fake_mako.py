"""A mako stand-in for a private bus. Lines on stdin show and end notifications:

  show {"id": 1, "summary": "..."}     expire 1     dump
"""
import json
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

from private_bus import StrictObject

IFACE = "fr.emersion.Mako"
SERVICE = "org.freedesktop.Notifications"
shown = {}
calls = []


class Closing(dbus.service.Object):
    @dbus.service.signal(SERVICE, signature="uu")
    def NotificationClosed(self, number, reason):
        pass


class Mako(StrictObject):
    @dbus.service.method(IFACE, out_signature="aa{sv}")
    def ListNotifications(self):
        return [dbus.Dictionary(item, signature="sv") for item in reversed(shown.values())]

    @dbus.service.method(IFACE, in_signature="a{sv}")
    def DismissNotifications(self, options):
        calls.append(["dismiss", *sorted(options)])
        for number in list(shown) if options.get("all") else [options["id"]]:
            end(int(number), 2)

    @dbus.service.method(IFACE, in_signature="us")
    def InvokeAction(self, number, name):
        calls.append(["invoke", int(number), str(name)])

    @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass


def changed():
    mako.PropertiesChanged(IFACE, dbus.Dictionary({}, signature="sv"), ["Notifications"])


def end(number, reason):
    shown.pop(number, None)
    closing.NotificationClosed(dbus.UInt32(number), dbus.UInt32(reason))
    changed()


def command(stream, condition):
    word, _, rest = stream.readline().decode().strip().partition(" ")
    if word == "show":
        item = json.loads(rest)
        shown[item["id"]] = {"app-name": "App", "summary": "", "body": "", **item, "id": dbus.UInt32(item["id"]),
                             "urgency": dbus.Byte(item.get("urgency", 1)),
                             "actions": dbus.Dictionary(item.get("actions", {}), signature="ss")}
        changed()
    elif word == "expire":
        end(int(rest), 1)
    elif word == "dump":
        print(json.dumps(calls), flush=True)
    return True


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    mako = Mako(bus, "/fr/emersion/Mako")
    closing = Closing(bus, "/org/freedesktop/Notifications")
    name = dbus.service.BusName(SERVICE, bus)
    GLib.io_add_watch(sys.stdin.buffer.raw, GLib.PRIORITY_DEFAULT, GLib.IO_IN, command)
    print("ready", flush=True)
    GLib.MainLoop().run()
