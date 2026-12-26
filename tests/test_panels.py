"""Panel state machines. No writes to the running desktop."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch, call

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "shell/scripts"))
import battery_state
import displays
import gaming
import network_info


class PanelTests(unittest.TestCase):
    @patch("gaming.run")
    def test_timed_quiet(self, run):
        state = {}
        run.return_value = ""
        self.assertTrue(gaming.update(state, "30", [], 100)["quiet"])
        run.return_value = gaming.MODE
        self.assertTrue(gaming.update(state, "status", [], 1899)["quiet"])
        self.assertFalse(gaming.update(state, "status", [], 1900)["quiet"])
        run.assert_called_with("makoctl", "mode", "-r", gaming.MODE)

    @patch("gaming.run")
    def test_game_restores_profile_and_keeps_manual_dnd(self, run):
        state = dict(manual=True, auto=True, boost=True)
        run.side_effect = [gaming.MODE, "balanced", "", gaming.MODE, "performance", ""]
        gaming.update(state, "status", ["game"], 100)
        self.assertEqual(state["previous"], "balanced")
        self.assertTrue(gaming.update(state, "status", [], 101)["quiet"])
        run.assert_called_with("powerprofilesctl", "set", "balanced")
        self.assertNotIn("previous", state)

    @patch("gaming.run")
    def test_user_override(self, run):
        state = dict(auto=True, previous="balanced")
        run.side_effect = [gaming.MODE, "", "power-saver", "", ""]
        gaming.update(state, "off", ["game"], 1)
        self.assertFalse(gaming.update(state, "status", ["game"], 2)["quiet"])
        gaming.update(state, "status", [], 3)
        self.assertNotIn("override", state)
        self.assertNotIn(call("powerprofilesctl", "set", "balanced"), run.call_args_list)

    @patch("gaming.run")
    def test_switched_outside_the_bar(self, run):
        state = dict(manual=True, until=500, applied=True, session="a")
        run.return_value = ""
        self.assertFalse(gaming.update(state, "status", [], 100, "a")["quiet"])
        self.assertEqual((state["manual"], state["until"]), (False, 0))
        run.return_value = gaming.MODE
        self.assertTrue(gaming.update(state, "status", [], 101, "a")["quiet"])
        run.assert_called_with("makoctl", "mode")
        # A mako that was started again forgot the mode, but nobody switched it off.
        run.return_value = ""
        self.assertTrue(gaming.update(state, "status", [], 102, "b")["quiet"])
        run.assert_called_with("makoctl", "mode", "-a", gaming.MODE)

    @patch("gaming.run")
    def test_switched_off_during_a_game(self, run):
        state = dict(manual=False, auto=True, applied=True, session="a")
        run.return_value = ""
        self.assertFalse(gaming.update(state, "status", ["game"], 100, "a")["quiet"])
        self.assertFalse(gaming.update(state, "status", ["game"], 101, "a")["quiet"])
        self.assertFalse(gaming.update(state, "status", [], 102, "a")["quiet"])
        self.assertTrue(gaming.update(state, "status", ["game"], 103, "a")["quiet"])

    @patch("gaming.run")
    def test_failed_action_keeps_the_rest(self, run):
        def installed(*args):
            if args[0] != "makoctl":
                raise OSError
            return ""
        run.side_effect = installed
        for action, text in (("hud", "HUD unavailable"), ("boost", "Power profile unavailable")):
            result = gaming.update({}, action, ["game"], 100)
            self.assertTrue(result["mako"])
            self.assertEqual(result["games"], ["game"])
            self.assertTrue(result["error"].startswith(text))

    def test_forget_layout(self):
        with tempfile.TemporaryDirectory() as d, patch.object(displays, "SAVED", Path(d)/"displays.json"), \
                patch.object(displays, "RUNTIME", Path(d)/"preview"), patch("displays.outputs", return_value=[]):
            displays.write(displays.SAVED, dict(work=[], games=[]))
            self.assertEqual(displays.main("forget", "work")["saved"], dict(games=[]))
            self.assertEqual(displays.main("forget", "work")["saved"], dict(games=[]))
            self.assertEqual(json.loads(displays.SAVED.read_text()), dict(games=[]))

    def test_monitors(self):
        off = dict(name="DP-1", enabled=False)
        on = dict(name="DP-2", enabled=True, mode="1920x1080@60", x=0, y=0, scale=1, transform=0)
        with self.assertRaises(ValueError):
            displays.commands([off])
        command = displays.commands([off, on])
        self.assertLess(command.index("DP-2"), command.index("DP-1"))
        with self.assertRaises(ValueError):
            displays.commands([dict(on, mode="invalid")])
        self.assertEqual(displays.connectors("Display 1\n I2C bus: /dev/i2c-7\n DRM connector: card1-DP-2"),
                         {"DP-2": "7"})

    @patch("gaming.run")
    def test_without_mako(self, run):
        def installed(*args):
            if args[0] == "makoctl":
                raise OSError
            return "balanced"
        run.side_effect = installed
        state = dict(boost=True)
        for action in ("status", "toggle"):
            result = gaming.update(state, action, ["game"], 100)
            self.assertFalse(result["mako"] or result["quiet"])
        self.assertEqual(state, dict(boost=True, previous="balanced"))

    def test_backlight(self):
        with tempfile.TemporaryDirectory() as d, patch.object(displays, "BACKLIGHT", Path(d) / "class"), \
                patch.object(displays, "run") as run, patch("shutil.which", return_value=None):
            displays.BACKLIGHT.mkdir()
            for name, kind, parent, value in (("intel_backlight", "raw", "card1-eDP-1", 300), ("acpi_video0", "firmware", "0000:00:02.0", 10)):
                (Path(d) / parent / name).mkdir(parents=True)
                for file, content in (("type", kind), ("brightness", value), ("max_brightness", 1000)):
                    (Path(d) / parent / name / file).write_text(f"{content}\n")
                (Path(d) / parent / name / "device").symlink_to(Path(d) / parent)
                (displays.BACKLIGHT / name).symlink_to(Path(d) / parent / name)
            self.assertEqual(displays.backlights(["DP-1"]), {})
            self.assertEqual(displays.backlights(["eDP-1", "DP-1"]), {"eDP-1": dict(bus="backlight:acpi_video0", value=1, maximum=1000)})
            (displays.BACKLIGHT / "acpi_video0").unlink()
            self.assertEqual(displays.panels(["eDP-1"])["eDP-1"]["value"], 30)
            screens = [dict(name="eDP-1", enabled=True)]
            with patch.object(displays, "outputs", return_value=screens):
                self.assertEqual(displays.main("nudge", -5), {"value": 25})
                self.assertEqual(run.call_args.args[-4:], ("ssu", "backlight", "intel_backlight", "250"))
                self.assertEqual(displays.main("nudge", -50), {"value": 1})
                self.assertEqual(run.call_args.args[-1], "10", "never dark")
            for bad in ("backlight:../x", "x"):
                with self.assertRaises(ValueError):
                    displays.main("light", [bad, 50, 100])

    @patch("displays.apply")
    def test_rollback_token(self, apply):
        with tempfile.TemporaryDirectory() as d, patch.object(displays, "RUNTIME", Path(d)/"preview"):
            displays.write(displays.RUNTIME, dict(id="new", rows=["old"]))
            displays.main("revert", "previous")
            apply.assert_not_called()
            displays.main("revert", "new")
            apply.assert_called_once_with(["old"])
            self.assertFalse(displays.RUNTIME.exists())

    @patch("battery_state.subprocess.Popen")
    def test_thresholds(self, notify):
        tracker = battery_state.BatteryState()
        for value in (23, 20, 20, 18, 10, 9, 5, 5):
            tracker.enrich([dict(name="mouse", percentage=value)])
        self.assertEqual(notify.call_count, 3)

    @patch("battery_state.subprocess.Popen")
    def test_first_reading(self, notify):
        tracker = battery_state.BatteryState()
        tracker.enrich([dict(name="mouse", percentage=8), dict(name="pad", percentage=8, charging=True),
                        dict(name="keyboard", percentage=80), dict(name="pen", percentage=-1)])
        self.assertEqual([c.args[0][4] for c in notify.call_args_list], ["mouse"])
        tracker.enrich([dict(name="mouse", percentage=8)])
        self.assertEqual(notify.call_count, 1)

    @patch("battery_state.subprocess.Popen")
    def test_wobbling_reading_alerts_once(self, notify):
        tracker = battery_state.BatteryState()
        for value in (22, 20, 21, 20, 22, 20, 19):
            tracker.enrich([dict(name="mouse", percentage=value)])
        self.assertEqual(notify.call_count, 1)
        for value in (60, 20):  # charged and drained again
            tracker.enrich([dict(name="mouse", percentage=value)])
        self.assertEqual(notify.call_count, 2)

    def test_channel(self):
        self.assertEqual([network_info.channel(f) for f in (2412, 2484, 5180, 5955)], [1, 14, 36, 1])


if __name__ == "__main__":
    unittest.main()
