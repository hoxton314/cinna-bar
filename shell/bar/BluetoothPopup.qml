// The Bluetooth panel, opened from Bluetooth.qml:
//   - "My devices": paired devices; click to connect, hover for the buttons
//   - "Available": nearby unpaired devices found while scanning; click to pair,
//     which also trusts and connects them
//   - header: scan toggle + power switch; footer: bluetui for anything advanced
// BluetoothService pairs and connects. Discovery runs only while the panel is
// open (if we started it).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import ".." // Theme, BluetoothService

PanelPopup {
    id: popup
    implicitWidth: 504

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapter !== null && adapter.enabled
    readonly property bool scanning: powered && adapter.discovering
    property bool startedDiscovery: false
    Timer { id: discovery; interval: 20000; onTriggered: if (popup.startedDiscovery) popup.setScanning(false) }

    readonly property var sinks: visible ? Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream) : []
    AudioRoutes { id: available; opened: popup.visible; nodes: popup.sinks }
    PwObjectTracker { objects: popup.sinks }

    readonly property var allDevices: adapter ? adapter.devices.values : []
    readonly property var myDevices: {
        const ds = allDevices.filter(d => d.paired || d.bonded);
        // Connected first, then by name.
        return ds.sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name));
    }
    readonly property var nearbyDevices: {
        // Skip nameless devices (BlueZ falls back to the address as the name).
        return allDevices.filter(d => !d.paired && !d.bonded && d.deviceName !== ""
                                      && d.name.replace(/-/g, ":") !== d.address);
    }

    function deviceGlyph(icon) {
        if (icon.indexOf("headset") >= 0) return "\u{F02CE}";
        if (icon.indexOf("headphone") >= 0 || icon === "audio-card") return "\u{F02CB}";
        if (icon.indexOf("audio") >= 0) return "\u{F04C3}";
        if (icon.indexOf("mouse") >= 0) return "\u{F037D}";
        if (icon.indexOf("keyboard") >= 0) return "\u{F030C}";
        if (icon.indexOf("gaming") >= 0) return "\u{F0297}";
        if (icon.indexOf("phone") >= 0) return "\u{F011C}";
        if (icon.indexOf("computer") >= 0) return "\u{F0322}";
        if (icon.indexOf("video") >= 0 || icon.indexOf("display") >= 0) return "\u{F0379}";
        return "\u{F00AF}";
    }
    function statusText(d) {
        if (d.pairing) return "Pairing…";
        if (d.state === BluetoothDeviceState.Connecting) return "Connecting…";
        if (d.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…";
        if (d.connected) return "Connected" + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + "%" : "");
        if (d.paired || d.bonded) return "Paired";
        return "";
    }
    function activate(d) {
        if (d.connected || d.pairing || d.state === BluetoothDeviceState.Connecting) return;
        if (d.paired || d.bonded) BluetoothService.connect(d);
        else BluetoothService.pair(d);
    }
    function setScanning(on) {
        if (!adapter) return;
        adapter.discovering = on;
        startedDiscovery = on;
        discovery.running = on;
    }

    onVisibleChanged: {
        if (visible) {
            if (!BluetoothService.busy) BluetoothService.error = "";
            if (powered && !adapter.discovering) setScanning(true);
        } else {
            if (startedDiscovery && adapter && adapter.discovering) adapter.discovering = false;
            startedDiscovery = false;
        }
    }
    // Turning the adapter on while the popup is open starts a scan.
    onPoweredChanged: if (visible && powered && !adapter.discovering) setScanning(true)

    // One row per device; used by both sections.
    component DeviceRow: PanelRow {
        id: row
        required property var modelData
        readonly property var dev: modelData
        readonly property bool known: dev.paired || dev.bonded
        readonly property bool busy: dev.pairing
            || dev.state === BluetoothDeviceState.Connecting
            || dev.state === BluetoothDeviceState.Disconnecting
        readonly property var sink: popup.sinks.find(n => n.properties["api.bluez5.address"] === dev.address)
        readonly property var battery: BtBatteryService.devices.find(d => d.address === dev.address)
        readonly property bool playing: !!sink && Pipewire.defaultAudioSink === sink
        property bool renaming: false
        onVisibleChanged: if (!visible) renaming = false

        glyph: popup.deviceGlyph(dev.icon || "")
        tint: known ? Theme.foreground : Theme.gray
        title: renaming ? "" : dev.name
        status: renaming ? "" : popup.statusText(dev) + (battery?.detail ? " · " + battery.detail
                              : battery && !dev.batteryAvailable ? " · " + battery.percentage + "%" : "")
        statusColor: busy ? Theme.yellow : dev.connected ? Theme.green : Theme.gray
        detail: [sink?.properties["api.bluez5.profile"], sink?.properties["api.bluez5.codec"], playing ? "Active" : ""]
            .filter(Boolean).join(" · ")
        active: dev.connected
        ready: known && !busy && !renaming
        onClicked: if (!renaming) popup.activate(dev)

        PanelField {
            id: alias
            visible: row.renaming
            x: 38
            width: parent.width - 48
            anchors.verticalCenter: parent.verticalCenter
            function done() {
                row.renaming = false;
                popup.focusPanel();
            }
            onAccepted: {
                if (text.trim()) row.dev.name = text.trim();
                done();
            }
            Keys.onEscapePressed: done()
        }
        actions: [
            PopupButton {
                visible: !!row.sink && !row.playing && available.selectableIds.includes(row.sink.id)
                label: "Set active"
                onClicked: Pipewire.preferredDefaultAudioSink = row.sink
            },
            PopupButton {
                label: "Rename"
                onClicked: { row.renaming = true; alias.text = row.dev.name; alias.forceActiveFocus(); alias.selectAll(); }
            },
            ConfirmButton { onConfirmed: row.dev.forget() },
            PopupButton {
                visible: row.dev.connected
                label: "Disconnect"
                tint: Theme.orange
                onClicked: row.dev.disconnect()
            }
        ]
    }

    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 10

        PanelHeader {
            title: "Bluetooth"
            glyph: popup.powered ? "\u{F00AF}" : "\u{F00B2}"
            tint: popup.powered ? Theme.accent : Theme.gray
            ScanButton {
                visible: popup.powered
                scanning: popup.scanning
                onClicked: popup.setScanning(!scanning)
            }
            PopupSwitch {
                visible: popup.adapter !== null
                checked: popup.powered
                onToggled: popup.adapter.enabled = !popup.adapter.enabled
            }
        }

        PanelNotice {
            error: !!BluetoothService.error
            text: BluetoothService.error || (!BluetoothService.busy ? ""
                : (BluetoothService.pairing ? "Pairing " : "Connecting to ") + BluetoothService.name + "…")
            PopupButton {
                visible: BluetoothService.busy
                label: "Cancel"
                tint: Theme.gray
                onClicked: BluetoothService.cancel()
            }
        }
        BluetoothQuestion {
            onAnswered: value => {
                BluetoothService.answer(value);
                popup.focusPanel();
            }
        }

        PanelText {
            width: parent.width
            height: 48
            horizontalAlignment: Text.AlignHCenter
            visible: !popup.powered
            text: popup.adapter === null ? "No Bluetooth adapter found" : "Bluetooth is off"
            color: Theme.gray
        }

        Flickable {
            width: parent.width
            visible: popup.powered
            height: Math.min(contentHeight, 44 * 9)
            contentHeight: sections.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: sections
                width: parent.width
                spacing: 2

                PanelSection {
                    text: "My devices"
                    visible: popup.myDevices.length > 0
                }
                Repeater {
                    model: ScriptModel { values: popup.myDevices }
                    DeviceRow {}
                }
                Item { // gap between sections
                    width: 1
                    height: 6
                    visible: popup.myDevices.length > 0
                }
                PanelSection { text: popup.scanning ? "Available · searching…" : "Available" }
                Repeater {
                    model: ScriptModel { values: popup.nearbyDevices }
                    DeviceRow {}
                }
                PanelText {
                    width: parent.width
                    height: 36
                    horizontalAlignment: Text.AlignHCenter
                    visible: popup.nearbyDevices.length === 0
                    text: popup.scanning ? "Looking for devices…" : "Click \u{F0450} to search for devices"
                    color: Theme.gray
                }
            }
        }

        PanelFooter {
            visible: Config.has(Config.program("bluetooth"))
            label: "\u{F0493}  Advanced (" + Config.label("bluetooth") + ")…"
            onClicked: {
                popup.visible = false;
                Config.open("bluetooth");
            }
        }
    }
}
