"""The real Wi-Fi helper against a fake iwd on a private bus."""
import json
from pathlib import Path
import subprocess
import sys
import unittest

import dbus
from private_bus import PrivateBusTest

WIFI = Path(__file__).resolve().parents[1] / "shell/scripts/wifi.py"


class WifiHelperTests(PrivateBusTest):
    fake = "fake_iwd.py"

    def wifi(self, *args, password=None):
        done = subprocess.run([sys.executable, str(WIFI), *args], env=self.env, text=True, capture_output=True,
                              input=json.dumps(password) + "\n", timeout=20)
        return json.loads(done.stdout)

    def networks(self):
        return {network["name"]: network for network in self.wifi("list")["networks"]}

    def test_connections(self):
        found = self.networks()
        self.assertEqual(list(found), ["Home", "Neighbour", "Cafe", "<b>Bold</b>", "Office", "Forgotten password"])
        self.assertEqual([found[name]["known"] for name in ("Home", "Cafe")], [True, False])
        self.assertEqual(self.wifi("disconnect")["error"], "Not connected")
        self.assertTrue(self.wifi("connect", found["Home"]["path"])["ok"])
        path = found["Neighbour"]["path"]
        self.assertEqual(self.wifi("connect-new", path, password="wrong")["error"], "Connection failed — wrong password?")
        self.assertTrue(self.networks()["Home"]["connected"])
        self.assertTrue(self.wifi("connect-new", path, password="correct")["ok"])
        self.assertEqual(list(self.networks())[0], "Neighbour")
        self.assertTrue(self.wifi("disconnect")["ok"])
        self.assertIn("forget the network", self.wifi("connect", found["Forgotten password"]["path"])["error"])
        self.assertEqual(self.wifi("connect", "/net/connman/iwd/gone")["ok"], False)

    def test_hidden_network(self):
        self.assertEqual(self.wifi("connect-hidden", "Attic", password="correct")["error"], "Network not found")
        self.assertTrue(self.wifi("connect-hidden", "Cellar", password="correct")["ok"])
        self.assertTrue(self.networks()["Cellar"]["connected"])

    def test_forget(self):
        self.assertTrue(self.wifi("connect", self.networks()["Cafe"]["path"])["ok"])
        cafe, = [network for network in self.wifi("list")["saved"] if network["name"] == "Cafe"]
        self.assertTrue(self.wifi("forget", cafe["knownPath"])["ok"])
        self.assertFalse(self.networks()["Cafe"]["known"])

    def test_switch_off(self):
        self.assertTrue(self.wifi("power", "off")["ok"])
        self.assertFalse(self.wifi("list")["powered"])
        self.assertEqual(self.wifi("connect-hidden", "Cellar", password="correct")["error"], "Wi-Fi is off")
        # Not with the helper, which would also run rfkill.
        bus = dbus.bus.BusConnection(self.env["DBUS_SYSTEM_BUS_ADDRESS"])
        self.addCleanup(bus.close)
        bus.get_object("net.connman.iwd", "/net/connman/iwd/0/4", introspect=False).Set(
            "net.connman.iwd.Device", "Powered", dbus.Boolean(True, variant_level=1), dbus_interface=dbus.PROPERTIES_IFACE)

    def test_scan(self):
        self.assertTrue(self.wifi("scan")["ok"])
        self.assertTrue(self.wifi("list")["scanning"])
        self.assertTrue(self.wifi("scan")["ok"])


if __name__ == "__main__":
    unittest.main()
