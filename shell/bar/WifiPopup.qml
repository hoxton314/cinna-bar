// Wi-Fi dropdown anchored under the bar's network icon (opened from
// Network.qml). Lists nearby networks from iwd via WifiService:
//   - click a saved/open network to connect, a secured one to enter its password
//   - hover a row for Disconnect / Forget
//   - header: rescan + Wi-Fi power switch; footer: hidden network
// Esc or clicking outside closes it.
import QtQuick
import Quickshell
import ".." // Theme, WifiService

PopupWindow {
    id: popup

    property Item anchorItem: null

    // Password form state: null = list view, otherwise the target network
    // ({ name, hidden }) the form is collecting a password for.
    property var pwTarget: null
    readonly property string statusError: WifiService.error || WifiService.listError
    property bool showPw: false

    anchor.item: anchorItem
    anchor.rect.x: anchorItem ? anchorItem.width / 2 : 0
    anchor.rect.y: anchorItem ? anchorItem.height + 10 : 0
    anchor.gravity: Edges.Bottom

    implicitWidth: 402
    implicitHeight: body.implicitHeight + 24
    visible: false
    color: "transparent"
    grabFocus: true

    readonly property var wifiLevels: ["\u{F092F}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"]
    function levelGlyph(s) {
        return wifiLevels[s >= 80 ? 4 : s >= 60 ? 3 : s >= 40 ? 2 : s >= 20 ? 1 : 0];
    }
    function levelColor(s) {
        return s >= 60 ? Theme.cyan : s >= 30 ? Theme.yellow : Theme.orange;
    }

    function openPasswordForm(name, hidden, path = "") {
        pwTarget = { name: name, hidden: hidden, path: path };
        showPw = false;
        ssidInput.text = "";
        pwInput.text = "";
        (hidden ? ssidInput : pwInput).forceActiveFocus();
    }
    function closePasswordForm() {
        pwTarget = null;
        pwInput.text = "";
        ssidInput.text = "";
        showPw = false;
        if (visible) keys.forceActiveFocus();
    }
    function submitPassword() {
        if (!pwTarget) return;
        const ssid = pwTarget.hidden ? ssidInput.text.trim() : pwTarget.name;
        if (ssid === "") return;
        if (pwTarget.hidden)
            WifiService.connectHidden(ssid, pwInput.text);
        else
            WifiService.connectNew(pwTarget.path, pwInput.text);
        closePasswordForm();
    }
    function activate(net) {
        if (WifiService.busy || net.connected) return;
        if (net.known || !net.secure) WifiService.connect(net);
        else if (net.type === "8021x") WifiService.error = "Enterprise (802.1X) networks need iwctl setup";
        else openPasswordForm(net.name, false, net.path);
    }

    function openNetwork(wifiOnly) {
        details.tab = wifiOnly ? "Wi-Fi" : ({"ethernet":"Ethernet","virtual":"VPN"})[SystemStats.network.state] || "Wi-Fi";
        PopupService.toggle(popup);
    }
    readonly property bool wifiActive: visible && details.tab === "Wi-Fi"
    onVisibleChanged: if (visible) keys.forceActiveFocus()
    onWifiActiveChanged: {
        if (wifiActive) {
            WifiService.owner = popup;
            keys.forceActiveFocus();
        } else {
            closePasswordForm();
            if (WifiService.owner === popup) WifiService.owner = null;
        }
    }

    // Shared bits -----------------------------------------------------------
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
    component Field: Rectangle {
        id: field
        property alias input: ti
        property string placeholder: ""
        implicitHeight: 34
        radius: 6
        color: Theme.pill
        border.width: 1
        border.color: ti.activeFocus ? Theme.accent : Theme.grayDark
        TextInput {
            id: ti
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 34
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.bright
            selectionColor: Theme.accent
            selectedTextColor: Theme.pillActiveText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 2
            clip: true
            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: field.placeholder
                visible: ti.text === "" && !ti.activeFocus
                color: Theme.gray
                font: ti.font
            }
        }
    }

    // Body ------------------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        color: Theme.background
        radius: Theme.radius
        border.width: 1
        border.color: Theme.grayDark

        // Key handler wraps the content so Esc from a focused field bubbles here.
        Item {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: {
                if (popup.pwTarget) popup.closePasswordForm();
                else popup.visible = false;
            }

            Column {
                id: body
                x: 12
                y: 12
                width: parent.width - 24
                spacing: 10

                NetworkDetails {
                    id: details
                    width: parent.width
                    opened: popup.visible
                    visible: !popup.pwTarget
                }
                Column {
                    width: parent.width
                    spacing: 10
                    visible: details.tab === "Wi-Fi"
                    // Header: title · rescan · power switch
                    Item {
                        width: parent.width
                        height: 28

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Glyph {
                                text: WifiService.powered ? "\u{F05A9}" : "\u{F05AA}"
                                color: WifiService.powered ? Theme.accent : Theme.gray
                            }
                            Text {
                                text: "Wi-Fi"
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

                            MouseArea { // rescan
                                id: rescan
                                visible: WifiService.powered
                                width: 24
                                height: 24
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (!WifiService.scanning) WifiService.scan()
                                Glyph {
                                    id: rescanGlyph
                                    anchors.centerIn: parent
                                    text: "\u{F0450}"
                                    color: WifiService.scanning ? Theme.accent
                                         : rescan.containsMouse ? Theme.bright : Theme.gray
                                    RotationAnimation on rotation {
                                        running: WifiService.scanning
                                        loops: Animation.Infinite
                                        from: 0
                                        to: 360
                                        duration: 900
                                        onRunningChanged: if (!running) rescanGlyph.rotation = 0
                                    }
                                }
                            }

                            PopupSwitch { // power switch
                                visible: WifiService.present
                                anchors.verticalCenter: parent.verticalCenter
                                checked: WifiService.powered
                                onToggled: WifiService.setPower(!WifiService.powered)
                            }
                        }
                    }

                    // Status line: in-flight action or last error
                    Rectangle {
                        width: parent.width
                        height: 28
                        radius: 6
                        visible: WifiService.busy && WifiService.busyText !== "" || popup.statusError !== ""
                        readonly property color tint: popup.statusError !== "" ? Theme.red : Theme.yellow
                        color: Qt.rgba(tint.r, tint.g, tint.b, 0.12)
                        Label {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            text: popup.statusError !== "" ? popup.statusError : WifiService.busyText
                            color: parent.tint
                        }
                    }

                    // Password form (replaces the list while open)
                    Column {
                        width: parent.width
                        spacing: 8
                        visible: popup.pwTarget !== null

                        Label {
                            width: parent.width
                            text: popup.pwTarget && !popup.pwTarget.hidden
                                  ? "Password for “" + popup.pwTarget.name + "”"
                                  : "Connect to a hidden network"
                            color: Theme.bright
                            font.pixelSize: Theme.fontSize - 2
                        }
                        Field {
                            id: ssidField
                            width: parent.width
                            visible: popup.pwTarget !== null && popup.pwTarget.hidden
                            placeholder: "Network name (SSID)"
                        }
                        Field {
                            id: pwField
                            width: parent.width
                            placeholder: popup.pwTarget && popup.pwTarget.hidden
                                         ? "Password (empty for open)" : "Password"

                            MouseArea { // show/hide password
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34
                                height: parent.height
                                cursorShape: Qt.PointingHandCursor
                                onClicked: popup.showPw = !popup.showPw
                                Glyph {
                                    anchors.centerIn: parent
                                    text: popup.showPw ? "\u{F0209}" : "\u{F0208}"
                                    color: Theme.gray
                                    font.pixelSize: Theme.fontSize - 2
                                }
                            }
                        }
                        Row {
                            anchors.right: parent.right
                            spacing: 8
                            PopupButton {
                                label: "Cancel"
                                tint: Theme.gray
                                onClicked: popup.closePasswordForm()
                            }
                            PopupButton {
                                label: "Connect"
                                filled: true
                                onClicked: popup.submitPassword()
                            }
                        }
                    }

                    // Off / empty states
                    Label {
                        width: parent.width
                        height: 48
                        horizontalAlignment: Text.AlignHCenter
                        visible: popup.pwTarget === null
                                 && (!WifiService.powered || (WifiService.loaded && WifiService.networks.length === 0))
                        text: !Config.has("net.connman.iwd") ? "Install iwd to manage Wi-Fi here"
                            : !WifiService.present ? "No Wi-Fi adapter found"
                            : !WifiService.powered ? "Wi-Fi is off"
                            : WifiService.scanning ? "Scanning…" : "No networks found"
                        color: Theme.gray
                    }

                    // Network list
                    Flickable {
                        id: flick
                        width: parent.width
                        visible: popup.pwTarget === null && WifiService.powered && WifiService.networks.length > 0
                        height: Math.min(list.implicitHeight, 44 * 8)
                        contentHeight: list.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: list
                            width: flick.width
                            spacing: 2

                            Repeater {
                                model: WifiService.networks

                                delegate: MouseArea {
                                    id: row
                                    required property var modelData
                                    readonly property var net: modelData

                                    width: list.width
                                    height: 42
                                    hoverEnabled: true
                                    cursorShape: net.connected ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: popup.activate(net)

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 6
                                        color: row.net.connected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                                             : row.containsMouse ? Theme.pill : "transparent"
                                    }

                                    Glyph { // signal
                                        id: sig
                                        x: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: popup.levelGlyph(row.net.strength)
                                        color: row.net.connected ? Theme.accent : popup.levelColor(row.net.strength)
                                    }

                                    Column {
                                        anchors.left: sig.right
                                        anchors.leftMargin: 10
                                        anchors.right: parent.right
                                        // Only reserve room for the hover buttons while they show.
                                        anchors.rightMargin: actions.visible ? actions.width + 16 : 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        Row {
                                            width: parent.width
                                            spacing: 6
                                            Label {
                                                id: nameLabel
                                                width: Math.min(implicitWidth, parent.width - (lock.visible ? lock.width + 6 : 0))
                                                text: row.net.name
                                                color: row.net.connected ? Theme.bright : Theme.foreground
                                                font.pixelSize: Theme.fontSize - 2
                                                font.weight: row.net.connected ? Font.DemiBold : Font.Normal
                                            }
                                            Glyph {
                                                id: lock
                                                visible: row.net.secure
                                                text: "\u{F033E}"
                                                color: Theme.gray
                                                font.pixelSize: Theme.fontSize - 5
                                                anchors.verticalCenter: nameLabel.verticalCenter
                                            }
                                        }
                                        Label {
                                            width: parent.width
                                            visible: text !== ""
                                            text: row.net.connected ? "Connected"
                                                : row.net.known ? "Saved"
                                                : ""
                                            color: row.net.connected ? Theme.green : Theme.gray
                                            font.pixelSize: Theme.fontSize - 5
                                        }
                                    }

                                    Row {
                                        id: actions
                                        anchors.right: parent.right
                                        anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        visible: row.containsMouse && !WifiService.busy

                                        ConfirmButton {
                                            visible: row.net.known
                                            onConfirmed: WifiService.forget(row.net)
                                        }
                                        PopupButton {
                                            visible: row.net.connected
                                            label: "Disconnect"
                                            tint: Theme.orange
                                            onClicked: WifiService.disconnect()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Footer
                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.pill
                        visible: popup.pwTarget === null && WifiService.powered
                    }
                    MouseArea {
                        id: hidden
                        width: parent.width
                        height: 26
                        visible: popup.pwTarget === null && WifiService.powered
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popup.openPasswordForm("", true)
                        Label {
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            text: "\u{F0415}  Hidden network…"
                            color: hidden.containsMouse ? Theme.bright : Theme.gray
                        }
                    }
                    PopupButton {
                        visible: !popup.pwTarget && WifiService.saved.length > 0
                        label: saved.visible ? "Hide saved networks" : "Saved networks  ▾"
                        onClicked: saved.visible = !saved.visible
                    }
                    ListView {
                        id: saved
                        visible: false
                        width: parent.width; height: Math.min(120, count * 32); clip: true
                        model: WifiService.saved
                        delegate: Row {
                            required property var modelData
                            height: 32
                            PanelText { width: 270; height: 26; text: parent.modelData.name }
                            ConfirmButton { onConfirmed: WifiService.forget(parent.modelData) }
                        }
                    }
                }
            }
        }
    }

    // Field inputs, exposed for the helper functions above.
    property alias ssidInput: ssidField.input
    property alias pwInput: pwField.input

    Connections {
        target: pwField.input
        function onAccepted() { popup.submitPassword(); }
    }
    Connections {
        target: ssidField.input
        function onAccepted() { pwField.input.forceActiveFocus(); }
    }
    Binding {
        target: pwField.input
        property: "echoMode"
        value: popup.showPw ? TextInput.Normal : TextInput.Password
    }
    Binding {
        target: ssidField.input
        property: "echoMode"
        value: TextInput.Normal
    }
}
