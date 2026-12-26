"""AMD and Intel cards, from a copy of what the kernel shows in /sys."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / "shell/scripts"
sys.path.insert(0, str(SCRIPTS))
import gpus
import system_stats as stats


class CardTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for change in (patch.object(gpus, "DRM", self.root / "drm"), patch.object(gpus, "title", lambda vendor, folder: vendor)):
            change.start()
            self.addCleanup(change.stop)

    def write(self, folder, **files):
        for name, value in files.items():
            path = folder / name.replace("__", "/")
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"{value}\n")

    def card(self, name, vendor, **files):
        device = self.root / "pci" / f"0000:0{name[-1]}:00.0"
        self.write(device, vendor=vendor, power__control="auto", power__runtime_status="active", **files)
        (self.root / "drm" / name).mkdir(parents=True)
        (self.root / "drm" / name / "device").symlink_to(device)
        return device

    def test_amd(self):
        self.card("card1", gpus.AMD, mem_info_vram_total=512 * 1048576, mem_info_vram_used=128 * 1048576, gpu_busy_percent=3)
        self.card("card0", gpus.AMD, mem_info_vram_total=16 * 2**30, mem_info_vram_used=4 * 2**30, gpu_busy_percent=42,
                  hwmon__hwmon3__temp1_input=61000, hwmon__hwmon3__power1_average=151000000, hwmon__hwmon3__power1_cap=300000000,
                  hwmon__hwmon3__freq1_input=2400000000, hwmon__hwmon3__fan1_input=900, hwmon__hwmon3__fan1_max=3000)
        cards = gpus.find()
        self.assertEqual([card.pci for card in cards], ["0000:00:00.0", "0000:01:00.0"], "the larger one first")
        result = stats.summarize_gpu([card.read() for card in cards])
        self.assertEqual({key: result.get(key) for key in ("util", "temp", "mem", "watts", "limit", "clock", "fan", "memClock")},
                         dict(util=42, temp=61, mem="4/16G", watts=151, limit=300, clock=2400, fan=30, memClock=None))
        self.assertIn("128M / 512M", result["ttMem"])
        self.assertNotIn("index", result)

    def test_intel(self):
        for name, idle, clock in (("card0", "gt/gt0/rc6_residency_ms", "gt/gt0/rps_act_freq_mhz"),
                                  ("card1", "device/tile0/gt0/gtidle/idle_residency_ms", "device/tile0/gt0/freq0/act_freq")):
            self.card(name, gpus.INTEL, hwmon__hwmon1__name="i915_gt0", hwmon__hwmon1__energy1_input=7,
                      hwmon__hwmon2__name="i915", hwmon__hwmon2__energy1_input=1000000, hwmon__hwmon2__power1_max=0)
            folder = self.root / "drm" / name
            self.write(folder, **{idle.replace("/", "__"): 1000, clock.replace("/", "__"): 1300})
        cards = gpus.find()
        with patch("time.monotonic", return_value=10):
            self.assertEqual([card.read()["util"] for card in cards], [0, 0], "nothing to compare with yet")
        for card, path in zip(cards, ("gt/gt0/rc6_residency_ms", "device/tile0/gt0/gtidle/idle_residency_ms")):
            (card.folder / path).write_text("2500\n")  # asleep for 1.5 of 2 seconds
            (card.device / "hwmon/hwmon2/energy1_input").write_text("21000000\n")
        with patch("time.monotonic", return_value=12):
            for card in cards:
                row = card.read()
                self.assertEqual((row["util"], row["watts"], row["clock"], row["limit"], row["total"]), (25, 10, 1300, None, None))
                self.assertNotIn("mem", stats.summarize_gpu([row]))

    def test_sleep(self):
        """A card without a monitor is read less often, and not at all while it sleeps."""
        second = self.card("card1", gpus.AMD, gpu_busy_percent=0)
        self.card("card0", gpus.INTEL)
        self.write(self.root / "drm/card0", **{"card0-eDP-1__enabled": "enabled"})
        self.write(self.root / "drm/card1", **{"card1-DP-1__enabled": "disabled"})
        self.write(second, power__runtime_status="suspended")
        with patch.object(stats.nvml, "sleepers", return_value=[]), patch.object(stats, "nvidia", return_value=[]):
            worker = stats.Stats()
            self.assertEqual({card.vendor: (card.sleeps(), card.asleep()) for card in worker.cards},
                             {gpus.AMD: (True, True), gpus.INTEL: (False, False)})
            self.assertEqual(worker.tasks["gpu"][0], 30)
            self.assertEqual(worker.gpu(), {"asleep": True}, "Intel without any counter has nothing to show")

    def test_programs(self):
        process = self.root / "proc/77"
        self.write(process, comm="game")
        (process / "fd").mkdir()
        for number, target in ((3, "/dev/dri/renderD128"), (4, "/dev/dri/renderD128"), (5, "/dev/null"), (6, "/dev/dri/card1")):
            (process / "fd" / str(number)).symlink_to(target)
        line = "drm-pdev:\t0000:03:00.0\ndrm-client-id:\t{}\ndrm-memory-vram:\t{} KiB\ndrm-memory-gtt:\t9999999 KiB"
        self.write(process, fdinfo__3=line.format(1, 204800), fdinfo__4=line.format(1, 204800), fdinfo__6=line.format(2, 102400))
        real = Path
        with patch.object(gpus, "Path", lambda path: self.root / "proc" if path == "/proc" else real(path)):
            self.assertEqual(gpus.programs("0000:03:00.0"), {"game": 300})
            self.assertEqual(gpus.programs("0000:04:00.0"), {})


if __name__ == "__main__":
    unittest.main()
