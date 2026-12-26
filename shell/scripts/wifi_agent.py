"""One short-lived iwd agent per interactive connection, on the caller's bus."""
import json
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

SERVICE = "net.connman.iwd"
AGENT = SERVICE + ".Agent"
PATH = "/org/quickshell/WifiAgent"


class Agent(dbus.service.Object):
    def __init__(self, bus, owner, target, hidden, password):
        super().__init__(bus, PATH)
        self.owner = owner
        self.target = target
        self.hidden = hidden
        self.password = password

    @dbus.service.method(AGENT, in_signature="o", out_signature="s", sender_keyword="sender")
    def RequestPassphrase(self, network, sender=None):
        if sender != self.owner:
            raise dbus.exceptions.DBusException("Unexpected caller", name=SERVICE + ".Canceled")
        if self.hidden:
            # Hidden networks get an object path only after iwd discovers them.
            proxy = self.connection.get_object(self.owner, network, introspect=False)
            identity = dbus.Interface(proxy, dbus.PROPERTIES_IFACE).Get(
                SERVICE + ".Network", "Name", timeout=3)
        else:
            identity = network
        if identity != self.target or not self.password:
            raise dbus.exceptions.DBusException("Unexpected network", name=SERVICE + ".Canceled")
        return self.password

    @dbus.service.method(AGENT, in_signature="s", out_signature="")
    def Cancel(self, reason):
        self.password = ""

    @dbus.service.method(AGENT, in_signature="", out_signature="")
    def Release(self):
        self.password = ""


def connect(target, station=None):
    password = json.loads(sys.stdin.readline())
    # A connection of its own: the caller's has no main loop, and iwd has to reach the agent.
    bus = dbus.SystemBus(private=True, mainloop=DBusGMainLoop())
    owner = bus.get_name_owner(SERVICE)
    manager = dbus.Interface(bus.get_object(owner, "/net/connman/iwd", introspect=False),
                             SERVICE + ".AgentManager")
    agent = Agent(bus, owner, target, station is not None, password)
    loop = GLib.MainLoop()
    errors = []

    def failed(error):
        errors.append(error)
        loop.quit()

    manager.RegisterAgent(dbus.ObjectPath(PATH), timeout=5)
    try:
        proxy = bus.get_object(owner, station or target, introspect=False)
        options = dict(reply_handler=loop.quit, error_handler=failed, timeout=45)
        if station:
            dbus.Interface(proxy, SERVICE + ".Station").ConnectHiddenNetwork(target, **options)
        else:
            dbus.Interface(proxy, SERVICE + ".Network").Connect(**options)
        loop.run()
        if errors:
            raise errors[0]
    finally:
        agent.password = ""
        agent.remove_from_connection()
        manager.UnregisterAgent(dbus.ObjectPath(PATH), timeout=5)
    return {"ok": True}
