// Bluetooth status: off / on / connected. Left-click toggles BluetoothPopup.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import ".." // Theme

MouseArea {
    id: bt

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    implicitHeight: Theme.pillHeight
    implicitWidth: icon.implicitWidth

    onClicked: toggle()

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: adapter !== null
    readonly property bool enabled: adapter !== null && adapter.enabled
    readonly property int numConnected: {
        let n = 0;
        const ds = Bluetooth.devices.values;
        for (let i = 0; i < ds.length; i++)
            if (ds[i].connected) n++;
        return n;
    }

    function iconGlyph() {
        if (!enabled) return "\u{F00B2}";          // off
        if (numConnected > 0) return "\u{F00B1}";   // connected
        return "\u{F00AF}";                          // on
    }

    Text {
        id: icon
        anchors.centerIn: parent
        text: bt.iconGlyph()
        color: bt.enabled ? Theme.accent : Theme.gray
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
    }

    HoverTooltip {
        target: bt
        text: bt.enabled ? "Devices connected: " + bt.numConnected : "Bluetooth off"
        show: bt.containsMouse && !btPopup.visible
    }

    BluetoothPopup {
        id: btPopup
        anchorItem: bt
    }

    function toggle() { PopupService.toggle(btPopup); }
    Connections {
        target: PopupService
        function onRequested(screen, panel) {
            if (panel === "bluetooth" && screen === bt.QsWindow.window?.screen?.name) bt.toggle();
        }
    }
}
