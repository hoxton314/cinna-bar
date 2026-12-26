// A panel under an item of the bar. Escape or a click outside closes it.
import QtQuick
import Quickshell
import ".."

PopupWindow {
    id: popup
    property Item anchorItem: null
    required property Item panel
    property int margin: 14
    // Give the keyboard back to the panel, after a text field in it is done.
    function focusPanel() { frame.forceActiveFocus(); }

    anchor.item: anchorItem
    anchor.rect.x: anchorItem ? anchorItem.width / 2 : 0
    anchor.rect.y: anchorItem ? anchorItem.height + 10 : 0
    anchor.gravity: Edges.Bottom
    implicitWidth: 406
    implicitHeight: panel.implicitHeight + 2 * margin
    visible: false
    color: "transparent"
    grabFocus: true
    onVisibleChanged: if (visible) focusPanel()

    Rectangle {
        id: frame
        anchors.fill: parent
        color: Theme.background
        radius: Theme.radius
        border.color: Theme.grayDark
        Keys.onEscapePressed: popup.visible = false
        Item {
            anchors.fill: parent
            anchors.margins: popup.margin
            children: [popup.panel]
        }
    }
}
