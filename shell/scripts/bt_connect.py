#!/usr/bin/env python3
"""Pair with and connect to one Bluetooth device.

  bt_connect.py pair|connect <device path>

Each question of the device is a JSON line on stdout, {"prompt", "code", "typed"}:
  confirm   does the device show this code? Answer true
  enter     answer the code as a string, "digits" is its largest length, 0 for any text
  type      type this code on the device, nothing to answer
An empty prompt takes the question back. false cancels everything, as does the
end of stdin. The last line is {"ok"}, with an "error" when that is false.
"""
import json
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

SERVICE = "org.bluez"
DEVICE = SERVICE + ".Device1"
MANAGER = SERVICE + ".AgentManager1"
AGENT = SERVICE + ".Agent1"
PATH = "/org/quickshell/BluetoothAgent"


class Rejected(dbus.DBusException):
    _dbus_error_name = SERVICE + ".Error.Rejected"


def emit(**values):
    print(json.dumps(values), flush=True)


class Agent(dbus.service.Object):
    """Answers BlueZ for one device, and only while this program runs."""

    def __init__(self, bus, owner, device):
        super().__init__(bus, PATH)
        self.owner = owner
        self.device = device
        self.pending = None

    def check(self, device, sender):
        if sender != self.owner or device != self.device:
            raise Rejected("Unexpected request")

    def ask(self, prompt, accept, reject, convert, **values):
        self.pending = accept, reject, convert
        emit(prompt=prompt, **values)

    def answer(self, value):
        if self.pending is None:
            return
        accept, reject, convert = self.pending
        self.pending = None
        emit(prompt="")
        try:
            accept(*convert(value))
        except (ValueError, OverflowError):
            reject(Rejected("Invalid answer"))

    def refuse(self):
        if self.pending is not None:
            self.pending[1](Rejected("Cancelled"))
            self.pending = None

    @dbus.service.method(AGENT, in_signature="o", out_signature="s", sender_keyword="sender",
                         async_callbacks=("accept", "reject"))
    def RequestPinCode(self, device, accept, reject, sender=None):
        self.check(device, sender)
        self.ask("enter", accept, reject, lambda value: [str(value)], digits=0)

    @dbus.service.method(AGENT, in_signature="o", out_signature="u", sender_keyword="sender",
                         async_callbacks=("accept", "reject"))
    def RequestPasskey(self, device, accept, reject, sender=None):
        self.check(device, sender)
        self.ask("enter", accept, reject, lambda value: [dbus.UInt32(int(value))], digits=6)

    @dbus.service.method(AGENT, in_signature="ou", out_signature="", sender_keyword="sender",
                         async_callbacks=("accept", "reject"))
    def RequestConfirmation(self, device, passkey, accept, reject, sender=None):
        self.check(device, sender)
        self.ask("confirm", accept, reject, lambda value: [], code=f"{passkey:06}")

    @dbus.service.method(AGENT, in_signature="os", out_signature="", sender_keyword="sender")
    def DisplayPinCode(self, device, pin, sender=None):
        self.check(device, sender)
        emit(prompt="type", code=pin, typed=0)

    @dbus.service.method(AGENT, in_signature="ouq", out_signature="", sender_keyword="sender")
    def DisplayPasskey(self, device, passkey, typed, sender=None):
        self.check(device, sender)
        emit(prompt="type", code=f"{passkey:06}", typed=typed)

    # The user picked this device, which is all these two ask about.
    @dbus.service.method(AGENT, in_signature="o", out_signature="", sender_keyword="sender")
    def RequestAuthorization(self, device, sender=None):
        self.check(device, sender)

    @dbus.service.method(AGENT, in_signature="os", out_signature="", sender_keyword="sender")
    def AuthorizeService(self, device, service, sender=None):
        self.check(device, sender)

    @dbus.service.method(AGENT, in_signature="", out_signature="")
    def Cancel(self):
        self.pending = None
        emit(prompt="")

    @dbus.service.method(AGENT, in_signature="", out_signature="")
    def Release(self):
        self.pending = None


