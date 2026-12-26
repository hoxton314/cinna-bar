"""The real pairing helper against a fake BlueZ on a private bus."""
import json
from pathlib import Path
import subprocess
import sys
import threading
import unittest

import dbus
from private_bus import PrivateBusTest

SCRIPTS = Path(__file__).resolve().parents[1] / "shell/scripts"
NAMES = ["Headphones", "Phone", "Keyboard", "Old headset", "Tablet", "Slow", "Thief", "Away", "Forgetful"]


class PairingTests(PrivateBusTest):
    fake = "fake_bluez.py"

    def helper(self, action, name, *answers):
        """The lines of the helper, which gets the next answer after each question."""
        path = f"/org/bluez/hci0/dev_00_00_00_00_01_{NAMES.index(name):02}" if name in NAMES else name
        process = subprocess.Popen([sys.executable, str(SCRIPTS / "bt_connect.py"), action, path], env=self.env,
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        answers, lines = list(answers), []
        watchdog = threading.Timer(15, process.kill)
        watchdog.start()
        self.addCleanup(watchdog.cancel)
        with process:
            for line in process.stdout:
                lines.append(json.loads(line))
                if lines[-1].get("prompt") in ("confirm", "enter") and answers:
                    answer = answers.pop(0)
                    if answer is None:
                        process.stdin.close()
                    else:
                        process.stdin.write(json.dumps(answer) + "\n")
                        process.stdin.flush()
        return lines

    def test_without_questions(self):
        self.assertEqual(self.helper("pair", "Headphones"), [dict(ok=True, error="")])
        bus = dbus.bus.BusConnection(self.env["DBUS_SYSTEM_BUS_ADDRESS"])
        self.addCleanup(bus.close)
        headphones = bus.get_object("org.bluez", "/org/bluez/hci0/dev_00_00_00_00_01_00", introspect=False)
        for state in ("Paired", "Trusted", "Connected"):
            self.assertTrue(headphones.Get("org.bluez.Device1", state, dbus_interface=dbus.PROPERTIES_IFACE), state)
        self.assertEqual(self.helper("connect", "Headphones"), [dict(ok=True, error="")])

    def test_compare_codes(self):
        lines = self.helper("pair", "Phone", True)
        self.assertEqual(lines[0], dict(prompt="confirm", code="004321"))
        self.assertTrue(lines[-1]["ok"])

    def test_type_on_the_keyboard(self):
        lines = self.helper("pair", "Keyboard")
        self.assertEqual([line["typed"] for line in lines[:-1]], [0, 1, 2, 3, 4, 5, 6])
        self.assertEqual({line["code"] for line in lines[:-1]}, {"123456"})
        self.assertTrue(lines[-1]["ok"])

    def test_enter_the_code(self):
        for name, digits, wrong, right in (("Old headset", 0, "0000", "1234"), ("Tablet", 6, "no number", "000042")):
            lines = self.helper("pair", name, wrong)
            self.assertEqual(lines[0], dict(prompt="enter", digits=digits))
            self.assertIn("wrong code", lines[-1]["error"])
            self.assertTrue(self.helper("pair", name, right)[-1]["ok"])

    def test_cancel(self):
        for answer in (False, None):  # the button, and a bar that was closed
            self.assertEqual(self.helper("pair", "Slow", answer)[-1], dict(ok=False, error=""))
            self.assertEqual(self.service.stdout.readline(), "cancelled\n")

    def test_other_device(self):
        lines = self.helper("pair", "Thief", True)
        self.assertEqual(len(lines), 1)
        self.assertFalse(lines[0]["ok"])

    def test_failed_connection(self):
        for name, text in (("Away", "is it on and nearby"), ("Forgetful", "pair again"),
                           ("/org/bluez/hci0/dev_gone", "search again")):
            line, = self.helper("connect", name)
            self.assertFalse(line["ok"])
            self.assertIn(text, line["error"])


if __name__ == "__main__":
    unittest.main()
