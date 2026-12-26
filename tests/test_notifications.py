"""What the bar remembers of mako's notifications, with a fake mako on a private bus."""
import json
from pathlib import Path
import subprocess
import sys
import threading
import unittest

from private_bus import PrivateBusTest

SCRIPTS = Path(__file__).resolve().parents[1] / "shell/scripts"
WORKER = f"""
import json, sys
sys.path.insert(0, {str(SCRIPTS)!r})
import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
from notifications import Notifications
DBusGMainLoop(set_as_default=True)
notes = Notifications(dbus.SessionBus(), lambda **values: print(json.dumps(values), flush=True))
def command(stream, condition):
    notes.command(*stream.readline().decode().split())
    return True
GLib.io_add_watch(sys.stdin.buffer.raw, 0, GLib.IO_IN, command)
GLib.MainLoop().run()
"""


class NotificationTests(PrivateBusTest):
    fake = "fake_mako.py"

    def setUp(self):
        self.worker = subprocess.Popen([sys.executable, "-c", WORKER], env=self.env, text=True,
                                       stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        watchdog = threading.Timer(15, self.worker.kill)
        watchdog.start()
        for cleanup in (self.worker.wait, self.worker.stdin.close, self.worker.stdout.close, self.worker.kill, watchdog.cancel):
            self.addCleanup(cleanup)

    def send(self, process, line):
        process.stdin.write(line + "\n")
        process.stdin.flush()

    def until(self, **expected):
        """The first state with these values."""
        for line in self.worker.stdout:
            state = json.loads(line).get("notifications", {})
            if all(state.get(key) == value for key, value in expected.items()):
                return state
        self.fail(f"never {expected}")

    def test_life(self):
        self.until(open=0, missed=0)
        self.send(self.service, 'show {"id": 1, "summary": "One &amp; <b>only</b>", "actions": {"default": "Open"}}')
        self.until(open=1, missed=0)
        self.send(self.service, 'show {"id": 2, "summary": "Low", "urgency": 0}')
        self.send(self.service, 'show {"id": 3, "summary": "Three", "urgency": 2}')
        self.until(open=3)
        for number in (2, 3):
            self.send(self.service, f"expire {number}")
        self.until(open=1, missed=1)
        self.send(self.worker, "show")
        rows = self.until(missed=0)["rows"]
        self.assertEqual([(row["title"], row["open"], row["urgent"], row["action"]) for row in rows],
                         [("Three", False, True, False), ("Low", False, False, False), ("One & only", True, False, True)])
        # Replaced by the app: the same one, but newer.
        self.send(self.service, 'show {"id": 1, "summary": "Two", "actions": {"default": "Open"}}')
        while (state := self.until(open=1))["rows"][0]["title"] != "Two":
            pass
        self.assertEqual(len(state["rows"]), 3)
        self.send(self.worker, "invoke " + state["rows"][0]["key"])
        self.until(open=0)
        self.send(self.worker, "dismiss " + rows[0]["key"])
        while len(self.until(open=0)["rows"]) != 2:
            pass
        self.send(self.service, 'show {"id": 4}')
        self.until(open=1)
        self.send(self.worker, "clear")
        self.until(open=0, rows=[])
        # The worker does not wait for mako, so the last call may still be on its way.
        calls = []
        while len(calls) < 3 and self.worker.poll() is None:
            self.send(self.service, "dump")
            calls = json.loads(self.service.stdout.readline())
        self.assertEqual(calls, [["invoke", 1, "default"], ["dismiss", "id"], ["dismiss", "all"]])


if __name__ == "__main__":
    unittest.main()
