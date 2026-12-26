"""A BlueZ stand-in for a private bus, with devices that pair in different ways.

Run with DBUS_SYSTEM_BUS_ADDRESS pointing at that bus. The name of a device says
how it behaves. A line is printed once it is ready.
"""
import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

from private_bus import StrictObject

NAME = "org.bluez"
DEVICE = NAME + ".Device1"
ADAPTER = NAME + ".Adapter1"
HCI = "/org/bluez/hci0"
PROPERTIES = dbus.PROPERTIES_IFACE
agents = {}


class Error(dbus.DBusException):
    def __init__(self, name, message=""):
        super().__init__(message, name=f"{NAME}.Error.{name}")


class Exported(StrictObject):
    def __init__(self, path, interface, **values):
        super().__init__(bus, path)
        self.path, self.interface, self.values = path, interface, values

    @dbus.service.method(PROPERTIES, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return dbus.Dictionary(self.values if interface == self.interface else {}, signature="sv")

    @dbus.service.method(PROPERTIES, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values[name]

    @dbus.service.method(PROPERTIES, in_signature="ssv", out_signature="")
    def Set(self, interface, name, value):
        self.update(**{name: value})

    @dbus.service.signal(PROPERTIES, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    def update(self, **values):
        self.values.update(values)
        self.PropertiesChanged(self.interface, dbus.Dictionary(values, signature="sv"), [])


class Adapter(Exported):
    @dbus.service.method(ADAPTER)
    def StartDiscovery(self):
        self.update(Discovering=True)

    @dbus.service.method(ADAPTER)
    def StopDiscovery(self):
        self.update(Discovering=False)

    @dbus.service.method(ADAPTER, in_signature="o")
    def RemoveDevice(self, path):
        devices[str(path)].update(Paired=False, Bonded=False, Connected=False, Trusted=False)


class Device(Exported):
    fail = None

    @dbus.service.method(DEVICE, sender_keyword="sender", async_callbacks=("accept", "reject"))
    def Pair(self, accept, reject, sender=None):
        self.fail = reject
        agent = dbus.Interface(bus.get_object(sender, agents[sender], introspect=False), NAME + ".Agent1")

        def done(*answer):
            if self.values["Name"] == "Old headset" and answer != ("1234",):
                return refused(None)
            self.update(Paired=True, Bonded=True)
            accept()

        def refused(error):
            if self.values["Name"] != "Slow":
                reject(Error("AuthenticationFailed", "Authentication Failed"))

        handlers = dict(reply_handler=done, error_handler=refused, timeout=20)
        name, path = self.values["Name"], dbus.ObjectPath(self.path)
        if name in ("Phone", "Slow"):
            agent.RequestConfirmation(path, dbus.UInt32(4321), **handlers)
        elif name == "Old headset":
            agent.RequestPinCode(path, **handlers)
        elif name == "Tablet":
            agent.RequestPasskey(path, reply_handler=lambda code: done() if code == 42 else refused(None),
                                 error_handler=refused, timeout=20)
        elif name == "Keyboard":
            def typed(count):
                agent.DisplayPasskey(path, dbus.UInt32(123456), dbus.UInt16(count), ignore_reply=True)
                GLib.timeout_add(KEY, *((done,) if count == 6 else (typed, count + 1)))
                return False
            typed(0)
        elif name == "Thief":  # asks about another device
            agent.RequestConfirmation(dbus.ObjectPath(HCI + "/dev_other"), dbus.UInt32(1), **handlers)
        else:
            agent.RequestAuthorization(path, **handlers)

    @dbus.service.method(DEVICE)
    def CancelPairing(self):
        print("cancelled", flush=True)
        self.fail(Error("AuthenticationCanceled"))

    @dbus.service.method(DEVICE, async_callbacks=("accept", "reject"))
    def Connect(self, accept, reject):
        def finish():
            errors = {"Away": "br-connection-page-timeout", "Forgetful": "br-connection-key-missing"}
            if self.values["Name"] in errors:
                reject(Error("Failed", errors[self.values["Name"]]))
            else:
                self.update(Connected=True)
                accept()
        GLib.timeout_add(KEY, finish)

    @dbus.service.method(DEVICE)
    def Disconnect(self):
        self.update(Connected=False)


class Manager(StrictObject):
    @dbus.service.method(NAME + ".AgentManager1", in_signature="os", sender_keyword="sender")
    def RegisterAgent(self, path, capability, sender=None):
        assert capability == "KeyboardDisplay"
        agents[sender] = path


class Root(StrictObject):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return dbus.Dictionary({item.path: {item.interface: dbus.Dictionary(item.values, signature="sv")}
                                for item in [adapter, *devices.values()]}, signature="oa{sa{sv}}")


if __name__ == "__main__":
    import sys
    KEY = int(sys.argv[1]) if len(sys.argv) > 1 else 5  # ms for each key and connection
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    adapter = Adapter(HCI, ADAPTER, Address="00:00:00:00:00:01", Name="test", Alias="test", Powered=True,
                      PowerState="on", Discovering=False, Discoverable=False, Pairable=True,
                      DiscoverableTimeout=dbus.UInt32(0), PairableTimeout=dbus.UInt32(0))
    devices = {}
    for number, (name, icon, paired) in enumerate([
            ("Headphones", "audio-headphones", False), ("Phone", "phone", False), ("Keyboard", "input-keyboard", False),
            ("Old headset", "audio-headset", False), ("Tablet", "computer", False), ("Slow", "phone", False),
            ("Thief", "phone", False), ("Away", "input-mouse", True), ("Forgetful", "input-gaming", True)]):
        path = f"{HCI}/dev_00_00_00_00_01_{number:02}"
        devices[path] = Device(path, DEVICE, Address=path[-17:].replace("_", ":"), Name=name, Alias=name, Icon=icon,
                               Paired=paired, Bonded=paired, Connected=False, Trusted=False, Blocked=False,
                               WakeAllowed=False, LegacyPairing=False, Adapter=dbus.ObjectPath(HCI))
    Manager(bus, "/org/bluez")
    Root(bus, "/")
    name = dbus.service.BusName(NAME, bus)
    print("ready", flush=True)
    GLib.MainLoop().run()
