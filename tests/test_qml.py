"""The bar's QML, run by Quickshell without a display and away from the user's session."""
import os
from pathlib import Path
import re
import shutil
import subprocess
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

    def test_layout(self):
        done = subprocess.run(["/usr/lib/qt6/bin/qmltestrunner", "-input", TESTS / "qml/tst_layout.qml"],
                              env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(done.returncode, 0, done.stdout)


if __name__ == "__main__":
    unittest.main()
