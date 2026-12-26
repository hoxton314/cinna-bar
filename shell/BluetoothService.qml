pragma Singleton

// Pairs and connects Bluetooth devices with scripts/bt_connect.py, which passes
// on the questions of the device (codes to compare, enter or type) and tells
// what went wrong. Everything else comes from Quickshell.Bluetooth.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string name: ""         // of the device in the works
    property bool pairing: false
    property var question: ({})      // { prompt, code, typed, digits }
    property string error: ""
    readonly property bool busy: job.running

    function pair(device) { start("pair", device); }
    function connect(device) { start("connect", device); }
    function start(action, device) {
        if (job.running) return;
        error = "";
        question = {};
        name = device.name;
        pairing = action === "pair";
        job.command = ["python3", Quickshell.shellPath("scripts/bt_connect.py"), action, device.dbusPath];
        job.running = true;
    }
    function answer(value) { if (job.running) job.write(JSON.stringify(value) + "\n"); }
    function cancel() { answer(false); }

    Process {
        id: job
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const message = JSON.parse(line);
                if ("ok" in message) root.error = message.error;
                else root.question = message.prompt ? message : ({});
            }
        }
        onExited: code => {
            root.question = {};
            if (code) root.error = "Bluetooth helper failed";
        }
    }
}
