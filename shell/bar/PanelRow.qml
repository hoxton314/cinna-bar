// A network or device in a list: icon, name and state, with buttons while the
// pointer or the keyboard is on it.
import QtQuick
import ".."

Pressable {
    id: row
    property string glyph: ""
    property color tint: Theme.foreground
    property string title: ""
    property string badge: ""      // a small glyph after the title
    property string status: ""
    property color statusColor: Theme.gray
    property string detail: ""
    property color detailColor: Theme.gray
    property bool active: false
    property bool ready: true      // the buttons can be used now
    property alias actions: buttons.data

    width: parent?.width ?? 0
    height: detail ? 62 : 44
    cursorShape: active ? Qt.ArrowCursor : Qt.PointingHandCursor

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: row.active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
             : row.containsMouse ? Theme.pill : "transparent"
    }
    PanelText {
        id: icon
        x: 10
        width: 22
        anchors.verticalCenter: parent.verticalCenter
        text: row.glyph
        color: row.active ? Theme.accent : row.tint
        font.pixelSize: Theme.fontSize
    }
    Column {
        anchors { left: icon.right; leftMargin: 8; verticalCenter: parent.verticalCenter; right: parent.right }
        // Only reserve room for the buttons while they show.
        anchors.rightMargin: buttons.visible && buttons.width ? buttons.width + 16 : 10
        spacing: 1
        Row {
            width: parent.width
            spacing: 6
            PanelText {
                id: name
                width: Math.min(implicitWidth, parent.width - (badge.visible ? badge.width + 6 : 0))
                text: row.title
                color: row.active ? Theme.bright : Theme.foreground
                font.pixelSize: Theme.fontSize - 2
                font.weight: row.active ? Font.DemiBold : Font.Normal
            }
            PanelText {
                id: badge
                visible: !!text
                anchors.verticalCenter: name.verticalCenter
                text: row.badge
                color: Theme.gray
                font.pixelSize: Theme.fontSize - 5
            }
        }
        PanelText { visible: !!text; width: parent.width; text: row.status; color: row.statusColor; font.pixelSize: Theme.fontSize - 5 }
        PanelText { visible: !!text; width: parent.width; text: row.detail; color: row.detailColor; font.pixelSize: Theme.fontSize - 5 }
    }
    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 6
        visible: row.ready && (row.containsMouse || row.activeFocus || [...children].some(button => button.activeFocus))
    }
}
