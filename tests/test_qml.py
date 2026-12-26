"""The bar's QML, run by Quickshell without a display and away from the user's session."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

TESTS = Path(__file__).resolve().parent
SHELL = TESTS.parent / "shell"


class QmlTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        shutil.copytree(SHELL, self.folder / "shell")
        # It talks to the mice and keyboards themselves.
        (self.folder / "shell/scripts/hid-battery.py").write_text("")
        for name in ("run", "bin"):
            (self.folder / name).mkdir(mode=0o700)
        dirs = {f"XDG_{name}_HOME": str(self.folder / name.lower()) for name in ("CONFIG", "STATE", "CACHE", "DATA")}
        nowhere = "unix:path=" + str(self.folder / "no-bus")
        self.env = {key: value for key, value in os.environ.items()
                    if key not in ("DISPLAY", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE")}
        self.env |= dirs | dict(XDG_RUNTIME_DIR=str(self.folder / "run"), QT_QPA_PLATFORM="offscreen",
                                DBUS_SESSION_BUS_ADDRESS=nowhere, DBUS_SYSTEM_BUS_ADDRESS=nowhere,
                                PYTHONDONTWRITEBYTECODE="1", PATH=f"{self.folder}/bin:{os.environ['PATH']}")

    def quickshell(self, name):
        shutil.copy(TESTS / "qml" / name, self.folder / "shell")
        done = subprocess.run(["timeout", "10", "quickshell", "--no-color", "-p", self.folder / "shell" / name],
                              env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(done.returncode, 0, done.stdout)
        return done.stdout

    def test_singletons(self):
        """One missing from qmldir is "not defined" only when it is used."""
        listed = re.findall(r"^singleton (\w+) \1\.qml$", (SHELL / "qmldir").read_text(), re.M)
        marked = [path.stem for path in SHELL.glob("*.qml") if "pragma Singleton" in path.read_text()]
        self.assertEqual(sorted(listed), sorted(marked))

    def test_shortcuts(self):
        """`cinna-bar toggle` knows all the panels, and each has one place."""
        found = []
        for path in (SHELL / "bar").glob("*.qml"):
            text = path.read_text()
            for names in re.findall(r"PanelShortcut \{.*?names: \[(.*?)\]", text, re.S):
                found += re.findall(r'"([\w-]+)"', names)
                self.assertIn("import Quickshell\n", text, f"{path.name}, see PanelShortcut.qml")
        panels = re.search(r'^panels="(.*)"$', (TESTS.parent / "bin/cinna-bar").read_text(), re.M)[1]
        self.assertEqual(sorted(found), panels.split())

    def test_settings(self):
        log = self.folder / "opened"
        record = self.folder / "bin/record"
        record.write_text(f'#!/bin/sh\nprintf "%s\\n" "$@" > "{log}.new"; mv "{log}.new" "{log}"\n')
        record.chmod(0o755)
        self.quickshell("Settings.qml")
        deadline = time.monotonic() + 5
        while not log.exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertEqual(log.read_text().splitlines(), ["terminal", "record", "files", "/run/media/My stick"])

    def test_modules(self):
        output = self.quickshell("Modules.qml")
        problems = [line for line in output.splitlines()
                    if re.search(r"ERROR qml|Error: |Unable to assign|not initialized|non-existent|Binding loop", line)]
        self.assertEqual(problems, [], output)

    def spawn(self, *command):
        process = subprocess.Popen(command, env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        for cleanup in (process.wait, process.stdin.close, process.stdout.close, process.kill):
            self.addCleanup(cleanup)
        process.stdout.readline()
        return process

    def test_services(self):
        address = f"unix:path={self.folder}/bus"
        self.env |= dict(DBUS_SESSION_BUS_ADDRESS=address, DBUS_SYSTEM_BUS_ADDRESS=address)
        self.spawn("dbus-daemon", "--session", "--nofork", "--print-address", "--address=" + address)
        self.spawn(sys.executable, str(TESTS / "fake_upower.py"))
        self.spawn(sys.executable, str(TESTS / "fake_tray.py"), "a", "b", "c")
        (self.folder / "config/cinna-bar").mkdir(parents=True)
        (self.folder / "config/cinna-bar/config.json").write_text(
            '{"clock": {"time": "h:mm AP"}, "calendar": {"firstDay": "saturday", "reminder": 10}}')
        sent = self.folder / "sent"
        (self.folder / "bin/notify-send").write_text(f'#!/bin/sh\necho "$@" >> "{sent}"\n')
        (self.folder / "bin/notify-send").chmod(0o755)
        output = self.quickshell("Services.qml")
        self.assertNotRegex(output, r"ERROR qml|Error: ")
        deadline = time.monotonic() + 5
        while not sent.exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertEqual(sent.read_text(), "-a Calendar -- Tea 2:45 PM · in 10 min\n")
        saved = json.loads((self.folder / "state/cinna-bar/tray.json").read_text())
        self.assertEqual(saved, {"order": ["c", "a", "b"], "folded": ["c"]})

    def test_layout(self):
        done = subprocess.run(["/usr/lib/qt6/bin/qmltestrunner", "-input", TESTS / "qml"],
                              env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(done.returncode, 0, done.stdout)


if __name__ == "__main__":
    unittest.main()
