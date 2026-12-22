import QtQuick
import Quickshell
import ".."

PopupWindow {
    id: popup
    required property Item anchorItem
    required property Item panel
    anchor.item: anchorItem
    anchor.rect.x: anchorItem ? anchorItem.width / 2 : 0
    anchor.rect.y: anchorItem ? anchorItem.height + 10 : 0
    anchor.gravity: Edges.Bottom
    implicitWidth: 406
    implicitHeight: panel.implicitHeight + 28
    visible: false
    color: "transparent"
    grabFocus: true
    onVisibleChanged: if (visible) frame.forceActiveFocus()

    Rectangle {
        id: frame
        anchors.fill: parent
        color: Theme.background
        radius: Theme.radius
        border.color: Theme.grayDark
        Keys.onEscapePressed: popup.visible = false
        Item {
            anchors.fill: parent
            anchors.margins: 14
            children: [popup.panel]
        }
    }
}
