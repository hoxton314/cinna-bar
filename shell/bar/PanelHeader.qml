// The first line of a panel: its name, and buttons or a switch on the right.
import QtQuick
import ".."

Item {
    id: header
    property string glyph: ""
    property color tint: Theme.accent
    property string title: ""
    default property alias actions: right.data

    width: parent?.width ?? 0
    implicitHeight: 26

    Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        PanelText {
            visible: !!header.glyph
            text: header.glyph
            color: header.tint
            font.pixelSize: Theme.fontSize
        }
        PanelText {
            text: header.title
            color: Theme.bright
            font.pixelSize: Theme.fontSize
            font.bold: true
        }
    }
    Row {
        id: right
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12
    }
}
