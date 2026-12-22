import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / "shell/scripts"
sys.path.insert(0, str(SCRIPTS))
import storage

BLOCKS = "/org/freedesktop/UDisks2/block_devices/"


class LevelTests(unittest.TestCase):
    def drive(self, percent, readonly=False, removable=False, failing=False):
        return dict(removable=removable, failing=failing,
                    volumes=[dict(usage=dict(percent=percent, readonly=readonly)), dict(usage={})])

    def test_level(self):
        for drives, expected in [([], ""), ([self.drive(89)], ""), ([self.drive(10), self.drive(90)], "warning"),
                                 ([self.drive(95)], "critical"), ([self.drive(100, readonly=True)], ""),
                                 ([self.drive(100, removable=True)], ""), ([self.drive(1, failing=True)], "critical")]:
            self.assertEqual(storage.level(drives), expected)

    def test_usage(self):
        self.assertEqual(storage.usage("/nonexistent"), {})
        self.assertEqual(storage.usage("/proc"), {})
        self.assertTrue(0 < storage.usage("/")["percent"] <= 100)


class WorkerTests(unittest.TestCase):
    """The real worker against a fake UDisks on a private bus."""

    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        address = f"unix:path={self.folder.name}/bus"
        self.env = os.environ | dict(DBUS_SYSTEM_BUS_ADDRESS=address, PYTHONDONTWRITEBYTECODE="1")
        self.spawn("dbus-daemon", "--session", "--nofork", "--print-address", "--address=" + address).stdout.readline()
        self.spawn(sys.executable, str(Path(__file__).with_name("fake_udisks.py")), self.folder.name).stdout.readline()
        self.worker = self.spawn(sys.executable, str(SCRIPTS / "storage.py"))
        self.state = {}
        self.wait(lambda s: s["drives"])

    def spawn(self, *command):
        process = subprocess.Popen(command, env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)

        def stop():
            process.kill()
            process.wait()
            process.stdin.close()
            process.stdout.close()
        self.addCleanup(stop)
        return process

    def wait(self, condition):
        end = time.monotonic() + 5
        while not (self.state and condition(self.state)):
            ready, _, _ = select.select([self.worker.stdout], [], [], max(0, end - time.monotonic()))
            self.assertTrue(ready, f"timeout, last state {self.state}")
            self.state = json.loads(self.worker.stdout.raw.readline())
        return self.state

    def do(self, what):
        subprocess.run(["dbus-send", "--bus=" + self.env["DBUS_SYSTEM_BUS_ADDRESS"], "--print-reply",
                        "--dest=org.freedesktop.UDisks2", "/org/freedesktop/UDisks2", "org.example.Test.Do",
                        "string:" + what], check=True, stdout=subprocess.DEVNULL)

    def send(self, **request):
        self.worker.stdin.write(json.dumps(request).encode() + b"\n")
        self.worker.stdin.flush()

    def drive(self, name):
        return next((d for d in self.state["drives"] if d["name"] == name), None)

    def test_system_drive(self):
        [drive] = self.state["drives"]
        self.assertEqual((drive["name"], drive["removable"], drive["ejectable"]), ("System SSD", False, False))
        [volume] = drive["volumes"]  # no loop device, no hidden partition, one row for both mounts
        self.assertEqual((volume["mounts"], volume["managed"]), (["/", "/home"], False))

    def test_stick(self):
        volume = BLOCKS + "fakeb1"
        self.do("plug stick")
        self.wait(lambda s: self.drive("SanDisk Ultra"))
        self.assertEqual(self.drive("SanDisk Ultra")["volumes"][0]["mounts"], [])
        self.send(action="mount", id=volume)
        self.wait(lambda s: self.drive("SanDisk Ultra")["volumes"][0]["usage"] and not s["busy"])
        self.do("busy")
        self.send(action="eject", id="fakeb")
        self.wait(lambda s: s["notice"].get("error"))
        self.assertIn("In use", self.state["notice"]["text"])
        self.assertTrue(self.drive("SanDisk Ultra")["volumes"][0]["mounts"])
        self.send(action="eject", id="fakeb")
        self.wait(lambda s: not self.drive("SanDisk Ultra"))
        self.assertEqual(self.state["notice"], dict(text="SanDisk Ultra can be unplugged", error=False))
        self.assertEqual(self.state["busy"], {})

    def test_encrypted(self):
        self.do("plug vault")
        self.wait(lambda s: self.drive("Kingston Vault"))
        self.assertTrue(self.drive("Kingston Vault")["volumes"][0]["locked"])
        self.do("plug clear")
        self.wait(lambda s: not self.drive("Kingston Vault")["volumes"][0]["locked"])
        [volume] = self.drive("Kingston Vault")["volumes"]
        self.assertEqual((volume["label"], volume["mounts"]), ("secret", [self.folder.name]))
        self.send(action="eject", id="fakec")
        self.wait(lambda s: not self.drive("Kingston Vault"))
        self.assertFalse(self.state["notice"]["error"])

    def test_system_volume_is_protected(self):
        self.send(action="unmount", id=BLOCKS + "fake0p1")
        self.send(action="eject", id="fake0")
        self.do("plug stick")
        self.wait(lambda s: self.drive("SanDisk Ultra"))
        self.assertEqual((self.state["busy"], self.state["notice"]), ({}, {}))
        self.assertEqual(self.drive("System SSD")["volumes"][0]["mounts"], ["/", "/home"])

    def test_unplugged_without_eject(self):
        self.do("plug stick")
        self.wait(lambda s: self.drive("SanDisk Ultra"))
        self.do("unplug stick")
        self.wait(lambda s: not self.drive("SanDisk Ultra"))


if __name__ == "__main__":
    unittest.main()
