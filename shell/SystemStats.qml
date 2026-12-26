pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var cpu: ({})
    property var ram: ({})
    property var gpu: ({})
    property var network: ({})
    property bool game: false
    property bool caps: false     // Caps Lock
    property var camera: []       // programs that use one
    signal quietChanged() // mako's modes were switched, maybe not by the bar
    property var notifications: ({}) // { open, missed }, and the rows while the panel is open
    property string detail: ""
    property var hovered: null
    property var monitor: null
    property var processes: []
    property string message: ""
    property var history: ({cpu: [], ram: [], gpu: [], down: [], up: [], cpuTemp: [], gpuTemp: []})
    readonly property string request: monitor?.metric || hovered?.metric || "none"
    function record(key, value) {
        const now = Date.now();
        const temp = key.endsWith("Temp");
        const previous = history[key];
        if (temp && previous.length && now - previous[previous.length-1].time < 10000) return;
        const samples = previous.filter(point => now - point.time < (temp ? 21600000 : 60000));
        samples.push({ time: now, value: value });
        history = Object.assign({}, history, { [key]: samples });
    }
    function terminate(proc) {
        if (proc.owned && request === "processes" && worker.running)
            worker.write((proc.stuck ? "kill " : "terminate ") + proc.pid + " " + proc.start + "\n");
    }

    function notify(command) { if (worker.running) worker.write("notifications " + command + "\n"); }
    function refresh() { if (worker.running) worker.write("refresh\n"); }
    onRequestChanged: {
        detail = "";
        message = "";
        processes = [];
        if (worker.running) worker.write(request + "\n");
    }

    Process {
        id: worker
        command: ["python3", Quickshell.shellPath("scripts/system_stats.py")]
        stdinEnabled: true
        running: true
        onStarted: if (root.request !== "none") write(root.request + "\n")
        onExited: {
            root.cpu = root.ram = root.gpu = root.network = ({});
            root.game = root.caps = false;
            root.camera = [];
            root.notifications = ({});
            root.detail = "";
            restart.start();
        }
        stdout: SplitParser {
            onRead: line => {
                const update = JSON.parse(line);
                if (update.network?.dev) {
                    if (update.network.dev !== root.network.dev)
                        root.history = Object.assign({}, root.history, {down: [], up: []});
                    root.record("down", update.network.downRate);
                    root.record("up", update.network.upRate);
                }
                for (const key of ["cpu", "gpu"])
                    if (update[key]?.temp != null) root.record(key + "Temp", update[key].temp);
                for (const key of ["cpu", "ram", "gpu", "network", "game", "notifications", "caps", "camera"])
                    if (key in update) root[key] = update[key];
                for (const key of ["cpu", "ram", "gpu"])
                    if (update[key]?.util != null) root.record(key, update[key].util);
                if (update.processes && root.request === "processes") root.processes = update.processes;
                if (update.quiet) root.quietChanged();
                if (update.message) root.message = update.message;
                if (update.metric === root.request) root.detail = update.detail;
            }
        }
    }
    Timer {
        id: restart
        interval: 5000
        onTriggered: worker.running = true
    }
}
