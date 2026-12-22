pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import ".."

Column {
    id: root
    spacing: 8
    required property bool opened
    property string tab: "Wi-Fi"
    property var snapshot: ({})
    property bool routes: false
    property string error: ""
    readonly property var links: snapshot.links || []
    readonly property var tabs: ["Ethernet","Wi-Fi","VPN"].filter(t =>
        t === "Wi-Fi" || links.some(l => l.kind === t) || (t === "VPN" && !!snapshot.tailscale))
    readonly property var current: links.filter(l => l.kind === tab)
    readonly property var net: SystemStats.network
    function request(action) {
        if (query.running) return;
        query.command = ["python3", Quickshell.shellPath("scripts/network_info.py")].concat(action ? [action] : []);
        query.running = true;
    }
    onOpenedChanged: if (opened) { error = ""; routes = false; request(""); }
    onTabChanged: routes = false
    Timer { interval: 6500; running: root.opened; repeat: true; onTriggered: root.request("") }
    Process {
        id: query
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.snapshot = JSON.parse(text);
                    if (root.snapshot.error) root.error = root.snapshot.error;
                    if (!root.tabs.includes(root.tab)) root.tab = "Wi-Fi";
                } catch (e) { root.error = "Unable to read links"; }
            }
        }
    }
    Row {
        spacing: 6
        Repeater {
            model: root.tabs
            PopupButton {
                required property string modelData
                width: (root.width + 6) / root.tabs.length - 6
                label: ({"Ethernet":"\u{F0200} ","Wi-Fi":"\u{F05A9} ","VPN":"\u{F0582} "})[modelData] + modelData
                filled: root.tab === modelData
                onClicked: root.tab = modelData
            }
        }
    }
    Row {
        visible: root.tab === "VPN" && !!root.snapshot.tailscale
        spacing: 8
        PanelText { width: 215; height: 26; text: "Tailscale · " + root.snapshot.tailscale }
        ConfirmButton {
            actionText: root.snapshot.tailscale === "Running" ? "Disconnect" : "Connect"
            enabled: !query.running
            onConfirmed: { root.error = ""; root.request(root.snapshot.tailscale === "Running" ? "down" : "up"); }
        }
    }
    PanelText { visible: !!root.error; text: root.error; color: Theme.orange; width: root.width }
    Flickable {
        width: root.width
        height: Math.min(contentHeight, root.tab === "Wi-Fi" ? 205 : 350)
        contentHeight: devices.implicitHeight
        clip: true
        Column {
            id: devices
            width: parent.width
            spacing: 8
            Repeater {
                model: root.current.filter(l => l.kind !== "Wi-Fi" || l.ips.length)
                Column {
                    id: device
                    required property var modelData
                    width: root.width
                    spacing: 5
                    PanelText {
                        width: parent.width
                        text: device.modelData.name + " · " + device.modelData.summary
                        color: Theme.bright; font.bold: true
                    }
                    Repeater {
                        model: device.modelData.ips
                        PopupButton {
                            required property string modelData
                            property bool copied: false
                            label: copied ? "Copied" : modelData + "  ⧉"
                            onClicked: { Quickshell.clipboardText = modelData; copied = true; }
                        }
                    }
                    PanelText { visible: !!device.modelData.gateway; text: "Gateway  " + device.modelData.gateway; width: root.width }
                    PanelText { visible: !!device.modelData.dns; text: "DNS  " + device.modelData.dns; width: root.width; wrapMode: Text.WrapAnywhere }
                    PanelText {
                        width: root.width
                        text: "Total  ↓ " + (device.modelData.rx/1073741824).toFixed(2) + " GiB   ↑ " + (device.modelData.tx/1073741824).toFixed(2) + " GiB"
                    }
                    PopupButton {
                        visible: device.modelData.routes.length > 0
                        label: root.routes ? "Hide routes" : "Routes  ▾"
                        onClicked: root.routes = !root.routes
                    }
                    PanelText {
                        visible: root.routes
                        width: root.width; wrapMode: Text.WrapAnywhere
                        text: device.modelData.routes.join("  ·  ")
                    }
                }
            }
        }
    }
    Column {
        visible: root.current.some(l => l.name === root.net.dev)
        width: root.width
        spacing: 4
        PanelText { text: "↓  " + (root.net.downRate / 1024).toFixed(1) + " KiB/s   ·   60s"; color: Theme.cyan }
        HistoryGraph { samples: SystemStats.history.down; tint: Theme.cyan; width: root.width; height: 35; maximum: Math.max(1,...samples.map(s=>s.value)) }
        PanelText { text: "↑  " + (root.net.upRate / 1024).toFixed(1) + " KiB/s"; color: Theme.purple }
        HistoryGraph { samples: SystemStats.history.up; tint: Theme.purple; width: root.width; height: 35; maximum: Math.max(1,...samples.map(s=>s.value)) }
    }
}
