pragma Singleton

// Wi-Fi network list + actions for the WifiPopup, driven by scripts/wifi.py
// (iwd or NetworkManager over D-Bus). Only polls while `active` (the popup is open), so it costs
// nothing the rest of the time; the bar icon itself reads SystemStats.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Set by the popup while it is visible.
    property var owner: null
    readonly property bool active: !!owner
    // Pause list refreshes (e.g. while the password form is open).
    readonly property bool paused: !!owner && owner.pwTarget !== null

    property bool present: true
    property bool powered: false
    property bool scanPending: false
    property bool scanning: false
    property string state: ""          // "connected", "disconnected" or on the way
    property var saved: []
    property var networks: []
    property bool loaded: false

    property bool busy: false          // an action is in flight
    property string busyText: ""       // e.g. "Connecting to Foo…"
    property string error: ""
    property string listError: ""

    property string _lastJson: ""
    readonly property string helper: Quickshell.shellPath("scripts/wifi.py")

    function refresh() {
        if (!listProc.running) listProc.running = true;
    }

    function scan() {
        if (!root.powered || root.busy || root.scanning) return;
        root.scanning = true;
        run(["scan"], "", "");
    }

    function connect(net) {
        run(["connect", net.path], "", "Connecting to " + net.name + "…");
    }
    function connectNew(path, passphrase) {
        run(["connect-new", path], passphrase, "Connecting…");
    }
    function connectHidden(ssid, passphrase) {
        run(["connect-hidden", ssid], passphrase, "Connecting to " + ssid + "…");
    }
    function disconnect() {
        run(["disconnect"], "", "Disconnecting…");
    }
    function forget(net) {
        run(["forget", net.knownPath], "", "Forgetting " + net.name + "…");
    }
    function setPower(on) {
        if (root.busy) return;
        root.scanPending = on;
        run(["power", on ? "on" : "off"], "", on ? "Turning Wi-Fi on…" : "");
    }

    function run(args, passphrase, label) {
        if (actionProc.running) return;
        root.error = "";
        root.busy = true;
        root.busyText = label;
        actionProc.command = ["python3", root.helper].concat(args);
        actionProc.input = passphrase;
        actionProc.running = true;
    }

    onActiveChanged: {
        if (active) {
            root.error = "";
            root.scanPending = true;
            refresh();
        }
    }

    Process {
        id: listProc
        command: ["python3", root.helper, "list"]
        stdout: StdioCollector {
            id: listOut
            onStreamFinished: {
                try {
                    const d = JSON.parse(listOut.text);
                    root.listError = d.ok ? "" : d.error;
                    if (!d.ok) { root.scanning = false; return; }
                    root.present = d.present;
                    if (JSON.stringify(root.saved) !== JSON.stringify(d.saved || [])) root.saved = d.saved || [];
                    root.powered = d.powered;
                    root.scanning = d.scanning || false;
                    root.state = d.state || "";
                    // Only swap the model when something changed, so the list
                    // (and its scroll position) doesn't rebuild every poll.
                    const j = JSON.stringify(d.networks || []);
                    if (j !== root._lastJson) {
                        root._lastJson = j;
                        root.networks = d.networks || [];
                    }
                    root.loaded = true;
                    // Scan once on open or when the station becomes ready.
                    if (!d.powered) root.scanPending = true;
                    else if (root.active && root.scanPending && !root.busy) {
                        root.scanPending = false;
                        root.scan();
                    }
                } catch (e) { root.listError = "Cannot read Wi-Fi status"; }
            }
        }
    }

    Process {
        id: actionProc
        property string input: ""
        stdinEnabled: true
        onStarted: {
            if (command[2] === "connect-new" || command[2] === "connect-hidden")
                write(JSON.stringify(input) + "\n");
            input = "";
        }
        stdout: StdioCollector {
            id: actOut
            onStreamFinished: {
                try {
                    const d = JSON.parse(actOut.text);
                    if (!d.ok) root.error = d.error || "Failed";
                } catch (e) {
                    root.error = "Failed";
                }
            }
        }
        onExited: {
            input = "";
            root.busy = false;
            root.busyText = "";
            root.refresh();
            SystemStats.refresh();
        }
    }

    // Poll fast while it is scanning, slower otherwise; only while visible.
    Timer {
        interval: root.scanning ? 700 : 3000
        running: root.active && !root.paused
        repeat: true
        onTriggered: root.refresh()
    }
}
