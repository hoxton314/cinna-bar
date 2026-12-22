// Reusable hover tooltip rendered as a Quickshell popup (QtQuick.Controls
// ToolTip gets clipped by the thin bar window, so we use a real popup window).
// Drop one inside a hovered item, set `target` + `text` + `show`.
import QtQuick
import Quickshell
import ".." // Theme

PopupWindow {
    id: tip

    property Item target: parent
    property string text: ""
    property bool show: false

    anchor.item: target
    anchor.rect.x: target ? target.width / 2 : 0
    anchor.rect.y: target ? target.height + 6 : 0
    anchor.gravity: Edges.Bottom

    implicitWidth: label.implicitWidth + 18
    implicitHeight: label.implicitHeight + 12
    visible: show && text !== ""
    color: "transparent"

    Rectangle {
        anchors.fill: parent
        color: Theme.pill
        radius: 6
        border.color: Theme.grayDark
        border.width: 1

        Text {
            id: label
            anchors.centerIn: parent
            text: tip.text
            textFormat: Text.PlainText
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 3
            horizontalAlignment: Text.AlignHCenter
            lineHeight: 1.1
        }
    }
}
