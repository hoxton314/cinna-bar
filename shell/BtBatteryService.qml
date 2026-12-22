pragma Singleton

// Single shared instance of the bluetooth-battery helper. The helper takes a
// single-instance AAP lock (only one client may talk to the AirPods at a time),
// so it MUST run exactly once regardless of how many monitors show the widget.
// Every per-monitor BtBattery reads these properties.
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
        command: ["python3", Quickshell.shellPath("scripts/bt-battery.py")]
        running: true
        // Self-heal if it exits (e.g. lost the single-instance lock once).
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
