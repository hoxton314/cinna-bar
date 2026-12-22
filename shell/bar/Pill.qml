// Reusable rounded "pill" surface. Lays its declared children out in a
// horizontal row; width tracks the visible children (so collapsed modules and
// their dividers free up space). Used for the right-side groups + the clock.
import QtQuick
import ".." // Theme

Rectangle {
    id: root

    default property alias content: row.data
    property int hpad: 12
    property int spacing: 8

    color: Theme.pill
    radius: Theme.radius
    implicitHeight: Theme.pillHeight
    implicitWidth: row.implicitWidth + hpad * 2

    Row {
        id: row
        anchors.centerIn: parent
        spacing: root.spacing
    }
}
