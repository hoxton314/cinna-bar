"""An iwd stand-in for a private bus, with a few networks and a hidden one, "Cellar".
The right password is always "correct".

Run with DBUS_SYSTEM_BUS_ADDRESS pointing at that bus. A line is printed once it is ready.
"""
import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

from private_bus import StrictObject

IWD = "net.connman.iwd"
STATION = "/net/connman/iwd/0/4"
agent = []


class Error(dbus.DBusException):
    def __init__(self, name):
        # The text is the user's language, or could be. Only the name counts.
        super().__init__("Operacja nie powiodła się", name=f"{IWD}.{name}")


class Station(StrictObject):
    values = {IWD + ".Device": dict(Name="wlan0", Mode="station", Powered=True, Adapter=dbus.ObjectPath("/a")),
              IWD + ".Station": dict(State="disconnected", Scanning=False)}

    @dbus.service.method(IWD + ".Station", out_signature="a(on)")
    def GetOrderedNetworks(self):
        return [(network.path, network.signal) for network in networks]

    @dbus.service.method(IWD + ".Station")
    def Scan(self):
        self.values[IWD + ".Station"]["Scanning"] = True
        GLib.timeout_add(1500, lambda: self.values[IWD + ".Station"].update(Scanning=False))

    @dbus.service.method(IWD + ".Station")
    def Disconnect(self):
        if not any(network.connected for network in networks):
            raise Error("NotConnected")
        connect(None)

    @dbus.service.method(IWD + ".Station", in_signature="s", async_callbacks=("accept", "reject"))
    def ConnectHiddenNetwork(self, name, accept, reject):
        if name != "Cellar":
            return reject(Error("NotFound"))
        networks.append(Network(str(name), "psk", -6000, False))
        networks[-1].Connect(accept, reject)

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ssv")
    def Set(self, interface, name, value):
        self.values[interface][name] = value


class Network(StrictObject):
    connected = False

    def __init__(self, name, kind, signal, known):
        self.path = f"{STATION}/{name.encode().hex()}_{kind}"
        self.name, self.kind, self.signal, self.known = name, kind, signal, known
        super().__init__(bus, self.path)
        Known(self)

    @property
    def values(self):
        values = dict(Name=self.name, Type=self.kind, Connected=self.connected)
        if self.known:
            values["KnownNetwork"] = dbus.ObjectPath(known_path(self))
        return {IWD + ".Network": values}

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values[interface][name]

    @dbus.service.method(IWD + ".Network", async_callbacks=("accept", "reject"))
    def Connect(self, accept, reject):
        def finish(password):
            if password != "correct":
                return reject(Error("Failed"))
            self.known = True
            connect(self)
            accept()
        if self.name == "Forgotten password":
            reject(Error("NoAgent"))
        elif self.known or self.kind == "open":
            finish("correct")
        else:
            dbus.Interface(bus.get_object(*agent, introspect=False), IWD + ".Agent").RequestPassphrase(
                dbus.ObjectPath(self.path), reply_handler=finish, error_handler=lambda e: reject(Error("Aborted")))


def known_path(network):
    return network.path.replace(STATION, "/known")


class Known(StrictObject):
    def __init__(self, network):
        super().__init__(bus, known_path(network))
        self.network = network

    @dbus.service.method(IWD + ".KnownNetwork")
    def Forget(self):
        self.network.known = self.network.connected = False


def connect(target):
    for network in networks:
        network.connected = network is target


class Manager(StrictObject):
    @dbus.service.method(IWD + ".AgentManager", in_signature="o", sender_keyword="sender")
    def RegisterAgent(self, path, sender=None):
        agent[:] = sender, path

    @dbus.service.method(IWD + ".AgentManager", in_signature="o")
    def UnregisterAgent(self, path):
        agent.clear()


class Root(StrictObject):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        found = {STATION: station.values} | {network.path: network.values for network in networks}
        found |= {network.values[IWD + ".Network"]["KnownNetwork"]: {IWD + ".KnownNetwork": dict(Name=network.name)}
                  for network in networks if network.known}
        return dbus.Dictionary({path: {interface: dbus.Dictionary(values, signature="sv")
                                       for interface, values in item.items()} for path, item in found.items()},
                               signature="oa{sa{sv}}")


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    station = Station(bus, STATION)
    networks = [Network("Home", "psk", -4500, True), Network("Neighbour", "psk", -6500, False),
                Network("Cafe", "open", -7000, False), Network("<b>Bold</b>", "psk", -7500, False),
                Network("Office", "8021x", -8000, False), Network("Forgotten password", "psk", -8800, True)]
    Manager(bus, "/net/connman/iwd")
    Root(bus, "/")
    name = dbus.service.BusName(IWD, bus)
    print("ready", flush=True)
    GLib.MainLoop().run()
