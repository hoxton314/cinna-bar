pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    readonly property bool running: process.running
    property string error: ""
    signal connected()

    function start() {
        if (running) return;
        error = "";
        process.running = true;
    }
    function cancel() {
        process.running = false;
    }
    Process {
        id: process
        command: ["uv", "run", "--frozen", "--script", Quickshell.shellPath("scripts/agenda.py"), "oauth"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) return;
                try {
                    root.error = JSON.parse(text).error;
                    if (!root.error) root.connected();
                } catch (e) { root.error = "Unable to start Google sign-in"; }
            }
        }
        onExited: (code, status) => {
            if (code > 0 && code !== 15) root.error = "Unable to start Google sign-in";
        }
    }
}
