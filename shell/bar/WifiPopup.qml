// The network panel, opened from the network icon (Network.qml). NetworkDetails
// shows every link. The Wi-Fi tab lists nearby networks from WifiService:
//   - click a saved/open network to connect, a secured one to enter its password
//   - hover a row for Disconnect / Forget
//   - header: rescan + Wi-Fi power switch; footer: hidden network
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".." // Theme, WifiService

PanelPopup {
    id: popup
    implicitWidth: 406

    // Password form state: null = list view, otherwise the target network
    // ({ name, hidden, path }) the form is collecting a password for.
    property var pwTarget: null
    readonly property string statusError: WifiService.error || WifiService.listError

    readonly property var wifiLevels: ["\u{F092F}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"]
    function levelGlyph(s) {
        return wifiLevels[s >= 80 ? 4 : s >= 60 ? 3 : s >= 40 ? 2 : s >= 20 ? 1 : 0];
    }
    function levelColor(s) {
        return s >= 60 ? Theme.cyan : s >= 30 ? Theme.yellow : Theme.orange;
    }

    function openPasswordForm(name, hidden, path = "") {
        pwTarget = { name: name, hidden: hidden, path: path };
        ssid.clear();
        password.clear();
        (hidden ? ssid : password).forceActiveFocus();
    }
    function closePasswordForm() {
        pwTarget = null;
        ssid.clear();
        password.clear();
        if (visible) focusPanel();
    }
    function submitPassword() {
        if (!pwTarget) return;
        const name = pwTarget.hidden ? ssid.text.trim() : pwTarget.name;
        if (name === "" || (!pwTarget.hidden && password.text === "")) return;
        if (pwTarget.hidden)
            WifiService.connectHidden(name, password.text);
        else
            WifiService.connectNew(pwTarget.path, password.text);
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
    onWifiActiveChanged: {
        if (wifiActive) {
            WifiService.owner = popup;
        } else {
            closePasswordForm();
            if (WifiService.owner === popup) WifiService.owner = null;
        }
    }

    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 10

        NetworkDetails {
            id: details
            width: parent.width
            opened: popup.visible
            visible: !popup.pwTarget
        }
        Column {
            id: wifi
            width: parent.width
            spacing: 10
            visible: details.tab === "Wi-Fi"
            readonly property bool listed: !popup.pwTarget && WifiService.powered

            PanelHeader {
                title: "Wi-Fi"
                glyph: WifiService.powered ? "\u{F05A9}" : "\u{F05AA}"
                tint: WifiService.powered ? Theme.accent : Theme.gray
                ScanButton {
                    visible: WifiService.powered
                    scanning: WifiService.scanning
                    onClicked: if (!scanning) WifiService.scan()
                }
                PopupSwitch {
                    visible: WifiService.present
                    checked: WifiService.powered
                    onToggled: WifiService.setPower(!WifiService.powered)
                }
            }
            PanelNotice {
                error: !!popup.statusError
                text: popup.statusError || (WifiService.busy ? WifiService.busyText : "")
            }

            // Password form, instead of the list
            Column {
                width: parent.width
                spacing: 8
                visible: !!popup.pwTarget
                Keys.onEscapePressed: popup.closePasswordForm()

                PanelText {
                    width: parent.width
                    text: popup.pwTarget && !popup.pwTarget.hidden ? "Password for “" + popup.pwTarget.name + "”"
                                                                   : "Connect to a hidden network"
                    color: Theme.bright
                }
                PanelField {
                    id: ssid
                    width: parent.width
                    visible: !!popup.pwTarget?.hidden
                    placeholder: "Network name (SSID)"
                    onAccepted: password.forceActiveFocus()
                }
                PanelField {
                    id: password
                    width: parent.width
                    secret: true
                    placeholder: popup.pwTarget?.hidden ? "Password (empty for open)" : "Password"
                    onAccepted: popup.submitPassword()
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    PopupButton { label: "Cancel"; tint: Theme.gray; onClicked: popup.closePasswordForm() }
                    PopupButton { label: "Connect"; filled: true; onClicked: popup.submitPassword() }
                }
            }

            // Off / empty states
            PanelText {
                width: parent.width
                height: 48
                horizontalAlignment: Text.AlignHCenter
                visible: !popup.pwTarget
                         && (!WifiService.powered || (WifiService.loaded && WifiService.networks.length === 0))
                text: !Config.has("net.connman.iwd") && !Config.has("org.freedesktop.NetworkManager") ? "Install iwd or NetworkManager for Wi-Fi"
                    : !WifiService.present ? "No Wi-Fi adapter found"
                    : !WifiService.powered ? "Wi-Fi is off"
                    : WifiService.scanning ? "Scanning…" : "No networks found"
                color: Theme.gray
            }

            Flickable {
                width: parent.width
                visible: wifi.listed && WifiService.networks.length > 0
                height: Math.min(contentHeight, 44 * 8)
                contentHeight: list.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: list
                    width: parent.width
                    spacing: 2
                    Repeater {
                        // Rows stay in place when only the signal changes.
                        model: ScriptModel { objectProp: "path"; values: WifiService.networks }
                        PanelRow {
                            id: row
                            required property var modelData
                            glyph: popup.levelGlyph(row.modelData.strength)
                            tint: popup.levelColor(row.modelData.strength)
                            title: row.modelData.name
                            badge: row.modelData.secure ? "\u{F033E}" : ""
                            status: row.modelData.connected ? "Connected" : row.modelData.known ? "Saved" : ""
                            statusColor: row.modelData.connected ? Theme.green : Theme.gray
                            active: row.modelData.connected
                            ready: !WifiService.busy
                            onClicked: popup.activate(row.modelData)
                            actions: [
                                ConfirmButton {
                                    visible: row.modelData.known
                                    onConfirmed: WifiService.forget(row.modelData)
                                },
                                PopupButton {
                                    visible: row.modelData.connected
                                    label: "Disconnect"
                                    tint: Theme.orange
                                    onClicked: WifiService.disconnect()
                                }
                            ]
                        }
                    }
                }
            }

            PanelFooter {
                visible: wifi.listed
                label: "\u{F0415}  Hidden network…"
                onClicked: popup.openPasswordForm("", true)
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
                    id: known
                    required property var modelData
                    height: 32
                    PanelText { width: 270; height: 26; text: known.modelData.name }
                    ConfirmButton { onConfirmed: WifiService.forget(known.modelData) }
                }
            }
        }
    }
}
