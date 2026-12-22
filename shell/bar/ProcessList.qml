pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."

Column {
    id: root
    spacing: 8
    property string sortBy: "cpu"
    property var pending: null
    onVisibleChanged: if (!visible) { pending = null; filter.clear(); }
    Row {
        spacing: 6
        Rectangle {
            width: 268; height: 26; radius: 6; color: Theme.pill
            PanelText { x: 8; height: 26; visible: !filter.text && !filter.activeFocus; text: "Filter by name or PID"; color: Theme.gray }
            TextInput {
                id: filter
                anchors.fill: parent
                leftPadding: 8; rightPadding: 8
                verticalAlignment: Text.AlignVCenter
                clip: true; color: Theme.bright; font.family: Theme.fontFamily; font.pixelSize: 13
            }
        }
        PopupButton { width: 82; label: "CPU ↓"; filled: root.sortBy === "cpu"; onClicked: root.sortBy = "cpu" }
        PopupButton { width: 82; label: "RAM ↓"; filled: root.sortBy === "ram"; onClicked: root.sortBy = "ram" }
    }
    ListView {
        id: list
        width: parent.width; height: 320; clip: true
        // Update rows in place. A plain array resets the list, and its scroll
        // position, on every sample.
        model: ScriptModel {
            objectProp: "key"
            values: {
                const query = filter.text.toLowerCase();
                const field = root.sortBy;
                return SystemStats.processes.filter(p => p.name.toLowerCase().includes(query)
                    || String(p.pid).includes(query)).sort((a,b) => b[field] - a[field]);
            }
        }
        delegate: Row {
            id: row
            required property var modelData
            height: 32
            PanelText { width: 67; height: 30; color: Theme.gray; text: row.modelData.pid }
            PanelText { width: 156; height: 30; text: row.modelData.name }
            PanelText { width: 70; height: 30; text: row.modelData.cpu + "%"; color: Theme.purple }
            PanelText { width: 86; height: 30; text: row.modelData.ram + "M"; color: Theme.yellow }
            PopupButton {
                visible: row.modelData.owned
                label: "End"
                width: 60
                tint: Theme.red
                onClicked: root.pending = row.modelData
            }
        }
    }
    PanelText { text: SystemStats.message || "CPU per logical core · RAM in MiB"; color: Theme.gray }
    Row {
        visible: !!root.pending
        spacing: 6
        PanelText { width: 254; height: 26; text: "End " + root.pending?.name + " (" + root.pending?.pid + ")?"; color: Theme.red }
        PopupButton { label: "Cancel"; onClicked: root.pending = null }
        PopupButton {
            label: "Confirm"
            tint: Theme.red
            filled: true
            onClicked: { SystemStats.terminate(root.pending); root.pending = null; }
        }
    }
}
