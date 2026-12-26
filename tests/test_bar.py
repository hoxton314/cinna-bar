import importlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import dbus

SCRIPTS = Path(__file__).resolve().parents[1] / "shell/scripts"
sys.path.insert(0, str(SCRIPTS))
from processes import Processes
import gpus
import nvml
import system_stats as stats
import wifi
import wifi_agent

app_icons = importlib.import_module("app-icons")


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
            self.assertEqual(stats.parse_gpu(text), [])

    def test_two_cards(self):
        gpu = stats.summarize_gpu(stats.parse_gpu("0, RTX 4090, 19, 56.27, 2048, 24576\n1, RTX 3050, 0, 40, 128, 6144"))
        self.assertEqual((gpu["util"], gpu["temp"], gpu["mem"]), (19, 56, "2/24G"))
        self.assertIn("RTX 3050", gpu["ttUtil"])

    def test_gpu_source(self):
        row = ["0", "Example", "17", "40", "100", "4000", "68.2", "300", "900", "2000", "N/A"]
        with patch.object(stats, "run", return_value=", ".join(row)) as smi, \
                patch("shutil.which", return_value="/usr/bin/nvidia-smi"):
            with patch.object(nvml, "cards", return_value=[row]):
                direct = stats.nvidia()
            smi.assert_not_called()
            with patch.object(nvml, "cards", side_effect=OSError("driver was updated")):
                self.assertEqual(stats.nvidia(), direct)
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
        gpu = stats.summarize_gpu(stats.parse_gpu("0, Example, 17, 40, 100, 4000, 68.2, 300, 900, 2000, N/A"))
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

    def test_sleeping_card(self):
        """A laptop's card is only read while something else keeps it awake."""
        with patch.object(nvml, "sleepers", return_value=["0000:01:00.0"]), patch.object(gpus, "find", return_value=[]):
            worker = stats.Stats()
        self.assertEqual(worker.tasks["gpu"][0], 30)
        with patch.object(stats, "nvidia", return_value=[dict(name="Card", util=1)]) as read, patch.object(nvml, "close") as close:
            with patch.object(nvml, "asleep", return_value=True):
                self.assertEqual(worker.gpu(), {"asleep": True})
            read.assert_not_called()
            with patch.object(nvml, "asleep", return_value=False):
                close.reset_mock()
                self.assertEqual(worker.gpu()["util"], 1)
                close.assert_called_once()
                worker.detail = "gpu"
                worker.gpu()
                close.assert_called_once()

    def test_sleepers(self):
        with tempfile.TemporaryDirectory() as d, patch.object(nvml, "PROC", Path(d) / "gpus"), \
                patch.object(nvml, "PCI", Path(d) / "pci"):
            for card, status in (("0000:01:00.0", "Enabled (fine-grained)"), ("0000:0A:00.0", "Disabled by default")):
                for folder in (nvml.PROC / card, nvml.PCI / card.lower() / "power"):
                    folder.mkdir(parents=True)
                (nvml.PROC / card / "power").write_text(f"Runtime D3 status:          {status}\nVideo Memory:  Active\n")
                (nvml.PCI / card.lower() / "power/runtime_status").write_text("suspended\n")
            self.assertEqual(nvml.sleepers(), ["0000:01:00.0"])
            self.assertTrue(nvml.asleep("0000:0A:00.0"))
            self.assertFalse(nvml.asleep("0000:99:00.0"))


class ProcessTests(unittest.TestCase):
    def test_kill_only_what_ignores_the_request(self):
        """A shell that does not listen is asked first, and can be killed when it had its time."""
        child = subprocess.Popen(["sh", "-c", "trap '' TERM; echo ready; while :; do sleep 0.05; done"], stdout=subprocess.PIPE)
        self.addCleanup(child.stdout.close)
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        child.stdout.readline()
        processes = Processes()

        def row():
            return next(row for row in processes.snapshot() if row["pid"] == child.pid)
        start = row()["start"]
        self.assertFalse(processes.terminate(child.pid, start, force=True), "not asked yet")
        self.assertTrue(processes.terminate(child.pid, start))
        self.assertFalse(row()["stuck"])
        self.assertFalse(processes.terminate(child.pid, start, force=True), "too soon")
        with patch("processes.PATIENCE", 0):
            self.assertTrue(row()["stuck"])
            self.assertTrue(processes.terminate(child.pid, start, force=True))
        self.assertEqual(child.wait(5), -9)


