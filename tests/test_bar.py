import io
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / "shell/scripts"
sys.path.insert(0, str(SCRIPTS))
from processes import Processes
import nvml
import system_stats as stats
import wifi
import wifi_agent


class StatsTests(unittest.TestCase):
    def test_rates(self):
        old = ("eth0", 10, 100, 800)
        self.assertEqual(stats.rates(old, ("eth0", 12.5, 200, 820)), (40, 8))
        for sample in [("eth0", 10, 200, 900), ("wlan0", 12, 2000, 3000),
                       ("eth0", 12, 1, 2)]:
            self.assertEqual(stats.rates(old, sample), (0, 0))

    def test_routes(self):
        with patch.object(stats, "run", return_value='[{"dev":"wlan0","metric":600},'
                          '{"dev":"eno1","metric":10},{"dev":"old","flags":["linkdown"]}]'):
            self.assertEqual(stats.default_device(), "eno1")

    def test_missing_gpu(self):
        for text in ["NVIDIA-SMI has failed", "", "0,gpu,N/A,40,1,2",
                     "0,gpu,10,nan,1,2", "0,gpu,50,45,0,0"]:
            self.assertEqual(stats.parse_gpu(text), {})

    def test_two_cards(self):
        gpu = stats.parse_gpu("0, RTX 4090, 19, 56.27, 2048, 24576\n1, RTX 3050, 0, 40, 128, 6144")
        self.assertEqual((gpu["util"], gpu["temp"], gpu["mem"]), (19, 56, "2/24G"))
        self.assertIn("RTX 3050", gpu["ttUtil"])

    def test_gpu_source(self):
        row = ["0", "Example", "17", "40", "100", "4000", "68.2", "300", "900", "2000", "N/A"]
        with patch.object(stats, "run", return_value=", ".join(row)) as smi, \
                patch("shutil.which", return_value="/usr/bin/nvidia-smi"):
            with patch.object(nvml, "cards", return_value=[row]):
                direct = stats.gpu()
            smi.assert_not_called()
            with patch.object(nvml, "cards", side_effect=OSError("driver was updated")):
                self.assertEqual(stats.gpu(), direct)
            smi.assert_called_once()

    def test_process_identity(self):
        import os
        processes = Processes()
        rows = processes.snapshot()
        current = next(p for p in rows if p["pid"] == os.getpid())
        self.assertFalse(current["owned"])
        self.assertEqual(len({p["key"] for p in rows}), len(rows))
        with patch("signal.pidfd_send_signal") as send:
            self.assertFalse(processes.terminate(current["pid"], current["start"]))
            self.assertFalse(processes.terminate(2, "stale"))
            send.assert_not_called()

    def test_telemetry(self):
        gpu = stats.parse_gpu("0, Example, 17, 40, 100, 4000, 68.2, 300, 900, 2000, N/A")
        self.assertEqual((gpu["clock"], gpu["watts"]), (900, 68))
        self.assertNotIn("fan", gpu)

    def test_load(self):
        self.assertEqual(stats.usage({"cpu": (100, 80)}, {"cpu": (200, 130)}), {"cpu": 50})
        self.assertFalse(stats.usage({}, {"cpu": (100, 80)}))

    @patch.object(stats, "emit")
    @patch.object(stats, "top_memory", return_value="sample")
    def test_details_on_demand(self, top, emit):
        worker = stats.Stats()
        worker.tasks = {}
        worker.tick()
        top.assert_not_called()
        worker.command(io.BytesIO(b"ram\n"), None)
        worker.tick()
        top.assert_called_once()
        worker.command(io.BytesIO(b"none\n"), None)
        worker.tick()
        top.assert_called_once()


class WifiTests(unittest.TestCase):
    on = {"/dev": {"Device": {"Powered": True, "Mode": "station"}, "Station": {}}}
    off = {"/dev": {"Device": {"Powered": False, "Adapter": "/adapter"}}}

    @patch.object(wifi, "busctl")
    def test_no_scan_when_off(self, call):
        with patch.object(wifi, "objects", return_value=self.off):
            self.assertFalse(wifi.cmd_list()["powered"])
            self.assertTrue(wifi.cmd_scan()["ok"])
        call.assert_not_called()

    @patch.object(wifi, "busctl", side_effect=RuntimeError("No matching method"))
    def test_power_race(self, call):
        with patch.object(wifi, "objects", side_effect=[self.on, self.off]):
            self.assertTrue(wifi.cmd_scan()["ok"])
        with patch.object(wifi, "objects", return_value=self.on):
            with self.assertRaises(RuntimeError):
                wifi.cmd_scan()

    def test_passphrase_scope(self):
        agent = wifi_agent.Agent.__new__(wifi_agent.Agent)
        agent.owner, agent.target, agent.hidden, agent.password = ":1.1", "/test", False, "test"
        for path, owner in [("/test", ":1.2"), ("/another", ":1.1")]:
            with self.assertRaises(wifi_agent.dbus.DBusException):
                agent.RequestPassphrase(path, sender=owner)
        self.assertEqual(agent.RequestPassphrase("/test", sender=":1.1"), "test")
        agent.Cancel("closed")
        self.assertFalse(agent.password)
        self.assertNotIn("test", wifi.friendly("unknown error: test"))


if __name__ == "__main__":
    unittest.main()
