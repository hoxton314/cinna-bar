pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import ".."

PanelPopup {
    id: popup
    property var client: null
    onClientChanged: if (!client) visible = false
    onVisibleChanged: if (visible) Hyprland.refreshToplevels()
    function act(command) {
        visible = false;
        HyprActions.window(client, command);
    }
    panel: Column {
        width: popup.implicitWidth - 28
        spacing: 10
        PanelText { width: parent.width; text: popup.client?.title || "Window"; color: Theme.bright; font.bold: true }
        Row {
            spacing: 5
            PopupButton { label: "Focus"; onClicked: popup.act("focus") }
            PopupButton { label: "Float"; onClicked: popup.act("float") }
            // Hyprland pins floating windows only.
            PopupButton { visible: !!popup.client?.lastIpcObject?.floating; label: "Pin"; onClicked: popup.act("pin") }
            PopupButton { label: "Full"; onClicked: popup.act("fullscreen") }
            PopupButton { label: "Close"; tint: Theme.red; onClicked: popup.act("close") }
        }
        PanelText { text: "Move to workspace"; color: Theme.gray }
        Flow {
            width: parent.width
            spacing: 4
            Repeater {
                model: Array.from(new Set([1,2,3,4,5,6,7,8,9,10].concat(Hyprland.workspaces.values.map(w => w.id).filter(i => i > 0)))).sort((a, b) => a - b)
                PopupButton {
                    required property int modelData
                    width: 34; label: modelData; filled: popup.client?.workspace?.id === modelData
                    onClicked: popup.act(modelData)
                }
            }
        }
        PanelText { text: "Move to monitor"; color: Theme.gray }
        Flow {
            width: parent.width; spacing: 6
            Repeater {
                model: Hyprland.monitors.values
                PopupButton {
                    required property var modelData
                    label: modelData.name
                    filled: modelData === popup.client?.monitor
                    onClicked: if (modelData.activeWorkspace) popup.act(modelData.activeWorkspace.id)
                }
            }
        }
    }
}