class FlagTests(unittest.TestCase):
    def test_camera(self):
        with tempfile.TemporaryDirectory() as d:
            cameras = stats.Cameras()
            cameras.COUNT = Path(d) / "refcnt"
            with patch.object(cameras, "search", return_value=["firefox"]) as search:
                self.assertEqual(cameras.read(), [])
                cameras.COUNT.write_text("0\n")
                self.assertEqual(cameras.read(), [])
                search.assert_not_called()
                cameras.COUNT.write_text("1\n")
                self.assertEqual((cameras.read(), cameras.read()), (["firefox"], ["firefox"]))
                search.assert_called_once()
                cameras.COUNT.write_text("0\n")
                self.assertEqual(cameras.read(), [])


class ToolTests(unittest.TestCase):
    def test_own_desktop_files_win(self):
        def write(folder, name, icon, extra=""):
            folder.mkdir(exist_ok=True)
            (folder / name).write_text(f"[Desktop Entry]\nName=App\nIcon={icon}\n{extra}")
        with tempfile.TemporaryDirectory() as d:
            own, system = Path(d) / "own", Path(d) / "system"
            write(own, "org.example.App.desktop", "mine")
            write(system, "org.example.App.desktop", "theirs", "StartupWMClass=App-Window")
            write(system, "other.desktop", "other", "StartupWMClass=org.example.app")
            icons = app_icons.scan([str(own), str(system)])
        self.assertEqual(icons["app"], "mine")
        self.assertNotIn("app-window", icons)
        self.assertEqual(icons["org.example.app"], "other")

    def test_terminal_path(self):
        def words(*args):
            command = ["sh", str(SCRIPTS / "terminal.sh"), *args, "printf", "%s|"]
            return subprocess.run(command, capture_output=True, text=True).stdout
        self.assertEqual(words("yazi --debug", "/run/media/me/My stick"), "yazi|--debug|/run/media/me/My stick|")
        self.assertEqual(words("btop", ""), "btop|")


class WifiTests(unittest.TestCase):
    on = {"/dev": {"Device": {"Powered": True, "Mode": "station"}, "Station": {}}}
    off = {"/dev": {"Device": {"Powered": False, "Adapter": "/adapter"}}}

    @patch.object(wifi, "call")
    def test_no_scan_when_off(self, call):
        with patch.object(wifi, "objects", return_value=self.off):
            self.assertFalse(wifi.cmd_list()["powered"])
            self.assertTrue(wifi.cmd_scan()["ok"])
        call.assert_not_called()

    @patch.object(wifi, "call", side_effect=dbus.DBusException("gone", name="org.freedesktop.DBus.Error.UnknownMethod"))
    def test_power_race(self, call):
        with patch.object(wifi, "objects", side_effect=[self.on, self.off]):
            self.assertTrue(wifi.cmd_scan()["ok"])
        with patch.object(wifi, "objects", return_value=self.on):
            with self.assertRaises(dbus.DBusException):
                wifi.cmd_scan()

    def test_messages(self):
        """By name, in any language, and never with the text of the error."""
        def error(name):
            return dbus.DBusException("Hasło secret", name=name)
        for name, connecting, text in [("net.connman.iwd.Failed", True, "Connection failed — wrong password?"),
                                       ("net.connman.iwd.Failed", False, "Wi-Fi operation failed"),
                                       ("net.connman.iwd.NoAgent", True, "Saved password is missing"),
                                       ("org.freedesktop.DBus.Error.ServiceUnknown", False, "Wi-Fi service unavailable"),
                                       ("com.example.Unknown", True, "Wi-Fi operation failed")]:
            self.assertTrue(wifi.friendly(error(name), connecting).startswith(text), name)
        self.assertNotIn("secret", wifi.friendly(ValueError("secret")))

    def test_passphrase_scope(self):
        agent = wifi_agent.Agent.__new__(wifi_agent.Agent)
        agent.owner, agent.target, agent.hidden, agent.password = ":1.1", "/test", False, "test"
        for path, owner in [("/test", ":1.2"), ("/another", ":1.1")]:
            with self.assertRaises(wifi_agent.dbus.DBusException):
                agent.RequestPassphrase(path, sender=owner)
        self.assertEqual(agent.RequestPassphrase("/test", sender=":1.1"), "test")
        agent.Cancel("closed")
        self.assertFalse(agent.password)


if __name__ == "__main__":
    unittest.main()
