// Thin vertical 1px divider between items inside a pill.
import QtQuick
import ".." // Theme

Rectangle {
    width: 1
    height: 16
    color: Theme.divider
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
}
