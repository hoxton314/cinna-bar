"""A bus of its own for the tests, instead of the system and session ones, with a stand-in for one service."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import dbus
import dbus.lowlevel
import dbus.service


class StrictObject(dbus.service.Object):
    """Refuses arguments of the wrong type, as real services do. dbus-python takes anything."""

    def _message_cb(self, connection, message):
        try:
            method = dbus.service._method_lookup(self, message.get_member(), message.get_interface())[0]
        except dbus.exceptions.UnknownMethodException:
            method = None
        wanted = getattr(method, "_dbus_in_signature", None) or ""
        if method is None or message.get_signature() == wanted:
            return super()._message_cb(connection, message)
        connection.send_message(dbus.lowlevel.ErrorMessage(
            message, "org.freedesktop.DBus.Error.UnknownMethod",
            f'{message.get_member()} takes "{wanted}", not "{message.get_signature()}"'))


class PrivateBusTest(unittest.TestCase):
    fake: str  # file name of the stand-in, which prints a line once it is ready

    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        address = f"unix:path={folder.name}/bus"
        cls.env = os.environ | dict(DBUS_SYSTEM_BUS_ADDRESS=address, DBUS_SESSION_BUS_ADDRESS=address,
                               PYTHONDONTWRITEBYTECODE="1")
        cls.start("dbus-daemon", "--session", "--nofork", "--print-address", "--address=" + address)
        cls.service = cls.start(sys.executable, str(Path(__file__).with_name(cls.fake)))

    @classmethod
    def start(cls, *command):
        process = subprocess.Popen(command, env=cls.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        cls.addClassCleanup(process.stdin.close)
        cls.addClassCleanup(process.wait)
        cls.addClassCleanup(process.stdout.close)
        cls.addClassCleanup(process.kill)
        process.stdout.readline()
        return process
