pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var info: ({})
    property var pending: []
    property bool open: false
    function send(action) {
        if (job.running) {
            if (action !== "status" || !pending.length) pending.push(action);
            return;
        }
        job.command = ["python3", Quickshell.shellPath("scripts/gaming.py"), action];
        job.running = true;
    }
    Component.onCompleted: send("status")
    Connections {
        target: SystemStats
        function onGameChanged() { root.send("status"); }
    }
    IpcHandler {
        target: "quiet"
        function toggle(): void { root.send("toggle"); }
    }
    Timer {
        repeat: true
        running: root.open
        interval: 5000
        onTriggered: root.send("status")
    }
    Timer { // mako may start after the bar.
        repeat: true
        running: !root.info.mako && Config.has("makoctl")
        interval: 30000
        onTriggered: root.send("status")
    }
    Timer { // End of timed quiet mode. Wall clock, so it survives suspend.
        repeat: true
        running: !!root.info.until
        interval: 5000
        onTriggered: if (Date.now() / 1000 >= root.info.until) root.send("status")
    }
    Process {
        id: job
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.info = JSON.parse(text); }
                catch (e) { root.info = {error: "Could not read gaming settings"}; }
            }
        }
        onExited: if (root.pending.length) Qt.callLater(() => root.send(root.pending.shift()))
    }
}
