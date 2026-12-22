// Bluetooth dropdown anchored under the bar's bluetooth icon (opened from
// Bluetooth.qml), the BlueZ twin of WifiPopup. Uses Quickshell.Bluetooth:
//   - "My devices": paired devices; click to connect, hover for Disconnect/Forget
//   - "Available": nearby unpaired devices found while scanning; click to pair
//     (then trust + connect)
//   - header: scan toggle + power switch; footer: bluetui for anything advanced
// Discovery runs only while the popup is open (if we started it). Esc or
// clicking outside closes it.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import ".." // Theme

PopupWindow {
    id: popup

    property Item anchorItem: null

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapter !== null && adapter.enabled
    readonly property bool scanning: powered && adapter.discovering
    property bool startedDiscovery: false
    // Address of a device we're pairing; trust + connect it once paired.
    property string pairTarget: ""

    property string feedback: ""
    property var pairingDevice: null
    readonly property var sinks: visible ? Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream) : []
    AudioRoutes { id: available; opened: popup.visible; nodes: popup.sinks }
    PwObjectTracker { objects: popup.sinks }
    Timer { id: discovery; interval: 20000; onTriggered: if (popup.startedDiscovery) popup.setScanning(false) }
    Timer {
        id: deadline
        interval: 25000
        onTriggered: {
            popup.pairTarget = "";
            if (popup.pairingDevice?.pairing) popup.pairingDevice.cancelPair();
            popup.feedback = "Pairing timed out · try again";
            popup.pairingDevice = null;
        }
    }
    Timer {
        id: settle
        interval: 500
        onTriggered: if (popup.pairTarget && !popup.pairingDevice?.paired && !popup.pairingDevice?.pairing) {
            deadline.stop();
            popup.feedback = "Pairing failed · check device";
            popup.pairTarget = "";
            popup.pairingDevice = null;
        }
    }
    Connections {
        target: popup.pairingDevice
        function onPairingChanged() { if (!popup.pairingDevice?.pairing) settle.restart(); }
        function onPairedChanged() {
            const d = popup.pairingDevice;
            if (d?.paired && popup.pairTarget === d.address) {
                deadline.stop();
                popup.feedback = "";
                popup.pairTarget = "";
                popup.pairingDevice = null;
                d.trusted = true;
                if (!d.connected) d.connect();
            }
        }
    }

    anchor.item: anchorItem
    anchor.rect.x: anchorItem ? anchorItem.width / 2 : 0
    anchor.rect.y: anchorItem ? anchorItem.height + 10 : 0
    anchor.gravity: Edges.Bottom

    implicitWidth: 500
    implicitHeight: body.implicitHeight + 24
    visible: false
    color: "transparent"
    grabFocus: true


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
        if (d.paired || d.bonded) {
            d.connect();
        } else {
            if (pairTarget) return;
            pairingDevice = d;
            feedback = "Pairing " + d.name + "…";
            deadline.restart();
            popup.pairTarget = d.address;
            d.pair();
        }
    }
    function setScanning(on) {
        if (!adapter) return;
        adapter.discovering = on;
        startedDiscovery = on;
        discovery.running = on;
    }

    onVisibleChanged: {
        if (visible) {
            keys.forceActiveFocus();
            if (powered && !adapter.discovering) setScanning(true);
        } else {
            if (startedDiscovery && adapter && adapter.discovering) adapter.discovering = false;
            startedDiscovery = false;
        }
    }
    // Turning the adapter on while the popup is open starts a scan.
    onPoweredChanged: if (visible && powered && !adapter.discovering) setScanning(true)

    component Glyph: Text {
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        verticalAlignment: Text.AlignVCenter
    }
    component Label: Text {
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 3
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    component SectionTitle: Text {
        color: Theme.gray
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 5
        font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase
        leftPadding: 4
    }

    // One row per device; used by both sections.
    component DeviceRow: MouseArea {
        id: row
        required property var modelData
        readonly property var dev: modelData
        readonly property bool known: dev.paired || dev.bonded
        readonly property bool busy: dev.pairing
            || dev.state === BluetoothDeviceState.Connecting
            || dev.state === BluetoothDeviceState.Disconnecting

        width: parent ? parent.width : 0
        height: sink || battery?.detail ? 66 : 48
        hoverEnabled: true
        cursorShape: dev.connected ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: popup.activate(dev)

        readonly property var sink: popup.sinks.find(n => n.properties["api.bluez5.address"] === dev.address)
        readonly property var battery: BtBatteryService.devices.find(d => d.address === dev.address)
        readonly property bool active: !!sink && Pipewire.defaultAudioSink === sink
        property bool renaming: false
        onVisibleChanged: if (!visible) renaming = false

        Rectangle {
            anchors.fill: parent
            radius: 6
            color: row.dev.connected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                 : row.containsMouse ? Theme.pill : "transparent"
        }

        Glyph {
            id: devIcon
            x: 10
            width: 22
            anchors.verticalCenter: parent.verticalCenter
            text: popup.deviceGlyph(row.dev.icon || "")
            color: row.dev.connected ? Theme.accent : row.known ? Theme.foreground : Theme.gray
        }

        Column {
            anchors.left: devIcon.right
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.rightMargin: actions.visible ? actions.width + 16 : 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            Label {
                width: parent.width
                visible: !row.renaming
                text: row.dev.name
                color: row.dev.connected ? Theme.bright : Theme.foreground
                font.pixelSize: Theme.fontSize - 2
                font.weight: row.dev.connected ? Font.DemiBold : Font.Normal
            }
            TextInput {
                id: aliasInput
                visible: row.renaming; width: parent.width; color: Theme.bright; clip: true
                onAccepted: { if (text.trim()) row.dev.name = text.trim(); row.renaming = false; }
                Keys.onEscapePressed: row.renaming = false
            }
            Label {
                width: parent.width
                visible: text !== ""
                text: popup.statusText(row.dev) + (row.battery?.detail ? " · " + row.battery.detail : row.battery && !row.dev.batteryAvailable ? " · " + row.battery.percentage + "%" : "")
            }
            Label {
                width: parent.width; visible: !!row.sink
                text: [row.sink?.properties["api.bluez5.profile"],row.sink?.properties["api.bluez5.codec"],row.active ? "Active" : ""].filter(Boolean).join(" · ")
                color: row.busy ? Theme.yellow : row.dev.connected ? Theme.green : Theme.gray
                font.pixelSize: Theme.fontSize - 5
            }
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            visible: row.containsMouse && row.known && !row.busy && !row.renaming

            PopupButton {
                visible: !!row.sink && !row.active && available.selectableIds.includes(row.sink.id)
                label: "Set active"
                onClicked: Pipewire.preferredDefaultAudioSink = row.sink
            }
            PopupButton {
                label: "Rename"
                onClicked: { row.renaming = true; aliasInput.text = row.dev.name; aliasInput.forceActiveFocus(); aliasInput.selectAll(); }
            }
            ConfirmButton { onConfirmed: row.dev.forget() }
            PopupButton {
                visible: row.dev.connected
                label: "Disconnect"
                tint: Theme.orange
                onClicked: row.dev.disconnect()
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
        radius: Theme.radius
        border.width: 1
        border.color: Theme.grayDark

        Item {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: popup.visible = false

            Column {
                id: body
                x: 12
                y: 12
                width: parent.width - 24
                spacing: 10

                // Header: title · scan · power switch
                Item {
                    width: parent.width
                    height: 28

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Glyph {
                            text: popup.powered ? "\u{F00AF}" : "\u{F00B2}"
                            color: popup.powered ? Theme.accent : Theme.gray
                        }
                        Text {
                            text: "Bluetooth"
                            color: Theme.bright
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSize - 1
                            font.weight: Font.DemiBold
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        MouseArea { // scan toggle
                            id: scanBtn
                            visible: popup.powered
                            width: 24
                            height: 24
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: popup.setScanning(!popup.scanning)
                            Glyph {
                                id: scanGlyph
                                anchors.centerIn: parent
                                text: "\u{F0450}"
                                color: popup.scanning ? Theme.accent
                                     : scanBtn.containsMouse ? Theme.bright : Theme.gray
                                RotationAnimation on rotation {
                                    running: popup.scanning
                                    loops: Animation.Infinite
                                    from: 0
                                    to: 360
                                    duration: 1200
                                    onRunningChanged: if (!running) scanGlyph.rotation = 0
                                }
                            }
                        }

                        PopupSwitch {
                            visible: popup.adapter !== null
                            anchors.verticalCenter: parent.verticalCenter
                            checked: popup.powered
                            onToggled: popup.adapter.enabled = !popup.adapter.enabled
                        }
                    }
                }

                Label { visible: !!popup.feedback; text: popup.feedback; width: parent.width; color: Theme.orange }
                Label {
                    width: parent.width
                    height: 48
                    horizontalAlignment: Text.AlignHCenter
                    visible: !popup.powered
                    text: popup.adapter === null ? "No Bluetooth adapter found" : "Bluetooth is off"
                    color: Theme.gray
                }

                Flickable {
                    id: flick
                    width: parent.width
                    visible: popup.powered
                    height: Math.min(sections.implicitHeight, 44 * 9)
                    contentHeight: sections.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: sections
                        width: flick.width
                        spacing: 2

                        SectionTitle {
                            text: "My devices"
                            visible: popup.myDevices.length > 0
                        }
                        Repeater {
                            model: popup.myDevices
                            delegate: DeviceRow {}
                        }

                        Item { // gap between sections
                            width: 1
                            height: 6
                            visible: popup.myDevices.length > 0
                        }

                        SectionTitle {
                            text: popup.scanning ? "Available · searching…" : "Available"
                        }
                        Repeater {
                            model: popup.nearbyDevices
                            delegate: DeviceRow {}
                        }
                        Label {
                            width: parent.width
                            height: 36
                            horizontalAlignment: Text.AlignHCenter
                            visible: popup.nearbyDevices.length === 0
                            text: popup.scanning ? "Looking for devices…" : "Click \u{F0450} to search for devices"
                            color: Theme.gray
                        }
                    }
                }

                // Footer
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.pill
                }
                MouseArea {
                    id: more
                    width: parent.width
                    height: 26
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        popup.visible = false;
                        Config.open("bluetooth");
                    }
                    Label {
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        text: "\u{F0493}  Advanced (" + Config.label("bluetooth") + ")…"
                        color: more.containsMouse ? Theme.bright : Theme.gray
                    }
                }
            }
        }
    }
}
