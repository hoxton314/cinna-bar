// A quiet link at the end of a panel, under a thin line.
import QtQuick
import ".."

Column {
    id: footer
    property string label: ""
    signal clicked()

    width: parent?.width ?? 0
    spacing: 8
    Rectangle { width: parent.width; height: 1; color: Theme.pill }
    MouseArea {
        id: link
        width: parent.width
        height: 26
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: footer.clicked()
        PanelText {
            anchors.fill: parent
            anchors.leftMargin: 4
            text: footer.label
            color: link.containsMouse ? Theme.bright : Theme.gray
        }
    }
}
