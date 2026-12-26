// A short list to pick from. Entries are { key, glyph, tint, label, active }
// with an optional gray note and a mark at the end.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."

PanelPopup {
    id: menu
    property var entries: []
    signal picked(var entry)
    margin: 6
    implicitWidth: rows.widest + 2 * margin

    panel: Column {
        id: rows
        spacing: 2
        // Rows as wide as the widest one. Taking the width of the column would
        // be a loop, which collapses the menu without a warning.
        readonly property real widest: {
            let width = 0;
            for (let i = 0; i < children.length; i++) width = Math.max(width, children[i].implicitWidth);
            return width;
        }
        Repeater {
            // Updated in place, so the menu keeps its size meanwhile.
            model: ScriptModel { objectProp: "key"; values: menu.entries }
            MouseArea {
                id: entry
                required property var modelData
                readonly property color tint: modelData.tint
                width: rows.widest
                implicitWidth: content.implicitWidth + 24
                height: 32
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    menu.picked(modelData);
                    menu.visible = false;
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: Qt.rgba(entry.tint.r, entry.tint.g, entry.tint.b,
                                   entry.containsMouse ? 0.18 : entry.modelData.active ? 0.10 : 0)
                }
                Row {
                    id: content
                    anchors.verticalCenter: parent.verticalCenter
                    x: 10
                    spacing: 8
                    PanelText { text: entry.modelData.glyph; color: entry.tint; font.pixelSize: Theme.fontSize }
                    PanelText {
                        text: entry.modelData.label
                        color: entry.modelData.active ? Theme.bright : Theme.foreground
                        font.pixelSize: Theme.fontSize - 1
                        font.weight: entry.modelData.active ? Font.DemiBold : Font.Normal
                    }
                    PanelText { visible: !!text; text: entry.modelData.note ?? ""; color: Theme.gray; font.pixelSize: Theme.fontSize - 2 }
                    PanelText { visible: !!text; text: entry.modelData.mark ?? ""; color: entry.tint; font.pixelSize: Theme.fontSize - 2 }
                }
            }
        }
    }
}