MESSAGES = {
    "AuthenticationFailed": "Pairing failed · wrong code, or not in pairing mode",
    "AuthenticationRejected": "The device refused to pair",
    "AuthenticationTimeout": "Pairing timed out · try again",
    "ConnectionAttemptFailed": "Cannot reach the device · is it in pairing mode?",
    "NotReady": "Bluetooth is off",
    "InProgress": "Bluetooth is busy · try again",
    "Busy": "Bluetooth is busy · try again",
    "NotAvailable": "Nothing on this device to connect to",
    "ProfileUnavailable": "Nothing on this device to connect to",
    "UnknownObject": "Device is gone · search again",
    "DoesNotExist": "Device is gone · search again",
    "NoReply": "No answer from the device · try again",
    "ServiceUnknown": "Bluetooth service unavailable",
    "NameHasNoOwner": "Bluetooth service unavailable",
    "AccessDenied": "Permission denied",
}


def friendly(error, pairing):
    """By D-Bus name. A failed connection only says more in its message, which is a fixed word."""
    name = (getattr(error, "get_dbus_name", str)() or "").rpartition(".")[2]
    if name in MESSAGES:
        return MESSAGES[name]
    reason = error.get_dbus_message() if name == "Failed" else ""
    if reason.endswith("-key-missing"):
        return "The device forgot this computer · forget it and pair again"
    if reason.endswith("-adapter-not-powered"):
        return "Bluetooth is off"
    if reason.endswith("-concurrent-connection-limit"):
        return "Too many devices are connected"
    return "Pairing failed · try again" if pairing else "Could not connect · is it on and nearby?"


def run(action, path):
    DBusGMainLoop(set_as_default=True)
    loop = GLib.MainLoop()
    bus = dbus.SystemBus()
    owner = bus.get_name_owner(SERVICE)
    device = bus.get_object(owner, path, introspect=False)
    call = dbus.Interface(device, DEVICE)
    state = dict(pairing=action == "pair", cancelled=False, error=None)
    agent = Agent(bus, owner, path)

    def failed(error):
        if state["pairing"] and error.get_dbus_name() == SERVICE + ".Error.AlreadyExists":
            paired()
        elif error.get_dbus_name() == SERVICE + ".Error.AlreadyConnected":
            loop.quit()
        else:
            state["error"] = error
            loop.quit()

    def connect():
        call.Connect(reply_handler=loop.quit, error_handler=failed, timeout=45)

    def paired():
        state["pairing"] = False
        # Lets the device connect on its own from now on. Without it, it still works today.
        dbus.Interface(device, dbus.PROPERTIES_IFACE).Set(
            DEVICE, "Trusted", dbus.Boolean(True, variant_level=1), timeout=5,
            reply_handler=connect, error_handler=lambda error: connect())

    def cancel():
        state["cancelled"] = True
        agent.refuse()
        try:
            call.CancelPairing(timeout=5) if state["pairing"] else call.Disconnect(timeout=5)
        except dbus.DBusException:
            pass
        loop.quit()

    def command(stream, condition):
        line = stream.readline()
        value = json.loads(line) if line else False
        if value is False:
            cancel()
            return False
        agent.answer(value)
        return True

    GLib.io_add_watch(sys.stdin.buffer.raw, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, command)
    manager = dbus.Interface(bus.get_object(owner, "/org/bluez", introspect=False), MANAGER)
    manager.RegisterAgent(dbus.ObjectPath(PATH), "KeyboardDisplay", timeout=5)
    if state["pairing"]:
        # Long enough to find the code and type it. BlueZ has its own limit for each question.
        call.Pair(reply_handler=paired, error_handler=failed, timeout=120)
    else:
        connect()
    loop.run()
    if state["error"] and not state["cancelled"]:
        return dict(ok=False, error=friendly(state["error"], state["pairing"]))
    return dict(ok=not state["cancelled"], error="")


if __name__ == "__main__":
    try:
        result = run(*sys.argv[1:])
    except dbus.DBusException as error:
        result = dict(ok=False, error=friendly(error, sys.argv[1] == "pair"))
    emit(**result)
