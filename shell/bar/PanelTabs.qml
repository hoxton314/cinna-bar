// Tabs across a panel. Entries are { key, label } with an optional tint.
import QtQuick
import Quickshell
import ".."

Row {
    id: tabs
    property var entries: []
    property var current
    signal picked(var key)

    width: parent?.width ?? 0
    spacing: 6
    Repeater {
        // Updated in place, so that a refresh does not swallow a click.
        model: ScriptModel { objectProp: "key"; values: tabs.entries }
        PopupButton {
            required property var modelData
            width: (tabs.width + tabs.spacing) / tabs.entries.length - tabs.spacing
            label: modelData.label
            filled: modelData.key === tabs.current
            tint: filled && modelData.tint || Theme.accent
            onClicked: tabs.picked(modelData.key)
        }
    }
}
