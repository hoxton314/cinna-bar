pragma Singleton

// Battery of 2.4 GHz peripherals read over their vendor HID protocols
// (scripts/hid-battery.py). One shared helper process regardless of monitor
// count; every per-monitor HidBattery reads these properties.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var devices: []
    property string valueText: ""
    property string tooltip: ""
    property string klass: "empty"

    Process {
        id: proc
        command: ["python3", Quickshell.shellPath("scripts/hid-battery.py")]
        running: true
        onExited: restartTimer.start()
        stdout: SplitParser {
            onRead: function (line) {
                try {
                    const d = JSON.parse(line);
                    root.devices = d.devices || [];
                    root.valueText = d.text || "";
                    root.tooltip = d.tooltip || "";
                    root.klass = d["class"] || "empty";
                } catch (e) {
                    // ignore malformed lines
                }
            }
        }
    }

    Timer {
        id: restartTimer
        interval: 5000
        repeat: false
        onTriggered: proc.running = true
    }
}
