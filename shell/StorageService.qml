pragma Singleton
// Drives and mounts from one UDisks2 worker, shared by the bar on every screen.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var drives: []
    property var usage: ({})   // root filesystem
    property string level: ""  // "", "warning" or "critical"
    property var busy: ({})    // drive or volume id -> what is happening
    property var notice: ({})
    property var panel: null   // the open StoragePopup, if any
    readonly property var removable: drives.filter(d => d.removable)

    function send(request) { if (worker.running) worker.write(JSON.stringify(request) + "\n"); }
    function act(action, id) { send({ action: action, id: id }); }
    function browse(path) { Config.open("files", path); }
    onPanelChanged: send({ open: panel !== null })

    // Decimal units, as printed on the drives and shown by file managers.
    function size(bytes) {
        const units = ["B", "kB", "MB", "GB", "TB", "PB"];
        let i = 0;
        for (; bytes >= 999.5 && i < units.length - 1; i++) bytes /= 1000;
        return (bytes < 9.95 && i > 1 ? bytes.toFixed(1).replace(".0", "") : Math.round(bytes)) + " " + units[i];
    }
    function title(volume) {
        if (volume.mounts[0] === "/") return "System";
        return volume.label || volume.mounts[0] || volume.device.replace("/dev/", "");
    }

    Process {
        id: worker
        command: ["python3", Quickshell.shellPath("scripts/storage.py")]
        stdinEnabled: true
        running: true
        onStarted: if (root.panel) root.send({ open: true })
        onExited: {
            root.drives = [];
            root.usage = root.busy = root.notice = ({});
            root.level = "";
            restart.start();
        }
        stdout: SplitParser {
            onRead: line => {
                const update = JSON.parse(line);
                root.drives = update.drives;
                root.usage = update.root;
                root.level = update.level;
                root.busy = update.busy;
                root.notice = update.notice;
            }
        }
    }
    Timer {
        id: restart
        interval: 5000
        onTriggered: worker.running = true
    }
}
