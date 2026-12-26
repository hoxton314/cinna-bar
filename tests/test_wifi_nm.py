"""The Wi-Fi helper against a fake NetworkManager on a private bus."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import dbus
from private_bus import PrivateBusTest

WIFI = Path(__file__).resolve().parents[1] / "shell/scripts/wifi.py"


class NetworkManagerTests(PrivateBusTest):
    fake = "fake_nm.py"

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.env = self.env | dict(XDG_RUNTIME_DIR=folder.name)

    def wifi(self, *args, password=None):
        done = subprocess.run([sys.executable, str(WIFI), *args], env=self.env, text=True, capture_output=True,
                              input=json.dumps(password) + "\n", timeout=20)
        self.assertEqual(done.stderr, "")
        return json.loads(done.stdout)

    def networks(self):
        return {network["name"]: network for network in self.wifi("list")["networks"]}

    def test_connections(self):
        found = self.networks()
        self.assertEqual(list(found), ["Home", "Forgotten password", "Neighbour", "Cafe", "<b>Bold</b>", "Office"])
        self.assertEqual([(found[name]["type"], found[name]["secure"], found[name]["strength"]) for name in found],
                         [("psk", True, 90), ("psk", True, 20), ("psk", True, 70), ("open", False, 60), ("sae", True, 50),
                          ("8021x", True, 40)])
        self.assertEqual(self.wifi("disconnect")["error"], "Not connected")
        self.assertTrue(self.wifi("connect", found["Home"]["path"])["ok"])
        self.assertTrue(self.networks()["Home"]["connected"])
        path = found["Neighbour"]["path"]
        self.assertEqual(self.wifi("connect-new", path, password="wrong")["error"], "Connection failed — wrong password?")
        self.assertEqual(self.wifi("connect-new", path, password="short")["error"], "Invalid password format")
        self.assertFalse(self.networks()["Neighbour"]["known"], "a profile that does not work is gone")
        self.assertTrue(self.wifi("connect-new", path, password="correct")["ok"])
        self.assertTrue(self.wifi("connect", found["Cafe"]["path"])["ok"])
        self.assertEqual(list(self.networks())[0], "Cafe")
        self.assertIn("forget the network", self.wifi("connect", found["Forgotten password"]["path"])["error"])
        self.assertIn("not supported", self.wifi("connect-new", found["Office"]["path"], password="x")["error"])
        for name in ("Neighbour", "Cafe"):
            self.assertTrue(self.wifi("forget", self.networks()[name]["knownPath"])["ok"])
        self.assertEqual([network["name"] for network in self.wifi("list")["saved"]], ["Forgotten password", "Home"])

    def test_hidden_network(self):
        self.assertEqual(self.wifi("connect-hidden", "Attic", password="correct")["error"], "Network not found")
        self.assertTrue(self.wifi("connect-hidden", "Cellar", password="correct")["ok"])
        saved = {network["name"]: network["knownPath"] for network in self.wifi("list")["saved"]}
        self.assertNotIn("Attic", saved)
        self.assertTrue(self.wifi("forget", saved["Cellar"])["ok"])

    def test_scan(self):
        self.assertTrue(self.wifi("scan")["ok"])
        self.assertTrue(self.wifi("list")["scanning"])
        while self.wifi("list")["scanning"]:
            pass
        self.assertTrue(self.wifi("scan")["ok"], "too soon, but no error")

    def test_switch_off(self):
        self.assertTrue(self.wifi("power", "off")["ok"])
        self.assertFalse(self.wifi("list")["powered"])
        self.assertEqual(self.wifi("connect-hidden", "Cellar", password="correct")["error"], "Wi-Fi is off")
        # Not with the helper, which would also run rfkill.
        bus = dbus.bus.BusConnection(self.env["DBUS_SYSTEM_BUS_ADDRESS"])
        self.addCleanup(bus.close)
        nm = "org.freedesktop.NetworkManager"
        bus.get_object(nm, "/org/freedesktop/NetworkManager", introspect=False).Set(
            nm, "WirelessEnabled", dbus.Boolean(True, variant_level=1), dbus_interface=dbus.PROPERTIES_IFACE)


if __name__ == "__main__":
    unittest.main()
